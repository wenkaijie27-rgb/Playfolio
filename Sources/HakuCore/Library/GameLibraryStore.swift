import Foundation

public struct LibraryState: Codable, Sendable, Hashable {
    public var games: [GameEntry]
    public var customRuntimePaths: [String: String]

    public init(games: [GameEntry] = [], customRuntimePaths: [String: String] = [:]) {
        self.games = games
        self.customRuntimePaths = customRuntimePaths
    }
}

public enum GameLibraryStoreError: LocalizedError, Sendable {
    case gameNotFound(UUID)
    case corruptedLibraryBackedUp(String)

    public var errorDescription: String? {
        switch self {
        case .gameNotFound(let id):
            return "Game entry not found: \(id.uuidString)"
        case .corruptedLibraryBackedUp(let backupPath):
            return "library.json could not be parsed and was backed up to \(backupPath). Refusing to overwrite existing library data."
        }
    }
}

public actor GameLibraryStore {
    public let baseDirectoryURL: URL
    private let libraryFileURL: URL
    private var state: LibraryState
    public private(set) var loadErrorMessage: String?

    public init(baseDirectoryURL: URL? = nil) {
        let root: URL
        if let baseDirectoryURL {
            root = baseDirectoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            root = appSupport.appendingPathComponent("HakuPlay", isDirectory: true)
        }
        self.baseDirectoryURL = root
        self.libraryFileURL = root.appendingPathComponent("library.json")
        let loaded = Self.loadState(from: libraryFileURL)
        self.state = loaded.state
        self.loadErrorMessage = loaded.errorMessage
    }

    public func currentLoadError() -> String? {
        loadErrorMessage
    }

    public func acknowledgeCorruptedLoadAndStartFresh() {
        loadErrorMessage = nil
    }

    public func games() -> [GameEntry] {
        state.games.sorted { lhs, rhs in
            if lhs.isFavorite != rhs.isFavorite {
                return lhs.isFavorite && !rhs.isFavorite
            }
            let lDate = lhs.lastPlayedAt ?? lhs.addedAt
            let rDate = rhs.lastPlayedAt ?? rhs.addedAt
            return lDate > rDate
        }
    }

    public func addOrUpdate(_ entry: GameEntry) throws {
        var mutable = entry
        if mutable.rootBookmarkData == nil {
            mutable.rootBookmarkData = GameEntry.createBookmarkData(for: mutable.rootURL)
        }
        if let index = state.games.firstIndex(where: { $0.id == mutable.id || $0.rootPath == mutable.rootPath }) {
            state.games[index] = mutable
        } else {
            state.games.append(mutable)
        }
        try persist()
    }

    /// Relocates an existing game entry in place, preserving its UUID, saves, configs, Wine prefix, overrides & playtime.
    @discardableResult
    public func relocateGame(
        id: UUID,
        newRootPath: String,
        updatedEntryRelativePath: String? = nil,
        updatedIconRelativePath: String? = nil,
        preserveExistingEntryIfMissing: Bool = false
    ) throws -> GameEntry {
        guard let index = state.games.firstIndex(where: { $0.id == id }) else {
            throw GameLibraryStoreError.gameNotFound(id)
        }
        var entry = state.games[index]
        let oldRoot = URL(fileURLWithPath: entry.rootPath).standardizedFileURL.path
        let newRoot = URL(fileURLWithPath: newRootPath).standardizedFileURL.path

        if let mtool = entry.mtoolDictionaryPath, !mtool.isEmpty {
            let stdMTool = URL(fileURLWithPath: mtool).standardizedFileURL.path
            if stdMTool == oldRoot {
                entry.mtoolDictionaryPath = newRoot
            } else if stdMTool.hasPrefix(oldRoot + "/") {
                let rel = String(stdMTool.dropFirst(oldRoot.count + 1))
                entry.mtoolDictionaryPath = URL(fileURLWithPath: newRoot).appendingPathComponent(rel).path
            }
        }

        entry.rootPath = newRoot
        if let updatedEntryRelativePath {
            entry.entryRelativePath = updatedEntryRelativePath
        } else if !preserveExistingEntryIfMissing {
            if let existingEntry = entry.entryRelativePath,
               !FileManager.default.fileExists(atPath: URL(fileURLWithPath: newRoot).appendingPathComponent(existingEntry).path) {
                entry.entryRelativePath = nil
            }
        }
        if let updatedIconRelativePath {
            entry.iconRelativePath = updatedIconRelativePath
        }
        if let bookmark = GameEntry.createBookmarkData(for: URL(fileURLWithPath: newRoot)) {
            entry.rootBookmarkData = bookmark
        }
        state.games[index] = entry
        try persist()
        return entry
    }

    /// Re-points an existing game entry to a freshly extracted update directory while preserving
    /// its UUID, isolated saves, snapshots, Wine prefix, playtime, favorites, and compatibility overrides.
    @discardableResult
    public func applyInPlaceUpdate(
        id: UUID,
        newRootPath: String,
        updatedEngine: GameEngine,
        updatedSubEngineDetail: String?,
        updatedEntryRelativePath: String?,
        updatedIconRelativePath: String?,
        sourcePageURL: String? = nil,
        sourceGameID: String? = nil,
        sourceVersionTag: String? = nil,
        sourceUpdatedAt: Date? = nil,
        coverImagePath: String? = nil
    ) throws -> GameEntry {
        guard let index = state.games.firstIndex(where: { $0.id == id }) else {
            throw GameLibraryStoreError.gameNotFound(id)
        }
        var entry = state.games[index]
        let oldRoot = URL(fileURLWithPath: entry.rootPath).standardizedFileURL.path
        let newRoot = URL(fileURLWithPath: newRootPath).standardizedFileURL.path

        if let mtool = entry.mtoolDictionaryPath, !mtool.isEmpty {
            let stdMTool = URL(fileURLWithPath: mtool).standardizedFileURL.path
            if stdMTool == oldRoot {
                entry.mtoolDictionaryPath = newRoot
            } else if stdMTool.hasPrefix(oldRoot + "/") {
                let rel = String(stdMTool.dropFirst(oldRoot.count + 1))
                entry.mtoolDictionaryPath = URL(fileURLWithPath: newRoot).appendingPathComponent(rel).path
            }
        }

        entry.rootPath = newRoot
        entry.engine = updatedEngine
        if !updatedEngine.supportedBackends.contains(entry.preferredBackend) {
            entry.preferredBackend = updatedEngine.defaultBackend
        }
        entry.subEngineDetail = updatedSubEngineDetail
        entry.entryRelativePath = updatedEntryRelativePath
        if let updatedIconRelativePath {
            entry.iconRelativePath = updatedIconRelativePath
        }
        if let sourcePageURL, !sourcePageURL.isEmpty {
            entry.sourcePageURL = sourcePageURL
        }
        if let sourceGameID, !sourceGameID.isEmpty {
            entry.sourceGameID = sourceGameID
        }
        if let sourceVersionTag, !sourceVersionTag.isEmpty {
            entry.sourceVersionTag = sourceVersionTag
        }
        if let sourceUpdatedAt {
            entry.sourceUpdatedAt = sourceUpdatedAt
        }
        if let coverImagePath, !coverImagePath.isEmpty {
            entry.coverImagePath = coverImagePath
        }
        if let bookmark = GameEntry.createBookmarkData(for: URL(fileURLWithPath: newRoot)) {
            entry.rootBookmarkData = bookmark
        }
        state.games[index] = entry
        try persist()
        return entry
    }

    /// Two-tier automatic path recovery for games moved or renamed outside Playfolio:
    /// 1) Same-volume macOS file-ID Bookmark resolution (zero-scan, works across renames & nested moves)
    /// 2) Cross-volume unambiguous folder name + entry-file match inside known storage roots
    @discardableResult
    public func autoHealMissingPaths(searchRoots: [URL], fm: FileManager = .default) throws -> [GameEntry] {
        var healed: [GameEntry] = []

        for idx in state.games.indices {
            var entry = state.games[idx]
            let currentStdPath = URL(fileURLWithPath: entry.rootPath).standardizedFileURL.path
            if fm.fileExists(atPath: currentStdPath) {
                if entry.rootBookmarkData == nil,
                   let freshBookmark = GameEntry.createBookmarkData(for: URL(fileURLWithPath: currentStdPath)) {
                    entry.rootBookmarkData = freshBookmark
                    state.games[idx] = entry
                }
                continue
            }

            // Tier 1: File-ID Bookmark resolution
            if let bookmarkData = entry.rootBookmarkData {
                var isStale = false
                if let resolved = try? URL(
                    resolvingBookmarkData: bookmarkData,
                    options: [.withoutUI, .withoutMounting],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                ) {
                    let resolvedPath = resolved.standardizedFileURL.path
                    var isDir: ObjCBool = false
                    if resolvedPath != currentStdPath,
                       fm.fileExists(atPath: resolvedPath, isDirectory: &isDir),
                       isDir.boolValue {
                        remapInnerMToolPath(&entry, from: currentStdPath, to: resolvedPath)
                        entry.rootPath = resolvedPath
                        if isStale, let fresh = GameEntry.createBookmarkData(for: resolved) {
                            entry.rootBookmarkData = fresh
                        }
                        state.games[idx] = entry
                        healed.append(entry)
                        continue
                    }
                }
            }

            // Tier 2: Cross-volume unambiguous folder match inside searchRoots (depth 0 & depth 1)
            let folderName = URL(fileURLWithPath: currentStdPath).lastPathComponent
            guard !folderName.isEmpty && folderName != "/" else { continue }
            var candidates: Set<String> = []
            for root in searchRoots {
                let rootStd = root.standardizedFileURL
                guard fm.fileExists(atPath: rootStd.path) else { continue }
                let direct = rootStd.appendingPathComponent(folderName, isDirectory: true).standardizedFileURL
                if isValidCandidate(direct, entryRelativePath: entry.entryRelativePath, fm: fm) {
                    candidates.insert(direct.path)
                }
                if let children = try? fm.contentsOfDirectory(
                    at: rootStd,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for child in children {
                        let isDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                        guard isDir else { continue }
                        let nested = child.appendingPathComponent(folderName, isDirectory: true).standardizedFileURL
                        if isValidCandidate(nested, entryRelativePath: entry.entryRelativePath, fm: fm) {
                            candidates.insert(nested.path)
                        }
                    }
                }
            }

            if candidates.count == 1, let healedPath = candidates.first {
                remapInnerMToolPath(&entry, from: currentStdPath, to: healedPath)
                entry.rootPath = healedPath
                entry.rootBookmarkData = GameEntry.createBookmarkData(for: URL(fileURLWithPath: healedPath))
                state.games[idx] = entry
                healed.append(entry)
            }
        }

        if !healed.isEmpty {
            try persist()
        }
        return healed
    }

    private func remapInnerMToolPath(_ entry: inout GameEntry, from oldRoot: String, to newRoot: String) {
        guard let mtool = entry.mtoolDictionaryPath, !mtool.isEmpty else { return }
        let stdMTool = URL(fileURLWithPath: mtool).standardizedFileURL.path
        if stdMTool == oldRoot {
            entry.mtoolDictionaryPath = newRoot
        } else if stdMTool.hasPrefix(oldRoot + "/") {
            let rel = String(stdMTool.dropFirst(oldRoot.count + 1))
            entry.mtoolDictionaryPath = URL(fileURLWithPath: newRoot).appendingPathComponent(rel).path
        }
    }

    private func isValidCandidate(_ candidate: URL, entryRelativePath: String?, fm: FileManager) -> Bool {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        if let rel = entryRelativePath, !rel.isEmpty {
            let entryFile = candidate.appendingPathComponent(rel).path
            return fm.fileExists(atPath: entryFile)
        }
        return true
    }

    /// Batch-relocates every game whose `rootPath` starts with `oldPrefix` and whose mapped folder exists under `newPrefix`.
    @discardableResult
    public func batchRelocatePrefix(oldPrefix: String, newPrefix: String, fm: FileManager = .default) throws -> Int {
        let stdOld = URL(fileURLWithPath: oldPrefix).standardizedFileURL.path
        let stdNew = URL(fileURLWithPath: newPrefix).standardizedFileURL.path
        guard !stdOld.isEmpty, !stdNew.isEmpty, stdOld != stdNew else { return 0 }

        var relocatedCount = 0
        for idx in state.games.indices {
            let currentRoot = URL(fileURLWithPath: state.games[idx].rootPath).standardizedFileURL.path
            guard currentRoot.hasPrefix(stdOld + "/") else { continue }
            let suffix = String(currentRoot.dropFirst(stdOld.count + 1))
            let candidate = URL(fileURLWithPath: stdNew).appendingPathComponent(suffix).standardizedFileURL.path
            guard fm.fileExists(atPath: candidate) else { continue }

            if let mtool = state.games[idx].mtoolDictionaryPath, !mtool.isEmpty {
                let stdMTool = URL(fileURLWithPath: mtool).standardizedFileURL.path
                if stdMTool.hasPrefix(currentRoot + "/") {
                    let rel = String(stdMTool.dropFirst(currentRoot.count + 1))
                    state.games[idx].mtoolDictionaryPath = URL(fileURLWithPath: candidate).appendingPathComponent(rel).path
                }
            }
            state.games[idx].rootPath = candidate
            relocatedCount += 1
        }
        if relocatedCount > 0 {
            try persist()
        }
        return relocatedCount
    }

    public func remove(id: UUID) throws {
        state.games.removeAll { $0.id == id }
        try persist()
    }

    public func recordSessionPlayTime(id: UUID, elapsed: TimeInterval) throws {
        guard let index = state.games.firstIndex(where: { $0.id == id }) else { return }
        state.games[index].playTimeSeconds += max(0, elapsed)
        state.games[index].lastPlayedAt = Date()
        try persist()
    }

    public func customRuntimePaths() -> [RuntimeBackend: String] {
        var result: [RuntimeBackend: String] = [:]
        for (key, value) in state.customRuntimePaths {
            if let backend = RuntimeBackend(rawValue: key) {
                result[backend] = value
            }
        }
        return result
    }

    public func setCustomRuntimePath(_ path: String?, for backend: RuntimeBackend) throws {
        if let path, !path.isEmpty {
            state.customRuntimePaths[backend.rawValue] = path
        } else {
            state.customRuntimePaths.removeValue(forKey: backend.rawValue)
        }
        try persist()
    }

    private func persist() throws {
        if let loadErrorMessage {
            throw GameLibraryStoreError.corruptedLibraryBackedUp(loadErrorMessage)
        }
        try FileManager.default.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(state)
        try data.write(to: libraryFileURL, options: .atomic)
    }

    private static func loadState(from url: URL) -> (state: LibraryState, errorMessage: String?) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            return (LibraryState(), nil)
        }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode(LibraryState.self, from: data)
            return (decoded, nil)
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let backupURL = url.deletingLastPathComponent().appendingPathComponent("library.json.corrupt-\(stamp)")
            try? fm.copyItem(at: url, to: backupURL)
            return (LibraryState(), backupURL.path)
        }
    }
}
