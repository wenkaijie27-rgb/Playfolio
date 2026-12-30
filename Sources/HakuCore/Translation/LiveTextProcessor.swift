import Foundation

public struct TextReplacementRule: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var pattern: String
    public var replacement: String
    public var isRegex: Bool
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        pattern: String,
        replacement: String,
        isRegex: Bool = false,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.pattern = pattern
        self.replacement = replacement
        self.isRegex = isRegex
        self.isEnabled = isEnabled
    }
}

public struct TextProcessingOptions: Codable, Sendable, Hashable {
    public var stripRubyBrackets: Bool
    public var stripEngineControlCodes: Bool
    public var mergeSoftLineBreaks: Bool
    public var normalizeUnicodeWidth: Bool
    public var deduplicateRepeatedChars: Bool
    public var customRules: [TextReplacementRule]

    public init(
        stripRubyBrackets: Bool = true,
        stripEngineControlCodes: Bool = true,
        mergeSoftLineBreaks: Bool = true,
        normalizeUnicodeWidth: Bool = true,
        deduplicateRepeatedChars: Bool = false,
        customRules: [TextReplacementRule] = []
    ) {
        self.stripRubyBrackets = stripRubyBrackets
        self.stripEngineControlCodes = stripEngineControlCodes
        self.mergeSoftLineBreaks = mergeSoftLineBreaks
        self.normalizeUnicodeWidth = normalizeUnicodeWidth
        self.deduplicateRepeatedChars = deduplicateRepeatedChars
        self.customRules = customRules
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.stripRubyBrackets = try c.decodeIfPresent(Bool.self, forKey: .stripRubyBrackets) ?? true
        self.stripEngineControlCodes = try c.decodeIfPresent(Bool.self, forKey: .stripEngineControlCodes) ?? true
        self.mergeSoftLineBreaks = try c.decodeIfPresent(Bool.self, forKey: .mergeSoftLineBreaks) ?? true
        self.normalizeUnicodeWidth = try c.decodeIfPresent(Bool.self, forKey: .normalizeUnicodeWidth) ?? true
        self.deduplicateRepeatedChars = try c.decodeIfPresent(Bool.self, forKey: .deduplicateRepeatedChars) ?? false
        self.customRules = try c.decodeIfPresent([TextReplacementRule].self, forKey: .customRules) ?? []
    }
}

public enum LiveTextProcessor {
    // Precompiled regexes (zero per-call compilation overhead)
    private static let rubyCurlySlash = try! NSRegularExpression(pattern: #"\{([^/{}:]+)[/:][^{}]+\}"#)
    private static let rubyPipeGuillemet = try! NSRegularExpression(pattern: #"[｜|]([^《》]+?)《[^》]+》"#)
    private static let rubyGuillemetOnly = try! NSRegularExpression(pattern: #"《[^》]{1,24}》"#)
    private static let rubyBracketTag = try! NSRegularExpression(pattern: #"\[ruby\s+text=[^\]]*\]"#, options: [.caseInsensitive])
    private static let rpgControlWithArg = try! NSRegularExpression(pattern: #"\\[CVNPIcvmnp]\[[^\]]*\]"#, options: [])
    private static let rpgControlSingle = try! NSRegularExpression(pattern: #"\\([G.$|!><^{}]|fb|fi|fs\[[^\]]*\]|fr|px\[[^\]]*\]|py\[[^\]]*\]|oc\[[^\]]*\]|ow\[[^\]]*\])"#, options: [.caseInsensitive])
    private static let vnBracketTags = try! NSRegularExpression(pattern: #"\[(?:r|l|p|cm|er|lr|np|nowait|endnowait|resetfont|resetstyle|wait\s+[^\]]*|font\s+[^\]]*|delay\s+[^\]]*|deffont\s+[^\]]*|graph\s+[^\]]*)\]"#, options: [.caseInsensitive])
    private static let brTag = try! NSRegularExpression(pattern: #"<br\s*/?>"#, options: [.caseInsensitive])
    private static let repeatedRun = try! NSRegularExpression(pattern: #"(.)\1{2,}"#)
    private static let multiSpace = try! NSRegularExpression(pattern: #"[ \t]{2,}"#)

    public static func process(_ raw: String, options: TextProcessingOptions = TextProcessingOptions()) -> String {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if text.isEmpty { return "" }

        if options.stripRubyBrackets {
            text = replace(rubyPipeGuillemet, in: text, with: "$1")
            text = replace(rubyCurlySlash, in: text, with: "$1")
            text = replace(rubyBracketTag, in: text, with: "")
            text = replace(rubyGuillemetOnly, in: text, with: "")
        }

        if options.stripEngineControlCodes {
            text = replace(brTag, in: text, with: "\n")
            text = replace(rpgControlWithArg, in: text, with: "")
            text = replace(rpgControlSingle, in: text, with: "")
            text = replace(vnBracketTags, in: text, with: "")
            // Strip ASCII control chars except \n and \t
            text = String(text.unicodeScalars.filter { scalar in
                scalar.value == 0x0A || scalar.value == 0x09 || scalar.value >= 0x20
            })
        }

        if options.normalizeUnicodeWidth {
            text = normalizeFullWidthASCII(text)
        }

        if options.deduplicateRepeatedChars {
            text = replace(repeatedRun, in: text, with: "$1")
        }

        for rule in options.customRules where rule.isEnabled && !rule.pattern.isEmpty {
            if rule.isRegex {
                if let regex = try? NSRegularExpression(pattern: rule.pattern) {
                    text = replace(regex, in: text, with: rule.replacement)
                }
            } else {
                text = text.replacingOccurrences(of: rule.pattern, with: rule.replacement)
            }
        }

        if options.mergeSoftLineBreaks {
            text = mergeDialogueSoftBreaks(text)
        }

        text = replace(multiSpace, in: text, with: " ")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Normalizes full-width ASCII letters, digits, basic punctuation, and ideographic space while keeping CJK brackets intact.
    public static func normalizeFullWidthASCII(_ input: String) -> String {
        var result = String()
        result.reserveCapacity(input.count)
        for scalar in input.unicodeScalars {
            let v = scalar.value
            if v == 0x3000 { // Ideographic space -> ASCII space
                result.append(" ")
            } else if v >= 0xFF01 && v <= 0xFF5E {
                // Preserve full-width punctuation often meaningful in CJK dialogue? Actually map ASCII letters/digits/!?().,:;~-
                if let mapped = UnicodeScalar(v - 0xFEE0) {
                    result.append(Character(mapped))
                } else {
                    result.unicodeScalars.append(scalar)
                }
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private static func mergeDialogueSoftBreaks(_ input: String) -> String {
        let paragraphs = input.components(separatedBy: "\n\n")
        let mergedParagraphs = paragraphs.map { paragraph -> String in
            let lines = paragraph
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard lines.count > 1 else { return lines.first ?? "" }
            var out = lines[0]
            for next in lines.dropFirst() {
                let prevLast = out.last
                let nextFirst = next.first
                let prevIsCJK = prevLast.map(isCJKScalar) ?? false
                let nextIsCJK = nextFirst.map(isCJKScalar) ?? false
                if prevIsCJK || nextIsCJK {
                    out += next
                } else {
                    out += " " + next
                }
            }
            return out
        }.filter { !$0.isEmpty }
        return mergedParagraphs.joined(separator: "\n\n")
    }

    private static func isCJKScalar(_ ch: Character) -> Bool {
        guard let v = ch.unicodeScalars.first?.value else { return false }
        return (0x3000...0x30FF).contains(v)
            || (0x3400...0x9FFF).contains(v)
            || (0xAC00...0xD7AF).contains(v)
            || (0xF900...0xFAFF).contains(v)
            || (0xFF00...0xFFEF).contains(v)
    }

    /// True Wagner-Fischer normalized similarity in [0.0, 1.0], bounded to 600 chars for O(1) latency.
    public static func normalizedLevenshteinSimilarity(_ lhs: String, _ rhs: String) -> Double {
        let a = Array(lhs.filter { !$0.isWhitespace }.prefix(600))
        let b = Array(rhs.filter { !$0.isWhitespace }.prefix(600))
        if a.isEmpty && b.isEmpty { return 1.0 }
        if a.isEmpty || b.isEmpty { return 0.0 }
        if a == b { return 1.0 }

        let n = a.count
        let m = b.count
        var prev = Array(0...m)
        var curr = Array(repeating: 0, count: m + 1)

        for i in 1...n {
            curr[0] = i
            let ai = a[i - 1]
            for j in 1...m {
                let cost = (ai == b[j - 1]) ? 0 : 1
                let del = prev[j] + 1
                let ins = curr[j - 1] + 1
                let sub = prev[j - 1] + cost
                curr[j] = min(del, min(ins, sub))
            }
            swap(&prev, &curr)
        }
        let distance = prev[m]
        return max(0.0, 1.0 - Double(distance) / Double(max(n, m)))
    }

    /// Detects visual-novel typewriter progression where `current` extends `previous`.
    public static func isIncrementalTypewriterExtension(previous: String, current: String) -> Bool {
        let a = previous.filter { !$0.isWhitespace }
        let b = current.filter { !$0.isWhitespace }
        guard a.count >= 2, b.count > a.count else { return false }
        return b.hasPrefix(a)
    }

    private static func replace(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        let range = NSRange(location: 0, length: text.utf16.count)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }
}
