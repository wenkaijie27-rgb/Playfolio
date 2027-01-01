import AVFoundation
import CoreServices
import Foundation
import Observation

// MARK: - Zero-Model Native Word Tokenization, Furigana & Dictionary Lookup

public struct AnalyzedToken: Identifiable, Sendable, Hashable {
    public let id: UUID
    public let text: String
    public let reading: String?
    public let isWord: Bool

    public init(id: UUID = UUID(), text: String, reading: String? = nil, isWord: Bool) {
        self.id = id
        self.text = text
        self.reading = reading
        self.isWord = isWord
    }
}

public enum NativeTextAnalyzer {
    public static func containsKanji(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
        }
    }

    public static func tokenize(
        _ text: String,
        language: TranslationLanguageCode = .auto,
        includeJapaneseFurigana: Bool = true
    ) -> [AnalyzedToken] {
        guard !text.isEmpty else { return [] }
        let resolved: TranslationLanguageCode = (language == .auto)
            ? AppleNativeTranslator.detectSourceLanguage(for: text)
            : language
        let localeID: String = {
            switch resolved {
            case .japanese: return "ja_JP"
            case .zhHans: return "zh_Hans"
            case .zhHant: return "zh_Hant"
            case .korean: return "ko_KR"
            case .english, .auto: return "en_US"
            }
        }()

        let cfText = text as CFString
        let totalLen = CFStringGetLength(cfText)
        let locale = CFLocaleCreate(kCFAllocatorDefault, CFLocaleIdentifier(rawValue: localeID as CFString))
        guard let tokenizer = CFStringTokenizerCreate(
            kCFAllocatorDefault,
            cfText,
            CFRange(location: 0, length: totalLen),
            kCFStringTokenizerUnitWord,
            locale
        ) else {
            return [AnalyzedToken(text: text, isWord: false)]
        }

        var tokens: [AnalyzedToken] = []
        var cursor = 0
        var tokenType = CFStringTokenizerAdvanceToNextToken(tokenizer)
        while tokenType != [] {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            if range.location > cursor {
                let gap = substring(cfText, location: cursor, length: range.location - cursor)
                if !gap.isEmpty {
                    tokens.append(AnalyzedToken(text: gap, isWord: false))
                }
            }
            let word = substring(cfText, location: range.location, length: range.length)
            var reading: String?
            if includeJapaneseFurigana && resolved == .japanese && containsKanji(word) {
                if let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String,
                   !latin.isEmpty {
                    let mutable = NSMutableString(string: latin)
                    if CFStringTransform(mutable, nil, kCFStringTransformLatinHiragana, false) {
                        let hiragana = mutable as String
                        if !hiragana.isEmpty && hiragana != word {
                            reading = hiragana
                        }
                    }
                }
            }
            tokens.append(AnalyzedToken(text: word, reading: reading, isWord: true))
            cursor = range.location + range.length
            tokenType = CFStringTokenizerAdvanceToNextToken(tokenizer)
        }
        if cursor < totalLen {
            let tail = substring(cfText, location: cursor, length: totalLen - cursor)
            if !tail.isEmpty {
                tokens.append(AnalyzedToken(text: tail, isWord: false))
            }
        }
        return tokens
    }

    public static func lookupSystemDictionary(word: String) -> String? {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let range = CFRange(location: 0, length: trimmed.utf16.count)
        guard let raw = DCSCopyTextDefinition(nil, trimmed as CFString, range)?.takeRetainedValue() as String? else {
            return nil
        }
        let cleaned = raw
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func substring(_ cfText: CFString, location: Int, length: Int) -> String {
        guard length > 0 else { return "" }
        let ns = cfText as NSString
        guard location >= 0, location + length <= ns.length else { return "" }
        return ns.substring(with: NSRange(location: location, length: length))
    }
}

// MARK: - Zero-Model macOS System Speech Synthesis (AVSpeechSynthesizer)

@MainActor
@Observable
public final class NativeSpeechService: NSObject, @preconcurrency AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    public var isSpeaking: Bool = false {
        didSet {
            if oldValue != isSpeaking {
                onSpeakingStateChanged?(isSpeaking)
            }
        }
    }
    public var onSpeakingStateChanged: (@MainActor (Bool) -> Void)?

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    public func speak(_ text: String, language: TranslationLanguageCode, rate: Double = 0.52) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let resolved: TranslationLanguageCode = (language == .auto)
            ? AppleNativeTranslator.detectSourceLanguage(for: trimmed)
            : language
        let voiceTag: String = {
            switch resolved {
            case .japanese: return "ja-JP"
            case .zhHans: return "zh-CN"
            case .zhHant: return "zh-TW"
            case .korean: return "ko-KR"
            case .english, .auto: return "en-US"
            }
        }()
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = AVSpeechSynthesisVoice(language: voiceTag)
        utterance.rate = Float(max(0.25, min(rate, 0.72)))
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    public func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        isSpeaking = false
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        isSpeaking = false
    }
}
