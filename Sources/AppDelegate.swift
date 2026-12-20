import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

private let hotkeyCallback: EventHandlerUPP = { _, event, context in
    guard let context, let event else { return OSStatus(eventNotHandledErr) }
    var identifier = EventHotKeyID(signature: 0, id: 0)
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier
    )
    guard status == noErr else { return OSStatus(eventNotHandledErr) }
    let app = Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async { [weak app] in
        switch identifier.id {
        case 1: app?.toggleActive()
        case 2: app?.convertSelection()
        case 3: app?.skipNextWord()
        case 4: app?.convertSelectionReverse()
        default: break
        }
    }
    return noErr
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let keyboard = KeyboardEventTap()
    private let selectionConverter = SelectionConverter()
    private let settings = SettingsModel()
    private let updateChecker = UpdateChecker()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let toggleItem = NSMenuItem()
    private let pauseAppItem = NSMenuItem()
    private let directionItem = NSMenuItem()
    private let convertItem = NSMenuItem()
    private let reverseConvertItem = NSMenuItem()
    private let bypassItem = NSMenuItem()
    private let settingsItem = NSMenuItem()
    private let loginItem = NSMenuItem()
    private let accessibilityItem = NSMenuItem()
    private let updateItem = NSMenuItem()
    private let quitItem = NSMenuItem()
    private let defaults = UserDefaults.standard
    private let activePreference = "conversionActive"
    private var permissionTimer: Timer?
    private var tapHealthTimer: Timer?
    private var lastKnownTrusted = false
    private var trustReadyAt = Date.distantPast
    private var isActive = true
    private var hotkey: EventHotKeyRef?
    private var selectionHotkey: EventHotKeyRef?
    private var reverseSelectionHotkey: EventHotKeyRef?
    private var bypassHotkey: EventHotKeyRef?
    private var registeredShortcut: Shortcut?
    private var hotkeyHandler: EventHandlerRef?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") {
            NSApp.applicationIconImage = NSImage(contentsOf: iconURL)
        }
        defaults.register(defaults: [activePreference: true])
        isActive = defaults.bool(forKey: activePreference)
        settings.onChange = { [weak self] in self?.refreshAccessibility() }
        keyboard.onPasteDetected = { [weak self] in
            guard let self, self.settings.autoConvertPaste else { return }
            let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            self.selectionConverter.convertClipboardInPlace(
                groups: self.settings.groups(for: bundleID),
                direction: self.settings.direction,
                smartBypass: self.settings.smartBypass,
                exceptions: Set(self.settings.exceptions)
            )
        }
        syncKeyboardSettings()
        configureMenu()
        installHotkeyHandler()
        registerActionHotkeys()
        if !registerHotkey(settings.shortcut) {
            settings.shortcut = .standard
            _ = registerHotkey(.standard)
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activeApplicationChanged),
            name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activeApplicationChanged),
            name: NSWorkspace.didWakeNotification, object: nil
        )

        let healthTimer = Timer(timeInterval: 3, target: self,
                                selector: #selector(checkTapHealth), userInfo: nil, repeats: true)
        healthTimer.tolerance = 0.5
        tapHealthTimer = healthTimer
        RunLoop.main.add(healthTimer, forMode: .common)

        refreshAccessibility()
        if !AXIsProcessTrusted() {
            showAccessibilityAlert()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        tapHealthTimer?.invalidate()
        if let hotkey { UnregisterEventHotKey(hotkey) }
        if let selectionHotkey { UnregisterEventHotKey(selectionHotkey) }
        if let reverseSelectionHotkey { UnregisterEventHotKey(reverseSelectionHotkey) }
        if let bypassHotkey { UnregisterEventHotKey(bypassHotkey) }
        if let hotkeyHandler { RemoveEventHandler(hotkeyHandler) }
        keyboard.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshAccessibility()
        refreshLoginItem()
        refreshMenuTitles()
    }

    private func configureMenu() {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        toggleItem.target = self
        toggleItem.action = #selector(toggleActive)
        pauseAppItem.target = self
        pauseAppItem.action = #selector(toggleCurrentApp)
        directionItem.target = self
        directionItem.action = #selector(toggleDirection)
        convertItem.target = self
        convertItem.action = #selector(convertSelection)
        reverseConvertItem.target = self
        reverseConvertItem.action = #selector(convertSelectionReverse)
        bypassItem.target = self
        bypassItem.action = #selector(skipNextWord)
        settingsItem.target = self
        settingsItem.action = #selector(openSettings)
        settingsItem.keyEquivalent = ","
        loginItem.target = self
        loginItem.action = #selector(toggleLaunchAtLogin)
        accessibilityItem.target = self
        accessibilityItem.action = #selector(openAccessibilitySettings)
        updateItem.target = self
        updateItem.action = #selector(checkUpdates)
        quitItem.target = NSApp
        quitItem.action = #selector(NSApplication.terminate(_:))
        quitItem.keyEquivalent = "q"

        for item in [
            toggleItem, pauseAppItem, directionItem, .separator(),
            convertItem, reverseConvertItem, bypassItem, .separator(),
            settingsItem, loginItem, accessibilityItem, updateItem, .separator(),
            quitItem,
        ] {
            menu.addItem(item)
        }
        statusItem.menu = menu
        refreshLoginItem()
        refreshMenuTitles()
    }

    private func refreshMenuTitles() {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier
        let isSelf = bundleID == Bundle.main.bundleIdentifier
        let appName = frontApp?.localizedName ?? settings.tr("joriy ilova", "this app")

        if isSelf || bundleID == nil {
            pauseAppItem.isEnabled = false
            pauseAppItem.title = settings.tr("Bu ilovada o‘chirish", "Pause for this app")
        } else {
            pauseAppItem.isEnabled = true
            let paused = settings.isAppPaused(bundleID)
            pauseAppItem.title = paused
                ? settings.tr("\(appName)’da yoqish", "Resume for \(appName)")
                : settings.tr("\(appName)’da o‘chirish", "Pause for \(appName)")
        }

        directionItem.title = settings.direction == .toNew
            ? settings.tr("Rejim: Yangi (ö, ğ, ş, ç) → Eski", "Mode: New (ö, ğ, ş, ç) → Old")
            : settings.tr("Rejim: Eski (o', g', sh, ch) → Yangi", "Mode: Old (o', g', sh, ch) → New")

        convertItem.title = settings.tr("Belgilangan matnni o‘girish (⌃⌥Y)", "Convert Selection (⌃⌥Y)")
        reverseConvertItem.title = settings.tr("Teskari o‘girish (⌃⌥⇧Y)", "Reverse Convert (⌃⌥⇧Y)")
        bypassItem.title = settings.tr("Keyingi so‘zni o‘tkazish (⌃⌥B)", "Skip Next Word (⌃⌥B)")
        settingsItem.title = settings.tr("Sozlamalar…", "Settings…")
        quitItem.title = settings.tr("Chiqish", "Quit")

        switch updateChecker.status {
        case .updateAvailable(let version, _):
            updateItem.title = settings.tr("Yangilanish mavjud: v\(version)", "Update Available: v\(version)")
        case .checking:
            updateItem.title = settings.tr("Yangilanish tekshirilmoqda…", "Checking for Updates…")
        default:
            updateItem.title = settings.tr("Yangilanishni tekshirish", "Check for Updates")
        }
    }

    private func syncKeyboardSettings() {
        let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        keyboard.enabledGroups = settings.groups(for: bundleID)
        keyboard.direction = settings.direction
        keyboard.smartBypass = settings.smartBypass
        keyboard.exceptions = Set(settings.exceptions)
        keyboard.autoConvertPaste = settings.autoConvertPaste
    }

    @objc private func activeApplicationChanged(_ notification: Notification) {
        keyboard.resetBuffer()
        refreshAccessibility()
    }

    @objc fileprivate func toggleActive() {
        isActive.toggle()
        saveActivePreference()
    }

    @objc private func toggleCurrentApp() {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontApp.bundleIdentifier,
              bundleID != Bundle.main.bundleIdentifier else { return }
        let name = frontApp.localizedName ?? bundleID
        settings.toggleApp(bundleID: bundleID, name: name)
    }

    @objc private func toggleDirection() {
        settings.direction = settings.direction == .toNew ? .toOld : .toNew
    }

    @objc private func checkUpdates() {
        if case .updateAvailable = updateChecker.status {
            updateChecker.openLatestRelease()
        } else {
            updateChecker.check()
        }
        refreshMenuTitles()
    }

    private func saveActivePreference() {
        defaults.set(isActive, forKey: activePreference)
        refreshAccessibility()
    }

    private func refreshIndicator() {
        let active = keyboard.isRunning && isActive
        let title = active ? (settings.direction == .toNew ? "O‘Z" : "O'") : "EN"
        statusItem.button?.attributedTitle = NSAttributedString(
            string: title,
            attributes: active ? [:] : [.foregroundColor: NSColor.secondaryLabelColor]
        )
        let excluded = settings.groups(
            for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        ).isEmpty
        let status = active
            ? settings.tr("Faol", "Active")
            : (excluded
                ? settings.tr("Bu ilovada pauzada", "Paused for this app")
                : (isActive
                    ? settings.tr("Klaviatura ruxsati mavjud emas", "Keyboard access unavailable")
                    : settings.tr("Pauzada", "Paused")))
        statusItem.button?.toolTip = "ÖzHarf — \(status)"
        statusItem.button?.setAccessibilityLabel("ÖzHarf, \(status)")
        toggleItem.title = isActive
            ? settings.tr("Pauza (\(settings.shortcut.title))", "Pause (\(settings.shortcut.title))")
            : settings.tr("Yoqish (\(settings.shortcut.title))", "Activate (\(settings.shortcut.title))")
        refreshMenuTitles()
    }

    private func refreshAccessibility() {
        let trusted = AXIsProcessTrusted()
        if trusted && !lastKnownTrusted {
            trustReadyAt = Date().addingTimeInterval(2)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.refreshAccessibility()
            }
        }
        lastKnownTrusted = trusted
        let frontmostBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        syncKeyboardSettings()
        let activeGroups = settings.groups(for: frontmostBundle)
        let allowedApp = frontmostBundle != Bundle.main.bundleIdentifier &&
            !activeGroups.isEmpty
        if trusted && Date() >= trustReadyAt && isActive && allowedApp {
            keyboard.start()
        } else {
            keyboard.stop()
        }
        accessibilityItem.title = trusted
            ? (Date() < trustReadyAt
                ? settings.tr("Accessibility: Ruxsat berildi, ishga tushmoqda…", "Accessibility: Granted, starting…")
                : (isActive && allowedApp && !keyboard.isRunning
                    ? settings.tr("Accessibility: Ruxsat berildi, klaviatura tap mavjud emas", "Accessibility: Granted, keyboard tap unavailable")
                    : settings.tr("Accessibility: Ruxsat berilgan", "Accessibility: Granted")))
            : settings.tr("Accessibility: Ruxsat kerak…", "Accessibility: Permission required…")
        if trusted {
            permissionTimer?.invalidate()
            permissionTimer = nil
        }
        refreshIndicator()
    }

    private func showAccessibilityAlert() {
        let alert = NSAlert()
        alert.messageText = settings.tr("Accessibility ruxsatini bering", "Allow Accessibility access")
        alert.informativeText = settings.tr(
            "ÖzHarf yozayotganda harflarni almashtirish uchun Accessibility ruxsatidan foydalanadi.",
            "ÖzHarf uses Accessibility to replace Uzbek letter pairs as you type."
        )
        alert.addButton(withTitle: settings.tr("Sozlamalarni ochish", "Open System Settings"))
        alert.addButton(withTitle: settings.tr("Keyinroq", "Later"))
        activateForAlert()
        if alert.runModal() == .alertFirstButtonReturn {
            openAccessibilitySettings()
        }
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        if permissionTimer == nil && !keyboard.isRunning {
            let timer = Timer(timeInterval: 1, target: self, selector: #selector(checkPermission),
                              userInfo: nil, repeats: true)
            timer.tolerance = 0.25
            permissionTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    @objc private func checkPermission() {
        refreshAccessibility()
    }

    @objc private func checkTapHealth() {
        refreshAccessibility()
    }

    private func refreshLoginItem() {
        loginItem.title = settings.tr("Tizim bilan ishga tushish", "Launch at Login")
        loginItem.isEnabled = true
        loginItem.toolTip = nil
        switch SMAppService.mainApp.status {
        case .enabled:
            loginItem.state = .on
        case .requiresApproval:
            loginItem.state = .mixed
            loginItem.title = settings.tr("Tizim bilan ishga tushish (Tasdiq kerak)", "Launch at Login (Approval Required)")
            loginItem.toolTip = "System Settings → General → Login Items"
        case .notRegistered:
            loginItem.state = .off
        default:
            loginItem.state = .off
            loginItem.isEnabled = false
            loginItem.toolTip = settings.tr("Bu ilova paketi uchun mavjud emas.", "Launch at Login is unavailable for this app bundle.")
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled, .requiresApproval:
                try service.unregister()
            case .notRegistered:
                try service.register()
            default:
                break
            }
        } catch {
            let alert = NSAlert(error: error)
            activateForAlert()
            alert.runModal()
        }
        refreshLoginItem()
    }

    private func activateForAlert() {
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView(
                model: settings,
                updateChecker: updateChecker,
                currentShortcut: { [weak self] newShortcut in
                    self?.setShortcut(newShortcut) ?? false
                },
                openAccessibility: { [weak self] in self?.openAccessibilitySettings() }
            )
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 470, height: 640),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            window.title = "ÖzHarf Settings"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.toolbar = NSToolbar(identifier: "UzbekAutoConverterSettingsToolbar")
            window.toolbarStyle = .unified
            window.appearance = NSAppearance(named: .darkAqua)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.isMovableByWindowBackground = true
            window.hasShadow = true
            window.contentView = NSHostingView(rootView: view)
            window.contentView?.wantsLayer = true
            window.contentView?.layer?.cornerRadius = 24
            window.contentView?.layer?.masksToBounds = true
            window.center()
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        NSApp.setActivationPolicy(.accessory)
        settingsWindow?.makeKeyAndOrderFront(nil)
        activateForAlert()
        if let window = settingsWindow {
            DispatchQueue.main.async { [weak window] in
                guard let window,
                      let close = window.standardWindowButton(.closeButton) else { return }
                let horizontalOffset = 28 - close.frame.minX
                for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    guard let button = window.standardWindowButton(kind) else { continue }
                    button.setFrameOrigin(NSPoint(
                        x: button.frame.minX + horizontalOffset,
                        y: button.frame.minY
                    ))
                }
            }
        }
    }

    private func setShortcut(_ newShortcut: Shortcut) -> Bool {
        guard registerHotkey(newShortcut) else {
            settings.errorMessage = settings.tr(
                "Bu qisqa tugma band. Boshqasini tanlang.",
                "This shortcut is already in use. Choose another one."
            )
            return false
        }
        settings.shortcut = newShortcut
        settings.errorMessage = nil
        refreshIndicator()
        return true
    }

    @objc fileprivate func convertSelection() {
        guard isActive, AXIsProcessTrusted() else { return }
        let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        selectionConverter.convertSelectedText(
            groups: settings.groups(for: bundleID),
            direction: settings.direction,
            smartBypass: settings.smartBypass,
            exceptions: Set(settings.exceptions)
        )
    }

    @objc fileprivate func convertSelectionReverse() {
        guard isActive, AXIsProcessTrusted() else { return }
        let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let reverse: ConversionDirection = settings.direction == .toNew ? .toOld : .toNew
        selectionConverter.convertSelectedText(
            groups: settings.groups(for: bundleID),
            direction: reverse,
            smartBypass: settings.smartBypass,
            exceptions: Set(settings.exceptions)
        )
    }

    @objc fileprivate func skipNextWord() {
        if keyboard.isRunning { keyboard.beginBypassNextWord() }
    }

    private func registerActionHotkeys() {
        let target = GetApplicationEventTarget()
        let modifiers = UInt32(controlKey | optionKey)
        let selectionID = EventHotKeyID(signature: 0x555A_424B, id: 2)
        let bypassID = EventHotKeyID(signature: 0x555A_424B, id: 3)
        let reverseID = EventHotKeyID(signature: 0x555A_424B, id: 4)
        _ = RegisterEventHotKey(
            UInt32(kVK_ANSI_Y), modifiers, selectionID, target, 0, &selectionHotkey
        )
        _ = RegisterEventHotKey(
            UInt32(kVK_ANSI_B), modifiers, bypassID, target, 0, &bypassHotkey
        )
        _ = RegisterEventHotKey(
            UInt32(kVK_ANSI_Y), modifiers | UInt32(shiftKey), reverseID, target, 0, &reverseSelectionHotkey
        )
    }

    private func installHotkeyHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let context = Unmanaged.passUnretained(self).toOpaque()
        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(), hotkeyCallback, 1, &eventType, context, &hotkeyHandler
        )
        guard handlerStatus == noErr else {
            settings.errorMessage = settings.tr(
                "Global hotkey ro‘yxatdan o‘tmadi.",
                "Failed to register global hotkey."
            )
            return
        }
    }

    private func registerHotkey(_ shortcut: Shortcut) -> Bool {
        if registeredShortcut == shortcut { return true }
        let identifier = EventHotKeyID(signature: 0x555A_424B, id: 1)
        let previousShortcut = registeredShortcut
        if let hotkey {
            UnregisterEventHotKey(hotkey)
            self.hotkey = nil
            registeredShortcut = nil
        }
        var replacement: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode, shortcut.modifiers, identifier,
            GetApplicationEventTarget(), 0, &replacement
        )
        guard status == noErr, let replacement else {
            if let previousShortcut {
                var restored: EventHotKeyRef?
                let restoreStatus = RegisterEventHotKey(
                    previousShortcut.keyCode, previousShortcut.modifiers, identifier,
                    GetApplicationEventTarget(), 0, &restored
                )
                if restoreStatus == noErr {
                    hotkey = restored
                    registeredShortcut = previousShortcut
                }
            }
            return false
        }
        hotkey = replacement
        registeredShortcut = shortcut
        return true
    }
}
