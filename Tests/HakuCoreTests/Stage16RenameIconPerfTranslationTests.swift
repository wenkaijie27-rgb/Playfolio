import Foundation
import Testing
@testable import HakuCore

@Suite("Phase 16 Batch 1 — Rename, AppIconStyle, Multi-Endpoint Google & Microsoft Translate")
struct Stage16RenameIconPerfTranslationTests {
    @Test("Legacy appIconStyle field decodes gracefully while icon selection is delegated to macOS")
    @MainActor
    func testLegacyAppIconStyleBackupDecodesGracefully() throws {
        let suite = "HakuPlay.Stage16.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults, persistenceDebounceSeconds: 0)
        #expect(settings.appIconStyle == .system)
        settings.appIconStyle = .clearDark
        settings.flushPersistence()

        var tl = TranslationSettings()
        let backup = try settings.exportBackupData(edition: "Apple Silicon", appVersion: "0.9.8", translationSettings: tl)

        let suite2 = "HakuPlay.Stage16.Restore.\(UUID().uuidString)"
        let defaults2 = UserDefaults(suiteName: suite2)!
        defer { defaults2.removePersistentDomain(forName: suite2) }
        let restored = AppSettings(defaults: defaults2, persistenceDebounceSeconds: 0)
        _ = try restored.importBackupData(backup, translationSettings: &tl)

        restored.resetGeneralCoreToDefaults(preservingOnboarding: true)
        #expect(restored.appIconStyle == .system)

        // Settings search no longer exposes redundant 6-state icon override (managed by macOS System Settings)
        let hits = SettingsSearchCatalog.search("app icon", includeAdvanced: true)
        #expect(!hits.contains(where: { $0.titleEn == "App Icon Style" }))
    }

    @Test("Stage 1 HIG fixes: local Apple HIG index, dark icon layers, clean sidebars, Help & Dock menu")
    func testStage1HIGAndIconFixes() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

        // 1. Official Apple HIG local reference exists
        let higIndex = try String(contentsOf: root.appendingPathComponent("docs/apple-hig/INDEX.md"), encoding: .utf8)
        #expect(higIndex.contains("app-icons.md"))
        #expect(higIndex.contains("sidebars.md"))
        #expect(higIndex.contains("segmented-controls.md"))

        // 2. Playfolio.icon defines genuine dark-mode hidden-specializations for cards
        let iconJSON = try String(contentsOf: root.appendingPathComponent("Resources/Playfolio.icon/icon.json"), encoding: .utf8)
        #expect(iconJSON.contains("VanillaDark.svg"))
        #expect(iconJSON.contains("CoralDark.svg"))
        #expect(iconJSON.contains("HoneyDark.svg"))
        #expect(iconJSON.contains("hidden-specializations"))

        // 3. Sidebars contain no trailing checkmark icon
        let contentView = try String(contentsOf: root.appendingPathComponent("Sources/HakuPlay/Views/ContentView.swift"), encoding: .utf8)
        if let idx = contentView.range(of: "func sidebarRow") {
            let slice = String(contentView[idx.lowerBound...].prefix(1200))
            #expect(!slice.contains("systemName: \"checkmark\""))
        }
        let settingsView = try String(contentsOf: root.appendingPathComponent("Sources/HakuPlay/Views/SettingsView.swift"), encoding: .utf8)
        if let idx = settingsView.range(of: "func settingsSidebarRow") {
            let slice = String(settingsView[idx.lowerBound...].prefix(1200))
            #expect(!slice.contains("systemName: \"checkmark\""))
        }

        // 4. HakuPlayApp wires real Help menu, Dock menu, and native Picker appearance menu
        let appSwift = try String(contentsOf: root.appendingPathComponent("Sources/HakuPlay/HakuPlayApp.swift"), encoding: .utf8)
        #expect(appSwift.contains("CommandGroup(replacing: .help)"))
        #expect(appSwift.contains("func applicationDockMenu"))
        #expect(appSwift.contains(".pickerStyle(.inline)"))
        #expect(!appSwift.contains("\"✓  \""))
    }

    @Test("GoogleWebTranslator parses clients5 shapes, encodes RFC 3986 form bodies, and chunks long text")
    func testGoogleHelpers() {
        let strData = Data(#""你好世界""#.utf8)
        #expect(GoogleWebTranslator.parseClients5Response(strData) == "你好世界")

        let listData = Data(#"["你好"]"#.utf8)
        #expect(GoogleWebTranslator.parseClients5Response(listData) == "你好")

        let pairData = Data(#"[["你好+世界","ja"]]"#.utf8)
        #expect(GoogleWebTranslator.parseClients5Response(pairData) == "你好+世界")

        let encoded = GoogleWebTranslator.formURLEncode("a+b&c=d?e f")
        #expect(!encoded.contains("+") && !encoded.contains("&") && !encoded.contains(" "))

        let long = Array(repeating: "第一行对白。", count: 600).joined(separator: "\n")
        let chunks = GoogleWebTranslator.chunkText(long, maxChars: 2400)
        #expect(chunks.count > 1)
        #expect(chunks.joined() == long)
    }

    @Test("MicrosoftWebTranslator parses responses and maps language codes cleanly")
    func testMicrosoftHelpers() {
        let json = #"[{"translations":[{"text":"欢迎光临，冒险者！","to":"zh-Hans"}]}]"#
        #expect(MicrosoftWebTranslator.parseResponse(Data(json.utf8)) == "欢迎光临，冒险者！")
        #expect(MicrosoftWebTranslator.parseResponse(Data("[]".utf8)) == nil)

        #expect(TranslationLanguageCode.auto.microsoftCode.isEmpty)
        #expect(TranslationLanguageCode.japanese.microsoftCode == "ja")
        #expect(TranslationLanguageCode.english.microsoftCode == "en")
        #expect(TranslationLanguageCode.korean.microsoftCode == "ko")
        #expect(TranslationLanguageCode.zhHans.microsoftCode == "zh-Hans")
        #expect(TranslationLanguageCode.zhHant.microsoftCode == "zh-Hant")

        #expect(OnlineTranslationEngine.allCases.contains(.microsoftTranslate))
        #expect(OnlineTranslationEngine.microsoftTranslate.localizedShortBadge(.zhHans) == "Microsoft")
    }

    @Test("MicrosoftWebTranslator extracts Bing Translator IG, IID, key, token, and TTL cleanly")
    func testBingSessionParamExtraction() throws {
        let html = """
        <script>var G={IG:"ABCDEF1234567890"};</script>
        <div data-iid="translator.5023"></div>
        <script>var params_AbusePreventionHelper = [1798351186835,"abcd1234tokenvalue",3600000];</script>
        """
        let params = try #require(MicrosoftWebTranslator.extractBingSessionParams(
            html: html,
            finalURL: URL(string: "https://www.bing.com/translator")!,
            cookieHeader: "MUID=123; SRCHD=AF"
        ))
        #expect(params.baseURL.absoluteString == "https://www.bing.com")
        #expect(params.ig == "ABCDEF1234567890")
        #expect(params.iid == "translator.5023")
        #expect(params.key == "1798351186835")
        #expect(params.token == "abcd1234tokenvalue")
        #expect(params.ttlSeconds == 3600)
        #expect(params.cookieHeader == "MUID=123; SRCHD=AF")
        #expect(MicrosoftWebTranslator.extractBingSessionParams(
            html: "<html>empty</html>",
            finalURL: URL(string: "https://www.bing.com/translator")!,
            cookieHeader: ""
        ) == nil)
    }

    @Test("GitHub repository URL defaults to renamed wenkaijie27-rgb/Playfolio")
    func testRenamedRepoURL() {
        #expect(PlayfolioBrand.gitRepoURL.contains("wenkaijie27-rgb/Playfolio"))
    }
}
