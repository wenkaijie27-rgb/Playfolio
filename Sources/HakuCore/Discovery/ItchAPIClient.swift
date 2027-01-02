import Foundation
import Security

// MARK: - Keychain Storage Protocol (Strictly Outside UserDefaults / Backups)

public protocol ItchAPIKeyStoring: Sendable {
    func loadAPIKey() -> String?
    func saveAPIKey(_ key: String) throws
    func deleteAPIKey() throws
}

public final class ItchKeychainStore: ItchAPIKeyStoring, @unchecked Sendable {
    public static let shared = ItchKeychainStore()

    private let service: String
    private let account: String

    public init(
        service: String = "io.github.hakuplay.itch.apiKey",
        account: String = "personal-api-key"
    ) {
        self.service = service
        self.account = account
    }

    public func loadAPIKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        let key = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }

    public func saveAPIKey(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            try deleteAPIKey()
            return
        }
        let data = Data(trimmed.utf8)
        let matchQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let existingStatus = SecItemCopyMatching(matchQuery as CFDictionary, nil)
        if existingStatus == errSecSuccess {
            let updateAttrs: [String: Any] = [
                kSecValueData as String: data
            ]
            let status = SecItemUpdate(matchQuery as CFDictionary, updateAttrs as CFDictionary)
            guard status == errSecSuccess else {
                throw ItchAPIError.keychainError(status)
            }
        } else {
            var addQuery = matchQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let status = SecItemAdd(addQuery as CFDictionary, nil)
            guard status == errSecSuccess else {
                throw ItchAPIError.keychainError(status)
            }
        }
    }

    public func deleteAPIKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ItchAPIError.keychainError(status)
        }
    }
}

// MARK: - Official API Models

public struct ItchUserProfile: Codable, Sendable, Hashable {
    public let id: Int
    public let username: String
    public let displayName: String?
    public let url: URL?

    public init(id: Int, username: String, displayName: String? = nil, url: URL? = nil) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.url = url
    }

    public var label: String {
        if let displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return displayName
        }
        return "@\(username)"
    }
}

public struct ItchUploadRecord: Codable, Sendable, Hashable, Identifiable {
    public let id: Int
    public let gameID: Int
    public let filename: String
    public let displayName: String?
    public let sizeBytes: Int64?
    public let pWindows: Bool
    public let pOSX: Bool
    public let pLinux: Bool
    public let pAndroid: Bool
    public let type: String?
    public let channelName: String?
    public let updatedAt: String?

    public init(
        id: Int,
        gameID: Int,
        filename: String,
        displayName: String? = nil,
        sizeBytes: Int64? = nil,
        pWindows: Bool = false,
        pOSX: Bool = false,
        pLinux: Bool = false,
        pAndroid: Bool = false,
        type: String? = nil,
        channelName: String? = nil,
        updatedAt: String? = nil
    ) {
        self.id = id
        self.gameID = gameID
        self.filename = filename
        self.displayName = displayName
        self.sizeBytes = sizeBytes
        self.pWindows = pWindows
        self.pOSX = pOSX
        self.pLinux = pLinux
        self.pAndroid = pAndroid
        self.type = type
        self.channelName = channelName
        self.updatedAt = updatedAt
    }

    public var effectiveTitle: String {
        if let displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return displayName
        }
        return filename
    }
}

public enum ItchAPIError: LocalizedError, Sendable {
    case missingAPIKey
    case unauthorized
    case forbiddenNotOwned
    case rateLimited
    case httpError(Int)
    case invalidResponse
    case missingDownloadURL
    case keychainError(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "No itch.io API key configured."
        case .unauthorized:
            return "Invalid or expired itch.io API key (HTTP 401)."
        case .forbiddenNotOwned:
            return "itch.io denied access to this game or upload (HTTP 403). Make sure the game is free or owned by your account."
        case .rateLimited:
            return "itch.io API rate limited (HTTP 429). Please retry later."
        case .httpError(let code):
            return "itch.io API returned HTTP \(code)."
        case .invalidResponse:
            return "Unexpected response from itch.io API."
        case .missingDownloadURL:
            return "itch.io did not return a downloadable CDN URL for this upload."
        case .keychainError(let status):
            return "macOS Keychain error (\(status))."
        }
    }

    public func localizedDescription(_ lang: AppLanguage) -> String {
        switch self {
        case .missingAPIKey:
            return L10n.t("尚未配置 itch.io API Key。", "No itch.io API key configured.", lang)
        case .unauthorized:
            return L10n.t("itch.io API Key 无效或已过期 (HTTP 401)。", "Invalid or expired itch.io API key (HTTP 401).", lang)
        case .forbiddenNotOwned:
            return L10n.t("itch.io 拒绝访问该文件 (HTTP 403)：请确认作品免费或已在账号中拥有。", "itch.io denied access (HTTP 403). Confirm the game is free or owned by your account.", lang)
        case .rateLimited:
            return L10n.t("itch.io API 请求受限 (HTTP 429)，请稍后再试。", "itch.io API rate limited (HTTP 429). Please retry later.", lang)
        case .httpError(let code):
            return L10n.t("itch.io API 返回异常 (HTTP \(code))。", "itch.io API returned HTTP \(code).", lang)
        case .invalidResponse:
            return L10n.t("itch.io API 返回的数据格式无法识别。", "Unexpected response format from itch.io API.", lang)
        case .missingDownloadURL:
            return L10n.t("未能从 itch.io 获取该版本的直链地址。", "itch.io did not return a download URL for this build.", lang)
        case .keychainError(let status):
            return L10n.t("访问 macOS 钥匙串失败（状态码 \(status)）。", "macOS Keychain error (\(status)).", lang)
        }
    }
}

// MARK: - Official API Client

public enum ItchAPIClient {
    private static let baseURL = "https://api.itch.io"
    private static let userAgent = "Mozilla/5.0 Playfolio/0.9"

    // MARK: Pure Decoders & Converters

    public static func parseProfileJSON(_ data: Data) throws -> ItchUserProfile {
        struct RawUser: Decodable {
            let id: Int
            let username: String
            let display_name: String?
            let url: String?
        }
        struct Wrapper: Decodable {
            let user: RawUser
        }
        guard let decoded = try? JSONDecoder().decode(Wrapper.self, from: data) else {
            throw ItchAPIError.invalidResponse
        }
        return ItchUserProfile(
            id: decoded.user.id,
            username: decoded.user.username,
            displayName: decoded.user.display_name,
            url: decoded.user.url.flatMap(URL.init(string:))
        )
    }

    public static func parseUploadsJSON(_ data: Data, gameID: Int) throws -> [ItchUploadRecord] {
        struct RawUpload: Decodable {
            let id: Int
            let game_id: Int?
            let filename: String
            let display_name: String?
            let size: Int64?
            let p_windows: Bool?
            let p_osx: Bool?
            let p_linux: Bool?
            let p_android: Bool?
            let type: String?
            let channel_name: String?
            let updated_at: String?
        }
        struct Wrapper: Decodable {
            let uploads: [RawUpload]
        }
        guard let decoded = try? JSONDecoder().decode(Wrapper.self, from: data) else {
            throw ItchAPIError.invalidResponse
        }
        return decoded.uploads.map { raw in
            ItchUploadRecord(
                id: raw.id,
                gameID: raw.game_id ?? gameID,
                filename: raw.filename,
                displayName: raw.display_name,
                sizeBytes: raw.size,
                pWindows: raw.p_windows ?? false,
                pOSX: raw.p_osx ?? false,
                pLinux: raw.p_linux ?? false,
                pAndroid: raw.p_android ?? false,
                type: raw.type,
                channelName: raw.channel_name,
                updatedAt: raw.updated_at
            )
        }
    }

    public static func convertToUploadPreviews(
        _ records: [ItchUploadRecord],
        tags: [String],
        engineHint: String?
    ) -> [DiscoveredGameUploadPreview] {
        let previews = records.map { rec -> DiscoveredGameUploadPreview in
            var platforms: [String] = []
            if rec.pWindows { platforms.append("windows") }
            if rec.pOSX { platforms.append("macos") }
            if rec.pLinux { platforms.append("linux") }
            if rec.type?.lowercased() == "html" { platforms.append("web") }
            if rec.pAndroid { platforms.append("android") }

            let sizeLabel = rec.sizeBytes.flatMap { bytes -> String? in
                guard bytes > 0 else { return nil }
                return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            }
            let langProbe = [rec.displayName, rec.filename, rec.channelName]
                .compactMap { $0 }
                .joined(separator: " ")
            let langs = GameSourceParser.detectLanguages(from: langProbe)

            return DiscoveredGameUploadPreview(
                id: "itch-upload-\(rec.id)",
                name: rec.effectiveTitle,
                sizeText: sizeLabel,
                sizeBytes: rec.sizeBytes,
                platforms: platforms,
                detectedLanguages: langs,
                directDownloadURL: nil,
                itchUploadID: rec.id
            )
        }
        return GameSourceParser.recommendUploads(previews, tags: tags, engineHint: engineHint)
    }

    // MARK: Live Network Calls

    public static func verifyAPIKey(_ apiKey: String) async throws -> ItchUserProfile {
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else { throw ItchAPIError.missingAPIKey }
        guard let url = URL(string: "\(baseURL)/profile") else { throw ItchAPIError.invalidResponse }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: req)
        try validateHTTPResponse(response)
        return try parseProfileJSON(data)
    }

    public static func fetchGameUploads(gameID: Int, apiKey: String) async throws -> [ItchUploadRecord] {
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else { throw ItchAPIError.missingAPIKey }
        guard let url = URL(string: "\(baseURL)/games/\(gameID)/uploads") else { throw ItchAPIError.invalidResponse }
        var req = URLRequest(url: url)
        req.timeoutInterval = 18
        req.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: req)
        try validateHTTPResponse(response)
        return try parseUploadsJSON(data, gameID: gameID)
    }

    /// Creates a download session and resolves the temporary signed CDN URL without forwarding Bearer tokens to the CDN.
    public static func resolveDownloadURL(gameID: Int, uploadID: Int, apiKey: String) async throws -> (url: URL, authHeader: String?) {
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else { throw ItchAPIError.missingAPIKey }
        guard let sessionURL = URL(string: "\(baseURL)/games/\(gameID)/download-sessions") else {
            throw ItchAPIError.invalidResponse
        }

        var sessionReq = URLRequest(url: sessionURL)
        sessionReq.httpMethod = "POST"
        sessionReq.timeoutInterval = 18
        sessionReq.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        sessionReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (sessionData, sessionResponse) = try await URLSession.shared.data(for: sessionReq)
        try validateHTTPResponse(sessionResponse)

        struct SessionReply: Decodable { let uuid: String }
        guard let session = try? JSONDecoder().decode(SessionReply.self, from: sessionData),
              !session.uuid.isEmpty else {
            throw ItchAPIError.invalidResponse
        }

        var comps = URLComponents(string: "\(baseURL)/uploads/\(uploadID)/download")!
        comps.queryItems = [URLQueryItem(name: "download_session_id", value: session.uuid)]
        guard let dlEndpoint = comps.url else { throw ItchAPIError.invalidResponse }

        var dlReq = URLRequest(url: dlEndpoint)
        dlReq.timeoutInterval = 18
        dlReq.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        dlReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let delegate = NoRedirectSessionDelegate()
        let ephemeral = URLSessionConfiguration.ephemeral
        ephemeral.timeoutIntervalForRequest = 18
        let noRedirectSession = URLSession(configuration: ephemeral, delegate: delegate, delegateQueue: nil)
        defer { noRedirectSession.invalidateAndCancel() }

        let (dlData, dlResp) = try await noRedirectSession.data(for: dlReq)
        if let http = dlResp as? HTTPURLResponse {
            if [301, 302, 303, 307, 308].contains(http.statusCode),
               let location = http.value(forHTTPHeaderField: "Location"),
               let cdnURL = URL(string: location) {
                return (cdnURL, nil)
            }
            try validateHTTPResponse(dlResp)
            struct URLReply: Decodable { let url: String }
            if let decoded = try? JSONDecoder().decode(URLReply.self, from: dlData),
               let cdnURL = URL(string: decoded.url) {
                return (cdnURL, nil)
            }
        }
        throw ItchAPIError.missingDownloadURL
    }

    private static func validateHTTPResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        switch http.statusCode {
        case 200..<300:
            return
        case 401:
            throw ItchAPIError.unauthorized
        case 403:
            throw ItchAPIError.forbiddenNotOwned
        case 429:
            throw ItchAPIError.rateLimited
        default:
            throw ItchAPIError.httpError(http.statusCode)
        }
    }
}

private final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
