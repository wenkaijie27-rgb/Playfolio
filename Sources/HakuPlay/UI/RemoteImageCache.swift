import AppKit
import CryptoKit
import Foundation
import SwiftUI

public actor StoreImageCache {
    public static let shared = StoreImageCache()

    private let memoryCache = NSCache<NSURL, NSImage>()
    private let diskDirectoryURL: URL
    private let session: URLSession
    private var inFlight: [URL: Task<NSImage?, Never>] = [:]
    private var didPruneDisk = false

    private static let maxDiskBytes: Int64 = 150 * 1024 * 1024
    private static let maxAgeSeconds: TimeInterval = 7 * 24 * 3600

    init() {
        memoryCache.countLimit = 220
        memoryCache.totalCostLimit = 64 * 1024 * 1024

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let bundleID = Bundle.main.bundleIdentifier ?? "io.github.hakuplay.HakuPlay"
        diskDirectoryURL = caches
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("StoreImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDirectoryURL, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.httpMaximumConnectionsPerHost = 6
        config.urlCache = nil
        session = URLSession(configuration: config)
    }

    public func image(for url: URL) async -> NSImage? {
        if let cached = memoryCache.object(forKey: url as NSURL) {
            return cached
        }

        if let existingTask = inFlight[url] {
            return await existingTask.value
        }

        let task = Task<NSImage?, Never> {
            await self.loadAndCache(url: url)
        }
        inFlight[url] = task
        let result = await task.value
        inFlight[url] = nil

        if !didPruneDisk {
            didPruneDisk = true
            Task.detached(priority: .utility) {
                await self.pruneDiskCacheIfNeeded()
            }
        }
        return result
    }

    public func clearCache() {
        memoryCache.removeAllObjects()
        let fm = FileManager.default
        try? fm.removeItem(at: diskDirectoryURL)
        try? fm.createDirectory(at: diskDirectoryURL, withIntermediateDirectories: true)
    }

    private func loadAndCache(url: URL) async -> NSImage? {
        let diskURL = cacheFileURL(for: url)
        if let diskData = try? Data(contentsOf: diskURL),
           let diskImage = NSImage(data: diskData) {
            storeInMemory(diskImage, for: url, costBytes: diskData.count)
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: diskURL.path)
            return diskImage
        }

        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Mozilla/5.0 Playfolio/0.9", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              !data.isEmpty,
              let image = NSImage(data: data) else {
            return nil
        }

        storeInMemory(image, for: url, costBytes: data.count)
        try? data.write(to: diskURL, options: .atomic)
        return image
    }

    private func storeInMemory(_ image: NSImage, for url: URL, costBytes: Int) {
        memoryCache.setObject(image, forKey: url as NSURL, cost: max(1, costBytes))
    }

    private func cacheFileURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return diskDirectoryURL.appendingPathComponent(hex)
    }

    private func pruneDiskCacheIfNeeded() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: diskDirectoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let cutoff = Date().addingTimeInterval(-Self.maxAgeSeconds)
        var entries: [(url: URL, date: Date, size: Int64)] = []
        var totalSize: Int64 = 0

        for fileURL in urls {
            guard let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else {
                continue
            }
            let modDate = values.contentModificationDate ?? .distantPast
            let fileSize = Int64(values.fileSize ?? 0)
            if modDate < cutoff {
                try? fm.removeItem(at: fileURL)
                continue
            }
            totalSize += fileSize
            entries.append((fileURL, modDate, fileSize))
        }

        guard totalSize > Self.maxDiskBytes else { return }
        entries.sort { $0.date < $1.date }
        for entry in entries {
            try? fm.removeItem(at: entry.url)
            totalSize -= entry.size
            if totalSize <= Self.maxDiskBytes {
                break
            }
        }
    }
}

@MainActor
final class CachedRemoteImageModel: ObservableObject {
    @Published var image: NSImage?
    @Published var isLoading = false
    @Published var failed = false

    private var loadedURL: URL?
    private var fetchTask: Task<Void, Never>?
    private var generation: Int = 0

    func load(url: URL?) {
        if url == loadedURL && (image != nil || isLoading) {
            return
        }
        fetchTask?.cancel()
        generation += 1
        let currentGen = generation
        loadedURL = url
        image = nil
        failed = false

        guard let url else {
            isLoading = false
            return
        }

        isLoading = true
        fetchTask = Task { [weak self] in
            let fetched = await StoreImageCache.shared.image(for: url)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.generation == currentGen else { return }
                self.isLoading = false
                if let fetched {
                    self.image = fetched
                } else {
                    self.failed = true
                }
            }
        }
    }

    deinit {
        fetchTask?.cancel()
    }
}

struct CachedRemoteImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder let placeholder: () -> Placeholder

    @StateObject private var model = CachedRemoteImageModel()

    var body: some View {
        Group {
            if let nsImage = model.image {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                ZStack {
                    placeholder()
                    if model.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .opacity(0.65)
                    }
                }
            }
        }
        .onAppear {
            model.load(url: url)
        }
        .onChange(of: url) { _, newURL in
            model.load(url: newURL)
        }
    }
}
