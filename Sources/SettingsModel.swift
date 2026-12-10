import AppKit
import Carbon.HIToolbox

struct AppRule: Codable, Identifiable {
    let bundleID: String
    var name: String
    var enabled: Bool
    var enabledGroups: Set<RuleGroup>?
    var id: String { bundleID }
}

struct Shortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32

    static let standard = Shortcut(keyCode: UInt32(kVK_ANSI_U), modifiers: UInt32(controlKey | optionKey))

    var title: String {
        let symbols = [
            (UInt32(controlKey), "⌃"), (UInt32(optionKey), "⌥"),
            (UInt32(shiftKey), "⇧"), (UInt32(cmdKey), "⌘"),
        ]
        let prefix = symbols.filter { modifiers & $0.0 != 0 }.map(\.1).joined()
        let key = Int(keyCode)
        let letters: [Int: String] = [
            Int(kVK_ANSI_A): "A", Int(kVK_ANSI_B): "B", Int(kVK_ANSI_C): "C",
            Int(kVK_ANSI_D): "D", Int(kVK_ANSI_E): "E", Int(kVK_ANSI_F): "F",
            Int(kVK_ANSI_G): "G", Int(kVK_ANSI_H): "H", Int(kVK_ANSI_I): "I",
            Int(kVK_ANSI_J): "J", Int(kVK_ANSI_K): "K", Int(kVK_ANSI_L): "L",
            Int(kVK_ANSI_M): "M", Int(kVK_ANSI_N): "N", Int(kVK_ANSI_O): "O",
            Int(kVK_ANSI_P): "P", Int(kVK_ANSI_Q): "Q", Int(kVK_ANSI_R): "R",
            Int(kVK_ANSI_S): "S", Int(kVK_ANSI_T): "T", Int(kVK_ANSI_U): "U",
            Int(kVK_ANSI_V): "V", Int(kVK_ANSI_W): "W", Int(kVK_ANSI_X): "X",
            Int(kVK_ANSI_Y): "Y", Int(kVK_ANSI_Z): "Z",
        ]
        return prefix + (letters[key] ?? "Key \(key)")
    }

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        guard modifiers & UInt32(controlKey | optionKey | cmdKey) != 0,
              event.keyCode != UInt16(kVK_Escape),
              event.keyCode != UInt16(kVK_Delete) else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers)
    }
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var appRules: [AppRule] {
        didSet {
            save(appRules, key: "appRules")
            onChange?()
        }
    }
    @Published var enabledGroups: Set<RuleGroup> {
        didSet {
            UserDefaults.standard.set(enabledGroups.map(\.rawValue), forKey: "enabledGroups")
            onChange?()
        }
    }
    @Published var shortcut: Shortcut {
        didSet { save(shortcut, key: "shortcut") }
    }
    @Published var errorMessage: String?
    var onChange: (() -> Void)?

    init() {
        let defaults = UserDefaults.standard
        appRules = Self.load([AppRule].self, key: "appRules") ?? []
        if let stored = defaults.stringArray(forKey: "enabledGroups") {
            enabledGroups = Set(stored.compactMap(RuleGroup.init(rawValue:)))
        } else {
            enabledGroups = Set(RuleGroup.allCases)
        }
        shortcut = Self.load(Shortcut.self, key: "shortcut") ?? .standard
    }

    func addApplication(_ url: URL) {
        guard let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else {
            errorMessage = "Tanlangan fayl macOS ilovasi emas."
            return
        }
        guard !appRules.contains(where: { $0.bundleID == bundleID }) else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        appRules.append(AppRule(bundleID: bundleID, name: name, enabled: false, enabledGroups: nil))
    }

    func groups(for bundleID: String?) -> Set<RuleGroup> {
        guard let bundleID,
              let rule = appRules.first(where: { $0.bundleID == bundleID }) else {
            return enabledGroups
        }
        guard rule.enabled else { return [] }
        return rule.enabledGroups ?? enabledGroups
    }

    func groups(for rule: AppRule) -> Set<RuleGroup> {
        rule.enabledGroups ?? enabledGroups
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
