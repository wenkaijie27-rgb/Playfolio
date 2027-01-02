import Foundation
@testable import HakuCore
import Testing

private final class MockItchKeyStore: ItchAPIKeyStoring, @unchecked Sendable {
    var stored: String?
    func loadAPIKey() -> String? { stored }
    func saveAPIKey(_ key: String) throws { stored = key }
    func deleteAPIKey() throws { stored = nil }
}

private final class RangeMockURLProtocol: URLProtocol, @unchecked Sendable {
    static let fullPayload = Data("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ".utf8)
    nonisolated(unsafe) static var supportRange = true

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "mock-dl.playfolio.test"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        if Self.supportRange,
           let rangeHeader = request.value(forHTTPHeaderField: "Range"),
           rangeHeader.hasPrefix("bytes="),
           let start = Int(rangeHeader.dropFirst("bytes=".count).replacingOccurrences(of: "-", with: "")),
           start >= 0 && start < Self.fullPayload.count {
            let slice = Self.fullPayload.subdata(in: start..<Self.fullPayload.count)
            let resp = HTTPURLResponse(
                url: url,
                statusCode: 206,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Length": "\(slice.count)",
                    "Content-Range": "bytes \(start)-\(Self.fullPayload.count - 1)/\(Self.fullPayload.count)",
                    "Content-Disposition": "attachment; filename=\"resumed-game.zip\""
                ]
            )!
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: slice)
            client?.urlProtocolDidFinishLoading(self)
        } else {
            let resp = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Length": "\(Self.fullPayload.count)",
                    "Content-Disposition": "attachment; filename=\"full-game.zip\""
                ]
            )!
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Self.fullPayload)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

@Suite("Stage 23 Multi-Volume Storage, Downloads & itch.io API", .serialized)
struct Stage23DiscoverDownloadsAndItchTests {
    @Test("AppSettings & SettingsBackupCodec round-trip storage settings with zero API key leak")
    @MainActor
    func testStorageSettingsRoundTripAndReset() throws {
        let suiteName = "Stage23Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.defaultGamesInstallPath.isEmpty)
        #expect(settings.keepDownloadedArchivesAfterImport == false)

        settings.defaultGamesInstallPath = "/Volumes/GameSSD/PlayfolioGames"
        settings.savedGameStoragePaths = ["/Volumes/GameSSD/PlayfolioGames", "/Volumes/BackupHDD/Games"]
        settings.keepDownloadedArchivesAfterImport = true

        let backupData = try settings.exportBackupData(
            edition: "Apple Silicon",
            appVersion: "0.9.8",
            translationSettings: nil,
            includeAPIKey: false,
            games: []
        )
        let backupJSON = String(decoding: backupData, as: UTF8.self)
        #expect(!backupJSON.lowercased().contains("itchapikey"))
        #expect(backupJSON.contains("GameSSD"))

        settings.resetGeneralCoreToDefaults()
        #expect(settings.defaultGamesInstallPath.isEmpty)
        #expect(settings.savedGameStoragePaths.isEmpty)
        #expect(settings.keepDownloadedArchivesAfterImport == false)

        let decoded = try SettingsBackupCodec.decodeBackup(from: backupData)
        settings.applySnapshot(decoded.settings)
        #expect(settings.defaultGamesInstallPath == "/Volumes/GameSSD/PlayfolioGames")
        #expect(settings.savedGameStoragePaths.count == 2)
        #expect(settings.keepDownloadedArchivesAfterImport == true)
    }

    @Test("SettingsSearchCatalog matches external SSD, archive cleanup, and itch.io keywords")
    func testSettingsSearchMatchesStageD2Keywords() {
        #expect(SettingsSearchCatalog.search("外置", includeAdvanced: false).contains(where: { $0.id == .defaultGamesInstallPath }))
        #expect(SettingsSearchCatalog.search("ssd", includeAdvanced: false).contains(where: { $0.id == .defaultGamesInstallPath }))
        #expect(SettingsSearchCatalog.search("压缩包", includeAdvanced: false).contains(where: { $0.id == .keepDownloadedArchivesAfterImport }))
        #expect(SettingsSearchCatalog.search("itch", includeAdvanced: false).contains(where: { $0.id == .itchAccountAPIKey }))
        #expect(SettingsSearchCatalog.search("api key", includeAdvanced: false).contains(where: { $0.id == .itchAccountAPIKey }))
    }

    @Test("SaveManager stages downloads directly on custom external volume root")
    func testSaveManagerCustomGamesStaging() {
        let customRoot = URL(fileURLWithPath: "/Volumes/TestSSD/Games", isDirectory: true)
        let mgr = SaveManager(baseDirectoryURL: URL(fileURLWithPath: "/tmp/haku-base"), customGamesRootURL: customRoot)
        #expect(mgr.importedGamesRootURL.path == "/Volumes/TestSSD/Games")
        #expect(mgr.downloadsStagingDirectory().path == "/Volumes/TestSSD/Games/.playfolio-downloads")
    }

    @Test("StorageVolumeInspector reports unmounted external paths cleanly and inspects local folder")
    func testStorageVolumeInspector() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Stage23Vol-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let list = StorageVolumeInspector.inspectLocations(
            defaultPath: "/Volumes/__Playfolio_Unmounted_Drive__/Games",
            savedPaths: [tempDir.path],
            builtInDefaultURL: tempDir
        )
        let configured = list.filter { !$0.isAutoDiscovered }
        #expect(configured.count == 2)
        #expect(configured[0].isBuiltInDefault)
        #expect(configured[0].isMounted)
        #expect(!configured[1].isMounted)
        #expect(configured[1].isExternal)
        for autoVol in list where autoVol.isAutoDiscovered {
            #expect(autoVol.isExternal)
            #expect(autoVol.isMounted)
        }

        let unmountedCheck = StorageVolumeInspector.checkSpace(
            at: URL(fileURLWithPath: "/Volumes/__Playfolio_Unmounted_Drive__/Games"),
            expectedBytes: 50 * 1024 * 1024
        )
        if case .unmounted = unmountedCheck {
            // expected
        } else {
            Issue.record("Expected .unmounted for disconnected /Volumes path")
        }

        let localCheck = StorageVolumeInspector.checkSpace(at: tempDir, expectedBytes: 1024)
        if case .ok = localCheck {
            // expected
        } else {
            Issue.record("Expected .ok for writable local temp folder with 1KB payload")
        }
    }

    @Test("ItchAPIClient parses profile, uploads, detects languages, and recommends RPG Maker Windows build")
    func testItchAPIClientDecoders() throws {
        let mockStore = MockItchKeyStore()
        try mockStore.saveAPIKey("secret-test-key")
        #expect(mockStore.loadAPIKey() == "secret-test-key")
        try mockStore.deleteAPIKey()
        #expect(mockStore.loadAPIKey() == nil)

        let profileJSON = """
        {
          "user": {
            "id": 12345,
            "username": "playfolio_tester",
            "display_name": "Playfolio Tester",
            "url": "https://playfolio_tester.itch.io"
          }
        }
        """
        let profile = try ItchAPIClient.parseProfileJSON(Data(profileJSON.utf8))
        #expect(profile.id == 12345)
        #expect(profile.label == "Playfolio Tester")

        let uploadsJSON = """
        {
          "uploads": [
            {
              "id": 101,
              "game_id": 2343933,
              "filename": "Game_ZH_Win.zip",
              "display_name": "Dead Plate [简体中文] Windows",
              "size": 1008730112,
              "p_windows": true,
              "p_osx": false
            },
            {
              "id": 102,
              "game_id": 2343933,
              "filename": "Game_EN_Mac.zip",
              "display_name": "Dead Plate [English] Mac",
              "size": 1073741824,
              "p_windows": false,
              "p_osx": true
            }
          ]
        }
        """
        let records = try ItchAPIClient.parseUploadsJSON(Data(uploadsJSON.utf8), gameID: 2343933)
        #expect(records.count == 2)
        let previews = ItchAPIClient.convertToUploadPreviews(records, tags: ["rpgmaker", "horror"], engineHint: "RPG Maker")
        #expect(previews.count == 2)
        #expect(previews[0].itchUploadID == 101)
        #expect(previews[0].sizeBytes == 1008730112)
        #expect(previews[0].detectedLanguages == ["zh-Hans"])
        #expect(previews[0].isRecommendedForPlayfolio)
        #expect(previews[1].detectedLanguages == ["en"])
    }

    @Test("GameDownloadManager handles WebKit external task registration and lifecycle")
    @MainActor
    func testGameDownloadManagerWebKitLifecycle() {
        let mgr = GameDownloadManager()
        var cancelCalled = false
        var finishedURL: URL?
        mgr.onDownloadReadyForImport = { _, fileURL, _, _ in
            finishedURL = fileURL
        }

        let id = mgr.registerWebKitDownload(
            title: "Sample VN",
            fileName: "sample.zip",
            pageURL: URL(string: "https://dev.itch.io/sample"),
            coverImageURL: nil,
            destinationRootPath: "/tmp/sample-dest",
            expectedBytes: 1000,
            cancelHandler: { cancelCalled = true }
        )
        #expect(mgr.activeTaskCount == 1)
        mgr.updateWebKitDownloadProgress(id: id, bytesReceived: 500, totalBytes: 1000, bytesPerSecond: 250)
        #expect(mgr.tasks[0].progress == 0.5)

        let fakeZip = URL(fileURLWithPath: "/tmp/sample-dest/.playfolio-downloads/sample.zip")
        mgr.finishWebKitDownload(id: id, localFileURL: fakeZip)
        #expect(finishedURL == fakeZip)

        let id2 = mgr.registerWebKitDownload(
            title: "Cancel Me",
            fileName: "cancel.zip",
            pageURL: nil,
            coverImageURL: nil,
            destinationRootPath: "/tmp/sample-dest",
            cancelHandler: { cancelCalled = true }
        )
        mgr.cancel(id: id2)
        #expect(cancelCalled)
        #expect(mgr.tasks.first(where: { $0.id == id2 })?.stage == .cancelled)
    }

    @Test("GameDownloadManager resumes HTTP 206 partial file and falls back cleanly on HTTP 200")
    @MainActor
    func testGameDownloadManagerRangeResumeAndFallback() async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [RangeMockURLProtocol.self]

        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("Stage23DL-\(UUID().uuidString)", isDirectory: true)
        let stagingDir = tempRoot.appendingPathComponent(".playfolio-downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        // 1. Test HTTP 206 resume from pre-seeded 10-byte .part file
        RangeMockURLProtocol.supportRange = true
        let mgr = GameDownloadManager(urlSessionConfiguration: cfg)
        var completedFile: URL?
        mgr.onDownloadReadyForImport = { _, url, _, _ in
            completedFile = url
        }

        let taskID = mgr.enqueueHTTPDownload(
            url: URL(string: "https://mock-dl.playfolio.test/game.zip")!,
            title: "Resume Test",
            destinationRoot: tempRoot
        )
        mgr.pause(id: taskID)
        let partPath = mgr.tasks.first(where: { $0.id == taskID })!.partFilePath
        try RangeMockURLProtocol.fullPayload.prefix(10).write(to: URL(fileURLWithPath: partPath))
        mgr.resume(id: taskID)

        for _ in 0..<60 where completedFile == nil {
            try await Task.sleep(for: .milliseconds(30))
        }
        guard let resumedURL = completedFile else {
            Issue.record("Timed out waiting for Range resume download")
            return
        }
        let resumedBytes = try Data(contentsOf: resumedURL)
        #expect(resumedBytes == RangeMockURLProtocol.fullPayload)
        #expect(resumedURL.lastPathComponent.hasSuffix("resumed-game.zip"))

        // 2. Test HTTP 200 full restart when server ignores Range
        RangeMockURLProtocol.supportRange = false
        completedFile = nil
        let taskID2 = mgr.enqueueHTTPDownload(
            url: URL(string: "https://mock-dl.playfolio.test/game2.zip")!,
            title: "Fallback 200 Test",
            destinationRoot: tempRoot
        )
        mgr.pause(id: taskID2)
        let partPath2 = mgr.tasks.first(where: { $0.id == taskID2 })!.partFilePath
        try Data("STALE".utf8).write(to: URL(fileURLWithPath: partPath2))
        mgr.resume(id: taskID2)

        for _ in 0..<60 where completedFile == nil {
            try await Task.sleep(for: .milliseconds(30))
        }
        guard let fallbackURL = completedFile else {
            Issue.record("Timed out waiting for HTTP 200 fallback download")
            return
        }
        #expect(try Data(contentsOf: fallbackURL) == RangeMockURLProtocol.fullPayload)
    }
}
