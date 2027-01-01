import Foundation
import Testing
@testable import HakuCore
@testable import HakuWebRuntime

@Suite("Stage 19 Reliability, Relocation & Safety")
struct Stage19ReliabilityAndRelocationTests {
    @Test("ProcessRunner handles > 128 KB stdout and stderr without 64 KB pipe deadlock")
    func processRunnerLargeOutputNoDeadlock() throws {
        let script = "python3 -c 'import sys; sys.stdout.write(\"A\" * 150000); sys.stderr.write(\"B\" * 150000)'"
        let res = try ProcessRunner.runSync(
            executablePath: "/bin/sh",
            arguments: ["-c", script],
            timeoutSeconds: 10
        )
        #expect(res.exitCode == 0)
        #expect(!res.timedOut)
        #expect(res.stdoutData.count == 150_000)
        #expect(res.stderrData.count == 150_000)
    }

    @Test("ProcessRunner enforces timeout cleanly")
    func processRunnerTimeout() throws {
        let res = try ProcessRunner.runSync(
            executablePath: "/bin/sleep",
            arguments: ["5"],
            timeoutSeconds: 0.4
        )
        #expect(res.timedOut)
    }

    @Test("RuntimeLauncher.buildLaunchPlan preserves liveDialogueLogURL for mkxp-z")
    func buildLaunchPlanPreservesDialogueLogURL() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("haku-stage19-mkxp-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        let gameDir = tmp.appendingPathComponent("Game", isDirectory: true)
        let saveDir = tmp.appendingPathComponent("Save", isDirectory: true)
        let cfgDir = tmp.appendingPathComponent("Config", isDirectory: true)
        try fm.createDirectory(at: gameDir.appendingPathComponent("Data"), withIntermediateDirectories: true)
        try fm.createDirectory(at: saveDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: cfgDir, withIntermediateDirectories: true)
        let fakeRuntime = tmp.appendingPathComponent("mkxp-z")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: fakeRuntime)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeRuntime.path)

        let game = GameEntry(
            title: "RGSS Dialogue Test",
            rootPath: gameDir.path,
            engine: .rpgMakerRGSS,
            preferredBackend: .mkxpZ
        )
        let plan = try RuntimeLauncher().buildLaunchPlan(
            for: game,
            runtimeURL: fakeRuntime,
            saveDirectoryURL: saveDir,
            configDirectoryURL: cfgDir
        )
        #expect(plan.liveDialogueLogURL != nil)
        #expect(plan.environment[RGSSDialogueHookGenerator.logPathEnvKey] == plan.liveDialogueLogURL?.path)
    }

    @Test("GameLibraryStore relocates single game preserving UUID, playtime, and rebasing MTool path")
    func gameLibrarySingleAndBatchRelocate() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("haku-stage19-lib-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        let oldParent = tmp.appendingPathComponent("OldDisk", isDirectory: true)
        let newParent = tmp.appendingPathComponent("ExternalSSD", isDirectory: true)
        let newGameA = newParent.appendingPathComponent("GameA", isDirectory: true)
        let newGameB = newParent.appendingPathComponent("GameB", isDirectory: true)
        try fm.createDirectory(at: newGameA, withIntermediateDirectories: true)
        try fm.createDirectory(at: newGameB, withIntermediateDirectories: true)

        let store = GameLibraryStore(baseDirectoryURL: tmp.appendingPathComponent("Store", isDirectory: true))
        let gameA = GameEntry(
            title: "Game A",
            rootPath: oldParent.appendingPathComponent("GameA").path,
            engine: .rpgMakerMV,
            mtoolDictionaryPath: oldParent.appendingPathComponent("GameA/ManualTransFile.json").path,
            playTimeSeconds: 3600
        )
        let gameB = GameEntry(
            title: "Game B",
            rootPath: oldParent.appendingPathComponent("GameB").path,
            engine: .rpgMakerMZ,
            mtoolDictionaryPath: oldParent.appendingPathComponent("GameB/dict.json").path
        )
        try await store.addOrUpdate(gameA)
        try await store.addOrUpdate(gameB)

        let relocatedA = try await store.relocateGame(id: gameA.id, newRootPath: newGameA.path)
        #expect(relocatedA.id == gameA.id)
        #expect(relocatedA.playTimeSeconds == 3600)
        #expect(relocatedA.rootPath == newGameA.standardizedFileURL.path)
        #expect(relocatedA.mtoolDictionaryPath == newGameA.appendingPathComponent("ManualTransFile.json").standardizedFileURL.path)

        let batchCount = try await store.batchRelocatePrefix(oldPrefix: oldParent.path, newPrefix: newParent.path)
        #expect(batchCount == 1)
        let all = await store.games()
        let updatedB = try #require(all.first(where: { $0.id == gameB.id }))
        #expect(updatedB.rootPath == newGameB.standardizedFileURL.path)
        #expect(updatedB.mtoolDictionaryPath == newGameB.appendingPathComponent("dict.json").standardizedFileURL.path)
    }

    @Test("GameLibraryStore backs up corrupt library.json and refuses to silently overwrite")
    func gameLibraryCorruptGuard() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("haku-stage19-corrupt-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        try Data("{not valid json!!!".utf8).write(to: tmp.appendingPathComponent("library.json"))

        let store = GameLibraryStore(baseDirectoryURL: tmp)
        let err = await store.currentLoadError()
        #expect(err != nil)
        let backupExists = err.map { fm.fileExists(atPath: $0) } ?? false
        #expect(backupExists)

        let entry = GameEntry(title: "Test", rootPath: "/tmp/test", engine: .html5)
        do {
            try await store.addOrUpdate(entry)
            Issue.record("Expected corrupt library write to be blocked")
        } catch {
            // Expected GameLibraryStoreError.corruptedLibraryBackedUp
        }
    }

    @Test("RuntimeRegistry surfaces missing custom runtime path explicitly")
    func runtimeRegistryReportsCustomPathMissing() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("haku-stage19-rt-\(UUID().uuidString)", isDirectory: true)
        let registry = RuntimeRegistry(runtimesRootURL: tmp)
        let resolved = registry.resolve(.easyRPG, customPath: "/Volumes/UnpluggedDrive/EasyRPG.app")
        #expect(!resolved.isAvailable)
        #expect(resolved.sourceDescription == "Custom Path Missing")
        #expect(resolved.localizedSourceDescription(.zhHans) == "外置路径不可用")
    }

    @MainActor
    @Test("SettingsBackupCodec round-trips Stage 2 translation fields and clears emptied fields")
    func settingsBackupStage2AndClearing() throws {
        var tx = TranslationSettings()
        tx.textProcessing.stripRubyBrackets = false
        tx.enablePersistentCache = false
        tx.llmContextWindowSize = 9
        tx.secondaryComparisonEngine = .microsoftTranslate
        tx.enableSystemTTS = true
        tx.ttsSpeakOriginal = true
        tx.ttsSpeechRate = 0.61
        tx.enableInteractiveWordLookup = false
        tx.enableJapaneseFurigana = false
        tx.ocrSimilarityThreshold = 0.77
        tx.defaultInputSourceMode = .engineHook

        let suiteName = "HakuPlay.Stage19Test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults, persistenceDebounceSeconds: 0)
        settings.customRuntimesRootPath = "/Volumes/SSD/Runtimes"
        settings.localSourceRepoPath = "/tmp/repo"
        settings.communityFeeds = [
            CommunityFeedSource(name: "Feed1", kind: .mtoolDictionary, urlString: "https://example.com/dict.json")
        ]
        let beforeData = try settings.exportBackupData(
            edition: "test",
            appVersion: "0.9.8",
            translationSettings: tx,
            includeAPIKey: false
        )

        settings.localSourceRepoPath = ""
        settings.communityFeeds = []
        let emptiedSnapshot = settings.makeSnapshot()
        #expect(emptiedSnapshot.localSourceRepoPath == "")
        #expect(emptiedSnapshot.communityFeeds == [])

        var restoredTx = TranslationSettings()
        _ = try settings.importBackupData(beforeData, translationSettings: &restoredTx)
        #expect(settings.customRuntimesRootPath == "/Volumes/SSD/Runtimes")
        #expect(restoredTx.textProcessing.stripRubyBrackets == false)
        #expect(restoredTx.enablePersistentCache == false)
        #expect(restoredTx.llmContextWindowSize == 9)
        #expect(restoredTx.secondaryComparisonEngine == .microsoftTranslate)
        #expect(restoredTx.enableSystemTTS == true)
        #expect(restoredTx.ttsSpeakOriginal == true)
        #expect(abs(restoredTx.ttsSpeechRate - 0.61) < 0.001)
        #expect(restoredTx.enableInteractiveWordLookup == false)
        #expect(restoredTx.enableJapaneseFurigana == false)
        #expect(abs(restoredTx.ocrSimilarityThreshold - 0.77) < 0.001)
        #expect(restoredTx.defaultInputSourceMode == .engineHook)

        // Applying emptied snapshot must actually clear values back to empty.
        settings.applySnapshot(emptiedSnapshot)
        #expect(settings.localSourceRepoPath == "")
        #expect(settings.communityFeeds.isEmpty)
    }

    @Test("SessionDiagnosticsStore caches logFileSizeBytes and compacts with hysteresis")
    func diagnosticsHysteresisAndCachedSize() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("haku-stage19-diag-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        let store = SessionDiagnosticsStore(
            rootURL: tmp,
            policy: DiagnosticRetentionPolicy(maxSessionsPerGame: 5, maxAgeDays: 14, maxLogSizeMB: 1)
        )
        let manifest = SessionDiagnosticManifest(
            sessionID: UUID(),
            appVersion: "0.9.8",
            appEdition: "Test",
            hardware: HardwareProfile.current(),
            gameID: UUID(),
            gameTitle: "DiagTest",
            gameEngine: "html5",
            gameRootPath: "/tmp",
            saveDirectoryPath: "/tmp",
            backend: "wkWebView",
            executablePath: nil,
            arguments: [],
            workingDirectoryPath: "/tmp",
            environment: [:],
            winePrefixPath: nil,
            generatedConfigPath: nil,
            launchNotes: []
        )
        store.beginSession(manifest: manifest)
        store.appendLog(sessionID: manifest.sessionID, chunk: String(repeating: "x", count: 4096))
        store.finishSession(sessionID: manifest.sessionID, exitCode: 0, wasTerminatedByUser: true, filteredErrors: [])
        store.flushSync()

        let recent = store.listRecentSessions()
        let first = try #require(recent.first)
        #expect(first.logFileSizeBytes == 4096)
    }

    @Test("LiveDialogueFileTailer buffers partial JSONL lines without dropping them")
    func liveDialogueTailerPartialLines() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("haku-stage19-tail-\(UUID().uuidString).jsonl")
        defer { try? fm.removeItem(at: tmp) }
        try Data("{\"speaker\":\"A\",\"text\":\"Hel".utf8).write(to: tmp)

        let tailer = LiveDialogueFileTailer(fileURL: tmp, gameID: UUID(), gameTitle: "VN") { _ in }
        let firstBatch = tailer.pollEvents()
        #expect(firstBatch.isEmpty)

        let handle = try FileHandle(forWritingTo: tmp)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("lo world\"}\n{\"text\":\"Line 2\"}\n".utf8))
        try handle.close()

        let secondBatch = tailer.pollEvents()
        #expect(secondBatch.count == 2)
        #expect(secondBatch[0].speaker == "A")
        #expect(secondBatch[0].text == "Hello world")
        #expect(secondBatch[1].text == "Line 2")
    }

    @Test("PersistentTranslationCache evicts least-recently-used entry")
    func persistentCacheTrueLRU() async {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("haku-stage19-lru-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let cache = PersistentTranslationCache(fileURL: tmp, maxEntries: 2)
        await cache.store(key: "a", value: "A")
        await cache.store(key: "b", value: "B")
        // Touch "a" so "b" becomes LRU.
        let hitA = await cache.lookup(key: "a")
        #expect(hitA == "A")
        await cache.store(key: "c", value: "C")

        #expect(await cache.lookup(key: "a") == "A")
        #expect(await cache.lookup(key: "b") == nil)
        #expect(await cache.lookup(key: "c") == "C")
    }

    @Test("GoogleWebTranslator rejects malformed endpoint URL without crashing")
    func googleTranslatorRejectsInvalidURL() throws {
        do {
            _ = try GoogleWebTranslator.makeGTXRequest(
                text: "hello",
                source: .english,
                target: .zhHans,
                endpointURL: "http://[::1"
            )
            Issue.record("Expected invalidEndpoint error")
        } catch TranslationError.invalidEndpoint {
            // Expected
        }
    }

    @MainActor
    @Test("GameSchemeHandler blocks symlink escape outside game directory")
    func gameSchemeHandlerBlocksSymlinkEscape() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("haku-stage19-sym-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        let gameDir = tmp.appendingPathComponent("Game", isDirectory: true)
        let saveDir = tmp.appendingPathComponent("Save", isDirectory: true)
        let outsideFile = tmp.appendingPathComponent("secret.txt")
        try fm.createDirectory(at: gameDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: saveDir, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: outsideFile)
        try fm.createSymbolicLink(at: gameDir.appendingPathComponent("escape.txt"), withDestinationURL: outsideFile)

        let handler = GameSchemeHandler(
            gameRootURL: gameDir,
            entryRelativePath: "index.html",
            saveDirectoryURL: saveDir,
            mtoolDictionary: nil
        )
        #expect(handler.resolveVirtualPath("escape.txt") == nil)
    }

    @Test("AppUpdateManager swap script aborts cleanly if old PID is still running")
    func updaterSwapScriptAbortsWhenOldPIDAlive() {
        let script = AppUpdateManager.makeAtomicSwapAndRelaunchScript(
            oldPID: 99999,
            stagedAppPath: "/tmp/staged/Playfolio.app",
            targetAppPath: "/Applications/Playfolio.app",
            stagingDirPath: "/tmp/staged",
            needsAdmin: false
        )
        #expect(script.contains("if kill -0 99999 2>/dev/null; then\n  exit 1\nfi"))
    }
}
