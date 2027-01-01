import Foundation
import Testing
@testable import HakuCore

@Suite("Stage 21: Foolproof LLM Troubleshooter Prompts & Tolerant Safe Patch Codec")
struct Stage21TroubleshooterPolishTests {

    @Test("All prompt templates provide plain-language Chinese and English guidance metadata")
    func testTemplatePlainLanguageMetadata() {
        for template in AIDiagnosticPromptTemplate.allCases {
            for lang in [AppLanguage.zhHans, AppLanguage.en] {
                #expect(!template.shortTitle(lang).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(!template.whoIsItFor(lang).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(!template.whatItIncludes(lang).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(!template.nextStepHint(lang).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    @Test("Guide Me prompt embeds exact engine-scoped schema cheat-sheet and respects English language")
    func testGuideMePromptCheatSheetAndLocalization() {
        let wineGame = GameEntry(title: "Wine Sample", rootPath: "/tmp/wine", engine: .windowsNative, preferredBackend: .microWine)
        let wineCtx = AIDiagnosticContext(
            game: wineGame,
            appVersion: "0.9.8",
            appBuild: "45",
            diagnosticsRootPath: "/tmp/diag",
            runtimesRootPath: "/tmp/runtimes",
            savesRootPath: "/tmp/saves",
            language: .zhHans
        )
        let wineRes = AIDiagnosticPromptBuilder.build(template: .guideMe, context: wineCtx)
        #expect(wineRes.prompt.contains("wineGraphicsBackend"))
        #expect(wineRes.prompt.contains("wined3d"))
        #expect(wineRes.prompt.contains("playfolio-fix.json"))
        #expect(wineRes.prompt.contains("schemaVersion"))
        #expect(wineRes.prompt.contains("读取剪贴板并预览修复"))

        let webGame = GameEntry(title: "MV Sample", rootPath: "/tmp/mv", engine: .rpgMakerMV, preferredBackend: .wkWebView)
        let webCtx = AIDiagnosticContext(
            game: webGame,
            appVersion: "0.9.8",
            appBuild: "45",
            diagnosticsRootPath: "/tmp/diag",
            runtimesRootPath: "/tmp/runtimes",
            savesRootPath: "/tmp/saves",
            language: .en
        )
        let webRes = AIDiagnosticPromptBuilder.build(template: .guideMe, context: webCtx)
        #expect(webRes.prompt.contains("enableMissingImageGuard"))
        #expect(webRes.prompt.contains("enableAudioSiblingFallback"))
        #expect(webRes.prompt.contains("Read Clipboard & Preview Fix"))
        #expect(webRes.prompt.contains("guide me step by step in plain English"))
    }

    @Test("AIFixPatchCodec normalizes safe enum aliases and rejects incompatible backends cleanly")
    func testTolerantEnumNormalizationAndEngineGuard() throws {
        let wineGame = GameEntry(
            title: "Arena Test",
            rootPath: "/tmp/arena",
            engine: .windowsNative,
            preferredBackend: .microWine
        )
        let replyWithAliases = """
        Here is the suggested patch:
        ```json
        {
          "schemaVersion": 1,
          "targetGameID": "\(wineGame.id.uuidString)",
          "summary": "Use WineD3D and Japanese locale",
          "rationale": "Avoids DXMT shader crash on this title",
          "gameChanges": {
            "preferredBackend": "microwine",
            "wineGraphicsBackend": "WineD3D",
            "wineLocale": "ja_JP",
            "textEncoding": "shift-jis",
            "wineWindowsVersion": "Windows 7"
          }
        }
        ```
        """
        let preview = try AIFixPatchCodec.parseAndPreview(rawInput: replyWithAliases, games: [wineGame])
        #expect(preview.rejectedFields.isEmpty)
        let applied = AIFixPatchCodec.apply(preview: preview, to: wineGame)
        #expect(applied.preferredBackend == .microWine)
        #expect(applied.wineConfig?.graphicsBackend == .wined3d)
        #expect(applied.localePreset == .jaJP)
        #expect(applied.encodingPreference == .shiftJIS)
        #expect(applied.wineConfig?.windowsVersion == .win7)

        // Incompatible backend switch must be stripped safely rather than crashing or corrupting config.
        let incompatibleReply = """
        ```json
        {
          "schemaVersion": 1,
          "targetGameID": "\(wineGame.id.uuidString)",
          "gameChanges": {
            "preferredBackend": "easyRPG"
          }
        }
        ```
        """
        let incompatPreview = try AIFixPatchCodec.parseAndPreview(rawInput: incompatibleReply, games: [wineGame])
        #expect(incompatPreview.rejectedFields.contains { $0.contains("easyRPG") })
        #expect(incompatPreview.diffs.isEmpty)
        let afterIncompat = AIFixPatchCodec.apply(preview: incompatPreview, to: wineGame)
        #expect(afterIncompat.preferredBackend == .microWine)

        // Missing JSON error returns friendly bilingual actionable copy.
        let zhMsg = AIFixPatchError.unparseableJSONObject.localizedMessage(.zhHans)
        let enMsg = AIFixPatchError.unparseableJSONObject.localizedMessage(.en)
        #expect(zhMsg.contains("playfolio-fix.json"))
        #expect(enMsg.contains("playfolio-fix.json"))
    }
}
