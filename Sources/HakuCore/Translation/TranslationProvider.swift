import Foundation
import NaturalLanguage
@preconcurrency import Translation

// MARK: - Online Live Translation Models

public enum OnlineTranslationEngine: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case appleNative
    case googleTranslate
    case microsoftTranslate
    case customOpenAI

    public var id: String { rawValue }

    public func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .appleNative:
            return L10n.t("Apple 原生翻译", "Apple Native Translation", lang)
        case .googleTranslate:
            return L10n.t("Google 在线翻译", "Google Translate (Online)", lang)
        case .microsoftTranslate:
            return L10n.t("Microsoft 免费翻译", "Microsoft Translate", lang)
        case .customOpenAI:
            return L10n.t("自定义 OpenAI 接口", "Custom OpenAI-Compatible API", lang)
        }
    }

    public func localizedShortBadge(_ lang: AppLanguage) -> String {
        switch self {
        case .appleNative:
            return L10n.t("Apple 原生", "Apple Native", lang)
        case .googleTranslate:
            return L10n.t("Google 在线", "Google", lang)
        case .microsoftTranslate:
            return "Microsoft"
        case .customOpenAI:
            return L10n.t("自定义接口", "Custom API", lang)
        }
    }

    public func localizedSubtitle(_ lang: AppLanguage) -> String {
        switch self {
        case .appleNative:
            return L10n.t("复用 macOS 系统语言包 · 零模型内置", "Uses macOS system language packs · No bundled models", lang)
        case .googleTranslate:
            return L10n.t("多端点容灾 · 0 MB 占用", "Multi-endpoint · 0 MB local", lang)
        case .microsoftTranslate:
            return L10n.t("免密钥在线翻译 · 0 MB 占用", "Free online · 0 MB footprint", lang)
        case .customOpenAI:
            return L10n.t("Ollama / DeepSeek / OpenAI 兼容", "Ollama / DeepSeek / OpenAI API", lang)
        }
    }

    public var systemImage: String {
        switch self {
        case .appleNative: return "apple.logo"
        case .googleTranslate: return "globe"
        case .microsoftTranslate: return "network"
        case .customOpenAI: return "sparkles"
        }
    }
}

public enum TranslationLanguageCode: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case auto
    case japanese
    case english
    case korean
    case zhHans
    case zhHant

    public var id: String { rawValue }

    public static let sourceCases: [TranslationLanguageCode] = [.auto, .japanese, .english, .korean, .zhHans, .zhHant]
    public static let targetCases: [TranslationLanguageCode] = [.zhHans, .zhHant, .english, .japanese, .korean]

    public var localeLanguage: Locale.Language? {
        switch self {
        case .auto: return nil
        case .japanese: return Locale.Language(identifier: "ja")
        case .english: return Locale.Language(identifier: "en")
        case .korean: return Locale.Language(identifier: "ko")
        case .zhHans: return Locale.Language(identifier: "zh-Hans")
        case .zhHant: return Locale.Language(identifier: "zh-Hant")
        }
    }

    public var googleCode: String {
        switch self {
        case .auto: return "auto"
        case .japanese: return "ja"
        case .english: return "en"
        case .korean: return "ko"
        case .zhHans: return "zh-CN"
        case .zhHant: return "zh-TW"
        }
    }

    public var microsoftCode: String {
        switch self {
        case .auto: return ""
        case .japanese: return "ja"
        case .english: return "en"
        case .korean: return "ko"
        case .zhHans: return "zh-Hans"
        case .zhHant: return "zh-Hant"
        }
    }

    public var englishPromptName: String {
        switch self {
        case .auto: return "Auto"
        case .japanese: return "Japanese"
        case .english: return "English"
        case .korean: return "Korean"
        case .zhHans: return "Simplified Chinese"
        case .zhHant: return "Traditional Chinese"
        }
    }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .auto: return L10n.t("自动检测", "Auto Detect", lang)
        case .japanese: return L10n.t("日语", "Japanese", lang)
        case .english: return L10n.t("英语", "English", lang)
        case .korean: return L10n.t("韩语", "Korean", lang)
        case .zhHans: return L10n.t("简体中文", "Simplified Chinese", lang)
        case .zhHant: return L10n.t("繁体中文", "Traditional Chinese", lang)
        }
    }

    public func shortLabel(_ lang: AppLanguage) -> String {
        switch self {
        case .auto: return L10n.t("自动", "Auto", lang)
        case .japanese: return L10n.t("日", "JA", lang)
        case .english: return L10n.t("英", "EN", lang)
        case .korean: return L10n.t("韩", "KO", lang)
        case .zhHans: return L10n.t("简中", "简", lang)
        case .zhHant: return L10n.t("繁中", "繁", lang)
        }
    }

    public var sampleSentence: String {
        switch self {
        case .auto, .japanese:
            return "ようこそ、冒険者さん！ここはプレイフォリオのテスト村です。"
        case .english:
            return "Welcome, adventurer! This is the Playfolio test village."
        case .korean:
            return "모험가님 환영합니다! 여기는 플레이폴리오 테스트 마을입니다."
        case .zhHans:
            return "欢迎来到 Playfolio 测试村庄，冒险者！"
        case .zhHant:
            return "歡迎來到 Playfolio 測試村莊，冒險者！"
        }
    }
}

public enum AppleTranslationAvailability: Sendable, Equatable {
    case installed
    case needsSystemPack
    case unsupported
}

public struct OnlineTranslationResult: Sendable, Equatable {
    public let text: String
    public let engineUsed: OnlineTranslationEngine
    public let elapsedMs: Int
    public let usedGoogleFallback: Bool
    public let needsApplePack: Bool
    public let secondaryText: String?
    public let secondaryEngineUsed: OnlineTranslationEngine?
    public let fromCache: Bool

    public init(
        text: String,
        engineUsed: OnlineTranslationEngine,
        elapsedMs: Int,
        usedGoogleFallback: Bool = false,
        needsApplePack: Bool = false,
        secondaryText: String? = nil,
        secondaryEngineUsed: OnlineTranslationEngine? = nil,
        fromCache: Bool = false
    ) {
        self.text = text
        self.engineUsed = engineUsed
        self.elapsedMs = elapsedMs
        self.usedGoogleFallback = usedGoogleFallback
        self.needsApplePack = needsApplePack
        self.secondaryText = secondaryText
        self.secondaryEngineUsed = secondaryEngineUsed
        self.fromCache = fromCache
    }
}

public struct TranslationSettings: Codable, Sendable, Hashable {
    public var endpointURL: String
    public var apiKey: String
    public var modelName: String
    public var targetLanguage: String
    public var enableLiveFallback: Bool
    public var engine: OnlineTranslationEngine
    public var sourceLanguage: TranslationLanguageCode
    public var targetLanguageCode: TranslationLanguageCode
    public var autoFallbackToGoogleIfAppleUnavailable: Bool
    public var enableLiveOCRTranslation: Bool
    public var googleAPIKey: String
    public var settingsSchemaVersion: Int
    // Stage 2: LunaTranslator-inspired live translation enhancements (zero bundled models)
    public var textProcessing: TextProcessingOptions
    public var enablePersistentCache: Bool
    public var llmContextWindowSize: Int
    public var secondaryComparisonEngine: OnlineTranslationEngine?
    public var enableSystemTTS: Bool
    public var ttsSpeakOriginal: Bool
    public var ttsSpeechRate: Double
    public var enableInteractiveWordLookup: Bool
    public var enableJapaneseFurigana: Bool
    public var ocrSimilarityThreshold: Double
    public var defaultInputSourceMode: LiveInputSourceMode

    public init(
        endpointURL: String = "http://127.0.0.1:11434/v1/chat/completions",
        apiKey: String = "",
        modelName: String = "qwen2.5:7b",
        targetLanguage: String = "Simplified Chinese",
        enableLiveFallback: Bool = false,
        engine: OnlineTranslationEngine = .appleNative,
        sourceLanguage: TranslationLanguageCode = .auto,
        targetLanguageCode: TranslationLanguageCode = .zhHans,
        autoFallbackToGoogleIfAppleUnavailable: Bool = false,
        enableLiveOCRTranslation: Bool = true,
        googleAPIKey: String = "",
        settingsSchemaVersion: Int = 2,
        textProcessing: TextProcessingOptions = TextProcessingOptions(),
        enablePersistentCache: Bool = true,
        llmContextWindowSize: Int = 6,
        secondaryComparisonEngine: OnlineTranslationEngine? = nil,
        enableSystemTTS: Bool = false,
        ttsSpeakOriginal: Bool = false,
        ttsSpeechRate: Double = 0.52,
        enableInteractiveWordLookup: Bool = true,
        enableJapaneseFurigana: Bool = true,
        ocrSimilarityThreshold: Double = 0.88,
        defaultInputSourceMode: LiveInputSourceMode = .windowOCR
    ) {
        self.endpointURL = endpointURL
        self.apiKey = apiKey
        self.modelName = modelName
        self.targetLanguage = targetLanguage
        self.enableLiveFallback = enableLiveFallback
        self.engine = engine
        self.sourceLanguage = sourceLanguage
        self.targetLanguageCode = targetLanguageCode
        self.autoFallbackToGoogleIfAppleUnavailable = autoFallbackToGoogleIfAppleUnavailable
        self.enableLiveOCRTranslation = enableLiveOCRTranslation
        self.googleAPIKey = googleAPIKey
        self.settingsSchemaVersion = settingsSchemaVersion
        self.textProcessing = textProcessing
        self.enablePersistentCache = enablePersistentCache
        self.llmContextWindowSize = max(0, min(12, llmContextWindowSize))
        self.secondaryComparisonEngine = secondaryComparisonEngine
        self.enableSystemTTS = enableSystemTTS
        self.ttsSpeakOriginal = ttsSpeakOriginal
        self.ttsSpeechRate = max(0.25, min(0.72, ttsSpeechRate))
        self.enableInteractiveWordLookup = enableInteractiveWordLookup
        self.enableJapaneseFurigana = enableJapaneseFurigana
        self.ocrSimilarityThreshold = max(0.55, min(0.98, ocrSimilarityThreshold))
        self.defaultInputSourceMode = defaultInputSourceMode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.endpointURL = try c.decodeIfPresent(String.self, forKey: .endpointURL) ?? "http://127.0.0.1:11434/v1/chat/completions"
        self.apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        self.modelName = try c.decodeIfPresent(String.self, forKey: .modelName) ?? "qwen2.5:7b"
        self.targetLanguage = try c.decodeIfPresent(String.self, forKey: .targetLanguage) ?? "Simplified Chinese"
        self.enableLiveFallback = try c.decodeIfPresent(Bool.self, forKey: .enableLiveFallback) ?? false
        self.engine = try c.decodeIfPresent(OnlineTranslationEngine.self, forKey: .engine) ?? .appleNative
        self.sourceLanguage = try c.decodeIfPresent(TranslationLanguageCode.self, forKey: .sourceLanguage) ?? .auto
        self.targetLanguageCode = try c.decodeIfPresent(TranslationLanguageCode.self, forKey: .targetLanguageCode) ?? .zhHans
        let schema = try c.decodeIfPresent(Int.self, forKey: .settingsSchemaVersion) ?? 1
        if schema < 2 {
            // Migrate away from legacy silent Google fallback default (build 30) so Apple Native stays pure.
            self.autoFallbackToGoogleIfAppleUnavailable = false
            self.settingsSchemaVersion = 2
        } else {
            self.autoFallbackToGoogleIfAppleUnavailable = try c.decodeIfPresent(Bool.self, forKey: .autoFallbackToGoogleIfAppleUnavailable) ?? false
            self.settingsSchemaVersion = schema
        }
        self.enableLiveOCRTranslation = try c.decodeIfPresent(Bool.self, forKey: .enableLiveOCRTranslation) ?? true
        self.googleAPIKey = try c.decodeIfPresent(String.self, forKey: .googleAPIKey) ?? ""
        self.textProcessing = try c.decodeIfPresent(TextProcessingOptions.self, forKey: .textProcessing) ?? TextProcessingOptions()
        self.enablePersistentCache = try c.decodeIfPresent(Bool.self, forKey: .enablePersistentCache) ?? true
        self.llmContextWindowSize = max(0, min(12, try c.decodeIfPresent(Int.self, forKey: .llmContextWindowSize) ?? 6))
        self.secondaryComparisonEngine = try c.decodeIfPresent(OnlineTranslationEngine.self, forKey: .secondaryComparisonEngine)
        self.enableSystemTTS = try c.decodeIfPresent(Bool.self, forKey: .enableSystemTTS) ?? false
        self.ttsSpeakOriginal = try c.decodeIfPresent(Bool.self, forKey: .ttsSpeakOriginal) ?? false
        self.ttsSpeechRate = max(0.25, min(0.72, try c.decodeIfPresent(Double.self, forKey: .ttsSpeechRate) ?? 0.52))
        self.enableInteractiveWordLookup = try c.decodeIfPresent(Bool.self, forKey: .enableInteractiveWordLookup) ?? true
        self.enableJapaneseFurigana = try c.decodeIfPresent(Bool.self, forKey: .enableJapaneseFurigana) ?? true
        self.ocrSimilarityThreshold = max(0.55, min(0.98, try c.decodeIfPresent(Double.self, forKey: .ocrSimilarityThreshold) ?? 0.88))
        self.defaultInputSourceMode = try c.decodeIfPresent(LiveInputSourceMode.self, forKey: .defaultInputSourceMode) ?? .windowOCR
    }
}

public protocol TranslationProvider: Sendable {
    func translate(_ text: String, context: String?) async throws -> String
}

public enum TranslationError: LocalizedError, Sendable {
    case invalidEndpoint(String)
    case httpError(Int, String)
    case rateLimited(provider: String)
    case malformedResponse
    case appleLanguagePackNotInstalled(source: String, target: String)
    case unsupportedLanguagePair(source: String, target: String)
    case networkUnavailable(String)

    public var errorDescription: String? {
        localizedMessage(.en)
    }

    public func localizedMessage(_ lang: AppLanguage) -> String {
        switch self {
        case .invalidEndpoint(let url):
            return L10n.t("无效的翻译接口地址：\(url)", "Invalid translation endpoint URL: \(url)", lang)
        case .httpError(let code, let body):
            let clean = Self.sanitizeErrorBody(body)
            return L10n.t(
                "翻译接口请求失败 (HTTP \(code))\(clean.isEmpty ? "" : "：\(clean)")",
                "Translation API error (HTTP \(code))\(clean.isEmpty ? "" : ": \(clean)")",
                lang
            )
        case .rateLimited(let provider):
            return L10n.t(
                "\(provider) 当前网络触发限流 (HTTP 429)。建议启用「Apple 原生翻译」系统离线语言包、填写个人 Google Cloud API Key，或稍后再试。",
                "\(provider) rate-limited this network (HTTP 429). Try enabling the offline Apple Native language pack, adding a personal Google Cloud API Key, or retrying later.",
                lang
            )
        case .malformedResponse:
            return L10n.t("翻译接口返回的数据格式异常。", "Unexpected response format from translation endpoint.", lang)
        case .appleLanguagePackNotInstalled(let source, let target):
            return L10n.t(
                "Apple 系统翻译语言包未启用 (\(source) → \(target))，请先下载系统语言包。",
                "Apple Translation language pack is not installed (\(source) → \(target)).",
                lang
            )
        case .unsupportedLanguagePair(let source, let target):
            return L10n.t(
                "当前不支持该翻译语种对 (\(source) → \(target))。",
                "Unsupported translation language pair (\(source) → \(target)).",
                lang
            )
        case .networkUnavailable(let detail):
            return L10n.t("翻译网络请求失败：\(detail)", "Translation network unavailable: \(detail)", lang)
        }
    }

    public static func looksLikeHTML(_ text: String) -> Bool {
        let head = text.prefix(256).lowercased()
        return head.contains("<html") || head.contains("<!doctype") || head.contains("<head") || head.contains("<body")
    }

    public static func sanitizeErrorBody(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if looksLikeHTML(trimmed) {
            return ""
        }
        if trimmed.count <= 180 {
            return trimmed
        }
        return String(trimmed.prefix(180)) + "..."
    }
}

// MARK: - Google Online Translator (Zero-Config GTX + Optional Official Cloud v2 Key)

public actor GoogleWebTranslator {
    private let session: URLSession
    private var apiKey: String
    private var cache: [String: String] = [:]
    private var cacheOrder: [String] = []
    private var rateLimitedUntil: Date?
    private let maxCacheEntries = 512

    public init(apiKey: String = "", session: URLSession? = nil) {
        self.apiKey = apiKey
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.httpCookieAcceptPolicy = .never
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: config)
        }
    }

    public func clearCache() {
        cache.removeAll()
        cacheOrder.removeAll()
    }

    public func updateAPIKey(_ newKey: String) {
        let trimmed = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != apiKey {
            apiKey = trimmed
            rateLimitedUntil = nil
        }
    }

    public func translate(
        _ text: String,
        source: TranslationLanguageCode = .auto,
        target: TranslationLanguageCode = .zhHans,
        bypassCooldown: Bool = false
    ) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let key = "\(source.googleCode)|\(target.googleCode)|\(trimmed)"
        if let hit = cache[key] {
            return hit
        }

        if !bypassCooldown, let until = rateLimitedUntil, Date() < until {
            throw TranslationError.rateLimited(provider: "Google Translate")
        }

        let trimmedAPIKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let result: String
        if !trimmedAPIKey.isEmpty {
            result = try await translateOfficialV2(trimmed, source: source, target: target, apiKey: trimmedAPIKey)
        } else {
            result = try await translateGTX(trimmed, source: source, target: target)
        }

        rateLimitedUntil = nil
        insertCache(key: key, value: result)
        return result
    }

    public static let browserUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    public static func formURLEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    public static func chunkText(_ text: String, maxChars: Int = 2400) -> [String] {
        guard text.count > maxChars, maxChars > 0 else { return [text] }
        let paragraphs = text.components(separatedBy: "\n")
        var chunks: [String] = []
        var current = ""
        for (idx, para) in paragraphs.enumerated() {
            let suffix = (idx == paragraphs.count - 1) ? "" : "\n"
            let piece = para + suffix
            if current.isEmpty {
                if piece.count <= maxChars {
                    current = piece
                } else {
                    var start = piece.startIndex
                    while start < piece.endIndex {
                        let end = piece.index(start, offsetBy: maxChars, limitedBy: piece.endIndex) ?? piece.endIndex
                        chunks.append(String(piece[start..<end]))
                        start = end
                    }
                }
            } else if current.count + piece.count <= maxChars {
                current += piece
            } else {
                chunks.append(current)
                if piece.count <= maxChars {
                    current = piece
                } else {
                    var start = piece.startIndex
                    while start < piece.endIndex {
                        let end = piece.index(start, offsetBy: maxChars, limitedBy: piece.endIndex) ?? piece.endIndex
                        chunks.append(String(piece[start..<end]))
                        start = end
                    }
                    current = ""
                }
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks.isEmpty ? [text] : chunks
    }

    public static func parseClients5Response(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        if let str = obj as? String, !str.isEmpty {
            return str
        }
        if let arr = obj as? [Any], let first = arr.first {
            if let pair = first as? [Any], let txt = pair.first as? String, !txt.isEmpty {
                return txt
            }
            if let txt = first as? String, !txt.isEmpty {
                return txt
            }
        }
        return nil
    }

    public static func withHardTimeout<T: Sendable>(
        seconds: Double,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: .milliseconds(max(50, Int(seconds * 1000))))
                throw TranslationError.networkUnavailable("Translation request timed out after \(Int(seconds))s.")
            }
            guard let first = try await group.next() else {
                group.cancelAll()
                throw CancellationError()
            }
            group.cancelAll()
            return first
        }
    }

    public static func makeGTXRequest(
        text: String,
        source: TranslationLanguageCode,
        target: TranslationLanguageCode,
        endpointURL: String = "https://translate.googleapis.com/translate_a/single",
        isClients5: Bool = false
    ) throws -> URLRequest {
        guard var components = URLComponents(string: endpointURL) else {
            throw TranslationError.invalidEndpoint(endpointURL)
        }
        if isClients5 {
            components.queryItems = [
                URLQueryItem(name: "client", value: "dict-chrome-ex"),
                URLQueryItem(name: "sl", value: source.googleCode),
                URLQueryItem(name: "tl", value: target.googleCode)
            ]
        } else {
            components.queryItems = [
                URLQueryItem(name: "client", value: "gtx"),
                URLQueryItem(name: "sl", value: source.googleCode),
                URLQueryItem(name: "tl", value: target.googleCode),
                URLQueryItem(name: "dt", value: "t")
            ]
        }
        guard let url = components.url else {
            throw TranslationError.invalidEndpoint(endpointURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.httpBody = Data("q=\(formURLEncode(text))".utf8)
        return request
    }

    private func translateGTX(
        _ text: String,
        source: TranslationLanguageCode,
        target: TranslationLanguageCode
    ) async throws -> String {
        let chunks = Self.chunkText(text, maxChars: 2400)
        return try await Self.withHardTimeout(seconds: 22) {
            if chunks.count == 1 {
                return try await self.translateGTXSingleChunk(chunks[0], source: source, target: target)
            }
            var outputs = [String](repeating: "", count: chunks.count)
            try await withThrowingTaskGroup(of: (Int, String).self) { group in
                var nextIdx = 0
                let maxConcurrency = min(2, chunks.count)
                for _ in 0..<maxConcurrency {
                    let idx = nextIdx
                    let chunk = chunks[idx]
                    nextIdx += 1
                    group.addTask {
                        let translated = try await self.translateGTXSingleChunk(chunk, source: source, target: target)
                        return (idx, translated)
                    }
                }
                for try await (idx, translated) in group {
                    outputs[idx] = translated
                    if nextIdx < chunks.count {
                        let nIdx = nextIdx
                        let nChunk = chunks[nIdx]
                        nextIdx += 1
                        group.addTask {
                            let nTranslated = try await self.translateGTXSingleChunk(nChunk, source: source, target: target)
                            return (nIdx, nTranslated)
                        }
                    }
                }
            }
            return outputs.joined()
        }
    }

    private func translateGTXSingleChunk(
        _ chunk: String,
        source: TranslationLanguageCode,
        target: TranslationLanguageCode
    ) async throws -> String {
        // Picktype 3-hop failover: googleapis-gtx -> clients5 chrome-ex -> googleapis-gtx retry
        let endpoints: [(label: String, url: String, isClients5: Bool)] = [
            ("googleapis-gtx", "https://translate.googleapis.com/translate_a/single", false),
            ("clients5-chrome-ex", "https://clients5.google.com/translate_a/t", true),
            ("googleapis-gtx-retry", "https://translate.googleapis.com/translate_a/single", false)
        ]

        var sawRateLimit = false
        var lastError: TranslationError = .malformedResponse

        for (attempt, endpoint) in endpoints.enumerated() {
            if attempt == 1 {
                try? await Task.sleep(for: .milliseconds(350))
            } else if attempt >= 2 {
                try? await Task.sleep(for: .milliseconds(800))
            }

            let request = try Self.makeGTXRequest(
                text: chunk,
                source: source,
                target: target,
                endpointURL: endpoint.url,
                isClients5: endpoint.isClients5
            )
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch {
                lastError = .networkUnavailable(error.localizedDescription)
                continue
            }

            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                let body = String(decoding: data, as: UTF8.self)
                if http.statusCode == 429 || TranslationError.looksLikeHTML(body) {
                    sawRateLimit = true
                    lastError = .rateLimited(provider: "Google Translate")
                } else {
                    lastError = .httpError(http.statusCode, body)
                }
                continue
            }

            let bodyPreview = String(decoding: data.prefix(256), as: UTF8.self)
            if TranslationError.looksLikeHTML(bodyPreview) {
                sawRateLimit = true
                lastError = .rateLimited(provider: "Google Translate")
                continue
            }

            if endpoint.isClients5, let parsed = Self.parseClients5Response(data) {
                return parsed
            }
            if !endpoint.isClients5, let parsed = try? Self.parseGTXResponse(data) {
                return parsed
            }
            lastError = .malformedResponse
        }

        if sawRateLimit {
            rateLimitedUntil = Date().addingTimeInterval(15)
            throw TranslationError.rateLimited(provider: "Google Translate")
        }
        throw lastError
    }

    private func translateOfficialV2(
        _ text: String,
        source: TranslationLanguageCode,
        target: TranslationLanguageCode,
        apiKey: String
    ) async throws -> String {
        var components = URLComponents(string: "https://translation.googleapis.com/language/translate/v2")!
        components.queryItems = [URLQueryItem(name: "key", value: apiKey)]
        guard let url = components.url else {
            throw TranslationError.invalidEndpoint("https://translation.googleapis.com/language/translate/v2")
        }

        var payload: [String: Any] = [
            "q": text,
            "target": target.googleCode,
            "format": "text"
        ]
        if source != .auto {
            payload["source"] = source.googleCode
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw TranslationError.networkUnavailable(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let body = String(decoding: data, as: UTF8.self)
            if http.statusCode == 429 || TranslationError.looksLikeHTML(body) {
                throw TranslationError.rateLimited(provider: "Google Cloud Translation")
            }
            throw TranslationError.httpError(http.statusCode, body)
        }
        return try Self.parseOfficialV2Response(data)
    }

    private func insertCache(key: String, value: String) {
        if cache[key] == nil {
            cacheOrder.append(key)
        }
        cache[key] = value
        if cacheOrder.count > maxCacheEntries {
            let overflow = cacheOrder.count - maxCacheEntries
            for oldKey in cacheOrder.prefix(overflow) {
                cache.removeValue(forKey: oldKey)
            }
            cacheOrder.removeFirst(overflow)
        }
    }

    public static func parseGTXResponse(_ data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            throw TranslationError.malformedResponse
        }
        var output = ""
        output.reserveCapacity(segments.count * 16)
        for seg in segments {
            if let pair = seg as? [Any], let chunk = pair.first as? String {
                output.append(chunk)
            }
        }
        guard !output.isEmpty else {
            throw TranslationError.malformedResponse
        }
        return output
    }

    public static func parseOfficialV2Response(_ data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataNode = root["data"] as? [String: Any],
              let translations = dataNode["translations"] as? [[String: Any]],
              let first = translations.first,
              let translated = first["translatedText"] as? String else {
            throw TranslationError.malformedResponse
        }
        return decodeBasicHTMLEntities(translated)
    }

    static func decodeBasicHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var s = text
        s = s.replacingOccurrences(of: "&quot;", with: "\"")
        s = s.replacingOccurrences(of: "&#39;", with: "'")
        s = s.replacingOccurrences(of: "&apos;", with: "'")
        s = s.replacingOccurrences(of: "&lt;", with: "<")
        s = s.replacingOccurrences(of: "&gt;", with: ">")
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        return s
    }
}

// MARK: - Apple Native Translator (System Translation.framework, Zero Bundled Models)

public actor AppleNativeTranslator {
    private var sessions: [String: TranslationSession] = [:]
    private var cache: [String: String] = [:]
    private var cacheOrder: [String] = []
    private let maxCacheEntries = 512

    public init() {}

    public func clearCache() {
        cache.removeAll()
        cacheOrder.removeAll()
    }

    public static func detectSourceLanguage(for text: String) -> TranslationLanguageCode {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let dominant = recognizer.dominantLanguage else { return .japanese }
        switch dominant {
        case .japanese: return .japanese
        case .english: return .english
        case .korean: return .korean
        case .simplifiedChinese: return .zhHans
        case .traditionalChinese: return .zhHant
        default: return .japanese
        }
    }

    /// Returns true when the text is predominantly already written in the target language (>= 4 meaningful chars, > 80%).
    public static func isPredominantlyTargetLanguage(_ text: String, target: TranslationLanguageCode) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        var hanCount = 0
        var kanaCount = 0
        var hangulCount = 0
        var latinCount = 0

        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x309F).contains(v) || (0x30A0...0x30FF).contains(v) || (0xFF66...0xFF9F).contains(v) {
                kanaCount += 1
            } else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v) {
                hangulCount += 1
            } else if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                hanCount += 1
            } else if (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) {
                latinCount += 1
            }
        }

        let total = hanCount + kanaCount + hangulCount + latinCount
        guard total >= 4 else { return false }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        let dominant = recognizer.dominantLanguage

        switch target {
        case .zhHans:
            if kanaCount > 0 || hangulCount > 0 { return false }
            let hanRatio = Double(hanCount) / Double(total)
            return hanRatio > 0.80 && (dominant == nil || dominant == .simplifiedChinese)
        case .zhHant:
            if kanaCount > 0 || hangulCount > 0 { return false }
            let hanRatio = Double(hanCount) / Double(total)
            return hanRatio > 0.80 && dominant == .traditionalChinese
        case .japanese:
            let jpRatio = Double(hanCount + kanaCount) / Double(total)
            return kanaCount > 0 && jpRatio > 0.80
        case .korean:
            let koRatio = Double(hangulCount) / Double(total)
            return koRatio > 0.80
        case .english:
            let enRatio = Double(latinCount) / Double(total)
            return enRatio > 0.80 && (dominant == nil || dominant == .english)
        case .auto:
            return false
        }
    }

    public static func availability(
        source: TranslationLanguageCode,
        target: TranslationLanguageCode
    ) async -> AppleTranslationAvailability {
        let resolvedSource = (source == .auto) ? .japanese : source
        guard let srcLocale = resolvedSource.localeLanguage,
              let dstLocale = target.localeLanguage else {
            return .unsupported
        }
        let status = await LanguageAvailability().status(from: srcLocale, to: dstLocale)
        switch status {
        case .installed: return .installed
        case .supported: return .needsSystemPack
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }

    public func invalidateSessions() {
        sessions.removeAll()
    }

    public func translate(
        _ text: String,
        source: TranslationLanguageCode,
        target: TranslationLanguageCode
    ) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let resolvedSource = (source == .auto) ? Self.detectSourceLanguage(for: trimmed) : source
        if resolvedSource == target {
            return trimmed
        }

        let cacheKey = "\(resolvedSource.rawValue)|\(target.rawValue)|\(trimmed)"
        if let hit = cache[cacheKey] {
            return hit
        }

        guard let srcLocale = resolvedSource.localeLanguage,
              let dstLocale = target.localeLanguage else {
            throw TranslationError.unsupportedLanguagePair(source: resolvedSource.rawValue, target: target.rawValue)
        }

        let status = await LanguageAvailability().status(from: srcLocale, to: dstLocale)
        switch status {
        case .supported:
            throw TranslationError.appleLanguagePackNotInstalled(source: resolvedSource.rawValue, target: target.rawValue)
        case .unsupported:
            throw TranslationError.unsupportedLanguagePair(source: resolvedSource.rawValue, target: target.rawValue)
        case .installed:
            break
        @unknown default:
            throw TranslationError.unsupportedLanguagePair(source: resolvedSource.rawValue, target: target.rawValue)
        }

        let sessionKey = "\(resolvedSource.rawValue)->\(target.rawValue)"
        let session: TranslationSession
        if let existing = sessions[sessionKey] {
            session = existing
        } else {
            if #available(macOS 26.4, *) {
                session = TranslationSession(installedSource: srcLocale, target: dstLocale, preferredStrategy: .lowLatency)
            } else {
                session = TranslationSession(installedSource: srcLocale, target: dstLocale)
            }
            sessions[sessionKey] = session
        }

        let response = try await session.translate(trimmed)
        let output = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
        insertCache(key: cacheKey, value: output)
        return output
    }

    private func insertCache(key: String, value: String) {
        if cache[key] == nil {
            cacheOrder.append(key)
        }
        cache[key] = value
        if cacheOrder.count > maxCacheEntries {
            let overflow = cacheOrder.count - maxCacheEntries
            for oldKey in cacheOrder.prefix(overflow) {
                cache.removeValue(forKey: oldKey)
            }
            cacheOrder.removeFirst(overflow)
        }
    }
}

// MARK: - OpenAI-Compatible Custom API Translator

/// Calls any OpenAI-compatible `/v1/chat/completions` endpoint (Ollama, LM Studio, DeepSeek, OpenAI, etc.).
public actor OpenAICompatibleTranslator: TranslationProvider {
    private var settings: TranslationSettings
    private var cache: [String: String] = [:]
    private var cacheOrder: [String] = []
    private let maxCacheEntries = 512
    private let session: URLSession

    public init(settings: TranslationSettings, session: URLSession = .shared) {
        self.settings = settings
        self.session = session
    }

    public func clearCache() {
        cache.removeAll()
        cacheOrder.removeAll()
    }

    public func updateSettings(_ newSettings: TranslationSettings) {
        if newSettings.targetLanguage != settings.targetLanguage ||
            newSettings.targetLanguageCode != settings.targetLanguageCode ||
            newSettings.endpointURL != settings.endpointURL ||
            newSettings.apiKey != settings.apiKey ||
            newSettings.modelName != settings.modelName {
            cache.removeAll()
            cacheOrder.removeAll()
        }
        self.settings = newSettings
    }

    public func translate(_ text: String, context: String? = nil) async throws -> String {
        try await translate(text, context: context, glossaryPrompt: nil)
    }

    public func translate(_ text: String, context: String?, glossaryPrompt: String?) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let useCache = (context?.isEmpty != false) && (glossaryPrompt?.isEmpty != false)
        let cacheKey = "\(settings.endpointURL)|\(settings.modelName)|\(trimmed)"
        if useCache, let cached = cache[cacheKey] {
            return cached
        }

        guard let url = URL(string: settings.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw TranslationError.invalidEndpoint(settings.endpointURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.setValue("Bearer \(settings.apiKey)", forHTTPHeaderField: "Authorization")
        }

        let targetName = settings.targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? settings.targetLanguageCode.englishPromptName
            : settings.targetLanguage
        var systemPrompt = """
        You are an accurate game localization translator. Translate the user's game dialogue or UI text naturally into \(targetName). Preserve character tone, formatting tags, and placeholders. Output ONLY the translated text with no commentary.
        """
        if let glossaryPrompt, !glossaryPrompt.isEmpty {
            systemPrompt += "\n\n" + glossaryPrompt
        }
        var userPrompt = trimmed
        if let context, !context.isEmpty {
            userPrompt = "\(context)\n\nLatest line to translate:\n\(trimmed)"
        }

        let payload: [String: Any] = [
            "model": settings.modelName,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let body = String(decoding: data, as: UTF8.self)
            if http.statusCode == 429 {
                throw TranslationError.rateLimited(provider: "OpenAI API")
            }
            throw TranslationError.httpError(http.statusCode, body)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw TranslationError.malformedResponse
        }

        let result = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if useCache {
            if cache[cacheKey] == nil {
                cacheOrder.append(cacheKey)
            }
            cache[cacheKey] = result
            if cacheOrder.count > maxCacheEntries {
                let oldest = cacheOrder.removeFirst()
                cache.removeValue(forKey: oldest)
            }
        }
        return result
    }
}

// MARK: - Microsoft Free Translator via Bing Web Session (Zero API Key, Zero Bundled Models)

public actor MicrosoftWebTranslator {
    public struct BingSessionParams: Sendable, Equatable {
        public let baseURL: URL
        public let ig: String
        public let iid: String
        public let key: String
        public let token: String
        public let ttlSeconds: TimeInterval
        public let cookieHeader: String

        public init(
            baseURL: URL,
            ig: String,
            iid: String,
            key: String,
            token: String,
            ttlSeconds: TimeInterval,
            cookieHeader: String
        ) {
            self.baseURL = baseURL
            self.ig = ig
            self.iid = iid
            self.key = key
            self.token = token
            self.ttlSeconds = ttlSeconds
            self.cookieHeader = cookieHeader
        }
    }

    private static let igRegex = try? NSRegularExpression(pattern: #"IG:"([A-Za-z0-9]+)""#)
    private static let iidRegex = try? NSRegularExpression(pattern: #"data-iid="([^"]+)""#)
    private static let abuseRegex = try? NSRegularExpression(
        pattern: #"var\s+params_AbusePreventionHelper\s*=\s*\[(\d+),"([^"]+)",(\d+)\]"#
    )

    private let session: URLSession
    private var bingSession: (params: BingSessionParams, expiresAt: Date, requestCounter: Int)?
    private var cache: [String: String] = [:]
    private var cacheOrder: [String] = []
    private let maxCacheEntries = 512

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.httpCookieAcceptPolicy = .never
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.timeoutIntervalForRequest = 12
            config.timeoutIntervalForResource = 20
            self.session = URLSession(configuration: config)
        }
    }

    public func clearCache() {
        cache.removeAll()
        cacheOrder.removeAll()
        bingSession = nil
    }

    public static func extractBingSessionParams(
        html: String,
        finalURL: URL,
        cookieHeader: String
    ) -> BingSessionParams? {
        let ns = html as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        guard let igMatch = igRegex?.firstMatch(in: html, range: fullRange),
              let abuseMatch = abuseRegex?.firstMatch(in: html, range: fullRange) else {
            return nil
        }
        let ig = ns.substring(with: igMatch.range(at: 1))
        let key = ns.substring(with: abuseMatch.range(at: 1))
        let token = ns.substring(with: abuseMatch.range(at: 2))
        let ttlMs = Double(ns.substring(with: abuseMatch.range(at: 3))) ?? 3_600_000
        let iid: String = {
            if let iidMatch = iidRegex?.firstMatch(in: html, range: fullRange) {
                return ns.substring(with: iidMatch.range(at: 1))
            }
            return "translator.5024"
        }()

        var comps = URLComponents(url: finalURL, resolvingAgainstBaseURL: false)
        comps?.path = ""
        comps?.query = nil
        comps?.fragment = nil
        let baseURL = comps?.url ?? URL(string: "https://www.bing.com")!

        return BingSessionParams(
            baseURL: baseURL,
            ig: ig,
            iid: iid,
            key: key,
            token: token,
            ttlSeconds: max(60, ttlMs / 1000.0),
            cookieHeader: cookieHeader
        )
    }

    public func translate(
        _ text: String,
        source: TranslationLanguageCode = .auto,
        target: TranslationLanguageCode = .zhHans
    ) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let key = "\(source.microsoftCode)|\(target.microsoftCode)|\(trimmed)"
        if let hit = cache[key] {
            return hit
        }

        let chunks = GoogleWebTranslator.chunkText(trimmed, maxChars: 1000)
        let result = try await GoogleWebTranslator.withHardTimeout(seconds: 22) {
            try await self.translateChunks(chunks, source: source, target: target)
        }
        insertCache(key: key, value: result)
        return result
    }

    private func fetchSession(forceRefresh: Bool) async throws -> BingSessionParams {
        if !forceRefresh, let cached = bingSession, Date() < cached.expiresAt {
            return cached.params
        }
        guard let url = URL(string: "https://www.bing.com/translator") else {
            throw TranslationError.invalidEndpoint("https://www.bing.com/translator")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 12
        req.setValue(GoogleWebTranslator.browserUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw TranslationError.networkUnavailable(error.localizedDescription)
        }

        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 429 {
                throw TranslationError.rateLimited(provider: "Microsoft Translate")
            }
            throw TranslationError.httpError(status, "Could not load Bing Translator session.")
        }

        let html = String(decoding: data, as: UTF8.self)
        let finalURL = http.url ?? url
        let headerFields = http.allHeaderFields.reduce(into: [String: String]()) { acc, pair in
            if let k = pair.key as? String, let v = pair.value as? String {
                acc[k] = v
            }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: finalURL)
        let cookieHeader = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")

        guard let params = Self.extractBingSessionParams(html: html, finalURL: finalURL, cookieHeader: cookieHeader) else {
            throw TranslationError.malformedResponse
        }

        let ttl = max(60, min(params.ttlSeconds - 60, 1800))
        bingSession = (params: params, expiresAt: Date().addingTimeInterval(ttl), requestCounter: 0)
        return params
    }

    private func nextCounter() -> Int {
        guard var current = bingSession else { return 1 }
        current.requestCounter += 1
        bingSession = current
        return current.requestCounter
    }

    private func translateChunks(
        _ chunks: [String],
        source: TranslationLanguageCode,
        target: TranslationLanguageCode
    ) async throws -> String {
        var results: [String] = []
        results.reserveCapacity(chunks.count)
        let fromCode = (source == .auto || source.microsoftCode.isEmpty) ? "auto-detect" : source.microsoftCode

        for chunk in chunks {
            var didRetrySession = false
            while true {
                let params = try await fetchSession(forceRefresh: didRetrySession)
                let counter = nextCounter()
                let urlStr = "\(params.baseURL.absoluteString)/ttranslatev3?isVertical=1&&IG=\(params.ig)&IID=\(params.iid).\(counter)"
                guard let url = URL(string: urlStr) else {
                    throw TranslationError.invalidEndpoint(urlStr)
                }

                let bodyPairs = [
                    ("fromLang", fromCode),
                    ("text", chunk),
                    ("to", target.microsoftCode),
                    ("token", params.token),
                    ("key", params.key),
                    ("tryFetchingGenderDebiasedTranslations", "true")
                ]
                let formBody = bodyPairs
                    .map { "\($0.0)=\(GoogleWebTranslator.formURLEncode($0.1))" }
                    .joined(separator: "&")

                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.timeoutInterval = 15
                req.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
                req.setValue(GoogleWebTranslator.browserUserAgent, forHTTPHeaderField: "User-Agent")
                req.setValue("\(params.baseURL.absoluteString)/translator", forHTTPHeaderField: "Referer")
                if !params.cookieHeader.isEmpty {
                    req.setValue(params.cookieHeader, forHTTPHeaderField: "Cookie")
                }
                req.httpBody = Data(formBody.utf8)

                let data: Data
                let resp: URLResponse
                do {
                    (data, resp) = try await session.data(for: req)
                } catch {
                    throw TranslationError.networkUnavailable(error.localizedDescription)
                }

                let httpStatus = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if (httpStatus == 401 || httpStatus == 403 || httpStatus == 205), !didRetrySession {
                    didRetrySession = true
                    bingSession = nil
                    continue
                }
                if httpStatus == 429 {
                    throw TranslationError.rateLimited(provider: "Microsoft Translate")
                }
                if !(200..<300).contains(httpStatus) {
                    let body = String(decoding: data, as: UTF8.self)
                    if TranslationError.looksLikeHTML(body) {
                        throw TranslationError.rateLimited(provider: "Microsoft Translate")
                    }
                    throw TranslationError.httpError(httpStatus, body)
                }

                let preview = String(decoding: data.prefix(256), as: UTF8.self)
                if TranslationError.looksLikeHTML(preview) {
                    throw TranslationError.rateLimited(provider: "Microsoft Translate")
                }

                // Stale token returns a JSON object like {"statusCode": 205, ...}
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let code = obj["statusCode"] as? Int {
                    if !didRetrySession && (code == 205 || code == 401 || code == 403) {
                        didRetrySession = true
                        bingSession = nil
                        continue
                    }
                    if code == 429 {
                        throw TranslationError.rateLimited(provider: "Microsoft Translate")
                    }
                    throw TranslationError.httpError(code, (obj["errorMessage"] as? String) ?? "Microsoft Translate returned statusCode \(code).")
                }

                guard let parsed = Self.parseResponse(data) else {
                    throw TranslationError.malformedResponse
                }
                results.append(parsed)
                break
            }
        }
        return results.joined()
    }

    public static func parseResponse(_ data: Data) -> String? {
        parseBatchResponse(data)?.first
    }

    public static func parseBatchResponse(_ data: Data) -> [String]? {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }
        var results: [String] = []
        results.reserveCapacity(arr.count)
        for item in arr {
            guard let translations = item["translations"] as? [[String: Any]],
                  let first = translations.first,
                  let text = first["text"] as? String else {
                return nil
            }
            results.append(text)
        }
        return results.isEmpty ? nil : results
    }

    private func insertCache(key: String, value: String) {
        if cache[key] == nil {
            cacheOrder.append(key)
        }
        cache[key] = value
        if cacheOrder.count > maxCacheEntries {
            let overflow = cacheOrder.count - maxCacheEntries
            for oldKey in cacheOrder.prefix(overflow) {
                cache.removeValue(forKey: oldKey)
            }
            cacheOrder.removeFirst(overflow)
        }
    }
}

// MARK: - Unified Online Translator Orchestrator

public actor UnifiedOnlineTranslator {
    private var settings: TranslationSettings
    private let appleTranslator: AppleNativeTranslator
    private let googleTranslator: GoogleWebTranslator
    private let microsoftTranslator: MicrosoftWebTranslator
    private let openAITranslator: OpenAICompatibleTranslator
    private let persistentCache: PersistentTranslationCache?

    public init(
        settings: TranslationSettings,
        session: URLSession? = nil,
        persistentCache: PersistentTranslationCache? = nil
    ) {
        self.settings = settings
        self.appleTranslator = AppleNativeTranslator()
        self.googleTranslator = GoogleWebTranslator(apiKey: settings.googleAPIKey, session: session)
        self.microsoftTranslator = MicrosoftWebTranslator(session: session)
        self.openAITranslator = OpenAICompatibleTranslator(settings: settings, session: session ?? .shared)
        self.persistentCache = persistentCache
    }

    public func updateSettings(_ newSettings: TranslationSettings) async {
        self.settings = newSettings
        await googleTranslator.updateAPIKey(newSettings.googleAPIKey)
        await openAITranslator.updateSettings(newSettings)
    }

    public func invalidateAppleSessions() async {
        await appleTranslator.invalidateSessions()
    }

    public func clearOnlineCaches() async {
        await googleTranslator.clearCache()
        await appleTranslator.clearCache()
        await microsoftTranslator.clearCache()
        await openAITranslator.clearCache()
        await persistentCache?.clear()
    }

    private func runSingleEngine(
        _ engine: OnlineTranslationEngine,
        text: String,
        source: TranslationLanguageCode,
        target: TranslationLanguageCode,
        context: String?,
        glossaryEntries: [GameGlossaryEntry],
        bypassCooldown: Bool
    ) async throws -> (text: String, usedFallback: Bool, needsPack: Bool, actualEngine: OnlineTranslationEngine, fromCache: Bool) {
        let glossaryFP = GlossaryProtection.fingerprint(for: glossaryEntries)
        let cacheKey = PersistentTranslationCache.makeKey(
            engine: engine,
            source: source,
            target: target,
            glossaryFingerprint: glossaryFP,
            text: text
        )
        let usePersistent = settings.enablePersistentCache && (engine != .customOpenAI || context?.isEmpty != false)
        if usePersistent, let persistentCache, let hit = await persistentCache.lookup(key: cacheKey) {
            return (hit, false, false, engine, true)
        }

        let outputText: String
        var usedFallback = false
        var needsPack = false
        var actualEngine = engine

        switch engine {
        case .appleNative:
            let protected = GlossaryProtection.protect(text: text, entries: glossaryEntries)
            do {
                let rawOut = try await appleTranslator.translate(protected.protectedText, source: source, target: target)
                outputText = GlossaryProtection.restore(in: rawOut, replacements: protected.replacements)
            } catch HakuCore.TranslationError.appleLanguagePackNotInstalled {
                guard settings.autoFallbackToGoogleIfAppleUnavailable else {
                    throw TranslationError.appleLanguagePackNotInstalled(source: source.rawValue, target: target.rawValue)
                }
                let rawFallback = try await googleTranslator.translate(protected.protectedText, source: source, target: target, bypassCooldown: bypassCooldown)
                outputText = GlossaryProtection.restore(in: rawFallback, replacements: protected.replacements)
                usedFallback = true
                needsPack = true
                actualEngine = .googleTranslate
            }

        case .googleTranslate:
            let protected = GlossaryProtection.protect(text: text, entries: glossaryEntries)
            let rawOut = try await googleTranslator.translate(protected.protectedText, source: source, target: target, bypassCooldown: bypassCooldown)
            outputText = GlossaryProtection.restore(in: rawOut, replacements: protected.replacements)

        case .microsoftTranslate:
            let protected = GlossaryProtection.protect(text: text, entries: glossaryEntries)
            let rawOut = try await microsoftTranslator.translate(protected.protectedText, source: source, target: target)
            outputText = GlossaryProtection.restore(in: rawOut, replacements: protected.replacements)

        case .customOpenAI:
            let glossaryPrompt = GlossaryProtection.formatLLMPromptBlock(glossaryEntries)
            outputText = try await openAITranslator.translate(
                text,
                context: context,
                glossaryPrompt: glossaryPrompt.isEmpty ? nil : glossaryPrompt
            )
        }

        if usePersistent, let persistentCache, !outputText.isEmpty, !usedFallback {
            await persistentCache.store(key: cacheKey, value: outputText)
        }
        return (outputText, usedFallback, needsPack, actualEngine, false)
    }

    public func translate(
        _ text: String,
        sourceOverride: TranslationLanguageCode? = nil,
        context: String? = nil,
        glossaryEntries: [GameGlossaryEntry] = [],
        bypassCooldown: Bool = false
    ) async throws -> OnlineTranslationResult {
        let start = CFAbsoluteTimeGetCurrent()
        let src = sourceOverride ?? settings.sourceLanguage
        let dst = settings.targetLanguageCode

        func elapsed() -> Int {
            max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000).rounded()))
        }

        let primary = try await runSingleEngine(
            settings.engine,
            text: text,
            source: src,
            target: dst,
            context: context,
            glossaryEntries: glossaryEntries,
            bypassCooldown: bypassCooldown
        )

        var secondaryText: String?
        var secondaryEngineUsed: OnlineTranslationEngine?
        if let secondary = settings.secondaryComparisonEngine, secondary != settings.engine {
            if let secondOut = try? await runSingleEngine(
                secondary,
                text: text,
                source: src,
                target: dst,
                context: context,
                glossaryEntries: glossaryEntries,
                bypassCooldown: bypassCooldown
            ) {
                secondaryText = secondOut.text
                secondaryEngineUsed = secondOut.actualEngine
            }
        }

        return OnlineTranslationResult(
            text: primary.text,
            engineUsed: primary.actualEngine,
            elapsedMs: elapsed(),
            usedGoogleFallback: primary.usedFallback,
            needsApplePack: primary.needsPack,
            secondaryText: secondaryText,
            secondaryEngineUsed: secondaryEngineUsed,
            fromCache: primary.fromCache
        )
    }
}
