import Foundation

public enum GameSourceKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case rssFeed
    case jsonCatalog
    case githubReleases
    case webPortal

    public var id: String { rawValue }

    public func displayName(_ lang: AppLanguage) -> String {
        switch self {
        case .rssFeed: L10n.t("RSS 订阅源", "RSS Feed", lang)
        case .jsonCatalog: L10n.t("JSON 目录源", "JSON Catalog", lang)
        case .githubReleases: L10n.t("GitHub 发布源", "GitHub Releases", lang)
        case .webPortal: L10n.t("网页直达站", "Web Portal", lang)
        }
    }
}

public struct GameCatalogSource: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public var name: String
    public var kind: GameSourceKind
    public var urlString: String
    public var summary: String
    public var tag: String
    public var isBuiltInPreset: Bool
    public var isEnabled: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        kind: GameSourceKind,
        urlString: String,
        summary: String,
        tag: String,
        isBuiltInPreset: Bool = false,
        isEnabled: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.urlString = urlString
        self.summary = summary
        self.tag = tag
        self.isBuiltInPreset = isBuiltInPreset
        self.isEnabled = isEnabled
    }

    public var url: URL? {
        URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

// MARK: - Storefront Detail & Version Models

public struct DiscoveredGameAuthor: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let url: URL?

    public init(id: String? = nil, name: String, url: URL? = nil) {
        self.name = name
        self.url = url
        self.id = id ?? url?.absoluteString ?? name
    }
}

public struct DiscoveredGameUploadPreview: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let sizeText: String?
    public let sizeBytes: Int64?
    public let platforms: [String]
    public let detectedLanguages: [String]
    public let directDownloadURL: URL?
    public let itchUploadID: Int?
    public let isRecommendedForPlayfolio: Bool
    public let isExtraAsset: Bool
    public let recommendationNoteZh: String?
    public let recommendationNoteEn: String?

    public init(
        id: String,
        name: String,
        sizeText: String? = nil,
        sizeBytes: Int64? = nil,
        platforms: [String] = [],
        detectedLanguages: [String] = [],
        directDownloadURL: URL? = nil,
        itchUploadID: Int? = nil,
        isRecommendedForPlayfolio: Bool = false,
        isExtraAsset: Bool = false,
        recommendationNoteZh: String? = nil,
        recommendationNoteEn: String? = nil
    ) {
        self.id = id
        self.name = name
        self.sizeText = sizeText
        self.sizeBytes = sizeBytes
        self.platforms = platforms
        self.detectedLanguages = detectedLanguages
        self.directDownloadURL = directDownloadURL
        self.itchUploadID = itchUploadID
        self.isRecommendedForPlayfolio = isRecommendedForPlayfolio
        self.isExtraAsset = isExtraAsset
        self.recommendationNoteZh = recommendationNoteZh
        self.recommendationNoteEn = recommendationNoteEn
    }

    public static func localizedLanguageLabel(_ code: String, lang: AppLanguage) -> String {
        switch code {
        case "zh-Hans": return L10n.t("简体中文", "Simplified Chinese", lang)
        case "zh-Hant": return L10n.t("繁体中文", "Traditional Chinese", lang)
        case "ja": return L10n.t("日本語", "Japanese", lang)
        case "en": return "English"
        case "ko": return L10n.t("한국어", "Korean", lang)
        case "es": return "Español"
        case "fr": return "Français"
        case "ru": return "Русский"
        case "pt": return "Português"
        case "de": return "Deutsch"
        default: return code
        }
    }

    public static func localizedPlatformLabel(_ platform: String, lang: AppLanguage) -> String {
        switch platform.lowercased() {
        case "windows": return "Windows"
        case "macos": return "macOS"
        case "linux": return "Linux"
        case "web": return L10n.t("网页", "Web", lang)
        case "android": return "Android"
        default: return platform
        }
    }
}

public struct DiscoveredGameItem: Identifiable, Sendable, Hashable {
    public let id: String
    public let sourceID: String
    public let sourceName: String
    public let title: String
    public let summary: String
    public let engineHint: String?
    public let pageURL: URL
    public let directDownloadURL: URL?
    public let publishedAt: String?
    public let coverImageURL: URL?
    public let author: String?
    public let platforms: [String]
    public let priceText: String?
    public let updatedAt: String?
    public let publishedAtDate: Date?
    public let updatedAtDate: Date?
    public let itchGameID: Int?
    public let genre: String?
    public let tags: [String]
    public let variants: [DiscoveredGameUploadPreview]
    public let screenshots: [URL]
    public let versionTag: String?

    public init(
        id: String,
        sourceID: String,
        sourceName: String,
        title: String,
        summary: String,
        engineHint: String? = nil,
        pageURL: URL,
        directDownloadURL: URL? = nil,
        publishedAt: String? = nil,
        coverImageURL: URL? = nil,
        author: String? = nil,
        platforms: [String] = [],
        priceText: String? = nil,
        updatedAt: String? = nil,
        publishedAtDate: Date? = nil,
        updatedAtDate: Date? = nil,
        itchGameID: Int? = nil,
        genre: String? = nil,
        tags: [String] = [],
        variants: [DiscoveredGameUploadPreview] = [],
        screenshots: [URL] = [],
        versionTag: String? = nil
    ) {
        self.id = id
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.title = title
        self.summary = summary
        self.engineHint = engineHint
        self.pageURL = pageURL
        self.directDownloadURL = directDownloadURL
        self.publishedAt = publishedAt
        self.coverImageURL = coverImageURL
        self.author = author
        self.platforms = platforms
        self.priceText = priceText
        self.updatedAt = updatedAt
        self.publishedAtDate = publishedAtDate
        self.updatedAtDate = updatedAtDate
        self.itchGameID = itchGameID
        self.genre = genre
        self.tags = tags
        self.variants = variants
        self.screenshots = screenshots
        self.versionTag = versionTag
    }

    public var isItchIOGame: Bool {
        guard let host = pageURL.host?.lowercased() else { return false }
        return host.hasSuffix(".itch.io")
    }

    public var displayDate: Date? {
        updatedAtDate ?? publishedAtDate
    }

    public var canonicalSourceGameID: String {
        if let gid = itchGameID {
            return "itch:\(gid)"
        }
        if let host = pageURL.host?.lowercased(), host == "github.com" {
            let parts = pageURL.path.split(separator: "/", omittingEmptySubsequences: true)
            if parts.count >= 2 {
                return "github:\(parts[0].lowercased())/\(parts[1].lowercased())"
            }
        }
        return id
    }
}

public struct DiscoveredGameDetail: Sendable, Hashable {
    public let itemID: String
    public let itchGameID: Int?
    public let title: String
    public let authors: [DiscoveredGameAuthor]
    public let coverImageURL: URL?
    public let screenshots: [URL]
    public let fullDescription: String
    public let tags: [String]
    public let genre: String?
    public let ratingSummary: String?
    public let statusText: String?
    public let priceText: String?
    public let suggestedPriceText: String?
    public let platforms: [String]
    public let languages: [String]
    public let uploads: [DiscoveredGameUploadPreview]
    public let devlogURL: URL?
    public let commentsURL: URL?
    public let pageURL: URL
    public let fetchedAt: Date

    public init(
        itemID: String,
        itchGameID: Int? = nil,
        title: String,
        authors: [DiscoveredGameAuthor] = [],
        coverImageURL: URL? = nil,
        screenshots: [URL] = [],
        fullDescription: String = "",
        tags: [String] = [],
        genre: String? = nil,
        ratingSummary: String? = nil,
        statusText: String? = nil,
        priceText: String? = nil,
        suggestedPriceText: String? = nil,
        platforms: [String] = [],
        languages: [String] = [],
        uploads: [DiscoveredGameUploadPreview] = [],
        devlogURL: URL? = nil,
        commentsURL: URL? = nil,
        pageURL: URL,
        fetchedAt: Date = Date()
    ) {
        self.itemID = itemID
        self.itchGameID = itchGameID
        self.title = title
        self.authors = authors
        self.coverImageURL = coverImageURL
        self.screenshots = screenshots
        self.fullDescription = fullDescription
        self.tags = tags
        self.genre = genre
        self.ratingSummary = ratingSummary
        self.statusText = statusText
        self.priceText = priceText
        self.suggestedPriceText = suggestedPriceText
        self.platforms = platforms
        self.languages = languages
        self.uploads = uploads
        self.devlogURL = devlogURL
        self.commentsURL = commentsURL
        self.pageURL = pageURL
        self.fetchedAt = fetchedAt
    }
}

public struct DiscoveredFeedPage: Sendable, Hashable {
    public let items: [DiscoveredGameItem]
    public let page: Int
    public let hasMore: Bool

    public init(items: [DiscoveredGameItem], page: Int, hasMore: Bool) {
        self.items = items
        self.page = page
        self.hasMore = hasMore
    }
}

public struct ItchGameDataMetadata: Sendable, Hashable {
    public let id: Int?
    public let title: String?
    public let price: String?
    public let suggestedPrice: String?
    public let coverImageURL: URL?
    public let tags: [String]
    public let authors: [DiscoveredGameAuthor]
    public let screenshots: [URL]
    public let devlogURL: URL?
    public let commentsURL: URL?

    public init(
        id: Int?,
        title: String?,
        price: String?,
        suggestedPrice: String?,
        coverImageURL: URL?,
        tags: [String],
        authors: [DiscoveredGameAuthor],
        screenshots: [URL],
        devlogURL: URL?,
        commentsURL: URL?
    ) {
        self.id = id
        self.title = title
        self.price = price
        self.suggestedPrice = suggestedPrice
        self.coverImageURL = coverImageURL
        self.tags = tags
        self.authors = authors
        self.screenshots = screenshots
        self.devlogURL = devlogURL
        self.commentsURL = commentsURL
    }
}

public struct ItchGamePageParsed: Sendable, Hashable {
    public let fullDescription: String
    public let statusText: String?
    public let ratingSummary: String?
    public let genre: String?
    public let platforms: [String]
    public let languages: [String]
    public let tags: [String]
    public let authors: [DiscoveredGameAuthor]
    public let uploads: [DiscoveredGameUploadPreview]

    public init(
        fullDescription: String,
        statusText: String? = nil,
        ratingSummary: String? = nil,
        genre: String? = nil,
        platforms: [String] = [],
        languages: [String] = [],
        tags: [String] = [],
        authors: [DiscoveredGameAuthor] = [],
        uploads: [DiscoveredGameUploadPreview] = []
    ) {
        self.fullDescription = fullDescription
        self.statusText = statusText
        self.ratingSummary = ratingSummary
        self.genre = genre
        self.platforms = platforms
        self.languages = languages
        self.tags = tags
        self.authors = authors
        self.uploads = uploads
    }
}

public enum GameSourceCatalog {
    /// Curated free & open indie game portals/RSS feeds. Strictly ALL disabled by default (opt-in BYOS).
    public static func defaultPresets() -> [GameCatalogSource] {
        [
            GameCatalogSource(
                id: "itch-rpg-maker",
                name: "itch.io · Free RPG Maker",
                kind: .rssFeed,
                urlString: "https://itch.io/games/free/tag-rpgmaker.xml",
                summary: "Community free RPG Maker MV/MZ/VX/2k3 releases via official itch.io RSS.",
                tag: "RPG Maker",
                isBuiltInPreset: true,
                isEnabled: false
            ),
            GameCatalogSource(
                id: "itch-visual-novel",
                name: "itch.io · Free Visual Novels",
                kind: .rssFeed,
                urlString: "https://itch.io/games/free/tag-visual-novel.xml",
                summary: "Free indie visual novels (Ren'Py / Tyrano / HTML5 / KiriKiri) via official RSS.",
                tag: "Visual Novel",
                isBuiltInPreset: true,
                isEnabled: false
            ),
            GameCatalogSource(
                id: "itch-renpy",
                name: "itch.io · Free Ren'Py",
                kind: .rssFeed,
                urlString: "https://itch.io/games/free/tag-renpy.xml",
                summary: "Latest free Ren'Py releases via official itch.io XML feed.",
                tag: "Ren'Py",
                isBuiltInPreset: true,
                isEnabled: false
            ),
            GameCatalogSource(
                id: "itch-html5",
                name: "itch.io · Free HTML5 / Web",
                kind: .rssFeed,
                urlString: "https://itch.io/games/free/platform-web.xml",
                summary: "Lightweight web & downloadable HTML5/Construct titles via itch.io RSS.",
                tag: "HTML5",
                isBuiltInPreset: true,
                isEnabled: false
            ),
            GameCatalogSource(
                id: "portal-freem",
                name: "Freem! (ふりーむ！)",
                kind: .webPortal,
                urlString: "https://www.freem.ne.jp/",
                summary: "Long-running Japanese freeware RPG Maker, Wolf RPG, and ADV portal.",
                tag: "JP Freeware",
                isBuiltInPreset: true,
                isEnabled: false
            ),
            GameCatalogSource(
                id: "portal-novelgame",
                name: "NovelGame.jp (ノベルゲームコレクション)",
                kind: .webPortal,
                urlString: "https://novelgame.jp/",
                summary: "Japanese indie visual novel & TyranoBuilder showcase portal.",
                tag: "Tyrano / VN",
                isBuiltInPreset: true,
                isEnabled: false
            ),
            GameCatalogSource(
                id: "portal-plicy",
                name: "PLiCy",
                kind: .webPortal,
                urlString: "https://plicy.net/",
                summary: "Japanese free indie RPG Maker & browser game hosting community.",
                tag: "Indie RPG",
                isBuiltInPreset: true,
                isEnabled: false
            )
        ]
    }
}

public enum GameSourceError: LocalizedError, Sendable {
    case invalidSourceURL(String)
    case httpError(Int)
    case rateLimited(Int)
    case invalidCatalogFormat(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSourceURL(let s):
            return "Invalid URL: \(s)"
        case .httpError(let code):
            return "Source returned HTTP \(code)"
        case .rateLimited(let code):
            return "Rate limited or blocked by source (HTTP \(code)). Please wait and retry."
        case .invalidCatalogFormat(let msg):
            return "Could not parse source feed: \(msg)"
        }
    }

    public func localizedDescription(_ lang: AppLanguage) -> String {
        switch self {
        case .invalidSourceURL(let s):
            return L10n.t("无效的源地址：\(s)", "Invalid URL: \(s)", lang)
        case .httpError(let code):
            return L10n.t("游戏源返回 HTTP \(code)", "Source returned HTTP \(code)", lang)
        case .rateLimited(let code):
            return L10n.t("请求频率受限或被拦截 (HTTP \(code))，请稍后重试。", "Rate limited or blocked by source (HTTP \(code)). Please wait and retry.", lang)
        case .invalidCatalogFormat(let msg):
            return L10n.t("无法解析订阅源内容：\(msg)", "Could not parse source feed: \(msg)", lang)
        }
    }
}

public enum GameSourceParser {
    private static let userAgent = "Mozilla/5.0 Playfolio/0.9"

    // MARK: - Pagination & Fetching

    public static func paginatedURL(for source: GameCatalogSource, page: Int) -> URL? {
        let trimmed = source.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if source.kind == .githubReleases {
            guard let normalized = normalizeGitHubReleasesEndpoint(trimmed) else { return nil }
            var comps = URLComponents(url: normalized.apiURL, resolvingAgainstBaseURL: false)
            comps?.queryItems = [
                URLQueryItem(name: "per_page", value: "20"),
                URLQueryItem(name: "page", value: String(max(1, page)))
            ]
            return comps?.url
        }

        if trimmed.contains("{page}") {
            let replaced = trimmed.replacingOccurrences(of: "{page}", with: String(max(1, page)))
            return URL(string: replaced)
        }

        guard let baseURL = URL(string: trimmed) else { return nil }
        if page <= 1 {
            return baseURL
        }

        let host = baseURL.host?.lowercased() ?? ""
        guard source.kind == .rssFeed, host.contains("itch.io") else {
            return nil
        }

        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        var queryItems = components?.queryItems?.filter { $0.name != "page" } ?? []
        queryItems.append(URLQueryItem(name: "page", value: String(page)))
        components?.queryItems = queryItems
        return components?.url
    }

    public static func fetchItems(for source: GameCatalogSource) async throws -> [DiscoveredGameItem] {
        try await fetchPage(for: source, page: 1).items
    }

    public static func fetchPage(for source: GameCatalogSource, page: Int = 1) async throws -> DiscoveredFeedPage {
        if source.kind == .webPortal {
            return DiscoveredFeedPage(items: [], page: page, hasMore: false)
        }
        guard let url = paginatedURL(for: source, page: page) else {
            if page > 1 {
                return DiscoveredFeedPage(items: [], page: page, hasMore: false)
            }
            throw GameSourceError.invalidSourceURL(source.urlString)
        }

        let accept = source.kind == .githubReleases
            ? "application/vnd.github+json"
            : "application/json, application/xml, text/html;q=0.9, */*;q=0.8"
        let data = try await performGET(url: url, timeout: 20, accept: accept)
        let items: [DiscoveredGameItem]
        switch source.kind {
        case .rssFeed:
            items = parseRSS(data, source: source)
        case .jsonCatalog:
            items = try parseJSONCatalog(data, source: source)
        case .githubReleases:
            let slug = normalizeGitHubReleasesEndpoint(source.urlString)?.repoSlug ?? source.name
            items = parseGitHubReleasesJSON(data, source: source, repoSlug: slug)
        case .webPortal:
            items = []
        }

        let host = url.host?.lowercased() ?? ""
        let supportsPagination = source.kind == .githubReleases
            || source.urlString.contains("{page}")
            || (source.kind == .rssFeed && host.contains("itch.io"))
        let hasMore = supportsPagination && items.count >= 20
        return DiscoveredFeedPage(items: items, page: page, hasMore: hasMore)
    }

    public static func searchItchIO(query: String, page: Int = 1) async throws -> DiscoveredFeedPage {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DiscoveredFeedPage(items: [], page: page, hasMore: false)
        }

        var components = URLComponents(string: "https://itch.io/search")!
        components.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "page", value: String(max(1, page)))
        ]
        guard let url = components.url else {
            throw GameSourceError.invalidSourceURL("https://itch.io/search")
        }

        let data = try await performGET(url: url, timeout: 20)
        let html = String(decoding: data, as: UTF8.self)
        let items = parseItchSearchHTML(html, query: trimmed)
        let hasMore = items.count >= 18
        return DiscoveredFeedPage(items: items, page: page, hasMore: hasMore)
    }

    public static func fetchGameDetail(for item: DiscoveredGameItem) async throws -> DiscoveredGameDetail {
        if !item.isItchIOGame {
            let uploads: [DiscoveredGameUploadPreview]
            if !item.variants.isEmpty {
                uploads = item.variants
            } else if let dl = item.directDownloadURL {
                let langs = detectLanguages(from: "\(item.title) \(dl.lastPathComponent)")
                uploads = [
                    DiscoveredGameUploadPreview(
                        id: "direct-\(item.id)",
                        name: dl.lastPathComponent.isEmpty ? item.title : dl.lastPathComponent,
                        platforms: item.platforms,
                        detectedLanguages: langs,
                        directDownloadURL: dl,
                        isRecommendedForPlayfolio: true,
                        recommendationNoteZh: "直链压缩包，可直接下载入库",
                        recommendationNoteEn: "Direct download archive ready to import"
                    )
                ]
            } else {
                uploads = []
            }

            let authors = item.author.map { [DiscoveredGameAuthor(name: $0)] } ?? []
            var allLangs: [String] = []
            for upload in uploads {
                for l in upload.detectedLanguages where !allLangs.contains(l) {
                    allLangs.append(l)
                }
            }

            return DiscoveredGameDetail(
                itemID: item.id,
                itchGameID: item.itchGameID,
                title: item.title,
                authors: authors,
                coverImageURL: item.coverImageURL,
                screenshots: item.screenshots,
                fullDescription: item.summary,
                tags: item.tags,
                genre: item.genre,
                priceText: item.priceText,
                platforms: item.platforms,
                languages: allLangs,
                uploads: uploads,
                pageURL: item.pageURL
            )
        }

        // itch.io: concurrently fetch official public data.json and game page HTML
        let dataJSONURL = buildItchDataJSONURL(from: item.pageURL)
        async let jsonTask: Result<ItchGameDataMetadata, Error>? = {
            guard let dataJSONURL else { return nil }
            do {
                let data = try await performGET(url: dataJSONURL, timeout: 15)
                if let parsed = parseItchGameDataJSON(data) {
                    return .success(parsed)
                }
                return .failure(GameSourceError.invalidCatalogFormat("Empty data.json"))
            } catch {
                return .failure(error)
            }
        }()

        async let htmlTask: Result<ItchGamePageParsed, Error> = {
            do {
                let data = try await performGET(url: item.pageURL, timeout: 18)
                let html = String(decoding: data, as: UTF8.self)
                return .success(parseItchGamePageHTML(html, fallbackTitle: item.title))
            } catch {
                return .failure(error)
            }
        }()

        let jsonResult = await jsonTask
        let htmlResult = await htmlTask

        let jsonMeta: ItchGameDataMetadata? = {
            if case .success(let meta) = jsonResult { return meta }
            return nil
        }()
        let htmlMeta: ItchGamePageParsed? = {
            if case .success(let parsed) = htmlResult { return parsed }
            return nil
        }()

        if jsonMeta == nil && htmlMeta == nil {
            if case .failure(let err) = htmlResult {
                throw err
            }
            if case .failure(let err) = jsonResult {
                throw err
            }
        }

        let mergedTitle = (jsonMeta?.title).flatMap { $0.isEmpty ? nil : $0 } ?? item.title
        let mergedAuthors: [DiscoveredGameAuthor] = {
            if let a = jsonMeta?.authors, !a.isEmpty { return a }
            if let a = htmlMeta?.authors, !a.isEmpty { return a }
            if let a = item.author, !a.isEmpty { return [DiscoveredGameAuthor(name: a)] }
            return []
        }()

        var mergedTags: [String] = []
        for t in (jsonMeta?.tags ?? []) + (htmlMeta?.tags ?? []) + item.tags {
            let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !mergedTags.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                mergedTags.append(trimmed)
            }
        }

        var mergedPlatforms: [String] = []
        for p in (htmlMeta?.platforms ?? []) + item.platforms {
            let norm = normalizePlatformToken(p)
            if let norm, !mergedPlatforms.contains(norm) {
                mergedPlatforms.append(norm)
            }
        }

        var mergedLanguages: [String] = []
        for l in (htmlMeta?.languages ?? []) {
            if !mergedLanguages.contains(l) {
                mergedLanguages.append(l)
            }
        }
        for u in (htmlMeta?.uploads ?? []) {
            for l in u.detectedLanguages where !mergedLanguages.contains(l) {
                mergedLanguages.append(l)
            }
        }

        let rawUploads = htmlMeta?.uploads ?? item.variants
        let annotatedUploads = recommendUploads(rawUploads, tags: mergedTags, engineHint: item.engineHint)

        let description: String = {
            if let desc = htmlMeta?.fullDescription, !desc.isEmpty { return desc }
            return item.summary
        }()

        return DiscoveredGameDetail(
            itemID: item.id,
            itchGameID: jsonMeta?.id ?? item.itchGameID,
            title: mergedTitle,
            authors: mergedAuthors,
            coverImageURL: jsonMeta?.coverImageURL ?? item.coverImageURL,
            screenshots: jsonMeta?.screenshots ?? item.screenshots,
            fullDescription: description,
            tags: mergedTags,
            genre: htmlMeta?.genre ?? item.genre,
            ratingSummary: htmlMeta?.ratingSummary,
            statusText: htmlMeta?.statusText,
            priceText: jsonMeta?.price ?? item.priceText,
            suggestedPriceText: jsonMeta?.suggestedPrice,
            platforms: mergedPlatforms,
            languages: mergedLanguages,
            uploads: annotatedUploads,
            devlogURL: jsonMeta?.devlogURL,
            commentsURL: jsonMeta?.commentsURL,
            pageURL: item.pageURL
        )
    }

    private static func buildItchDataJSONURL(from pageURL: URL) -> URL? {
        guard var components = URLComponents(url: pageURL, resolvingAgainstBaseURL: false) else { return nil }
        components.query = nil
        components.fragment = nil
        var path = components.path
        while path.hasSuffix("/") && path.count > 1 {
            path.removeLast()
        }
        guard !path.isEmpty && path != "/" else { return nil }
        if !path.hasSuffix("/data.json") {
            path += "/data.json"
        }
        components.path = path
        return components.url
    }

    private static func performGET(
        url: URL,
        timeout: TimeInterval,
        accept: String = "application/json, application/xml, text/html;q=0.9, */*;q=0.8"
    ) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(accept, forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 429 || http.statusCode == 403 {
                throw GameSourceError.rateLimited(http.statusCode)
            }
            if !(200..<300).contains(http.statusCode) {
                throw GameSourceError.httpError(http.statusCode)
            }
        }
        return data
    }

    // MARK: - RSS & JSON Catalog Parsers

    public static func parseRSS(_ data: Data, source: GameCatalogSource) -> [DiscoveredGameItem] {
        let delegate = RSSFeedXMLParser(source: source)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    public static func parseJSONCatalog(_ data: Data, source: GameCatalogSource) throws -> [DiscoveredGameItem] {
        struct RawVariant: Decodable {
            let id: String?
            let name: String?
            let title: String?
            let language: String?
            let languages: [String]?
            let platform: String?
            let platforms: [String]?
            let size: String?
            let sizeBytes: Int64?
            let downloadURL: String?
            let url: String?
        }

        struct RawItem: Decodable {
            let id: String?
            let title: String
            let summary: String?
            let description: String?
            let engine: String?
            let engineHint: String?
            let pageURL: String?
            let url: String?
            let downloadURL: String?
            let publishedAt: String?
            let updatedAt: String?
            let coverURL: String?
            let coverImage: String?
            let screenshots: [String]?
            let author: String?
            let genre: String?
            let tags: [String]?
            let platforms: [String]?
            let price: String?
            let version: String?
            let versionTag: String?
            let variants: [RawVariant]?
            let releases: [RawVariant]?
        }

        struct Wrapper: Decodable {
            let items: [RawItem]
        }

        let decoder = JSONDecoder()
        let rawItems: [RawItem]
        if let wrapper = try? decoder.decode(Wrapper.self, from: data) {
            rawItems = wrapper.items
        } else if let list = try? decoder.decode([RawItem].self, from: data) {
            rawItems = list
        } else {
            throw GameSourceError.invalidCatalogFormat("Expected { \"items\": [...] } or [...] JSON array.")
        }

        return rawItems.enumerated().compactMap { idx, raw in
            let pageStr = raw.pageURL ?? raw.url ?? raw.downloadURL ?? source.urlString
            guard let pageURL = URL(string: pageStr) else { return nil }
            let dlURL = raw.downloadURL.flatMap { URL(string: $0) }
            let coverURL = (raw.coverURL ?? raw.coverImage).flatMap { URL(string: $0) }
            let screenshotURLs = (raw.screenshots ?? []).compactMap { URL(string: $0) }
            let textSummary = stripHTML(raw.summary ?? raw.description ?? "")

            var normPlatforms: [String] = []
            for p in (raw.platforms ?? []) {
                if let token = normalizePlatformToken(p), !normPlatforms.contains(token) {
                    normPlatforms.append(token)
                }
            }

            let rawVariants = raw.variants ?? raw.releases ?? []
            let parsedVariants: [DiscoveredGameUploadPreview] = rawVariants.enumerated().map { vIdx, rv in
                let vName = (rv.name ?? rv.title ?? "Build \(vIdx + 1)").trimmingCharacters(in: .whitespacesAndNewlines)
                var vLangs: [String] = []
                if let single = rv.language {
                    vLangs.append(contentsOf: detectLanguages(from: single))
                }
                for l in (rv.languages ?? []) {
                    let detected = detectLanguages(from: l)
                    if detected.isEmpty && !l.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        vLangs.append(l.trimmingCharacters(in: .whitespacesAndNewlines))
                    } else {
                        vLangs.append(contentsOf: detected)
                    }
                }
                if vLangs.isEmpty {
                    vLangs.append(contentsOf: detectLanguages(from: vName))
                }
                var uniqueLangs: [String] = []
                for l in vLangs where !uniqueLangs.contains(l) { uniqueLangs.append(l) }

                var vPlats: [String] = []
                if let singleP = rv.platform, let token = normalizePlatformToken(singleP) {
                    vPlats.append(token)
                }
                for p in (rv.platforms ?? []) {
                    if let token = normalizePlatformToken(p), !vPlats.contains(token) {
                        vPlats.append(token)
                    }
                }

                let sizeLabel: String? = {
                    if let s = rv.size, !s.isEmpty { return s }
                    if let bytes = rv.sizeBytes, bytes > 0 {
                        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                    }
                    return nil
                }()

                let vURL = (rv.downloadURL ?? rv.url).flatMap { URL(string: $0) }
                return DiscoveredGameUploadPreview(
                    id: rv.id ?? "\(source.id)-\(idx)-v\(vIdx)",
                    name: vName,
                    sizeText: sizeLabel,
                    platforms: vPlats,
                    detectedLanguages: uniqueLangs,
                    directDownloadURL: vURL,
                    isRecommendedForPlayfolio: false
                )
            }

            let annotatedVariants = recommendUploads(parsedVariants, tags: raw.tags ?? [], engineHint: raw.engineHint ?? raw.engine)
            let pubDate = parseFeedDate(raw.publishedAt)
            let updDate = parseFeedDate(raw.updatedAt)
            let resolvedDL = dlURL ?? annotatedVariants.first(where: { $0.isRecommendedForPlayfolio && $0.directDownloadURL != nil })?.directDownloadURL ?? annotatedVariants.first(where: { $0.directDownloadURL != nil })?.directDownloadURL

            return DiscoveredGameItem(
                id: raw.id ?? "\(source.id)-\(idx)-\(raw.title)",
                sourceID: source.id,
                sourceName: source.name,
                title: raw.title.trimmingCharacters(in: .whitespacesAndNewlines),
                summary: textSummary,
                engineHint: raw.engineHint ?? raw.engine ?? (source.tag.isEmpty ? nil : source.tag),
                pageURL: pageURL,
                directDownloadURL: resolvedDL,
                publishedAt: raw.publishedAt,
                coverImageURL: coverURL,
                author: raw.author ?? inferItchAuthor(from: pageURL),
                platforms: normPlatforms,
                priceText: raw.price,
                updatedAt: raw.updatedAt,
                publishedAtDate: pubDate,
                updatedAtDate: updDate,
                itchGameID: nil,
                genre: raw.genre,
                tags: raw.tags ?? [],
                variants: annotatedVariants,
                screenshots: screenshotURLs,
                versionTag: raw.versionTag ?? raw.version
            )
        }
    }

    // MARK: - GitHub Releases Source Support

    public static func normalizeGitHubReleasesEndpoint(_ raw: String) -> (apiURL: URL, repoSlug: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Shorthand "owner/repo"
        if !trimmed.contains("://") {
            let clean = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let parts = clean.split(separator: "/", omittingEmptySubsequences: true)
            guard parts.count == 2 else { return nil }
            let slug = "\(parts[0])/\(parts[1])"
            guard let url = URL(string: "https://api.github.com/repos/\(slug)/releases") else { return nil }
            return (url, slug)
        }

        guard let parsed = URL(string: trimmed), let host = parsed.host?.lowercased() else { return nil }
        let parts = parsed.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if host == "api.github.com", parts.count >= 3, parts[0].lowercased() == "repos" {
            let slug = "\(parts[1])/\(parts[2])"
            guard let url = URL(string: "https://api.github.com/repos/\(slug)/releases") else { return nil }
            return (url, slug)
        }
        if host == "github.com", parts.count >= 2 {
            let slug = "\(parts[0])/\(parts[1])"
            guard let url = URL(string: "https://api.github.com/repos/\(slug)/releases") else { return nil }
            return (url, slug)
        }
        return nil
    }

    public static func parseGitHubReleasesJSON(
        _ data: Data,
        source: GameCatalogSource,
        repoSlug: String
    ) -> [DiscoveredGameItem] {
        struct RawAuthor: Decodable {
            let login: String?
        }
        struct RawAsset: Decodable {
            let id: Int
            let name: String
            let size: Int64?
            let browser_download_url: String
        }
        struct RawRelease: Decodable {
            let id: Int
            let tag_name: String
            let name: String?
            let body: String?
            let html_url: String
            let published_at: String?
            let draft: Bool?
            let prerelease: Bool?
            let author: RawAuthor?
            let assets: [RawAsset]?
        }

        guard let releases = try? JSONDecoder().decode([RawRelease].self, from: data) else {
            return []
        }

        let allowedExts: Set<String> = ["zip", "7z", "rar", "dmg", "tgz", "gz", "exe", "swf"]
        let rejectedTokens = [".sha256", ".sha512", ".sig", ".asc", ".txt", ".json", ".blockmap", ".yml", ".yaml"]

        return releases.compactMap { rel in
            if rel.draft == true { return nil }
            guard let pageURL = URL(string: rel.html_url) else { return nil }

            let validAssets = (rel.assets ?? []).filter { asset in
                let lower = asset.name.lowercased()
                if rejectedTokens.contains(where: { lower.contains($0) }) { return false }
                let ext = URL(fileURLWithPath: lower).pathExtension
                return allowedExts.contains(ext)
            }

            let rawPreviews = validAssets.map { asset -> DiscoveredGameUploadPreview in
                let lower = asset.name.lowercased()
                var plats: [String] = []
                if lower.contains("mac") || lower.contains("osx") || lower.contains("darwin") || lower.contains("arm64") {
                    plats.append("macos")
                }
                if lower.contains("win") || lower.hasSuffix(".exe") {
                    plats.append("windows")
                }
                if lower.contains("linux") || lower.contains("appimage") {
                    plats.append("linux")
                }
                if lower.contains("web") || lower.contains("html") {
                    plats.append("web")
                }
                let sizeLabel = asset.size.flatMap { $0 > 0 ? ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) : nil }
                return DiscoveredGameUploadPreview(
                    id: "gh-asset-\(asset.id)",
                    name: asset.name,
                    sizeText: sizeLabel,
                    sizeBytes: asset.size,
                    platforms: plats,
                    detectedLanguages: detectLanguages(from: asset.name),
                    directDownloadURL: URL(string: asset.browser_download_url)
                )
            }

            let annotated = recommendUploads(rawPreviews, tags: [source.tag], engineHint: source.tag)
            let preferredDL = annotated.first(where: { $0.isRecommendedForPlayfolio && $0.directDownloadURL != nil })?.directDownloadURL
                ?? annotated.first(where: { $0.directDownloadURL != nil })?.directDownloadURL
            let relTitle = (rel.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? "\(repoSlug) \(rel.tag_name)"
            let bodyClean = stripHTML(rel.body ?? "")
            let pubDate = parseFeedDate(rel.published_at)

            var aggPlatforms: [String] = []
            for u in annotated {
                for p in u.platforms where !aggPlatforms.contains(p) {
                    aggPlatforms.append(p)
                }
            }

            return DiscoveredGameItem(
                id: "gh-\(repoSlug.lowercased())-\(rel.id)",
                sourceID: source.id,
                sourceName: source.name,
                title: relTitle,
                summary: bodyClean,
                engineHint: source.tag.isEmpty ? "GitHub" : source.tag,
                pageURL: pageURL,
                directDownloadURL: preferredDL,
                publishedAt: rel.published_at,
                coverImageURL: nil,
                author: rel.author?.login ?? repoSlug.split(separator: "/").first.map(String.init),
                platforms: aggPlatforms,
                priceText: rel.prerelease == true ? "Pre-release" : "Free",
                updatedAt: rel.published_at,
                publishedAtDate: pubDate,
                updatedAtDate: pubDate,
                itchGameID: nil,
                genre: source.tag,
                tags: rel.prerelease == true ? ["github", "prerelease"] : ["github", "release"],
                variants: annotated,
                screenshots: [],
                versionTag: rel.tag_name
            )
        }
    }

    // MARK: - itch.io Search, data.json & Game Page HTML Parsers

    public static func parseItchSearchHTML(_ html: String, query: String) -> [DiscoveredGameItem] {
        guard !html.isEmpty else { return [] }
        guard let cellStartRegex = try? NSRegularExpression(pattern: #"class="game_cell(?:\s|")"#, options: [.caseInsensitive]) else {
            return []
        }
        let fullRange = NSRange(html.startIndex..., in: html)
        let matches = cellStartRegex.matches(in: html, range: fullRange)
        guard !matches.isEmpty else { return [] }

        var seenURLs: Set<String> = []
        var results: [DiscoveredGameItem] = []

        for idx in 0..<matches.count {
            guard let startRange = Range(matches[idx].range, in: html) else { continue }
            let prevStart = idx == 0
                ? html.startIndex
                : (Range(matches[idx - 1].range, in: html)?.upperBound ?? html.startIndex)
            let prevTail = String(html[prevStart..<startRange.lowerBound].suffix(160))
            let gameID = firstMatch(in: prevTail, pattern: #"data-game_id="(\d+)""#).flatMap { Int($0) }

            let nextBoundary: String.Index
            if idx + 1 < matches.count, let nextRange = Range(matches[idx + 1].range, in: html) {
                nextBoundary = nextRange.lowerBound
            } else {
                nextBoundary = html.endIndex
            }
            let cellScope = String(html[startRange.upperBound..<nextBoundary].prefix(4500))

            guard let linkAndTitle = firstMatches(in: cellScope, pattern: #"class="title game_link"[^>]*href="([^"]+)"[^>]*>(.*?)</a>"#)
                ?? firstMatchesReordered(in: cellScope) else {
                continue
            }

            let rawHref = decodeHTMLEntities(linkAndTitle.0).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let pageURL = URL(string: rawHref),
                  let host = pageURL.host?.lowercased(),
                  host.contains("itch.io"),
                  seenURLs.insert(pageURL.absoluteString).inserted else {
                continue
            }

            let title = stripHTML(linkAndTitle.1)
            guard !title.isEmpty else { continue }

            let coverStr = firstMatch(in: cellScope, pattern: #"data-lazy_src="([^"]+)""#)
                ?? firstMatch(in: cellScope, pattern: #"<img[^>]+src="([^"]+)""#)
            let coverURL = coverStr.flatMap { URL(string: decodeHTMLEntities($0)) }

            let summary = firstMatch(in: cellScope, pattern: #"class="game_text"[^>]*>(.*?)</div>"#).map(stripHTML) ?? ""
            let author = firstMatch(in: cellScope, pattern: #"class="game_author"[^>]*>.*?<a[^>]*>(.*?)</a>"#).map(stripHTML)
                ?? inferItchAuthor(from: pageURL)
            let genre = firstMatch(in: cellScope, pattern: #"class="game_genre"[^>]*>(.*?)</div>"#).map(stripHTML)
            let price = firstMatch(in: cellScope, pattern: #"class="price_value"[^>]*>(.*?)</div>"#).map(stripHTML)
                ?? firstMatch(in: cellScope, pattern: #"class="sale_tag"[^>]*>(.*?)</div>"#).map(stripHTML)

            let platforms = extractItchPlatforms(from: cellScope)
            let idSuffix = gameID.map(String.init) ?? "\(idx)"

            results.append(
                DiscoveredGameItem(
                    id: "itch-search-\(idSuffix)-\(pageURL.lastPathComponent)",
                    sourceID: "itch-search",
                    sourceName: "itch.io",
                    title: title,
                    summary: summary,
                    engineHint: genre,
                    pageURL: pageURL,
                    directDownloadURL: nil,
                    publishedAt: nil,
                    coverImageURL: coverURL,
                    author: author,
                    platforms: platforms,
                    priceText: price,
                    updatedAt: nil,
                    publishedAtDate: nil,
                    updatedAtDate: nil,
                    itchGameID: gameID,
                    genre: genre,
                    tags: []
                )
            )
        }

        return results
    }

    private static func firstMatchesReordered(in text: String) -> (String, String)? {
        guard let regex = try? NSRegularExpression(pattern: #"<a[^>]*href="([^"]+)"[^>]*class="title game_link"[^>]*>(.*?)</a>"#, options: [.dotMatchesLineSeparators]) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..., in: text)
        guard let m = regex.firstMatch(in: text, range: nsRange),
              let hrefRange = Range(m.range(at: 1), in: text),
              let titleRange = Range(m.range(at: 2), in: text) else {
            return nil
        }
        return (String(text[hrefRange]), String(text[titleRange]))
    }

    public static func parseItchGameDataJSON(_ data: Data) -> ItchGameDataMetadata? {
        struct RawAuthor: Decodable {
            let name: String
            let url: String?
        }
        struct RawLinks: Decodable {
            let devlog: String?
            let comments: String?
        }
        struct RawDataJSON: Decodable {
            let id: Int?
            let title: String?
            let price: String?
            let suggested_price: String?
            let cover_image: String?
            let tags: [String]?
            let authors: [RawAuthor]?
            let screenshots: [String]?
            let links: RawLinks?
        }

        guard let decoded = try? JSONDecoder().decode(RawDataJSON.self, from: data) else {
            return nil
        }
        let authors = (decoded.authors ?? []).map { raw in
            DiscoveredGameAuthor(name: raw.name, url: raw.url.flatMap(URL.init(string:)))
        }
        let screenshots = (decoded.screenshots ?? []).compactMap(URL.init(string:))
        return ItchGameDataMetadata(
            id: decoded.id,
            title: decoded.title.map { decodeHTMLEntities($0) },
            price: decoded.price,
            suggestedPrice: decoded.suggested_price,
            coverImageURL: decoded.cover_image.flatMap(URL.init(string:)),
            tags: decoded.tags ?? [],
            authors: authors,
            screenshots: screenshots,
            devlogURL: decoded.links?.devlog.flatMap(URL.init(string:)),
            commentsURL: decoded.links?.comments.flatMap(URL.init(string:))
        )
    }

    public static func parseItchGamePageHTML(_ html: String, fallbackTitle: String) -> ItchGamePageParsed {
        // 1. Formatted description preserving paragraphs
        var description = ""
        if let rawDesc = firstMatch(
            in: html,
            pattern: #"class="formatted_description[^"]*"[^>]*>(.*?)</div>\s*(?:<div class="(?:more_information_toggle|game_info_panel_widget|buy_row|uploads|game_comments_widget|footer)|<h2 id="download")"#,
            options: [.dotMatchesLineSeparators]
        ) ?? firstMatch(
            in: html,
            pattern: #"class="formatted_description[^"]*"[^>]*>(.*?)</div>"#,
            options: [.dotMatchesLineSeparators]
        ) {
            description = htmlToReadableParagraphs(rawDesc)
        }

        // 2. More information table rows
        var statusText: String?
        var ratingSummary: String?
        var genre: String?
        var platforms: [String] = []
        var languages: [String] = []
        var tags: [String] = []
        var authors: [DiscoveredGameAuthor] = []

        if let rowRegex = try? NSRegularExpression(pattern: #"<tr><td>([^<]+)</td><td>(.*?)</td></tr>"#, options: [.dotMatchesLineSeparators, .caseInsensitive]) {
            let matches = rowRegex.matches(in: html, range: NSRange(html.startIndex..., in: html))
            for m in matches {
                guard let keyRange = Range(m.range(at: 1), in: html),
                      let valRange = Range(m.range(at: 2), in: html) else { continue }
                let key = stripHTML(String(html[keyRange])).lowercased()
                let rawVal = String(html[valRange])
                let cleanVal = stripHTML(rawVal)

                switch key {
                case "status":
                    statusText = cleanVal
                case "rating":
                    ratingSummary = cleanVal
                case "genre":
                    genre = cleanVal
                case "platforms":
                    for part in cleanVal.split(separator: ",") {
                        if let norm = normalizePlatformToken(String(part)), !platforms.contains(norm) {
                            platforms.append(norm)
                        }
                    }
                case "languages", "language":
                    for part in cleanVal.split(separator: ",") {
                        let detected = detectLanguages(from: String(part))
                        if detected.isEmpty {
                            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty && !languages.contains(trimmed) {
                                languages.append(trimmed)
                            }
                        } else {
                            for d in detected where !languages.contains(d) {
                                languages.append(d)
                            }
                        }
                    }
                case "tags":
                    for part in cleanVal.split(separator: ",") {
                        let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty && !tags.contains(trimmed) {
                            tags.append(trimmed)
                        }
                    }
                case "author", "authors":
                    if let linkRegex = try? NSRegularExpression(pattern: #"<a[^>]*href="([^"]+)"[^>]*>(.*?)</a>"#, options: [.dotMatchesLineSeparators]) {
                        let aMatches = linkRegex.matches(in: rawVal, range: NSRange(rawVal.startIndex..., in: rawVal))
                        for am in aMatches {
                            if let hr = Range(am.range(at: 1), in: rawVal),
                               let nr = Range(am.range(at: 2), in: rawVal) {
                                let name = stripHTML(String(rawVal[nr]))
                                let url = URL(string: decodeHTMLEntities(String(rawVal[hr])))
                                if !name.isEmpty {
                                    authors.append(DiscoveredGameAuthor(name: name, url: url))
                                }
                            }
                        }
                    }
                    if authors.isEmpty && !cleanVal.isEmpty {
                        authors.append(DiscoveredGameAuthor(name: cleanVal))
                    }
                default:
                    break
                }
            }
        }

        // 3. Upload rows
        var uploads: [DiscoveredGameUploadPreview] = []
        if let uploadRegex = try? NSRegularExpression(pattern: #"<div[^>]*class="upload"[^>]*>(.*?)</div>\s*</div>"#, options: [.dotMatchesLineSeparators]) {
            let matches = uploadRegex.matches(in: html, range: NSRange(html.startIndex..., in: html))
            for (idx, m) in matches.enumerated() {
                guard let blockRange = Range(m.range(at: 1), in: html) else { continue }
                let block = String(html[blockRange])
                let rawName = firstMatch(in: block, pattern: #"class="name"[^>]*title="([^"]+)""#)
                    ?? firstMatch(in: block, pattern: #"<strong[^>]*class="name"[^>]*>(.*?)</strong>"#, options: [.dotMatchesLineSeparators])
                    ?? fallbackTitle
                let name = stripHTML(rawName)
                guard !name.isEmpty else { continue }

                let sizeText = firstMatch(in: block, pattern: #"class="file_size"[^>]*>.*?<span[^>]*>([^<]+)</span>"#, options: [.dotMatchesLineSeparators])
                    .map(stripHTML)
                var uPlats = extractItchPlatforms(from: block)
                if uPlats.isEmpty {
                    uPlats = inferPlatformsFromText(name)
                }
                let detectedLangs = detectLanguages(from: name)
                let uploadID = firstMatch(in: block, pattern: #"data-upload_id="(\d+)""#) ?? "upload-\(idx)-\(name)"

                uploads.append(
                    DiscoveredGameUploadPreview(
                        id: uploadID,
                        name: name,
                        sizeText: sizeText,
                        platforms: uPlats,
                        detectedLanguages: detectedLangs,
                        directDownloadURL: nil
                    )
                )
            }
        }

        let annotated = recommendUploads(uploads, tags: tags, engineHint: genre)
        return ItchGamePageParsed(
            fullDescription: description,
            statusText: statusText,
            ratingSummary: ratingSummary,
            genre: genre,
            platforms: platforms,
            languages: languages,
            tags: tags,
            authors: authors,
            uploads: annotated
        )
    }

    // MARK: - Language Detection & Compatibility Helpers

    public static func detectLanguages(from text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        let patterns: [(code: String, pattern: String)] = [
            ("zh-Hans", #"(简体中文|简体|简中|zh[-_]?cn|zh[-_]?hans|(?<![a-z0-9])(chs|sc)(?![a-z0-9])|(?<=[\[\(\s_-])(cn|zh)(?=[\]\)\s_\.-]|$)|chinese\s*\(simplified\)|simplified\s+chinese)"#),
            ("zh-Hant", #"(繁体中文|繁體中文|繁体|繁體|繁中|zh[-_]?tw|zh[-_]?hk|zh[-_]?hant|(?<![a-z0-9])(cht|tc)(?![a-z0-9])|traditional\s+chinese|chinese\s*\(traditional\))"#),
            ("ja", #"(日本語|日文|日语|(?<![a-z0-9])(japanese|jpn|ja)(?![a-z0-9])|(?<=[\[\(\s_-])jp(?=[\]\)\s_\.-]|$))"#),
            ("en", #"(英文|英语|(?<![a-z0-9])(english|eng)(?![a-z0-9])|(?<=[\[\(\s_-])(en|en[-_]us|en[-_]gb)(?=[\]\)\s_\.-]|$))"#),
            ("ko", #"(한국어|韩文|韩语|韓文|(?<![a-z0-9])(korean|kor|ko)(?![a-z0-9])|(?<=[\[\(\s_-])kr(?=[\]\)\s_\.-]|$))"#),
            ("es", #"(español|spanish|(?<=[\[\(\s_-])es(?=[\]\)\s_\.-]|$))"#),
            ("fr", #"(français|french|(?<=[\[\(\s_-])fr(?=[\]\)\s_\.-]|$))"#),
            ("ru", #"(русский|russian|(?<=[\[\(\s_-])ru(?=[\]\)\s_\.-]|$))"#),
            ("pt", #"(português|portuguese|(?<=[\[\(\s_-])(pt|pt[-_]br)(?=[\]\)\s_\.-]|$))"#),
            ("de", #"(deutsch|german|(?<=[\[\(\s_-])de(?=[\]\)\s_\.-]|$))"#)
        ]

        var found: [String] = []
        let lowered = text.lowercased()
        let nsRange = NSRange(lowered.startIndex..., in: lowered)
        for entry in patterns {
            if let regex = try? NSRegularExpression(pattern: entry.pattern, options: [.caseInsensitive]),
               regex.firstMatch(in: lowered, range: nsRange) != nil {
                if !found.contains(entry.code) {
                    found.append(entry.code)
                }
            }
        }

        // Generic "中文" / "Chinese" fallback when neither Simplified nor Traditional matched
        if !found.contains("zh-Hans") && !found.contains("zh-Hant") {
            if lowered.contains("中文") || lowered.contains("汉化") || lowered.contains("漢化")
                || (try? NSRegularExpression(pattern: #"(?<![a-z0-9])chinese(?![a-z0-9])"#, options: [.caseInsensitive]))?
                    .firstMatch(in: lowered, range: nsRange) != nil {
                found.append("zh-Hans")
            }
        }
        return found
    }

    public static func recommendUploads(
        _ uploads: [DiscoveredGameUploadPreview],
        tags: [String],
        engineHint: String?
    ) -> [DiscoveredGameUploadPreview] {
        guard !uploads.isEmpty else { return [] }
        let tagBlob = (tags.joined(separator: " ") + " " + (engineHint ?? "")).lowercased()
        let isRPGMaker = tagBlob.contains("rpgmaker") || tagBlob.contains("rpg maker")
        let isRenpy = tagBlob.contains("renpy") || tagBlob.contains("ren'py")

        let extraExts: Set<String> = ["txt", "pdf", "md", "mp3", "flac", "wav", "ogg", "m4a", "rtf", "doc", "docx"]
        let extraKeywords = ["hint", "spoiler", "walkthrough", "soundtrack", "ost", "artbook", "sheet music", "guide", "manual", "readme", "strategy"]

        let classified: [(originalIndex: Int, upload: DiscoveredGameUploadPreview, isExtra: Bool, isMobileOnly: Bool, score: Int)] = uploads.enumerated().map { idx, u in
            let lower = u.name.lowercased()
            let ext = URL(fileURLWithPath: lower).pathExtension
            let isExtra = extraExts.contains(ext) || extraKeywords.contains(where: { lower.contains($0) })
            let isMobileOnly = (!u.platforms.contains("windows") && !u.platforms.contains("macos") && !u.platforms.contains("linux") && !u.platforms.contains("web"))
                && (u.platforms.contains("android") || lower.contains("mobile") || lower.contains("android") || ext == "apk")

            var score = 0
            if isExtra {
                score -= 100
            } else if isMobileOnly {
                score -= 40
            }
            if lower.contains("demo") { score -= 2 }
            if isRPGMaker {
                if u.platforms.contains("windows") { score += 10 }
                if u.platforms.contains("macos") && !u.platforms.contains("windows") { score += 2 }
            } else if isRenpy {
                if u.platforms.contains("macos") { score += 10 }
                else if u.platforms.contains("windows") { score += 8 }
            } else {
                if u.platforms.contains("macos") { score += 8 }
                if u.platforms.contains("windows") { score += 7 }
                if u.platforms.contains("web") { score += 5 }
            }
            if u.directDownloadURL != nil { score += 3 }
            return (idx, u, isExtra, isMobileOnly, score)
        }

        let bestPlayable = classified
            .filter { !$0.isExtra && !$0.isMobileOnly }
            .max { lhs, rhs in
                lhs.score == rhs.score ? lhs.originalIndex > rhs.originalIndex : lhs.score < rhs.score
            }
        let bestIndex = (bestPlayable != nil && bestPlayable!.score >= 0) ? bestPlayable!.originalIndex : nil

        let annotated = classified.map { entry -> (orderBucket: Int, score: Int, originalIndex: Int, upload: DiscoveredGameUploadPreview) in
            let u = entry.upload
            let isRec = (entry.originalIndex == bestIndex)
            let bucket: Int
            if isRec { bucket = 0 }
            else if !entry.isExtra && !entry.isMobileOnly { bucket = 1 }
            else if entry.isMobileOnly && !entry.isExtra { bucket = 2 }
            else { bucket = 3 }

            if isRec {
                let noteZh: String
                let noteEn: String
                if isRPGMaker && u.platforms.contains("windows") {
                    noteZh = "RPG Maker 优先推荐 Windows 资源包，可通过原生 WebRuntime 直接运行（比旧版 Mac 壳更稳定）"
                    noteEn = "Recommended for RPG Maker: Windows package runs via native WebRuntime (more reliable than legacy macOS wrappers)"
                } else if isRenpy {
                    noteZh = "优先推荐此版本，可直接由 Ren'Py 运行时启动"
                    noteEn = "Recommended build for the managed Ren'Py runtime"
                } else if u.platforms.contains("macos") {
                    noteZh = "包含原生 macOS 构建"
                    noteEn = "Includes native macOS build"
                } else {
                    noteZh = "最适合 Playfolio 运行的版本"
                    noteEn = "Best match for Playfolio"
                }
                return (
                    bucket, entry.score, entry.originalIndex,
                    DiscoveredGameUploadPreview(
                        id: u.id, name: u.name, sizeText: u.sizeText, sizeBytes: u.sizeBytes,
                        platforms: u.platforms, detectedLanguages: u.detectedLanguages,
                        directDownloadURL: u.directDownloadURL, itchUploadID: u.itchUploadID,
                        isRecommendedForPlayfolio: true, isExtraAsset: false,
                        recommendationNoteZh: noteZh, recommendationNoteEn: noteEn
                    )
                )
            }
            return (
                bucket, entry.score, entry.originalIndex,
                DiscoveredGameUploadPreview(
                    id: u.id, name: u.name, sizeText: u.sizeText, sizeBytes: u.sizeBytes,
                    platforms: u.platforms, detectedLanguages: u.detectedLanguages,
                    directDownloadURL: u.directDownloadURL, itchUploadID: u.itchUploadID,
                    isRecommendedForPlayfolio: false, isExtraAsset: entry.isExtra,
                    recommendationNoteZh: nil, recommendationNoteEn: nil
                )
            )
        }

        return annotated
            .sorted { lhs, rhs in
                if lhs.orderBucket != rhs.orderBucket { return lhs.orderBucket < rhs.orderBucket }
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.originalIndex < rhs.originalIndex
            }
            .map(\.upload)
    }

    public static func inferCompatibilitySummary(
        engineHint: String?,
        tags: [String],
        platforms: [String],
        lang: AppLanguage
    ) -> (backend: RuntimeBackend?, badge: String, detail: String) {
        let blob = (tags.joined(separator: " ") + " " + (engineHint ?? "")).lowercased()
        let hasWeb = platforms.contains("web")
        let hasWin = platforms.contains("windows")

        if blob.contains("rpgmaker") || blob.contains("rpg maker") {
            return (
                .wkWebView,
                L10n.t("预计 WebRuntime 原生直跑（MV/MZ）", "Likely WebRuntime Native (MV/MZ)", lang),
                L10n.t(
                    "如果是 MV/MZ 可直接由内置 WKWebView 零配置运行；若是 VX Ace/XP/2003 则自动匹配 mkxp-z 或 EasyRPG。",
                    "MV/MZ titles run directly inside built-in WKWebView; VX Ace/XP/2003 map to mkxp-z or EasyRPG.",
                    lang
                )
            )
        }
        if blob.contains("renpy") || blob.contains("ren'py") {
            return (
                .renpySDK,
                L10n.t("预计使用 Ren'Py 运行时", "Likely Ren'Py Runtime", lang),
                L10n.t(
                    "导入后将由受管的 Ren'Py SDK 跨架构启动，支持自动倍速与原生翻译。",
                    "Launches through managed Ren'Py SDK across Intel & Apple Silicon.",
                    lang
                )
            )
        }
        if blob.contains("tyrano") || blob.contains("html5") || blob.contains("twine") || (hasWeb && !hasWin) {
            return (
                .wkWebView,
                L10n.t("预计 WebRuntime 网页引擎直跑", "Likely Built-in WebRuntime", lang),
                L10n.t(
                    "轻量 HTML5 / Tyrano 作品可直接使用内置 WKWebView，无需额外安装运行时。",
                    "Lightweight HTML5 / Tyrano games run via built-in WKWebView with zero extra runtime.",
                    lang
                )
            )
        }
        if hasWin && (blob.contains("visual-novel") || blob.contains("visual novel") || blob.contains("kirikiri") || blob.contains("wolf")) {
            return (
                .microWine,
                L10n.t("预计需要 Micro-Wine 兼容层", "May Require Micro-Wine", lang),
                L10n.t(
                    "Windows 原生视觉小说或独立作品将自动隔离至独立容器运行；部分 Tyrano/KiriKiri 亦可走原生路径。",
                    "Windows visual novels run inside isolated Micro-Wine containers when no native engine applies.",
                    lang
                )
            )
        }
        if hasWin {
            return (
                .microWine,
                L10n.t("导入时自动识别引擎", "Auto-Detected on Import", lang),
                L10n.t(
                    "下载并解压后，Playfolio 会自动指纹识别具体引擎并分配最优运行时（WebRuntime / mkxp-z / Micro-Wine）。",
                    "After extraction, Playfolio fingerprints the exact engine and picks the best runtime.",
                    lang
                )
            )
        }
        return (
            nil,
            L10n.t("导入时自动识别引擎", "Auto-Detected on Import", lang),
            L10n.t(
                "仅根据公开标签给出预判，最终运行时以压缩包实际内容为准。",
                "Preview hint from public tags; final runtime is decided from the extracted files.",
                lang
            )
        )
    }

    // MARK: - String & HTML Helpers

    public static func stripHTML(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        let stripped = raw.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        return decodeHTMLEntities(stripped)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func htmlToReadableParagraphs(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        var text = raw
        text = text.replacingOccurrences(of: #"<script[^>]*>.*?</script>"#, with: "", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<style[^>]*>.*?</style>"#, with: "", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"</(p|div|li|h[1-6]|tr)>"#, with: "\n\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<li[^>]*>"#, with: "• ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        text = decodeHTMLEntities(text)
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        var collapsed: [String] = []
        var blankRun = 0
        for line in lines {
            if line.isEmpty {
                blankRun += 1
                if blankRun <= 1 && !collapsed.isEmpty {
                    collapsed.append("")
                }
            } else {
                blankRun = 0
                collapsed.append(line)
            }
        }
        return collapsed.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func decodeHTMLEntities(_ input: String) -> String {
        guard !input.isEmpty else { return "" }
        var text = input
        let namedEntities: [(String, String)] = [
            ("&quot;", "\""),
            ("&apos;", "'"),
            ("&nbsp;", " "),
            ("&mdash;", "—"),
            ("&ndash;", "–"),
            ("&hellip;", "…"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&amp;", "&")
        ]
        for (entity, replacement) in namedEntities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        if let decRegex = try? NSRegularExpression(pattern: #"&#(\d+);"#) {
            let matches = decRegex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            for match in matches.reversed() {
                if let fullRange = Range(match.range, in: text),
                   let codeRange = Range(match.range(at: 1), in: text),
                   let code = UInt32(text[codeRange]),
                   let scalar = UnicodeScalar(code) {
                    text.replaceSubrange(fullRange, with: String(scalar))
                }
            }
        }
        if let hexRegex = try? NSRegularExpression(pattern: #"&#[xX]([0-9a-fA-F]+);"#) {
            let matches = hexRegex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            for match in matches.reversed() {
                if let fullRange = Range(match.range, in: text),
                   let hexRange = Range(match.range(at: 1), in: text),
                   let code = UInt32(text[hexRange], radix: 16),
                   let scalar = UnicodeScalar(code) {
                    text.replaceSubrange(fullRange, with: String(scalar))
                }
            }
        }
        return text
    }

    public static func normalizePlatformToken(_ raw: String) -> String? {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("win") { return "windows" }
        if lower.contains("mac") || lower.contains("osx") || lower.contains("os x") { return "macos" }
        if lower.contains("linux") || lower.contains("tux") { return "linux" }
        if lower.contains("html") || lower.contains("web") || lower.contains("browser") { return "web" }
        if lower.contains("android") { return "android" }
        return nil
    }

    fileprivate static func inferItchAuthor(from url: URL) -> String? {
        guard let host = url.host?.lowercased(), host.hasSuffix(".itch.io") else { return nil }
        let sub = String(host.dropLast(".itch.io".count))
        return sub.isEmpty || sub == "www" ? nil : sub
    }

    fileprivate static func inferPlatformsFromText(_ text: String) -> [String] {
        let lower = text.lowercased()
        var found: [String] = []
        if lower.contains("[windows]") || lower.contains("win64") || lower.contains("win32") { found.append("windows") }
        if lower.contains("[macos]") || lower.contains("[mac]") || lower.contains("osx") { found.append("macos") }
        if lower.contains("[linux]") { found.append("linux") }
        if lower.contains("[web]") || lower.contains("[html5]") || lower.contains("browser") { found.append("web") }
        if lower.contains("[android]") || lower.contains(".apk") { found.append("android") }
        return found
    }

    private static func extractItchPlatforms(from html: String) -> [String] {
        var found: [String] = []
        if html.contains("icon-windows8") || html.contains("Download for Windows") { found.append("windows") }
        if html.contains("icon-apple") || html.contains("Download for macOS") { found.append("macos") }
        if html.contains("icon-tux") || html.contains("Download for Linux") { found.append("linux") }
        if html.contains("web_flag") || html.contains("Play in browser") { found.append("web") }
        if html.contains("icon-android") || html.contains("Download for Android") { found.append("android") }
        return found
    }

    fileprivate static func parseFeedDate(_ raw: String?) -> Date? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: trimmed) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: trimmed) { return d }

        let rfc = DateFormatter()
        rfc.locale = Locale(identifier: "en_US_POSIX")
        for fmt in [
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "dd MMM yyyy HH:mm:ss Z",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd"
        ] {
            rfc.dateFormat = fmt
            if let d = rfc.date(from: trimmed) { return d }
        }
        return nil
    }

    private static func firstMatch(
        in text: String,
        pattern: String,
        options: NSRegularExpression.Options = [.caseInsensitive]
    ) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = regex.firstMatch(in: text, range: range),
              m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text) else {
            return nil
        }
        return String(text[r])
    }

    private static func firstMatches(in text: String, pattern: String) -> (String, String)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = regex.firstMatch(in: text, range: range),
              m.numberOfRanges > 2,
              let r1 = Range(m.range(at: 1), in: text),
              let r2 = Range(m.range(at: 2), in: text) else {
            return nil
        }
        return (String(text[r1]), String(text[r2]))
    }
}

private final class RSSFeedXMLParser: NSObject, XMLParserDelegate {
    let source: GameCatalogSource
    var items: [DiscoveredGameItem] = []

    private var insideItem = false
    private var insidePlatforms = false
    private var currentElement = ""
    private var currentTitle = ""
    private var currentPlainTitle = ""
    private var currentLink = ""
    private var currentDescription = ""
    private var currentPubDate = ""
    private var currentUpdateDate = ""
    private var currentImageURL = ""
    private var currentPrice = ""
    private var currentAuthor = ""
    private var currentEnclosureURL = ""
    private var currentPlatformValues: [String: String] = [:]

    init(source: GameCatalogSource) {
        self.source = source
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lower = elementName.lowercased()
        currentElement = lower
        if lower == "item" || lower == "entry" {
            insideItem = true
            insidePlatforms = false
            currentTitle = ""
            currentPlainTitle = ""
            currentLink = ""
            currentDescription = ""
            currentPubDate = ""
            currentUpdateDate = ""
            currentImageURL = ""
            currentPrice = ""
            currentAuthor = ""
            currentEnclosureURL = ""
            currentPlatformValues = [:]
        } else if insideItem && lower == "platforms" {
            insidePlatforms = true
        } else if insideItem && lower == "enclosure", let url = attributeDict["url"] {
            currentEnclosureURL = url
        } else if insideItem && (lower == "media:thumbnail" || lower == "media:content"),
                  let url = attributeDict["url"], currentImageURL.isEmpty {
            currentImageURL = url
        } else if insideItem && lower == "link", let href = attributeDict["href"], currentLink.isEmpty {
            currentLink = href
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideItem else { return }
        if insidePlatforms {
            if currentElement != "platforms" && !currentElement.isEmpty {
                currentPlatformValues[currentElement, default: ""] += string
            }
            return
        }
        switch currentElement {
        case "title":
            currentTitle += string
        case "plaintitle":
            currentPlainTitle += string
        case "link":
            currentLink += string
        case "description", "summary", "content":
            currentDescription += string
        case "pubdate", "published", "createdate":
            if currentElement == "pubdate" || currentPubDate.isEmpty {
                currentPubDate += string
            }
        case "updatedate", "updated":
            currentUpdateDate += string
        case "imageurl":
            currentImageURL += string
        case "price":
            currentPrice += string
        case "author", "dc:creator":
            currentAuthor += string
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lower = elementName.lowercased()
        if lower == "platforms" {
            insidePlatforms = false
            currentElement = ""
            return
        }
        guard lower == "item" || lower == "entry" else {
            currentElement = ""
            return
        }
        insideItem = false
        let rawTitleClean = GameSourceParser.stripHTML(currentTitle)
        let plainTitleClean = GameSourceParser.stripHTML(currentPlainTitle)
        let resolvedTitle = plainTitleClean.isEmpty ? rawTitleClean : plainTitleClean
        let cleanLink = currentLink.trimmingCharacters(in: .whitespacesAndNewlines)

        if !resolvedTitle.isEmpty, let pageURL = URL(string: cleanLink) {
            let dlURL = currentEnclosureURL.isEmpty ? nil : URL(string: currentEnclosureURL.trimmingCharacters(in: .whitespacesAndNewlines))

            // Cover image URL: prefer <imageurl>, then fallback to <img src="..."> in <description>
            var coverStr = currentImageURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if coverStr.isEmpty,
               let regex = try? NSRegularExpression(pattern: #"<img[^>]+src=["']([^"']+)["']"#, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: currentDescription, range: NSRange(currentDescription.startIndex..., in: currentDescription)),
               let range = Range(match.range(at: 1), in: currentDescription) {
                coverStr = GameSourceParser.decodeHTMLEntities(String(currentDescription[range]))
            }
            let coverURL = coverStr.isEmpty ? nil : URL(string: coverStr)

            // Platforms from <platforms> tags or brackets in raw <title>
            var platforms: [String] = []
            for (tag, val) in currentPlatformValues {
                let v = val.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard v == "yes" || v == "true" || v == "1" else { continue }
                if let token = GameSourceParser.normalizePlatformToken(tag), !platforms.contains(token) {
                    platforms.append(token)
                }
            }
            if platforms.isEmpty {
                platforms = GameSourceParser.inferPlatformsFromText(rawTitleClean)
            }
            let order = ["windows", "macos", "linux", "web", "android"]
            platforms.sort { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }

            let cleanAuthor = GameSourceParser.stripHTML(currentAuthor)
            let resolvedAuthor = cleanAuthor.isEmpty ? GameSourceParser.inferItchAuthor(from: pageURL) : cleanAuthor
            let cleanPrice = GameSourceParser.stripHTML(currentPrice)
            let pubStr = currentPubDate.trimmingCharacters(in: .whitespacesAndNewlines)
            let updStr = currentUpdateDate.trimmingCharacters(in: .whitespacesAndNewlines)

            let item = DiscoveredGameItem(
                id: "\(source.id)-\(items.count)-\(pageURL.absoluteString)",
                sourceID: source.id,
                sourceName: source.name,
                title: resolvedTitle,
                summary: GameSourceParser.stripHTML(currentDescription),
                engineHint: source.tag.isEmpty ? nil : source.tag,
                pageURL: pageURL,
                directDownloadURL: dlURL,
                publishedAt: pubStr.isEmpty ? nil : pubStr,
                coverImageURL: coverURL,
                author: resolvedAuthor,
                platforms: platforms,
                priceText: cleanPrice.isEmpty ? nil : cleanPrice,
                updatedAt: updStr.isEmpty ? nil : updStr,
                publishedAtDate: GameSourceParser.parseFeedDate(pubStr),
                updatedAtDate: GameSourceParser.parseFeedDate(updStr)
            )
            items.append(item)
        }
    }
}

public enum DiscoverLibraryMatcher {
    public static func normalizedURLKey(_ urlString: String) -> String {
        guard var comps = URLComponents(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        comps.query = nil
        comps.fragment = nil
        var path = comps.path.lowercased()
        while path.hasSuffix("/") && path.count > 1 {
            path.removeLast()
        }
        let scheme = (comps.scheme ?? "https").lowercased()
        let host = (comps.host ?? "").lowercased()
        return "\(scheme)://\(host)\(path)"
    }

    public static func matchInstalledGame(for item: DiscoveredGameItem, in games: [GameEntry]) -> GameEntry? {
        let itemURLKey = normalizedURLKey(item.pageURL.absoluteString)
        let itemSourceID = item.canonicalSourceGameID

        if let match = games.first(where: { entry in
            guard let srcURL = entry.sourcePageURL, !srcURL.isEmpty else { return false }
            return normalizedURLKey(srcURL) == itemURLKey
        }) {
            return match
        }

        if let match = games.first(where: { entry in
            guard let sid = entry.sourceGameID, !sid.isEmpty else { return false }
            return sid == itemSourceID
        }) {
            return match
        }

        let cleanTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !cleanTitle.isEmpty {
            return games.first { entry in
                entry.sourcePageURL == nil &&
                entry.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanTitle
            }
        }
        return nil
    }

    public static func hasAvailableUpdate(item: DiscoveredGameItem, installed: GameEntry) -> Bool {
        if let remoteVer = item.versionTag?.trimmingCharacters(in: .whitespacesAndNewlines), !remoteVer.isEmpty,
           let localVer = installed.sourceVersionTag?.trimmingCharacters(in: .whitespacesAndNewlines), !localVer.isEmpty {
            return remoteVer.caseInsensitiveCompare(localVer) != .orderedSame
        }
        if let remoteDate = item.updatedAtDate ?? item.publishedAtDate,
           let localDate = installed.sourceUpdatedAt {
            return remoteDate.timeIntervalSince(localDate) > 60
        }
        return false
    }
}

public enum GameDirectDownloader {
    public static func download(
        from url: URL,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> URL {
        let candidateName = sanitizedFileName(from: url)
        let downloader = FastFileDownloader()
        let tempFile = try await downloader.download(from: url, fileName: candidateName, onProgress: onProgress)
        let knownExts = ["zip", "7z", "rar", "swf", "exe"]
        if !knownExts.contains(tempFile.pathExtension.lowercased()) {
            let zipFallback = tempFile.appendingPathExtension("zip")
            try? FileManager.default.moveItem(at: tempFile, to: zipFallback)
            return zipFallback
        }
        return tempFile
    }

    public static func sanitizedFileName(from url: URL) -> String {
        let last = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        if last.isEmpty || last == "/" {
            return "haku-download-\(UUID().uuidString.prefix(6)).zip"
        }
        return last.replacingOccurrences(of: "/", with: "_")
    }
}
