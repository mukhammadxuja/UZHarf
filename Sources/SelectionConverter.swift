import AppKit
import ApplicationServices
import Carbon.HIToolbox

@MainActor
final class SelectionConverter {
    private var isWorking = false

    func convertSelectedText(
        groups: Set<RuleGroup>,
        direction: ConversionDirection = .toNew,
        smartBypass: Bool = true,
        exceptions: Set<String> = Set(ReplacementEngine.defaultExceptions)
    ) {
        guard !isWorking, !groups.isEmpty,
              let targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              targetPID != ProcessInfo.processInfo.processIdentifier else { return }

        if convertThroughAccessibility(
            groups: groups,
            direction: direction,
            smartBypass: smartBypass,
            exceptions: exceptions
        ) { return }
        convertThroughClipboard(
            groups: groups,
            direction: direction,
            smartBypass: smartBypass,
            exceptions: exceptions,
            targetPID: targetPID
        )
    }

    func convertClipboardInPlace(
        groups: Set<RuleGroup>,
        direction: ConversionDirection = .toNew,
        smartBypass: Bool = true,
        exceptions: Set<String> = Set(ReplacementEngine.defaultExceptions)
    ) {
        guard !groups.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        guard let current = pasteboard.string(forType: .string), !current.isEmpty else { return }
        let converted = TextConverter.convert(
            current,
            groups: groups,
            direction: direction,
            smartBypass: smartBypass,
            exceptions: exceptions
        )
        guard converted != current else { return }
        pasteboard.clearContents()
        pasteboard.setString(converted, forType: .string)
    }

    private func convertThroughAccessibility(
        groups: Set<RuleGroup>,
        direction: ConversionDirection,
        smartBypass: Bool,
        exceptions: Set<String>
    ) -> Bool {
        let system = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            system, kAXFocusedUIElementAttribute as CFString, &focusedValue
        ) == .success, let focusedValue,
              CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else { return false }
        let focused = focusedValue as! AXUIElement
        var selectedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            focused, kAXSelectedTextAttribute as CFString, &selectedValue
        ) == .success, let selected = selectedValue as? String, !selected.isEmpty else {
            return false
        }
        let converted = TextConverter.convert(
            selected,
            groups: groups,
            direction: direction,
            smartBypass: smartBypass,
            exceptions: exceptions
        )
        guard converted != selected else { return true }
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(
            focused, kAXSelectedTextAttribute as CFString, &settable
        ) == .success, settable.boolValue else { return false }
        return AXUIElementSetAttributeValue(
            focused, kAXSelectedTextAttribute as CFString, converted as CFTypeRef
        ) == .success
    }

    private func convertThroughClipboard(
        groups: Set<RuleGroup>,
        direction: ConversionDirection,
        smartBypass: Bool,
        exceptions: Set<String>,
        targetPID: pid_t
    ) {
        let pasteboard = NSPasteboard.general
        let original = pasteboard.pasteboardItems?.map { item in
            item.types.compactMap { type -> (NSPasteboard.PasteboardType, Data)? in
                guard let data = item.data(forType: type) else { return nil }
                return (type, data)
            }
        } ?? []
        let initialChangeCount = pasteboard.changeCount
        guard postCommandKey(CGKeyCode(kVK_ANSI_C)) else { return }
        isWorking = true

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self else { return }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID else {
                if pasteboard.changeCount != initialChangeCount {
                    self.restore(original, to: pasteboard)
                }
                self.isWorking = false
                return
            }
            guard pasteboard.changeCount != initialChangeCount,
                  let selected = pasteboard.string(forType: .string), !selected.isEmpty else {
                self.isWorking = false
                return
            }
            let converted = TextConverter.convert(
                selected,
                groups: groups,
                direction: direction,
                smartBypass: smartBypass,
                exceptions: exceptions
            )
            if converted == selected {
                self.restore(original, to: pasteboard)
                self.isWorking = false
                return
            }
            pasteboard.clearContents()
            guard pasteboard.setString(converted, forType: .string) else {
                self.restore(original, to: pasteboard)
                self.isWorking = false
                return
            }
            let pastedChangeCount = pasteboard.changeCount
            guard self.postCommandKey(CGKeyCode(kVK_ANSI_V)) else {
                self.restore(original, to: pasteboard)
                self.isWorking = false
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if pasteboard.changeCount == pastedChangeCount {
                    self.restore(original, to: pasteboard)
                }
                self.isWorking = false
            }
        }
    }

    private func restore(
        _ snapshot: [[(NSPasteboard.PasteboardType, Data)]], to pasteboard: NSPasteboard
    ) {
        pasteboard.clearContents()
        let items = snapshot.map { entries -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in entries {
                item.setData(data, forType: type)
            }
            return item
        }
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }

    private func postCommandKey(_ keyCode: CGKeyCode) -> Bool {
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}
