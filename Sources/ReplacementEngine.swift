import Foundation

enum ConversionDirection: String, CaseIterable, Identifiable, Codable {
    case toNew
    case toOld

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .toNew: return "ö ğ ş ç"
        case .toOld: return "o' g' sh ch"
        }
    }
}

enum RuleGroup: String, CaseIterable, Identifiable, Codable {
    case o, g, sh, ch
    var id: String { rawValue }
    var title: String {
        switch self {
        case .o: return "O → Ö"
        case .g: return "G → Ğ"
        case .sh: return "SH → Ş"
        case .ch: return "CH → Ç"
        }
    }
    var reverseTitle: String {
        switch self {
        case .o: return "Ö → O'"
        case .g: return "Ğ → G'"
        case .sh: return "Ş → SH"
        case .ch: return "Ç → CH"
        }
    }
    var example: String {
        switch self {
        case .o: return "o', o’, o‘, oʻ, oʼ, o` → ö"
        case .g: return "g', g’, g‘, gʻ, gʼ, g` → ğ"
        case .sh: return "sh, Sh, SH → ş, Ş"
        case .ch: return "ch, Ch, CH → ç, Ç"
        }
    }
}

struct Replacement {
    let text: String
    let deleteCount: Int
    let original: String
}

struct ReplacementEngine {
    static let apostrophes: Set<Character> = ["'", "’", "‘", "ʻ", "ʼ", "`"]
    static let defaultExceptions: [String] = [
        "chatgpt", "chrome", "github", "gitlab", "google", "openai",
        "shell", "ssh", "bash", "zsh", "push", "fetch", "search",
        "short", "show", "shop", "share", "sheet", "dashboard",
        "cache", "check", "change", "chart", "chat", "switch", "branch",
    ]

    private static let replacements: [Character: [Character: Character]] = [
        "o": ["'": "ö", "’": "ö", "‘": "ö", "ʻ": "ö", "ʼ": "ö", "`": "ö"],
        "O": ["'": "Ö", "’": "Ö", "‘": "Ö", "ʻ": "Ö", "ʼ": "Ö", "`": "Ö"],
        "g": ["'": "ğ", "’": "ğ", "‘": "ğ", "ʻ": "ğ", "ʼ": "ğ", "`": "ğ"],
        "G": ["'": "Ğ", "’": "Ğ", "‘": "Ğ", "ʻ": "Ğ", "ʼ": "Ğ", "`": "Ğ"],
        "s": ["h": "ş"],
        "S": ["h": "Ş", "H": "Ş"],
        "c": ["h": "ç"],
        "C": ["h": "Ç", "H": "Ç"],
    ]

    private static let reverseReplacements: [Character: (group: RuleGroup, text: String)] = [
        "ö": (.o, "o'"),
        "Ö": (.o, "O'"),
        "ğ": (.g, "g'"),
        "Ğ": (.g, "G'"),
        "ş": (.sh, "sh"),
        "Ş": (.sh, "Sh"),
        "ç": (.ch, "ch"),
        "Ç": (.ch, "Ch"),
    ]

    private static let codeOrURLTriggers: Set<Character> = [":", "/", "\\", "@", "_"]
    private static let knownTLDs: Set<String> = [
        "com", "uz", "org", "net", "io", "dev", "ai", "ru", "co", "app", "me", "edu", "gov",
    ]

    private var previousCharacter: Character?
    private var rawWord = ""
    private var renderedWord = ""
    private var bypassCurrentWord = false

    var enabledGroups = Set(RuleGroup.allCases) {
        didSet { reset() }
    }
    var direction: ConversionDirection = .toNew {
        didSet { reset() }
    }
    var smartBypass = true
    var exceptions = Set(defaultExceptions)

    mutating func process(_ character: Character) -> Replacement? {
        if smartBypass && shouldTriggerBypass(for: character) {
            bypassCurrentWord = true
            previousCharacter = nil
            if rawWord != renderedWord {
                let deleteCount = renderedWord.count
                let original = renderedWord
                let restored = rawWord + String(character)
                rawWord = restored
                renderedWord = restored
                return Replacement(text: restored, deleteCount: deleteCount, original: original)
            }
            rawWord.append(character)
            renderedWord.append(character)
            return nil
        }

        if bypassCurrentWord {
            rawWord.append(character)
            renderedWord.append(character)
            previousCharacter = nil
            return nil
        }

        switch direction {
        case .toNew:
            if let previousCharacter,
               let group = Self.group(for: previousCharacter),
               enabledGroups.contains(group),
               let replacement = Self.replacements[previousCharacter]?[character] {
                let replacementText = String(replacement)
                let original = String(previousCharacter) + String(character)
                self.previousCharacter = nil
                rawWord.append(character)
                if !renderedWord.isEmpty { renderedWord.removeLast() }
                renderedWord.append(replacement)
                return Replacement(text: replacementText, deleteCount: 1, original: original)
            }
            previousCharacter = Self.group(for: character).flatMap {
                enabledGroups.contains($0) ? character : nil
            }
            rawWord.append(character)
            renderedWord.append(character)
            return nil

        case .toOld:
            previousCharacter = nil
            if let entry = Self.reverseReplacements[character],
               enabledGroups.contains(entry.group) {
                rawWord.append(character)
                renderedWord.append(entry.text)
                // Triggering character is swallowed, so deleteCount is 0.
                return Replacement(text: entry.text, deleteCount: 0, original: String(character))
            }
            rawWord.append(character)
            renderedWord.append(character)
            return nil
        }
    }

    mutating func finishWordIfNeeded() -> Replacement? {
        let shouldRevert: Bool
        if rawWord == renderedWord || rawWord.isEmpty {
            shouldRevert = false
        } else if direction == .toNew && exceptions.contains(rawWord.lowercased()) {
            shouldRevert = true
        } else if smartBypass && Self.looksLikeURLOrDomain(rawWord) {
            shouldRevert = true
        } else {
            shouldRevert = false
        }

        defer { reset() }
        guard shouldRevert else { return nil }
        return Replacement(text: rawWord, deleteCount: renderedWord.count, original: renderedWord)
    }

    mutating func reset() {
        previousCharacter = nil
        rawWord.removeAll(keepingCapacity: true)
        renderedWord.removeAll(keepingCapacity: true)
        bypassCurrentWord = false
    }

    private func shouldTriggerBypass(for character: Character) -> Bool {
        if bypassCurrentWord { return true }
        if Self.codeOrURLTriggers.contains(character) { return true }
        if let prev = rawWord.last, prev.isLowercase && character.isUppercase {
            return true
        }
        let candidate = rawWord + String(character)
        let lower = candidate.lowercased()
        if lower == "www." || lower.hasPrefix("http") {
            return lower.hasPrefix("http:") || lower.hasPrefix("https:") || lower == "www."
        }
        return Self.looksLikeURLOrDomain(candidate)
    }

    private static func looksLikeURLOrDomain(_ token: String) -> Bool {
        let lower = token.lowercased()
        if lower.contains("://") || lower.contains("@") || lower.hasPrefix("www.") {
            return true
        }
        let parts = lower.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, let tld = parts.last, !parts[parts.count - 2].isEmpty else {
            return false
        }
        return knownTLDs.contains(String(tld))
    }

    private static func group(for character: Character) -> RuleGroup? {
        switch character {
        case "o", "O": return .o
        case "g", "G": return .g
        case "s", "S": return .sh
        case "c", "C": return .ch
        default: return nil
        }
    }
}

enum TextConverter {
    static func convert(
        _ text: String,
        groups: Set<RuleGroup>,
        direction: ConversionDirection = .toNew,
        smartBypass: Bool = true,
        exceptions: Set<String> = Set(ReplacementEngine.defaultExceptions)
    ) -> String {
        guard !groups.isEmpty else { return text }
        var result = ""
        var token = ""

        func flushToken() {
            guard !token.isEmpty else { return }
            result.append(convertToken(
                token,
                groups: groups,
                direction: direction,
                smartBypass: smartBypass,
                exceptions: exceptions
            ))
            token.removeAll(keepingCapacity: true)
        }

        for character in text {
            if character.isWhitespace || character.isNewline {
                flushToken()
                result.append(character)
            } else {
                token.append(character)
            }
        }
        flushToken()
        return result
    }

    private static func convertToken(
        _ token: String,
        groups: Set<RuleGroup>,
        direction: ConversionDirection,
        smartBypass: Bool,
        exceptions: Set<String>
    ) -> String {
        let trimmed = token.trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(
            CharacterSet(charactersIn: "'’‘ʻʼ`_:/\\@.")
        ))
        if direction == .toNew && exceptions.contains(trimmed.lowercased()) {
            return token
        }
        if smartBypass && shouldSkipToken(token) {
            return token
        }
        var engine = ReplacementEngine()
        engine.enabledGroups = groups
        engine.direction = direction
        engine.smartBypass = false
        engine.exceptions = []
        var output = ""
        for character in token {
            if let replacement = engine.process(character) {
                for _ in 0..<replacement.deleteCount where !output.isEmpty {
                    output.removeLast()
                }
                output.append(replacement.text)
            } else {
                output.append(character)
            }
        }
        return output
    }

    private static func shouldSkipToken(_ token: String) -> Bool {
        let lower = token.lowercased()
        if lower.contains("://") || lower.contains("@") || lower.contains("_") ||
            lower.contains("/") || lower.contains("\\") || lower.hasPrefix("www.") {
            return true
        }
        let knownTLDs: Set<String> = [
            "com", "uz", "org", "net", "io", "dev", "ai", "ru", "co", "app", "me", "edu", "gov",
        ]
        let cleaned = lower.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]{}\"'"))
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count >= 2, let tld = parts.last, knownTLDs.contains(String(tld)) {
            return true
        }
        // Detect camelCase like getChild or myShape.
        var previous: Character?
        for ch in token {
            if let prev = previous, prev.isLowercase && ch.isUppercase {
                return true
            }
            previous = ch
        }
        return false
    }
}
