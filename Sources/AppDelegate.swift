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
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let toggleItem = NSMenuItem()
    private let loginItem = NSMenuItem()
    private let accessibilityItem = NSMenuItem()
    private let defaults = UserDefaults.standard
    private let activePreference = "conversionActive"
    private var permissionTimer: Timer?
    private var tapHealthTimer: Timer?
    private var lastKnownTrusted = false
    private var trustReadyAt = Date.distantPast
    private var isActive = true
    private var hotkey: EventHotKeyRef?
    private var selectionHotkey: EventHotKeyRef?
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
        keyboard.enabledGroups = settings.enabledGroups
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
        if let bypassHotkey { UnregisterEventHotKey(bypassHotkey) }
        if let hotkeyHandler { RemoveEventHandler(hotkeyHandler) }
        keyboard.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshAccessibility()
        refreshLoginItem()
    }

    private func configureMenu() {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        toggleItem.target = self
        toggleItem.action = #selector(toggleActive)
        loginItem.target = self
        loginItem.action = #selector(toggleLaunchAtLogin)
        accessibilityItem.target = self
        accessibilityItem.action = #selector(openAccessibilitySettings)
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        let convertItem = NSMenuItem(title: "Convert Selection (⌃⌥Y)", action: #selector(convertSelection), keyEquivalent: "")
        convertItem.target = self
        let bypassItem = NSMenuItem(title: "Skip Next Word (⌃⌥B)", action: #selector(skipNextWord), keyEquivalent: "")
        bypassItem.target = self

        let quit = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        for item in [toggleItem, convertItem, bypassItem, settingsItem, .separator(),
                     loginItem, accessibilityItem, .separator(), quit] {
            menu.addItem(item)
        }
        statusItem.menu = menu
        refreshLoginItem()
    }

    @objc private func activeApplicationChanged(_ notification: Notification) {
        keyboard.resetBuffer()
        refreshAccessibility()
    }

    @objc fileprivate func toggleActive() {
        isActive.toggle()
        saveActivePreference()
    }

    private func saveActivePreference() {
        defaults.set(isActive, forKey: activePreference)
        refreshAccessibility()
    }

    private func refreshIndicator() {
        let active = keyboard.isRunning && isActive
        let title = active ? "O‘Z" : "EN"
        statusItem.button?.attributedTitle = NSAttributedString(
            string: title,
            attributes: active ? [:] : [.foregroundColor: NSColor.secondaryLabelColor]
        )
        let excluded = settings.groups(
            for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        ).isEmpty
        let status = active ? "Active" : (excluded ? "Paused for this app" :
            (isActive ? "Keyboard access unavailable" : "Paused"))
        statusItem.button?.toolTip = "Uzbek Auto Converter — \(status)"
        statusItem.button?.setAccessibilityLabel("Uzbek Auto Converter, \(status)")
        toggleItem.title = isActive ? "Pause (\(settings.shortcut.title))"
            : "Activate (\(settings.shortcut.title))"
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
        let activeGroups = settings.groups(for: frontmostBundle)
        keyboard.enabledGroups = activeGroups
        let allowedApp = frontmostBundle != Bundle.main.bundleIdentifier &&
            !activeGroups.isEmpty
        if trusted && Date() >= trustReadyAt && isActive && allowedApp {
            keyboard.start()
        } else {
            keyboard.stop()
        }
        accessibilityItem.title = trusted
            ? (Date() < trustReadyAt
                ? "Accessibility: Granted, starting…"
                : (isActive && allowedApp && !keyboard.isRunning
                    ? "Accessibility: Granted, keyboard tap unavailable"
                    : "Accessibility: Granted"))
            : "Accessibility: Permission required…"
        if trusted {
            permissionTimer?.invalidate()
            permissionTimer = nil
        }
        refreshIndicator()
    }

    private func showAccessibilityAlert() {
        let alert = NSAlert()
        alert.messageText = "Allow Accessibility access"
        alert.informativeText = "Uzbek Auto Converter uses Accessibility to replace Uzbek letter pairs as you type."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")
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
        loginItem.title = "Launch at Login"
        loginItem.isEnabled = true
        loginItem.toolTip = nil
        switch SMAppService.mainApp.status {
        case .enabled:
            loginItem.state = .on
        case .requiresApproval:
            loginItem.state = .mixed
            loginItem.title = "Launch at Login (Approval Required)"
            loginItem.toolTip = "Approve in System Settings → General → Login Items."
        case .notRegistered:
            loginItem.state = .off
        default:
            loginItem.state = .off
            loginItem.isEnabled = false
            loginItem.toolTip = "Launch at Login is unavailable for this app bundle."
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
                currentShortcut: { [weak self] newShortcut in
                    self?.setShortcut(newShortcut) ?? false
                },
                openAccessibility: { [weak self] in self?.openAccessibilitySettings() }
            )
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 470, height: 620),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            window.title = "Uzbek Auto Converter Settings"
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
            settings.errorMessage = "Bu qisqa tugma band. Boshqasini tanlang."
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
        selectionConverter.convertSelectedText(groups: settings.groups(for: bundleID))
    }

    @objc fileprivate func skipNextWord() {
        if keyboard.isRunning { keyboard.beginBypassNextWord() }
    }

    private func registerActionHotkeys() {
        let target = GetApplicationEventTarget()
        let modifiers = UInt32(controlKey | optionKey)
        let selectionID = EventHotKeyID(signature: 0x555A_424B, id: 2)
        let bypassID = EventHotKeyID(signature: 0x555A_424B, id: 3)
        _ = RegisterEventHotKey(
            UInt32(kVK_ANSI_Y), modifiers, selectionID, target, 0, &selectionHotkey
        )
        _ = RegisterEventHotKey(
            UInt32(kVK_ANSI_B), modifiers, bypassID, target, 0, &bypassHotkey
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
            settings.errorMessage = "Global hotkey ro‘yxatdan o‘tmadi."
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
