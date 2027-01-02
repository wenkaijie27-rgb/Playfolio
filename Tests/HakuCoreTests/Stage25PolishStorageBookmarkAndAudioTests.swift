import Foundation
@testable import HakuCore
import Testing

@Suite("Stage 25 Polish, Bookmark Auto-Heal, External SSD Discovery & Upload Sorting")
struct Stage25PolishStorageBookmarkAndAudioTests {
    @Test("GameLibraryStore.autoHealMissingPaths resolves same-volume rename via macOS file-ID bookmark")
    func testTier1BookmarkAutoHeal() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("Stage25BM-\(UUID().uuidString)", isDirectory: true)
        let originalDir = tempRoot.appendingPathComponent("Games/OldGameName", isDirectory: true)
        let renamedDir = tempRoot.appendingPathComponent("MovedGames/RenamedGameFolder", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: originalDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: renamedDir.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let indexFile = originalDir.appendingPathComponent("www/index.html")
        try fm.createDirectory(at: indexFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("<html></html>".utf8).write(to: indexFile)

        let store = GameLibraryStore(baseDirectoryURL: tempRoot)
        let entry = GameEntry(
            title: "Moved Game",
            rootPath: originalDir.path,
            engine: .rpgMakerMV,
            entryRelativePath: "www/index.html",
            mtoolDictionaryPath: originalDir.appendingPathComponent("ManualTransFile.json").path,
            rootBookmarkData: GameEntry.createBookmarkData(for: originalDir)
        )
        #expect(entry.rootBookmarkData != nil)
        try await store.addOrUpdate(entry)

        // Move & rename folder outside Playfolio
        try fm.moveItem(at: originalDir, to: renamedDir)
        #expect(!fm.fileExists(atPath: originalDir.path))

        let healed = try await store.autoHealMissingPaths(searchRoots: [])
        #expect(healed.count == 1)
        #expect(healed[0].id == entry.id)
        #expect(healed[0].rootPath == renamedDir.standardizedFileURL.path)
        #expect(healed[0].mtoolDictionaryPath == renamedDir.appendingPathComponent("ManualTransFile.json").standardizedFileURL.path)
    }

    @Test("GameLibraryStore.autoHealMissingPaths Tier-2 resolves unambiguous cross-folder match and refuses ambiguous duplicates")
    func testTier2CrossFolderAutoHeal() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("Stage25T2-\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        let targetRoot = tempRoot.appendingPathComponent("ExternalSSD/PlayfolioGames", isDirectory: true)
        let movedCopy = targetRoot.appendingPathComponent("MyRPG", isDirectory: true)
        try fm.createDirectory(at: movedCopy.appendingPathComponent("www"), withIntermediateDirectories: true)
        try Data("<html></html>".utf8).write(to: movedCopy.appendingPathComponent("www/index.html"))
        defer { try? fm.removeItem(at: tempRoot) }

        let store = GameLibraryStore(baseDirectoryURL: tempRoot)
        let entry = GameEntry(
            title: "My RPG",
            rootPath: tempRoot.appendingPathComponent("OldInternal/MyRPG").path,
            engine: .rpgMakerMV,
            entryRelativePath: "www/index.html",
            rootBookmarkData: nil
        )
        try await store.addOrUpdate(entry)

        let healed = try await store.autoHealMissingPaths(searchRoots: [targetRoot])
        #expect(healed.count == 1)
        #expect(healed[0].rootPath == movedCopy.standardizedFileURL.path)

        // Ambiguity guard: create TWO identical folders matching entry.entryRelativePath and ensure auto-heal does NOT guess
        let ambigStore = GameLibraryStore(baseDirectoryURL: tempRoot.appendingPathComponent("Ambig"))
        let dupA = tempRoot.appendingPathComponent("ScanRoot/A/DupGame", isDirectory: true)
        let dupB = tempRoot.appendingPathComponent("ScanRoot/B/DupGame", isDirectory: true)
        try fm.createDirectory(at: dupA.appendingPathComponent("www"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dupB.appendingPathComponent("www"), withIntermediateDirectories: true)
        try Data("<html></html>".utf8).write(to: dupA.appendingPathComponent("www/index.html"))
        try Data("<html></html>".utf8).write(to: dupB.appendingPathComponent("www/index.html"))

        let ambigEntry = GameEntry(
            title: "Dup",
            rootPath: tempRoot.appendingPathComponent("Missing/DupGame").path,
            engine: .rpgMakerMV,
            entryRelativePath: "www/index.html",
            rootBookmarkData: nil
        )
        try await ambigStore.addOrUpdate(ambigEntry)
        let healedAmbig = try await ambigStore.autoHealMissingPaths(searchRoots: [tempRoot.appendingPathComponent("ScanRoot")])
        #expect(healedAmbig.isEmpty)
    }

    @Test("recommendUploads sorts playable desktop builds ahead of mobile and marks Hints.txt as extra assets")
    func testUploadSortingAndExtraDemotion() {
        let uploads = [
            DiscoveredGameUploadPreview(id: "1", name: "Hints.txt", sizeText: "434 bytes"),
            DiscoveredGameUploadPreview(id: "2", name: "SPOILER_True_End_Hints.txt", sizeText: "815 bytes"),
            DiscoveredGameUploadPreview(id: "3", name: "HCS_Mobile.zip", sizeText: "138 MB", platforms: ["android"]),
            DiscoveredGameUploadPreview(id: "4", name: "HCS_中文版_v1.2_Windows.zip", sizeText: "209 MB", platforms: ["windows"], detectedLanguages: ["zh-Hans"]),
            DiscoveredGameUploadPreview(id: "5", name: "HCS_Mac.zip", sizeText: "336 MB", platforms: ["macos"])
        ]
        let sorted = GameSourceParser.recommendUploads(uploads, tags: ["rpgmaker", "survival"], engineHint: "RPG Maker")
        #expect(sorted.count == 5)
        #expect(sorted[0].name == "HCS_中文版_v1.2_Windows.zip")
        #expect(sorted[0].isRecommendedForPlayfolio)
        #expect(!sorted[0].isExtraAsset)
        #expect(sorted[1].name == "HCS_Mac.zip")
        #expect(sorted[2].name == "HCS_Mobile.zip")
        #expect(sorted[3].isExtraAsset)
        #expect(sorted[4].isExtraAsset)
    }

    @Test("StorageVolumeInspector deduplicates built-in and saved paths cleanly")
    func testStorageVolumeInspectorDeduplicates() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Stage25Vol-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let locs = StorageVolumeInspector.inspectLocations(
            defaultPath: tempDir.path,
            savedPaths: [tempDir.path, tempDir.path],
            builtInDefaultURL: tempDir
        )
        let matching = locs.filter { $0.path == tempDir.standardizedFileURL.path }
        #expect(matching.count == 1)
        #expect(matching[0].isBuiltInDefault)
    }
}
