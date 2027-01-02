import Foundation
import Observation

// MARK: - Multi-Volume Storage Inspection

public struct StorageVolumeStatus: Identifiable, Sendable, Hashable {
    public let id: String
    public let path: String
    public let displayName: String
    public let isBuiltInDefault: Bool
    public let isExternal: Bool
    public let isMounted: Bool
    public let availableBytes: Int64?
    public let isAutoDiscovered: Bool

    public init(
        path: String,
        displayName: String,
        isBuiltInDefault: Bool,
        isExternal: Bool,
        isMounted: Bool,
        availableBytes: Int64?,
        isAutoDiscovered: Bool = false
    ) {
        self.id = path
        self.path = path
        self.displayName = displayName
        self.isBuiltInDefault = isBuiltInDefault
        self.isExternal = isExternal
        self.isMounted = isMounted
        self.availableBytes = availableBytes
        self.isAutoDiscovered = isAutoDiscovered
    }

    public var url: URL {
        URL(fileURLWithPath: path, isDirectory: true)
    }

    public var formattedFreeSpace: String? {
        guard let availableBytes, availableBytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: availableBytes, countStyle: .file)
    }
}

public enum StorageSpaceCheckResult: Sendable, Hashable {
    case ok(availableBytes: Int64?)
    case unmounted(path: String)
    case insufficientSpace(availableBytes: Int64, requiredBytes: Int64)
}

public enum StorageVolumeInspector {
    public static func inspectLocations(
        defaultPath: String,
        savedPaths: [String],
        builtInDefaultURL: URL,
        fm: FileManager = .default
    ) -> [StorageVolumeStatus] {
        var orderedPaths: [(path: String, isBuiltIn: Bool)] = [
            (builtInDefaultURL.standardizedFileURL.path, true)
        ]
        var seen: Set<String> = [builtInDefaultURL.standardizedFileURL.path]

        let trimmedDefault = defaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDefault.isEmpty {
            let std = URL(fileURLWithPath: trimmedDefault).standardizedFileURL.path
            if seen.insert(std).inserted {
                orderedPaths.append((std, false))
            }
        }
        for raw in savedPaths {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let std = URL(fileURLWithPath: trimmed).standardizedFileURL.path
            if seen.insert(std).inserted {
                orderedPaths.append((std, false))
            }
        }

        var statuses = orderedPaths.map { entry in
            inspectSingle(path: entry.path, isBuiltInDefault: entry.isBuiltIn, fm: fm)
        }

        // Auto-discover mounted writable external volumes not already represented by a saved path
        let existingMountRoots = Set(statuses.compactMap { mountRoot(for: $0.path) })
        for ext in discoverMountedExternalVolumes(fm: fm) {
            if let root = mountRoot(for: ext.path), !existingMountRoots.contains(root) {
                statuses.append(ext)
            }
        }
        return statuses
    }

    public static func discoverMountedExternalVolumes(fm: FileManager = .default) -> [StorageVolumeStatus] {
        guard let urls = fm.mountedVolumeURLs(
            includingResourceValuesForKeys: [
                .volumeIsInternalKey,
                .volumeIsReadOnlyKey,
                .volumeIsBrowsableKey,
                .volumeNameKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey
            ],
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        var results: [StorageVolumeStatus] = []
        for volURL in urls {
            let values = try? volURL.resourceValues(forKeys: [
                .volumeIsInternalKey,
                .volumeIsReadOnlyKey,
                .volumeIsBrowsableKey,
                .volumeNameKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey
            ])
            guard values?.volumeIsInternal == false,
                  values?.volumeIsReadOnly != true,
                  values?.volumeIsBrowsable != false else {
                continue
            }
            let volPath = volURL.standardizedFileURL.path
            guard volPath.hasPrefix("/Volumes/") else { continue }
            let name = values?.volumeName ?? volURL.lastPathComponent
            let suggested = volURL.appendingPathComponent("PlayfolioGames", isDirectory: true).standardizedFileURL.path
            let freeBytes: Int64? = {
                if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
                    return important
                }
                if let basic = values?.volumeAvailableCapacity, basic > 0 {
                    return Int64(basic)
                }
                return nil
            }()
            results.append(
                StorageVolumeStatus(
                    path: suggested,
                    displayName: "\(name) / PlayfolioGames",
                    isBuiltInDefault: false,
                    isExternal: true,
                    isMounted: true,
                    availableBytes: freeBytes,
                    isAutoDiscovered: true
                )
            )
        }
        return results
    }

    private static func mountRoot(for path: String) -> String? {
        if path.hasPrefix("/Volumes/") {
            let parts = path.split(separator: "/", omittingEmptySubsequences: true)
            guard parts.count >= 2 else { return nil }
            return "/Volumes/\(parts[1])"
        }
        return "/"
    }

    public static func inspectSingle(path: String, isBuiltInDefault: Bool, fm: FileManager = .default) -> StorageVolumeStatus {
        let stdURL = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        let stdPath = stdURL.path
        let mounted = isPathVolumeMounted(stdPath, fm: fm)

        let displayName: String
        if isBuiltInDefault {
            displayName = "Built-in"
        } else if stdPath.hasPrefix("/Volumes/") {
            let parts = stdPath.split(separator: "/", omittingEmptySubsequences: true)
            let volName = parts.count >= 2 ? String(parts[1]) : stdURL.lastPathComponent
            let tail = stdURL.lastPathComponent
            displayName = tail == volName ? volName : "\(volName) / \(tail)"
        } else {
            displayName = stdURL.lastPathComponent.isEmpty ? stdPath : stdURL.lastPathComponent
        }

        guard mounted else {
            return StorageVolumeStatus(
                path: stdPath,
                displayName: displayName,
                isBuiltInDefault: isBuiltInDefault,
                isExternal: true,
                isMounted: false,
                availableBytes: nil
            )
        }

        let probeURL = existingAncestorURL(for: stdURL, fm: fm)
        let values = try? probeURL.resourceValues(forKeys: [.volumeIsInternalKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let isExternal = stdPath.hasPrefix("/Volumes/") || (values?.volumeIsInternal == false)
        let freeBytes: Int64? = {
            if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
                return important
            }
            if let basic = values?.volumeAvailableCapacity, basic > 0 {
                return Int64(basic)
            }
            return nil
        }()

        return StorageVolumeStatus(
            path: stdPath,
            displayName: displayName,
            isBuiltInDefault: isBuiltInDefault,
            isExternal: isExternal,
            isMounted: true,
            availableBytes: freeBytes
        )
    }

    public static func checkSpace(at rootURL: URL, expectedBytes: Int64, fm: FileManager = .default) -> StorageSpaceCheckResult {
        let stdPath = rootURL.standardizedFileURL.path
        guard isPathVolumeMounted(stdPath, fm: fm) else {
            return .unmounted(path: stdPath)
        }
        let status = inspectSingle(path: stdPath, isBuiltInDefault: false, fm: fm)
        guard expectedBytes > 0, let available = status.availableBytes else {
            return .ok(availableBytes: status.availableBytes)
        }
        let required = max(Int64(Double(expectedBytes) * 2.2), 200 * 1024 * 1024)
        if available < required {
            return .insufficientSpace(availableBytes: available, requiredBytes: required)
        }
        return .ok(availableBytes: available)
    }

    public static func isPathVolumeMounted(_ path: String, fm: FileManager = .default) -> Bool {
        if path.hasPrefix("/Volumes/") {
            let parts = path.split(separator: "/", omittingEmptySubsequences: true)
            guard parts.count >= 2 else { return false }
            let mountPoint = "/Volumes/\(parts[1])"
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: mountPoint, isDirectory: &isDir) && isDir.boolValue
        }
        return true
    }

    private static func existingAncestorURL(for url: URL, fm: FileManager) -> URL {
        var cursor = url.standardizedFileURL
        while !fm.fileExists(atPath: cursor.path) {
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path {
                break
            }
            cursor = parent
        }
        return cursor
    }
}

// MARK: - Download Task Models

public enum GameDownloadStage: Sendable, Hashable {
    case queued
    case downloading
    case paused(reason: String?)
    case extracting
    case importing
    case completed(gameID: UUID?)
    case failed(String)
    case cancelled

    public var isActive: Bool {
        switch self {
        case .queued, .downloading, .extracting, .importing:
            return true
        case .paused, .completed, .failed, .cancelled:
            return false
        }
    }

    public var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled:
            return true
        case .queued, .downloading, .paused, .extracting, .importing:
            return false
        }
    }
}

public struct GameDownloadTaskItem: Identifiable, Sendable, Hashable {
    public let id: UUID
    public var title: String
    public var sourceURL: URL?
    public var pageURL: URL?
    public var coverImageURL: URL?
    public var fileName: String
    public var destinationRootPath: String
    public var partFilePath: String
    public var stage: GameDownloadStage
    public var bytesReceived: Int64
    public var totalBytes: Int64
    public var bytesPerSecond: Double
    public var progress: Double
    public var canResume: Bool
    public var isWebKitManaged: Bool
    public let createdAt: Date
    public var expectedBytes: Int64?
    public var authHeader: String?
    public var sourceGameID: String?
    public var sourceVersionTag: String?
    public var sourceUpdatedAt: Date?
    public var updatingGameID: UUID?

    public init(
        id: UUID = UUID(),
        title: String,
        sourceURL: URL?,
        pageURL: URL? = nil,
        coverImageURL: URL? = nil,
        fileName: String,
        destinationRootPath: String,
        partFilePath: String,
        stage: GameDownloadStage = .queued,
        bytesReceived: Int64 = 0,
        totalBytes: Int64 = 0,
        bytesPerSecond: Double = 0,
        progress: Double = 0,
        canResume: Bool = true,
        isWebKitManaged: Bool = false,
        createdAt: Date = Date(),
        expectedBytes: Int64? = nil,
        authHeader: String? = nil,
        sourceGameID: String? = nil,
        sourceVersionTag: String? = nil,
        sourceUpdatedAt: Date? = nil,
        updatingGameID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.sourceURL = sourceURL
        self.pageURL = pageURL
        self.coverImageURL = coverImageURL
        self.fileName = fileName
        self.destinationRootPath = destinationRootPath
        self.partFilePath = partFilePath
        self.stage = stage
        self.bytesReceived = bytesReceived
        self.totalBytes = totalBytes
        self.bytesPerSecond = bytesPerSecond
        self.progress = progress
        self.canResume = canResume
        self.isWebKitManaged = isWebKitManaged
        self.createdAt = createdAt
        self.expectedBytes = expectedBytes
        self.authHeader = authHeader
        self.sourceGameID = sourceGameID
        self.sourceVersionTag = sourceVersionTag
        self.sourceUpdatedAt = sourceUpdatedAt
        self.updatingGameID = updatingGameID
    }
}

// MARK: - Resumable Multi-Task Download Manager

@MainActor
@Observable
public final class GameDownloadManager {
    public private(set) var tasks: [GameDownloadTaskItem] = []

    /// Fired on MainActor when an HTTP or WebKit download reaches disk cleanly and is ready for extraction & import.
    @ObservationIgnored public var onDownloadReadyForImport: ((_ taskID: UUID, _ fileURL: URL, _ destinationRoot: URL, _ title: String) -> Void)?

    @ObservationIgnored private let maxConcurrentDownloads = 2
    @ObservationIgnored private var activeWorkers: [UUID: RangeDownloadWorker] = [:]
    @ObservationIgnored private var webKitCancelHandlers: [UUID: () -> Void] = [:]
    @ObservationIgnored private var urlSessionConfigOverride: URLSessionConfiguration?

    public init(urlSessionConfiguration: URLSessionConfiguration? = nil) {
        self.urlSessionConfigOverride = urlSessionConfiguration
    }

    public var activeTaskCount: Int {
        tasks.filter { $0.stage.isActive }.count
    }

    public var hasActiveDownloads: Bool {
        tasks.contains { $0.stage.isActive }
    }

    public var overallActiveProgress: Double? {
        let active = tasks.filter { $0.stage.isActive }
        guard !active.isEmpty else { return nil }
        let sum = active.reduce(0.0) { $0 + min(1.0, max(0.0, $1.progress)) }
        return sum / Double(active.count)
    }

    @discardableResult
    public func enqueueHTTPDownload(
        url: URL,
        title: String? = nil,
        fileName: String? = nil,
        pageURL: URL? = nil,
        coverImageURL: URL? = nil,
        destinationRoot: URL,
        expectedBytes: Int64? = nil,
        authHeader: String? = nil,
        sourceGameID: String? = nil,
        sourceVersionTag: String? = nil,
        sourceUpdatedAt: Date? = nil,
        updatingGameID: UUID? = nil
    ) -> UUID {
        let id = UUID()
        let cleanName = Self.sanitizeFileName(fileName ?? GameDirectDownloader.sanitizedFileName(from: url))
        let stagingDir = destinationRoot.standardizedFileURL.appendingPathComponent(".playfolio-downloads", isDirectory: true)
        let partFile = stagingDir.appendingPathComponent("\(id.uuidString).part")
        let cleanTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? URL(fileURLWithPath: cleanName).deletingPathExtension().lastPathComponent

        let item = GameDownloadTaskItem(
            id: id,
            title: cleanTitle,
            sourceURL: url,
            pageURL: pageURL,
            coverImageURL: coverImageURL,
            fileName: cleanName,
            destinationRootPath: destinationRoot.standardizedFileURL.path,
            partFilePath: partFile.path,
            stage: .queued,
            bytesReceived: 0,
            totalBytes: expectedBytes ?? 0,
            canResume: true,
            isWebKitManaged: false,
            expectedBytes: expectedBytes,
            authHeader: authHeader,
            sourceGameID: sourceGameID,
            sourceVersionTag: sourceVersionTag,
            sourceUpdatedAt: sourceUpdatedAt,
            updatingGameID: updatingGameID
        )
        tasks.insert(item, at: 0)
        drainQueue()
        return id
    }

    @discardableResult
    public func registerWebKitDownload(
        title: String,
        fileName: String,
        pageURL: URL?,
        coverImageURL: URL?,
        destinationRootPath: String,
        expectedBytes: Int64? = nil,
        sourceGameID: String? = nil,
        sourceVersionTag: String? = nil,
        sourceUpdatedAt: Date? = nil,
        updatingGameID: UUID? = nil,
        cancelHandler: @escaping () -> Void
    ) -> UUID {
        let id = UUID()
        let cleanName = Self.sanitizeFileName(fileName)
        let item = GameDownloadTaskItem(
            id: id,
            title: title.isEmpty ? cleanName : title,
            sourceURL: nil,
            pageURL: pageURL,
            coverImageURL: coverImageURL,
            fileName: cleanName,
            destinationRootPath: URL(fileURLWithPath: destinationRootPath).standardizedFileURL.path,
            partFilePath: "",
            stage: .downloading,
            bytesReceived: 0,
            totalBytes: max(0, expectedBytes ?? 0),
            progress: 0,
            canResume: false,
            isWebKitManaged: true,
            expectedBytes: expectedBytes,
            sourceGameID: sourceGameID,
            sourceVersionTag: sourceVersionTag,
            sourceUpdatedAt: sourceUpdatedAt,
            updatingGameID: updatingGameID
        )
        tasks.insert(item, at: 0)
        webKitCancelHandlers[id] = cancelHandler
        return id
    }

    public func updateWebKitDownloadProgress(
        id: UUID,
        bytesReceived: Int64,
        totalBytes: Int64,
        bytesPerSecond: Double
    ) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].bytesReceived = max(0, bytesReceived)
        if totalBytes > 0 {
            tasks[idx].totalBytes = totalBytes
            tasks[idx].progress = min(1.0, max(0.0, Double(bytesReceived) / Double(totalBytes)))
        }
        tasks[idx].bytesPerSecond = max(0, bytesPerSecond)
        tasks[idx].stage = .downloading
    }

    public func finishWebKitDownload(id: UUID, localFileURL: URL) {
        webKitCancelHandlers[id] = nil
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].progress = 1.0
        tasks[idx].bytesPerSecond = 0
        tasks[idx].stage = .extracting
        let destRoot = URL(fileURLWithPath: tasks[idx].destinationRootPath, isDirectory: true)
        let title = tasks[idx].title
        onDownloadReadyForImport?(id, localFileURL, destRoot, title)
    }

    public func failWebKitDownload(id: UUID, error: String) {
        webKitCancelHandlers[id] = nil
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].bytesPerSecond = 0
        tasks[idx].stage = .failed(error)
    }

    public func updateStage(id: UUID, stage: GameDownloadStage, progress: Double? = nil) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].stage = stage
        if let progress {
            tasks[idx].progress = min(1.0, max(0.0, progress))
        }
        if !stage.isActive {
            tasks[idx].bytesPerSecond = 0
        }
    }

    public func pause(id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }), !tasks[idx].isWebKitManaged else { return }
        if let worker = activeWorkers.removeValue(forKey: id) {
            worker.cancel(deletePartFile: false)
        }
        tasks[idx].bytesPerSecond = 0
        tasks[idx].stage = .paused(reason: nil)
        drainQueue()
    }

    public func resume(id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }), !tasks[idx].isWebKitManaged else { return }
        guard tasks[idx].sourceURL != nil else { return }
        tasks[idx].stage = .queued
        drainQueue()
    }

    public func retry(id: UUID) {
        resume(id: id)
    }

    public func cancel(id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        if tasks[idx].isWebKitManaged {
            let cancel = webKitCancelHandlers.removeValue(forKey: id)
            cancel?()
        } else if let worker = activeWorkers.removeValue(forKey: id) {
            worker.cancel(deletePartFile: true)
        } else {
            let partPath = tasks[idx].partFilePath
            if !partPath.isEmpty {
                try? FileManager.default.removeItem(atPath: partPath)
            }
        }
        tasks[idx].bytesPerSecond = 0
        tasks[idx].stage = .cancelled
        drainQueue()
    }

    public func clearFinishedTasks() {
        tasks.removeAll { $0.stage.isTerminal }
    }

    private func drainQueue() {
        while activeWorkers.count < maxConcurrentDownloads {
            guard let nextIdx = tasks.lastIndex(where: {
                if case .queued = $0.stage { return !$0.isWebKitManaged && $0.sourceURL != nil }
                return false
            }) else {
                break
            }
            startWorker(forTaskAt: nextIdx)
        }
    }

    private func startWorker(forTaskAt idx: Int) {
        let task = tasks[idx]
        guard let sourceURL = task.sourceURL else { return }
        let destRoot = URL(fileURLWithPath: task.destinationRootPath, isDirectory: true)
        let partURL = URL(fileURLWithPath: task.partFilePath)

        guard StorageVolumeInspector.isPathVolumeMounted(destRoot.path) else {
            tasks[idx].stage = .paused(reason: "Target volume disconnected")
            return
        }

        tasks[idx].stage = .downloading
        let taskID = task.id
        let expectedBytes = task.expectedBytes ?? task.totalBytes
        let authHeader = task.authHeader
        let suggestedName = task.fileName
        let customConfig = urlSessionConfigOverride

        let worker = RangeDownloadWorker(
            sourceURL: sourceURL,
            partFileURL: partURL,
            destinationRoot: destRoot,
            taskID: taskID,
            suggestedFileName: suggestedName,
            expectedBytes: expectedBytes,
            authHeader: authHeader,
            sessionConfigOverride: customConfig,
            onProgress: { [weak self] received, total, speed in
                Task { @MainActor [weak self] in
                    guard let self, let i = self.tasks.firstIndex(where: { $0.id == taskID }) else { return }
                    guard case .downloading = self.tasks[i].stage else { return }
                    self.tasks[i].bytesReceived = received
                    if total > 0 {
                        self.tasks[i].totalBytes = total
                        self.tasks[i].progress = min(1.0, max(0.0, Double(received) / Double(total)))
                    }
                    self.tasks[i].bytesPerSecond = speed
                }
            },
            onFinished: { [weak self] finalURL, resolvedName in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.activeWorkers.removeValue(forKey: taskID)
                    guard let i = self.tasks.firstIndex(where: { $0.id == taskID }) else {
                        self.drainQueue()
                        return
                    }
                    self.tasks[i].fileName = resolvedName
                    self.tasks[i].progress = 1.0
                    self.tasks[i].bytesPerSecond = 0
                    self.tasks[i].stage = .extracting
                    let title = self.tasks[i].title
                    self.onDownloadReadyForImport?(taskID, finalURL, destRoot, title)
                    self.drainQueue()
                }
            },
            onPausedOrFailed: { [weak self] reason, isPause in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.activeWorkers.removeValue(forKey: taskID)
                    if let i = self.tasks.firstIndex(where: { $0.id == taskID }) {
                        self.tasks[i].bytesPerSecond = 0
                        if case .cancelled = self.tasks[i].stage {
                            // keep cancelled
                        } else if case .paused = self.tasks[i].stage {
                            // keep paused
                        } else if isPause {
                            self.tasks[i].stage = .paused(reason: reason)
                        } else {
                            self.tasks[i].stage = .failed(reason)
                        }
                    }
                    self.drainQueue()
                }
            }
        )
        activeWorkers[taskID] = worker
        worker.start()
    }

    nonisolated public static func sanitizeFileName(_ raw: String) -> String {
        let base = URL(fileURLWithPath: raw).lastPathComponent
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return base.isEmpty ? "game-download.zip" : base
    }
}

// MARK: - Off-Main-Thread HTTP Range Streaming Worker

private final class RangeDownloadWorker: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let sourceURL: URL
    private let partFileURL: URL
    private let destinationRoot: URL
    private let taskID: UUID
    private var fileName: String
    private let expectedBytes: Int64
    private let authHeader: String?
    private let sessionConfigOverride: URLSessionConfiguration?
    private let onProgress: @Sendable (Int64, Int64, Double) -> Void
    private let onFinished: @Sendable (URL, String) -> Void
    private let onPausedOrFailed: @Sendable (String, Bool) -> Void

    private let lock = NSLock()
    private var session: URLSession?
    private var dataTask: URLSessionDataTask?
    private var fileHandle: FileHandle?
    private var isCancelled = false
    private var deletePartOnCancel = false
    private var existingOffset: Int64 = 0
    private var receivedTotal: Int64 = 0
    private var totalExpected: Int64 = 0
    private var lastSampleTime: CFAbsoluteTime = 0
    private var lastSampleBytes: Int64 = 0
    private var writeFailed = false

    init(
        sourceURL: URL,
        partFileURL: URL,
        destinationRoot: URL,
        taskID: UUID,
        suggestedFileName: String,
        expectedBytes: Int64,
        authHeader: String?,
        sessionConfigOverride: URLSessionConfiguration?,
        onProgress: @escaping @Sendable (Int64, Int64, Double) -> Void,
        onFinished: @escaping @Sendable (URL, String) -> Void,
        onPausedOrFailed: @escaping @Sendable (String, Bool) -> Void
    ) {
        self.sourceURL = sourceURL
        self.partFileURL = partFileURL
        self.destinationRoot = destinationRoot
        self.taskID = taskID
        self.fileName = suggestedFileName
        self.expectedBytes = expectedBytes
        self.totalExpected = expectedBytes
        self.authHeader = authHeader
        self.sessionConfigOverride = sessionConfigOverride
        self.onProgress = onProgress
        self.onFinished = onFinished
        self.onPausedOrFailed = onPausedOrFailed
    }

    func start() {
        let stagingDir = partFileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: partFileURL.path) {
                let attrs = try FileManager.default.attributesOfItem(atPath: partFileURL.path)
                existingOffset = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            } else {
                FileManager.default.createFile(atPath: partFileURL.path, contents: nil)
                existingOffset = 0
            }
        } catch {
            onPausedOrFailed("Cannot write staging folder: \(error.localizedDescription)", true)
            return
        }

        var request = URLRequest(url: sourceURL)
        request.timeoutInterval = 30
        request.setValue("Mozilla/5.0 Playfolio/0.9", forHTTPHeaderField: "User-Agent")
        if let authHeader, !authHeader.isEmpty {
            request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        }
        if existingOffset > 0 {
            request.setValue("bytes=\(existingOffset)-", forHTTPHeaderField: "Range")
        }

        let cfg: URLSessionConfiguration
        if let override = sessionConfigOverride {
            cfg = override
        } else {
            let defaultCfg = URLSessionConfiguration.default
            defaultCfg.timeoutIntervalForRequest = 30
            defaultCfg.timeoutIntervalForResource = 3600
            defaultCfg.urlCache = nil
            cfg = defaultCfg
        }
        let activeSession = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)

        lock.lock()
        guard !isCancelled else {
            lock.unlock()
            activeSession.invalidateAndCancel()
            return
        }
        session = activeSession
        lastSampleTime = CFAbsoluteTimeGetCurrent()
        lastSampleBytes = existingOffset
        receivedTotal = existingOffset
        let task = activeSession.dataTask(with: request)
        dataTask = task
        lock.unlock()

        task.resume()
    }

    func cancel(deletePartFile: Bool) {
        lock.lock()
        isCancelled = true
        deletePartOnCancel = deletePartFile
        let t = dataTask
        let fh = fileHandle
        let s = session
        fileHandle = nil
        dataTask = nil
        lock.unlock()

        t?.cancel()
        try? fh?.close()
        s?.invalidateAndCancel()
        if deletePartFile {
            try? FileManager.default.removeItem(at: partFileURL)
        }
    }

    // MARK: URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse {
            if let disp = http.value(forHTTPHeaderField: "Content-Disposition"),
               let parsedName = Self.parseFilename(fromContentDisposition: disp),
               !parsedName.isEmpty {
                lock.lock()
                fileName = GameDownloadManager.sanitizeFileName(parsedName)
                lock.unlock()
            }

            if http.statusCode == 206 {
                // Append to existing .part
                let remaining = http.expectedContentLength > 0 ? http.expectedContentLength : 0
                lock.lock()
                receivedTotal = existingOffset
                if remaining > 0 {
                    totalExpected = existingOffset + remaining
                }
                do {
                    let fh = try FileHandle(forWritingTo: partFileURL)
                    fh.seekToEndOfFile()
                    fileHandle = fh
                } catch {
                    writeFailed = true
                    lock.unlock()
                    completionHandler(.cancel)
                    onPausedOrFailed("Write error: \(error.localizedDescription)", true)
                    return
                }
                lock.unlock()
                completionHandler(.allow)
                return
            }

            if (200..<300).contains(http.statusCode) {
                // Server returned full body — restart from 0
                lock.lock()
                existingOffset = 0
                receivedTotal = 0
                lastSampleBytes = 0
                if http.expectedContentLength > 0 {
                    totalExpected = http.expectedContentLength
                }
                do {
                    let fh = try FileHandle(forWritingTo: partFileURL)
                    try fh.truncate(atOffset: 0)
                    fileHandle = fh
                } catch {
                    writeFailed = true
                    lock.unlock()
                    completionHandler(.cancel)
                    onPausedOrFailed("Write error: \(error.localizedDescription)", true)
                    return
                }
                lock.unlock()
                completionHandler(.allow)
                return
            }

            let message: String
            switch http.statusCode {
            case 401: message = "Unauthorized (HTTP 401)"
            case 403: message = "Access denied (HTTP 403)"
            case 429: message = "Rate limited (HTTP 429)"
            default: message = "Server returned HTTP \(http.statusCode)"
            }
            completionHandler(.cancel)
            onPausedOrFailed(message, false)
            return
        }

        // Non-HTTP response (e.g. mocked URLProtocol)
        do {
            let fh = try FileHandle(forWritingTo: partFileURL)
            try fh.truncate(atOffset: 0)
            lock.lock()
            existingOffset = 0
            receivedTotal = 0
            fileHandle = fh
            lock.unlock()
            completionHandler(.allow)
        } catch {
            completionHandler(.cancel)
            onPausedOrFailed("Write error: \(error.localizedDescription)", true)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        guard !isCancelled, let fh = fileHandle else {
            lock.unlock()
            return
        }
        do {
            try fh.write(contentsOf: data)
        } catch {
            writeFailed = true
            isCancelled = true
            dataTask.cancel()
            try? fh.close()
            fileHandle = nil
            lock.unlock()
            onPausedOrFailed("Disk write paused (drive disconnected?): \(error.localizedDescription)", true)
            return
        }

        receivedTotal += Int64(data.count)
        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - lastSampleTime
        let shouldEmit = elapsed >= 0.25
        let recv = receivedTotal
        let total = totalExpected
        var speed = 0.0
        if shouldEmit {
            let delta = recv - lastSampleBytes
            speed = elapsed > 0 ? max(0, Double(delta) / elapsed) : 0
            lastSampleTime = now
            lastSampleBytes = recv
        }
        lock.unlock()

        if shouldEmit {
            onProgress(recv, total, speed)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let cancelled = isCancelled
        let failedWrite = writeFailed
        let fh = fileHandle
        let resolvedName = fileName
        fileHandle = nil
        dataTask = nil
        let activeSession = self.session
        self.session = nil
        lock.unlock()

        try? fh?.close()
        activeSession?.finishTasksAndInvalidate()

        if cancelled || failedWrite {
            return
        }

        if let error {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                return
            }
            onPausedOrFailed(error.localizedDescription, false)
            return
        }

        // Rename .part to final staging archive filename
        let stagingDir = partFileURL.deletingLastPathComponent()
        var finalName = resolvedName
        let knownExts = ["zip", "7z", "rar", "swf", "exe", "tgz", "gz"]
        let ext = URL(fileURLWithPath: finalName).pathExtension.lowercased()
        if !knownExts.contains(ext) && Self.fileHasZipMagic(at: partFileURL) {
            finalName += ".zip"
        }
        let finalURL = stagingDir.appendingPathComponent("\(taskID.uuidString)-\(finalName)")
        do {
            if FileManager.default.fileExists(atPath: finalURL.path) {
                try FileManager.default.removeItem(at: finalURL)
            }
            try FileManager.default.moveItem(at: partFileURL, to: finalURL)
            onFinished(finalURL, finalName)
        } catch {
            onPausedOrFailed("Cannot finalize downloaded file: \(error.localizedDescription)", true)
        }
    }

    private static func fileHasZipMagic(at url: URL) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        guard let head = try? fh.read(upToCount: 4), head.count == 4 else { return false }
        return head[0] == 0x50 && head[1] == 0x4B && head[2] == 0x03 && head[3] == 0x04
    }

    private static func parseFilename(fromContentDisposition header: String) -> String? {
        if let regex = try? NSRegularExpression(pattern: #"filename\*=UTF-8''([^;\r\n]+)"#, options: [.caseInsensitive]),
           let m = regex.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)),
           let r = Range(m.range(at: 1), in: header) {
            return String(header[r]).removingPercentEncoding
        }
        if let regex = try? NSRegularExpression(pattern: #"filename="?([^";\r\n]+)"?"#, options: [.caseInsensitive]),
           let m = regex.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)),
           let r = Range(m.range(at: 1), in: header) {
            return String(header[r]).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
}
