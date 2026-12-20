import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation

private let keyboardCallback: CGEventTapCallBack = { proxy, type, event, context in
    guard let context else { return Unmanaged.passUnretained(event) }
    let keyboard = Unmanaged<KeyboardEventTap>.fromOpaque(context).takeUnretainedValue()
    return keyboard.handle(proxy: proxy, type: type, event: event)
}

final class KeyboardEventTap {
    private static let syntheticTag: Int64 = 0x1337
    private static let shortcutModifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate]
    private static let hardResetKeyCodes: Set<Int64> = [
        Int64(kVK_Escape), Int64(kVK_Delete), Int64(kVK_ForwardDelete),
        Int64(kVK_LeftArrow), Int64(kVK_RightArrow), Int64(kVK_UpArrow), Int64(kVK_DownArrow),
        Int64(kVK_Home), Int64(kVK_End), Int64(kVK_PageUp), Int64(kVK_PageDown),
    ]
    private static let wordFinishKeyCodes: Set<Int64> = [
        Int64(kVK_Space), Int64(kVK_Return), Int64(kVK_ANSI_KeypadEnter), Int64(kVK_Tab),
    ]
    private static let wordFinishPunctuation: Set<Character> = [
        ",", ";", "!", "?", ")", "]", "}", "\"",
    ]

    private let eventSource = CGEventSource(stateID: .privateState)
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var engine = ReplacementEngine()
    private var swallowedKeys: Set<Int64> = []
    private var pendingUndo: (original: String, deleteCount: Int)?
    private var bypassNextWord = false
    private var retryAfter = Date.distantPast
    private var consecutiveDisables = 0
    private var startedAt: Date?

    var autoConvertPaste = false
    var onPasteDetected: (() -> Void)?

    var enabledGroups: Set<RuleGroup> {
        get { engine.enabledGroups }
        set {
            guard engine.enabledGroups != newValue else { return }
            engine.enabledGroups = newValue
            pendingUndo = nil
        }
    }

    var direction: ConversionDirection {
        get { engine.direction }
        set {
            guard engine.direction != newValue else { return }
            engine.direction = newValue
            pendingUndo = nil
        }
    }

    var smartBypass: Bool {
        get { engine.smartBypass }
        set {
            guard engine.smartBypass != newValue else { return }
            engine.smartBypass = newValue
        }
    }

    var exceptions: Set<String> {
        get { engine.exceptions }
        set {
            guard engine.exceptions != newValue else { return }
            engine.exceptions = newValue
        }
    }

    var isRunning: Bool {
        guard let tap else { return false }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    @discardableResult
    func start() -> Bool {
        if isRunning { return true }
        guard Date() >= retryAfter else { return false }
        stop()
        guard eventSource != nil else { return false }

        let eventTypes: [CGEventType] = [
            .keyDown, .keyUp,
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
        ]
        let mask = eventTypes.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: keyboardCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            retryAfter = Date().addingTimeInterval(5)
            return false
        }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }

        self.tap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        startedAt = Date()
        if isRunning { return true }
        stop()
        retryAfter = Date().addingTimeInterval(5)
        return false
    }

    func stop() {
        if let tap, CFMachPortIsValid(tap) {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        if let tap {
            CFMachPortInvalidate(tap)
            self.tap = nil
        }
        startedAt = nil
        resetBuffer()
        swallowedKeys.removeAll()
    }

    func resetBuffer() {
        engine.reset()
        pendingUndo = nil
        bypassNextWord = false
    }

    func beginBypassNextWord() {
        resetBuffer()
        bypassNextWord = true
    }

    fileprivate func handle(
        proxy: CGEventTapProxy, type: CGEventType, event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        let original = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            resetBuffer()
            swallowedKeys.removeAll()
            if let startedAt, Date().timeIntervalSince(startedAt) > 30 {
                consecutiveDisables = 0
            }
            consecutiveDisables = min(consecutiveDisables + 1, 5)
            let delay = min(60.0, Double(1 << consecutiveDisables))
            retryAfter = Date().addingTimeInterval(
                type == .tapDisabledByUserInput ? max(10, delay) : delay
            )
            // Tear down after this callback returns so the event pipeline is never
            // re-enabled repeatedly while macOS is changing its permission state.
            DispatchQueue.main.async { [weak self] in self?.stop() }
            return original
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticTag {
            return original
        }

        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            resetBuffer()
            return original
        case .keyDown, .keyUp:
            break
        default:
            return original
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp {
            return swallowedKeys.remove(keyCode) == nil ? original : nil
        }

        let shortcut = event.flags.intersection(Self.shortcutModifiers)
        // A forwarded auto-repeat will need its corresponding physical key-up.
        swallowedKeys.remove(keyCode)

        // Optional: convert clipboard text right before Cmd+V pastes it.
        if autoConvertPaste && keyCode == Int64(kVK_ANSI_V) && shortcut == .maskCommand {
            onPasteDetected?()
            resetBuffer()
            return original
        }

        if keyCode == Int64(kVK_Delete), shortcut.isEmpty,
           let undo = pendingUndo {
            pendingUndo = nil
            engine.reset()
            if postText(undo.original, deleteCount: undo.deleteCount, through: proxy) {
                swallowedKeys.insert(keyCode)
                return nil
            }
        }
        pendingUndo = nil

        guard shortcut.isEmpty else {
            resetBuffer()
            return original
        }

        if Self.wordFinishKeyCodes.contains(keyCode) {
            if let revert = engine.finishWordIfNeeded() {
                _ = postText(revert.text, deleteCount: revert.deleteCount, through: proxy)
            }
            if bypassNextWord { bypassNextWord = false }
            return original
        }

        if Self.hardResetKeyCodes.contains(keyCode) {
            resetBuffer()
            return original
        }

        guard let character = typedCharacter(in: event) else {
            resetBuffer()
            return original
        }

        if bypassNextWord {
            let isWordCharacter = character.isLetter || character.isNumber ||
                ReplacementEngine.apostrophes.contains(character)
            if !isWordCharacter {
                bypassNextWord = false
            }
            engine.reset()
            return original
        }

        if Self.wordFinishPunctuation.contains(character) {
            if let revert = engine.finishWordIfNeeded() {
                _ = postText(revert.text, deleteCount: revert.deleteCount, through: proxy)
            }
            return original
        }

        guard let replacement = engine.process(character) else { return original }
        guard postText(replacement.text, deleteCount: replacement.deleteCount, through: proxy)
        else { return original }
        pendingUndo = (original: replacement.original, deleteCount: replacement.text.count)
        swallowedKeys.insert(keyCode)
        return nil
    }

    private func typedCharacter(in event: CGEvent) -> Character? {
        var units = [UniChar](repeating: 0, count: 8)
        var length = 0
        units.withUnsafeMutableBufferPointer { buffer in
            event.keyboardGetUnicodeString(
                maxStringLength: buffer.count,
                actualStringLength: &length,
                unicodeString: buffer.baseAddress
            )
        }
        guard length > 0, length < units.count else { return nil }
        let text = String(decoding: units.prefix(length), as: UTF16.self)
        guard text.count == 1, let character = text.first,
              !character.isWhitespace, !character.isNewline else { return nil }
        return character
    }

    private func postText(_ text: String, deleteCount: Int, through proxy: CGEventTapProxy) -> Bool {
        // Inline autocomplete (e.g. browser address bars) leaves the suggested suffix
        // selected after the typed character. A single Backspace deletes only that
        // selection instead of the previous character, producing doubled letters like "cçatgpt".
        let totalDeletes = deleteCount > 0 && hasSelectedText() ? deleteCount + 1 : deleteCount
        var events: [CGEvent] = []
        events.reserveCapacity(totalDeletes * 2 + 2)
        for _ in 0..<totalDeletes {
            guard let eraseDown = makeKey(CGKeyCode(kVK_Delete), down: true),
                  let eraseUp = makeKey(CGKeyCode(kVK_Delete), down: false) else { return false }
            events.append(eraseDown)
            events.append(eraseUp)
        }
        guard let insertDown = makeKey(0, down: true),
              let insertUp = makeKey(0, down: false) else { return false }

        let units = Array(text.utf16)
        units.withUnsafeBufferPointer { buffer in
            insertDown.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
            insertUp.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
        }
        events.append(insertDown)
        events.append(insertUp)
        for event in events {
            event.tapPostEvent(proxy)
        }
        return true
    }

    private func hasSelectedText() -> Bool {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.05)
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            system, kAXFocusedUIElementAttribute as CFString, &focusedValue
        ) == .success, let focusedValue,
              CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else { return false }
        let focused = focusedValue as! AXUIElement
        AXUIElementSetMessagingTimeout(focused, 0.05)

        var rangeValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            focused, kAXSelectedTextRangeAttribute as CFString, &rangeValue
        ) == .success, let rangeValue,
           CFGetTypeID(rangeValue) == AXValueGetTypeID() {
            var range = CFRange()
            if AXValueGetValue(rangeValue as! AXValue, .cfRange, &range) {
                return range.length > 0
            }
        }

        var textValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            focused, kAXSelectedTextAttribute as CFString, &textValue
        ) == .success, let text = textValue as? String {
            return !text.isEmpty
        }
        return false
    }

    private func makeKey(_ code: CGKeyCode, down: Bool) -> CGEvent? {
        guard let eventSource,
              let event = CGEvent(keyboardEventSource: eventSource, virtualKey: code, keyDown: down)
        else { return nil }
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticTag)
        return event
    }
}
