import Foundation
@testable import HakuCore
import Testing

@Suite("Stage 24 Store Linkage, Updates, Cover Backfill & GitHub Releases")
struct Stage24DiscoverDeepLinkageAndGitHubTests {
    @Test("GameEntry decodes legacy JSON without source metadata and prefers local coverImagePath when present")
    func testGameEntrySourceMetadataAndArtwork() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Stage24Art-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let coverFile = tempDir.appendingPathComponent("cover.png")
        try Data("PNG".utf8).write(to: coverFile)

        let entry = GameEntry(
            title: "Starlight",
            rootPath: tempDir.path,
            engine: .rpgMakerMV,
            iconRelativePath: "icon.png",
            sourcePageURL: "https://dev.itch.io/starlight",
            sourceGameID: "itch:42",
            sourceVersionTag: "v1.0",
            sourceUpdatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            coverImagePath: coverFile.path
        )
        #expect(entry.preferredArtworkURL == coverFile)

        let missingCoverEntry = GameEntry(
            title: "Fallback",
            rootPath: tempDir.path,
            engine: .rpgMakerMV,
            iconRelativePath: "icon.png",
            coverImagePath: tempDir.appendingPathComponent("missing.png").path
        )
        #expect(missingCoverEntry.preferredArtworkURL == tempDir.appendingPathComponent("icon.png"))

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let data = try enc.encode(entry)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let decoded = try dec.decode(GameEntry.self, from: data)
        #expect(decoded.sourcePageURL == "https://dev.itch.io/starlight")
        #expect(decoded.sourceGameID == "itch:42")
        #expect(decoded.sourceVersionTag == "v1.0")
        #expect(decoded.coverImagePath == coverFile.path)
    }

    @Test("DiscoverLibraryMatcher matches by normalized URL, sourceGameID, and title, and detects updates")
    func testDiscoverLibraryMatcher() {
        let baseDate = Date(timeIntervalSince1970: 1_750_000_000)
        let newerDate = baseDate.addingTimeInterval(3600)

        let installedByURL = GameEntry(
            title: "My Installed Game",
            rootPath: "/tmp/game-a",
            engine: .rpgMakerMV,
            sourcePageURL: "https://racheldrawsthis.itch.io/dead-plate/",
            sourceGameID: "itch:2343933",
            sourceVersionTag: "v1.0",
            sourceUpdatedAt: baseDate
        )

        let itemURLMatch = DiscoveredGameItem(
            id: "rss-1",
            sourceID: "itch-rpg-maker",
            sourceName: "itch.io",
            title: "Dead Plate",
            summary: "",
            pageURL: URL(string: "https://RACHELDRAWSTHIS.itch.io/dead-plate?ref=feed#top")!,
            updatedAtDate: newerDate,
            itchGameID: 2343933,
            versionTag: "v1.1"
        )
        let matched = DiscoverLibraryMatcher.matchInstalledGame(for: itemURLMatch, in: [installedByURL])
        #expect(matched?.id == installedByURL.id)
        #expect(DiscoverLibraryMatcher.hasAvailableUpdate(item: itemURLMatch, installed: installedByURL))

        let sameVersionItem = DiscoveredGameItem(
            id: "rss-2",
            sourceID: "itch-rpg-maker",
            sourceName: "itch.io",
            title: "Dead Plate",
            summary: "",
            pageURL: URL(string: "https://racheldrawsthis.itch.io/dead-plate")!,
            updatedAtDate: baseDate,
            itchGameID: 2343933,
            versionTag: "v1.0"
        )
        #expect(!DiscoverLibraryMatcher.hasAvailableUpdate(item: sameVersionItem, installed: installedByURL))

        let legacyTitleOnly = GameEntry(
            title: "Elevator Hitch",
            rootPath: "/tmp/game-b",
            engine: .rpgMakerMV
        )
        let titleItem = DiscoveredGameItem(
            id: "rss-3",
            sourceID: "itch-rpg-maker",
            sourceName: "itch.io",
            title: "elevator hitch",
            summary: "",
            pageURL: URL(string: "https://racheldrawsthis.itch.io/elevator-hitch")!
        )
        #expect(DiscoverLibraryMatcher.matchInstalledGame(for: titleItem, in: [installedByURL, legacyTitleOnly])?.id == legacyTitleOnly.id)
    }

    @Test("GameSourceParser normalizes GitHub endpoints and parses releases while skipping drafts and checksums")
    func testGitHubReleasesParsing() {
        let ep1 = GameSourceParser.normalizeGitHubReleasesEndpoint("owner/indie-rpg")
        #expect(ep1?.repoSlug == "owner/indie-rpg")
        #expect(ep1?.apiURL.absoluteString == "https://api.github.com/repos/owner/indie-rpg/releases")

        let ep2 = GameSourceParser.normalizeGitHubReleasesEndpoint("https://github.com/foo/bar/releases")
        #expect(ep2?.repoSlug == "foo/bar")

        let ep3 = GameSourceParser.normalizeGitHubReleasesEndpoint("https://api.github.com/repos/foo/bar/releases")
        #expect(ep3?.repoSlug == "foo/bar")

        let source = GameCatalogSource(
            id: "gh-test",
            name: "foo/bar",
            kind: .githubReleases,
            urlString: "https://github.com/foo/bar",
            summary: "",
            tag: "RPG"
        )
        let json = """
        [
          {
            "id": 10,
            "tag_name": "v2.0.0",
            "name": "Dungeon Quest v2.0",
            "body": "Major update with **Simplified Chinese**",
            "html_url": "https://github.com/foo/bar/releases/tag/v2.0.0",
            "published_at": "2026-12-25T10:00:00Z",
            "draft": false,
            "prerelease": false,
            "author": {"login": "indie-dev"},
            "assets": [
              {"id": 101, "name": "SHA256SUMS.txt", "size": 256, "browser_download_url": "https://example.com/SHA256SUMS.txt"},
              {"id": 102, "name": "DungeonQuest_ZH_Win.zip", "size": 52428800, "browser_download_url": "https://example.com/dq-zh-win.zip"},
              {"id": 103, "name": "DungeonQuest_EN_macOS_arm64.zip", "size": 54428800, "browser_download_url": "https://example.com/dq-en-mac.zip"}
            ]
          },
          {
            "id": 11,
            "tag_name": "v2.1.0-draft",
            "name": "Draft Release",
            "html_url": "https://github.com/foo/bar/releases/tag/v2.1.0-draft",
            "draft": true,
            "assets": []
          }
        ]
        """
        let items = GameSourceParser.parseGitHubReleasesJSON(Data(json.utf8), source: source, repoSlug: "foo/bar")
        #expect(items.count == 1)
        let rel = items[0]
        #expect(rel.versionTag == "v2.0.0")
        #expect(rel.author == "indie-dev")
        #expect(rel.canonicalSourceGameID == "github:foo/bar")
        #expect(rel.variants.count == 2)
        // Recommended macOS build sorts first for generic "RPG" tags
        #expect(rel.variants[0].isRecommendedForPlayfolio == true)
        #expect(rel.variants[0].detectedLanguages == ["en"])
        #expect(rel.variants[0].platforms == ["macos"])
        #expect(rel.variants[1].isRecommendedForPlayfolio == false)
        #expect(rel.variants[1].detectedLanguages == ["zh-Hans"])
        #expect(rel.variants[1].platforms == ["windows"])
        #expect(rel.directDownloadURL == rel.variants[0].directDownloadURL)
    }

    @Test("GameLibraryStore.applyInPlaceUpdate preserves UUID, saves metadata, playtime, and remaps inner MTool path")
    func testApplyInPlaceUpdatePreservesSettings() async throws {
        let baseDir = FileManager.default.temporaryDirectory.appendingPathComponent("Stage24Store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: baseDir) }

        let store = GameLibraryStore(baseDirectoryURL: baseDir)
        let originalID = UUID()
        let oldRoot = baseDir.appendingPathComponent("Games/OldBuild").path
        let newRoot = baseDir.appendingPathComponent("Games/NewBuild").path

        let original = GameEntry(
            id: originalID,
            title: "Chrono Quest",
            rootPath: oldRoot,
            engine: .rpgMakerMV,
            preferredBackend: .wkWebView,
            mtoolDictionaryPath: "\(oldRoot)/ManualTransFile.json",
            defaultSpeed: 1.5,
            sourcePageURL: "https://dev.itch.io/chrono",
            sourceGameID: "itch:777",
            sourceVersionTag: "v1.0",
            isFavorite: true,
            playTimeSeconds: 3600
        )
        try await store.addOrUpdate(original)

        let updated = try await store.applyInPlaceUpdate(
            id: originalID,
            newRootPath: newRoot,
            updatedEngine: .rpgMakerMV,
            updatedSubEngineDetail: "RPG Maker MV 1.6.3",
            updatedEntryRelativePath: "www/index.html",
            updatedIconRelativePath: "www/icon/icon.png",
            sourcePageURL: "https://dev.itch.io/chrono",
            sourceGameID: "itch:777",
            sourceVersionTag: "v1.2",
            sourceUpdatedAt: Date(timeIntervalSince1970: 1_760_000_000),
            coverImagePath: "\(baseDir.path)/Covers/\(originalID.uuidString).png"
        )

        #expect(updated.id == originalID)
        #expect(updated.rootPath == URL(fileURLWithPath: newRoot).standardizedFileURL.path)
        #expect(updated.isFavorite)
        #expect(updated.playTimeSeconds == 3600)
        #expect(updated.defaultSpeed == 1.5)
        #expect(updated.sourceVersionTag == "v1.2")
        #expect(updated.mtoolDictionaryPath == "\(URL(fileURLWithPath: newRoot).standardizedFileURL.path)/ManualTransFile.json")

        let saveMgr = SaveManager(baseDirectoryURL: baseDir)
        #expect(saveMgr.coversRootURL.path == baseDir.appendingPathComponent("Covers").path)
    }
}
