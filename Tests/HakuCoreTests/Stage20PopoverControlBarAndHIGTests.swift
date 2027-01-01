import CoreGraphics
import Foundation
import Testing
@testable import HakuCore

@Suite("Stage 20: Popover 9-Widget Trim, Menu Bar Icon, Size Bounds & LLM Copy")
struct Stage20PopoverControlBarAndHIGTests {

    @Test("Active popover library contains exactly 9 core widgets and all presets stay inside it")
    func testActiveWidgetTrimAndPresets() {
        let active = HakuPopoverWidgetID.activeLibraryCases
        #expect(active.count == 9)

        let deprecated: [HakuPopoverWidgetID] = [
            .openLibrary, .upscalerToggle, .runtimeHealth,
            .discoverGames, .importFolder, .importArchive, .quickDropZone
        ]
        for widget in deprecated {
            #expect(widget.isDeprecatedInStudio == true)
            #expect(!active.contains(widget))
        }
        for widget in active {
            #expect(widget.isDeprecatedInStudio == false)
        }
        for preset in HakuPopoverLayoutPreset.allCases {
            #expect(!preset.widgets.isEmpty)
            for widget in preset.widgets {
                #expect(!widget.isDeprecatedInStudio)
            }
        }
    }

    @Test("Legacy persisted popover widget lists sanitize cleanly without breaking Codable decode")
    @MainActor
    func testSanitizedPopoverWidgetsAndMigration() throws {
        let migrated = AppSettings.sanitizedPopoverWidgets([
            .openLibrary, .localOCR, .upscalerToggle, .localOCR, .quickDropZone, .fpsMeter
        ])
        #expect(migrated == [.localOCR, .fpsMeter])

        let allDeprecated = AppSettings.sanitizedPopoverWidgets([.openLibrary, .runtimeHealth, .importFolder])
        #expect(allDeprecated == HakuPopoverLayoutPreset.fullLauncher.widgets)

        let suite = "io.github.hakuplay.stage20.mig.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let legacyBackup = """
        {
          "schemaVersion": 2,
          "appEdition": "Apple Silicon",
          "appVersion": "0.9.8",
          "exportedAt": "2026-12-20T00:00:00Z",
          "settings": {
            "appLanguage": "zh-Hans",
            "hasCompletedOnboarding": true,
            "keepResidentInMenuBar": true,
            "confirmQuitWithRunningGames": true,
            "defaultGameSpeed": 1.0,
            "defaultGameVolume": 1.0,
            "defaultStartMuted": false,
            "autoSnapshotBeforeTrainer": true,
            "autoCheckAppUpdates": true,
            "autoDownloadAppUpdates": true,
            "popoverWidgets": ["openLibrary", "runtimeHealth", "localOCR", "activeSessions"],
            "popoverWidgetSpans": {},
            "popoverCustomWidth": 260,
            "popoverCustomHeight": 240,
            "catalogSources": []
          }
        }
        """
        let settings = AppSettings(defaults: defaults)
        var translation = TranslationSettings()
        _ = try settings.importBackupData(Data(legacyBackup.utf8), translationSettings: &translation)

        #expect(settings.popoverWidgets == [.localOCR, .activeSessions])
        #expect(settings.menuBarIconStyle == .appLogo)
        #expect(settings.showRunningCountInMenuBar == true)
    }

    @Test("Unified popover bounds support 240x220 through 820x900 with 2-to-6 adaptive columns")
    @MainActor
    func testUnifiedPopoverBoundsAndGridColumns() {
        #expect(AppSettings.popoverMinWidth == 240)
        #expect(AppSettings.popoverMaxWidth == 820)
        #expect(AppSettings.popoverMinHeight == 220)
        #expect(AppSettings.popoverMaxHeight == 900)

        #expect(HakuPopoverWidgetSpan.gridColumns(forContentWidth: 240) == 2)
        #expect(HakuPopoverWidgetSpan.gridColumns(forContentWidth: 320) == 3)
        #expect(HakuPopoverWidgetSpan.gridColumns(forContentWidth: 420) == 4)
        #expect(HakuPopoverWidgetSpan.gridColumns(forContentWidth: 540) == 5)
        #expect(HakuPopoverWidgetSpan.gridColumns(forContentWidth: 700) == 6)

        let suite = "io.github.hakuplay.stage20.bounds.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults)
        settings.popoverCustomWidth = 150
        settings.popoverCustomHeight = 120
        #expect(settings.effectivePopoverSize() == CGSize(width: 240, height: 220))

        settings.popoverCustomWidth = 1200
        settings.popoverCustomHeight = 1500
        #expect(settings.effectivePopoverSize() == CGSize(width: 820, height: 900))
    }

    @Test("HakuMenuBarIconStyle and showRunningCountInMenuBar round-trip and reset cleanly")
    @MainActor
    func testMenuBarIconBackupAndReset() throws {
        let suiteA = "io.github.hakuplay.stage20.icon.a.\(UUID().uuidString)"
        let suiteB = "io.github.hakuplay.stage20.icon.b.\(UUID().uuidString)"
        let defA = UserDefaults(suiteName: suiteA)!
        let defB = UserDefaults(suiteName: suiteB)!
        defer {
            defA.removePersistentDomain(forName: suiteA)
            defB.removePersistentDomain(forName: suiteB)
        }

        let src = AppSettings(defaults: defA)
        src.menuBarIconStyle = .minimalDot
        src.showRunningCountInMenuBar = false

        let data = try src.exportBackupData(edition: "Apple Silicon", appVersion: "0.9.8", translationSettings: nil)
        let dst = AppSettings(defaults: defB)
        var trans = TranslationSettings()
        _ = try dst.importBackupData(data, translationSettings: &trans)

        #expect(dst.menuBarIconStyle == .minimalDot)
        #expect(dst.showRunningCountInMenuBar == false)

        dst.resetMenuBarPopoverToDefaults()
        #expect(dst.menuBarIconStyle == .appLogo)
        #expect(dst.showRunningCountInMenuBar == true)
    }

    @Test("Every Menu Bar pin maps back to an active non-deprecated Popover widget")
    func testMenuBarPinReverseMapping() {
        for pin in HakuMenuBarPinID.allCases {
            let mapped = pin.popoverWidgetID
            #expect(!mapped.isDeprecatedInStudio)
            #expect(HakuPopoverWidgetID.activeLibraryCases.contains(mapped))
        }
    }

    @Test("Search catalog exposes menuBarIconStyle/showRunningCountInMenuBar and uses LLM/大模型 copy with ai keyword alias")
    func testSearchCatalogAndLLMCopy() {
        let iconHits = SettingsSearchCatalog.search("菜单栏图标", includeAdvanced: false)
        #expect(iconHits.contains { $0.id == .menuBarIconStyle })

        let countHits = SettingsSearchCatalog.search("角标", includeAdvanced: false)
        #expect(countHits.contains { $0.id == .showRunningCountInMenuBar })

        let aiHits = SettingsSearchCatalog.search("ai", includeAdvanced: false)
        #expect(aiHits.contains { $0.id == .aiPromptStudio })
        #expect(aiHits.contains { $0.id == .aiFixPatchImport })

        let promptItem = SettingsSearchCatalog.allItems.first { $0.id == .aiPromptStudio }!
        #expect(promptItem.titleZh.contains("大模型"))
        #expect(promptItem.titleEn.contains("LLM"))
    }
}
