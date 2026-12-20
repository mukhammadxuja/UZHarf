import Foundation

var passed = 0
var failed = 0

func expectEqual(_ actual: String, _ expected: String, _ label: String) {
    if actual == expected {
        passed += 1
    } else {
        failed += 1
        print("FAIL [\(label)]: got \"\(actual)\", expected \"\(expected)\"")
    }
}

func simulateTyping(
    _ input: String,
    direction: ConversionDirection = .toNew,
    smartBypass: Bool = true,
    exceptions: Set<String> = Set(ReplacementEngine.defaultExceptions)
) -> String {
    var engine = ReplacementEngine()
    engine.direction = direction
    engine.smartBypass = smartBypass
    engine.exceptions = exceptions
    var out = ""
    for ch in input {
        if ch == " " || ch == "\n" || ch == "," {
            if let revert = engine.finishWordIfNeeded() {
                for _ in 0..<revert.deleteCount where !out.isEmpty { out.removeLast() }
                out.append(revert.text)
            }
            out.append(ch)
        } else if let rep = engine.process(ch) {
            for _ in 0..<rep.deleteCount where !out.isEmpty { out.removeLast() }
            out.append(rep.text)
        } else {
            out.append(ch)
        }
    }
    if let revert = engine.finishWordIfNeeded() {
        for _ in 0..<revert.deleteCount where !out.isEmpty { out.removeLast() }
        out.append(revert.text)
    }
    return out
}

let allGroups = Set(RuleGroup.allCases)

// 1. All apostrophe variants
expectEqual(TextConverter.convert("o'zbek", groups: allGroups), "özbek", "ascii apostrophe")
expectEqual(TextConverter.convert("o’zbek", groups: allGroups), "özbek", "right single quote")
expectEqual(TextConverter.convert("o‘zbek", groups: allGroups), "özbek", "left single quote")
expectEqual(TextConverter.convert("oʻzbek", groups: allGroups), "özbek", "turned comma")
expectEqual(TextConverter.convert("oʼzbek", groups: allGroups), "özbek", "modifier apostrophe")
expectEqual(TextConverter.convert("o`zbek", groups: allGroups), "özbek", "backtick")
expectEqual(TextConverter.convert("O‘zbekiston", groups: allGroups), "Özbekiston", "uppercase O'")
expectEqual(TextConverter.convert("gʻisht", groups: allGroups), "ğişt", "g' + sh")
expectEqual(TextConverter.convert("G‘olib", groups: allGroups), "Ğolib", "uppercase G'")

// 2. SH / CH cases
expectEqual(TextConverter.convert("shahar Shahar SHAHAR", groups: allGroups), "şahar Şahar ŞAHAR", "sh cases")
expectEqual(TextConverter.convert("choy Choy CHOY", groups: allGroups), "çoy Çoy ÇOY", "ch cases")

// 3. Reverse direction (New -> Old)
expectEqual(TextConverter.convert("özbek ğişt şahar çoy", groups: allGroups, direction: .toOld), "o'zbek g'isht shahar choy", "reverse lowercase")
expectEqual(TextConverter.convert("Özbek Ğolib Şahar Çoy", groups: allGroups, direction: .toOld), "O'zbek G'olib Shahar Choy", "reverse uppercase")

// 4. Smart bypass (URLs, emails, snake_case, camelCase)
expectEqual(TextConverter.convert("https://chatgpt.com/chat", groups: allGroups), "https://chatgpt.com/chat", "URL skipped")
expectEqual(TextConverter.convert("shop@example.com", groups: allGroups), "shop@example.com", "email skipped")
expectEqual(TextConverter.convert("chat.com", groups: allGroups), "chat.com", "domain skipped")
expectEqual(TextConverter.convert("my_shape", groups: allGroups), "my_shape", "snake_case skipped")
expectEqual(TextConverter.convert("getChild", groups: allGroups), "getChild", "camelCase skipped")

// 5. Exceptions
expectEqual(TextConverter.convert("chatgpt bilan shahar", groups: allGroups), "chatgpt bilan şahar", "exception preserved")
expectEqual(TextConverter.convert("github dashboard o'zbek", groups: allGroups), "github dashboard özbek", "multiple exceptions")

// 6. Live typing simulation (real-time revert on exception / smart bypass)
expectEqual(simulateTyping("chatgpt "), "chatgpt ", "live typing exception revert")
expectEqual(simulateTyping("chat_sh "), "chat_sh ", "live typing snake_case revert")
expectEqual(simulateTyping("getChild "), "getChild ", "live typing camelCase revert")
expectEqual(simulateTyping("shahar "), "şahar ", "live typing uzbek word")
expectEqual(simulateTyping("özbek ", direction: .toOld), "o'zbek ", "live typing reverse")
expectEqual(simulateTyping("https://chat.openai.com "), "https://chat.openai.com ", "live typing URL")

print("Tests finished: \(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
