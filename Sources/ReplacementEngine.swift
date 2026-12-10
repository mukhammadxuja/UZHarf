import Foundation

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
    var example: String {
        switch self {
        case .o: return "o', o’, o` → ö"
        case .g: return "g', g’, g` → ğ"
        case .sh: return "sh, Sh, SH → ş, Ş"
        case .ch: return "ch, Ch, CH → ç, Ç"
        }
    }
}

struct Replacement {
    let character: Character
    let original: String
}

struct ReplacementEngine {
    private static let replacements: [Character: [Character: Character]] = [
        "o": ["'": "ö", "’": "ö", "`": "ö"],
        "O": ["'": "Ö", "’": "Ö", "`": "Ö"],
        "g": ["'": "ğ", "’": "ğ", "`": "ğ"],
        "G": ["'": "Ğ", "’": "Ğ", "`": "Ğ"],
        "s": ["h": "ş"],
        "S": ["h": "Ş", "H": "Ş"],
        "c": ["h": "ç"],
        "C": ["h": "Ç", "H": "Ç"],
    ]

    private var previousCharacter: Character?
    var enabledGroups = Set(RuleGroup.allCases) {
        didSet { reset() }
    }

    mutating func process(_ character: Character) -> Replacement? {
        if let previousCharacter,
           let group = Self.group(for: previousCharacter),
           enabledGroups.contains(group),
           let replacement = Self.replacements[previousCharacter]?[character] {
            reset()
            return Replacement(
                character: replacement,
                original: String(previousCharacter) + String(character)
            )
        }

        previousCharacter = Self.group(for: character).flatMap {
            enabledGroups.contains($0) ? character : nil
        }
        return nil
    }

    mutating func reset() {
        previousCharacter = nil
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
    static func convert(_ text: String, groups: Set<RuleGroup>) -> String {
        var engine = ReplacementEngine()
        engine.enabledGroups = groups
        var result = ""
        for character in text {
            if let replacement = engine.process(character) {
                result.removeLast()
                result.append(replacement.character)
            } else {
                result.append(character)
            }
        }
        return result
    }
}
