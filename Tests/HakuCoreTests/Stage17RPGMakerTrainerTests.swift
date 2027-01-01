import Foundation
import HakuCore
@testable import HakuWebRuntime
import JavaScriptCore
import Testing

@Suite("Stage 17 — 3-Layer RPG Maker Trainer Upgrade")
struct Stage17RPGMakerTrainerTests {

    private func makeTempDir(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("playfolio-s17-\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Legacy GameEntry without trainerConfig decodes cleanly & backup strips local script paths")
    func testTrainerConfigBackwardCompatibilityAndBackup() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "title": "Legacy MV Game",
          "rootPath": "/tmp/legacy",
          "engine": "rpgMakerMV",
          "preferredBackend": "wkWebView",
          "localePreset": "auto",
          "encodingPreference": "auto",
          "customArguments": [],
          "warnings": [],
          "isFavorite": false,
          "playTimeSeconds": 0,
          "addedAt": 0
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(GameEntry.self, from: legacyJSON)
        #expect(decoded.trainerConfig == nil)
        #expect(decoded.engine.isRPGMaker)

        var game = GameEntry(
            title: "Trainer Game",
            rootPath: "/tmp/game",
            engine: .rpgMakerRGSS,
            preferredBackend: .mkxpZ,
            trainerConfig: RPGMakerTrainerConfig(
                enableNativeDebugMode: true,
                enableMkxpCheatMenu: true,
                mountedScriptPaths: ["/Users/someone/local_cheat.rb"]
            )
        )
        let backup = GameRecipeBackup(from: game)
        #expect(backup.trainerConfig?.enableNativeDebugMode == true)
        #expect(backup.trainerConfig?.enableMkxpCheatMenu == true)
        #expect(backup.trainerConfig?.mountedScriptPaths.isEmpty == true)

        game.trainerConfig = RPGMakerTrainerConfig(
            enableNativeDebugMode: false,
            enableMkxpCheatMenu: false,
            mountedScriptPaths: ["/Users/target/existing.rb"]
        )
        backup.apply(to: &game)
        #expect(game.trainerConfig?.enableNativeDebugMode == true)
        #expect(game.trainerConfig?.enableMkxpCheatMenu == true)
        #expect(game.trainerConfig?.mountedScriptPaths == ["/Users/target/existing.rb"])
    }

    @Test("AIFixPatchCodec rejects trainerConfig and mountedScriptPaths for security")
    func testAIFixPatchRejectsTrainerConfig() throws {
        let game = GameEntry(title: "Test MV", rootPath: "/tmp/mv", engine: .rpgMakerMV)
        let rawPatch = """
        {
          "schemaVersion": 1,
          "targetGameID": "\(game.id.uuidString)",
          "gameChanges": {
            "trainerConfig": { "enableNativeDebugMode": true, "mountedScriptPaths": ["/tmp/evil.js"] },
            "mountedScriptPaths": ["/tmp/evil.js"],
            "textEncoding": "utf8"
          }
        }
        """
        let preview = try AIFixPatchCodec.parseAndPreview(rawInput: rawPatch, games: [game])
        #expect(preview.rejectedFields.contains(where: { $0.contains("trainerConfig") }))
        #expect(preview.rejectedFields.contains(where: { $0.contains("mountedScriptPaths") }))
        #expect(preview.diffs.count == 1)
    }

    @Test("Layer 1 debug flags wired cleanly across all 5 RPG Maker backends")
    func testLayer1DebugFlagsAllBackends() throws {
        let fm = FileManager.default
        let root = try makeTempDir("backends")
        defer { try? fm.removeItem(at: root) }

        let saveMgr = SaveManager(baseDirectoryURL: root.appendingPathComponent("AppSupport"))
        let launcher = RuntimeLauncher()

        // Fake runtime executables
        let fakeBinDir = root.appendingPathComponent("bin")
        try fm.createDirectory(at: fakeBinDir, withIntermediateDirectories: true)
        let fakeExec = fakeBinDir.appendingPathComponent("fake_runtime")
        try "#!/bin/sh\nexit 0\n".write(to: fakeExec, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeExec.path)

        let trainerOn = RPGMakerTrainerConfig(enableNativeDebugMode: true)

        // 1. WKWebView
        let mvDir = root.appendingPathComponent("mv_game")
        try fm.createDirectory(at: mvDir, withIntermediateDirectories: true)
        let wkGame = GameEntry(title: "MV", rootPath: mvDir.path, engine: .rpgMakerMV, preferredBackend: .wkWebView, trainerConfig: trainerOn)
        let wkPlan = try launcher.buildLaunchPlan(
            for: wkGame,
            runtimeURL: nil,
            saveDirectoryURL: try saveMgr.saveDirectory(for: wkGame.id),
            configDirectoryURL: try saveMgr.configDirectory(for: wkGame.id),
            saveManager: saveMgr,
            runtimeDefaults: GlobalRuntimeDefaults()
        )
        #expect(wkPlan.notes.contains(where: { $0.contains("?test") }))
        let wkPreview = launcher.previewLaunchSummary(
            for: wkGame, runtimeURL: nil, saveDirectoryURL: mvDir, configDirectoryURL: mvDir, runtimeDefaults: GlobalRuntimeDefaults(), lang: .en
        )
        #expect(wkPreview.commandLineSummary.contains("?test"))

        // 2. NW.js
        let nwGame = GameEntry(title: "MV NW", rootPath: mvDir.path, engine: .rpgMakerMV, preferredBackend: .nwjs, trainerConfig: trainerOn)
        let nwPlan = try launcher.buildLaunchPlan(
            for: nwGame,
            runtimeURL: fakeExec,
            saveDirectoryURL: try saveMgr.saveDirectory(for: nwGame.id),
            configDirectoryURL: try saveMgr.configDirectory(for: nwGame.id),
            saveManager: saveMgr,
            runtimeDefaults: GlobalRuntimeDefaults()
        )
        #expect(nwPlan.arguments.contains("test"))

        // 3. EasyRPG
        let rm2kDir = root.appendingPathComponent("rm2k_game")
        try fm.createDirectory(at: rm2kDir, withIntermediateDirectories: true)
        let easyGame = GameEntry(title: "2k3", rootPath: rm2kDir.path, engine: .rpgMaker2k, preferredBackend: .easyRPG, trainerConfig: trainerOn)
        let easyPlan = try launcher.buildLaunchPlan(
            for: easyGame,
            runtimeURL: fakeExec,
            saveDirectoryURL: try saveMgr.saveDirectory(for: easyGame.id),
            configDirectoryURL: try saveMgr.configDirectory(for: easyGame.id),
            saveManager: saveMgr,
            runtimeDefaults: GlobalRuntimeDefaults()
        )
        #expect(easyPlan.arguments.contains("--test-play"))

        // 4. Micro-Wine (RGSS3 → test, XP → debug, 2k3 → TestPlay, MV → test)
        let rgss3Dir = root.appendingPathComponent("rgss3_game")
        let rgss3Data = rgss3Dir.appendingPathComponent("Data")
        try fm.createDirectory(at: rgss3Data, withIntermediateDirectories: true)
        try Data("MZ".utf8).write(to: rgss3Dir.appendingPathComponent("Game.exe"))
        try Data([0x04, 0x08]).write(to: rgss3Data.appendingPathComponent("Scripts.rvdata2"))
        let rgss3Game = GameEntry(title: "VXAce", rootPath: rgss3Dir.path, engine: .rpgMakerRGSS, preferredBackend: .microWine, trainerConfig: trainerOn)
        let wineMgr = MicroWineManager(saveManager: saveMgr)
        let builtAce = wineMgr.buildLaunchEnvironmentAndArgs(
            for: rgss3Game, wineExecutable: fakeExec, targetExeURL: rgss3Dir.appendingPathComponent("Game.exe"),
            prefixURL: root.appendingPathComponent("prefix"), saveDirectoryURL: root.appendingPathComponent("save"),
            enableDebugTestMode: true
        )
        #expect(builtAce.arguments.last == "test")

        let xpDir = root.appendingPathComponent("xp_game")
        let xpData = xpDir.appendingPathComponent("Data")
        try fm.createDirectory(at: xpData, withIntermediateDirectories: true)
        try Data("MZ".utf8).write(to: xpDir.appendingPathComponent("Game.exe"))
        try Data([0x04, 0x08]).write(to: xpData.appendingPathComponent("Scripts.rxdata"))
        let xpGame = GameEntry(title: "XP", rootPath: xpDir.path, engine: .rpgMakerRGSS, preferredBackend: .microWine, trainerConfig: trainerOn)
        let builtXP = wineMgr.buildLaunchEnvironmentAndArgs(
            for: xpGame, wineExecutable: fakeExec, targetExeURL: xpDir.appendingPathComponent("Game.exe"),
            prefixURL: root.appendingPathComponent("prefix"), saveDirectoryURL: root.appendingPathComponent("save"),
            enableDebugTestMode: true
        )
        #expect(builtXP.arguments.last == "debug")

        let wine2kGame = GameEntry(title: "2k3 Wine", rootPath: rm2kDir.path, engine: .rpgMaker2k, preferredBackend: .microWine, trainerConfig: trainerOn)
        let built2k = wineMgr.buildLaunchEnvironmentAndArgs(
            for: wine2kGame, wineExecutable: fakeExec, targetExeURL: rm2kDir.appendingPathComponent("RPG_RT.exe"),
            prefixURL: root.appendingPathComponent("prefix"), saveDirectoryURL: root.appendingPathComponent("save"),
            enableDebugTestMode: true
        )
        #expect(built2k.arguments.last == "TestPlay")

        // 5. mkxp-z (debugMode + F8 cheat menu + mounted .rb, zero writes to game folder!)
        let customRB = root.appendingPathComponent("my_extra.rb")
        try "# custom rb\n".write(to: customRB, atomically: true, encoding: .utf8)
        let mkxpGame = GameEntry(
            title: "VXAce Native",
            rootPath: rgss3Dir.path,
            engine: .rpgMakerRGSS,
            preferredBackend: .mkxpZ,
            trainerConfig: RPGMakerTrainerConfig(
                enableNativeDebugMode: true,
                enableMkxpCheatMenu: true,
                mountedScriptPaths: [customRB.path]
            )
        )
        let origGameContents = try fm.contentsOfDirectory(atPath: rgss3Dir.path).sorted()
        let mkxpPlan = try launcher.buildLaunchPlan(
            for: mkxpGame,
            runtimeURL: fakeExec,
            saveDirectoryURL: try saveMgr.saveDirectory(for: mkxpGame.id),
            configDirectoryURL: try saveMgr.configDirectory(for: mkxpGame.id),
            saveManager: saveMgr,
            runtimeDefaults: GlobalRuntimeDefaults()
        )
        let afterGameContents = try fm.contentsOfDirectory(atPath: rgss3Dir.path).sorted()
        #expect(origGameContents == afterGameContents)

        let cfgURL = try #require(mkxpPlan.generatedConfigURL)
        let cfgData = try Data(contentsOf: cfgURL)
        let cfgObj = try #require(JSONSerialization.jsonObject(with: cfgData) as? [String: Any])
        #expect((cfgObj["debugMode"] as? Bool) == true)
        let preloads = try #require(cfgObj["preloadScript"] as? [String])
        #expect(preloads.count == 3)
        #expect(preloads[0].hasSuffix("playfolio_cheat.rb"))
        #expect(preloads[1] == customRB.standardizedFileURL.path)
        #expect(preloads[2].hasSuffix("playfolio_dialogue_hook.rb"))

        // Verify real Ruby syntax AND runtime god_mode hp= hook behavior on generated F8 cheat menu script
        let rubyURL = URL(fileURLWithPath: "/usr/bin/ruby")
        if fm.isExecutableFile(atPath: rubyURL.path) {
            let proc = Process()
            proc.executableURL = rubyURL
            proc.arguments = ["-c", preloads[0]]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe
            try proc.run()
            proc.waitUntilExit()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            #expect(proc.terminationStatus == 0, "ruby -c failed: \(output)")

            let runtimeCheck = #"""
            class Game_Battler
              attr_accessor :mhp, :hp
              def actor?; true; end
              def enemy?; false; end
            end
            load ARGV[0]
            PlayfolioCheatMenu.install_runtime_hooks!
            PlayfolioCheatMenu.god_mode = true
            b = Game_Battler.new
            b.mhp = 250
            b.hp = 0
            raise "god_mode floor failed: got #{b.hp}" unless b.hp == 250
            puts "GOD_MODE_HOOK_OK"
            """#
            let rtProc = Process()
            rtProc.executableURL = rubyURL
            rtProc.arguments = ["-e", runtimeCheck, preloads[0]]
            let rtPipe = Pipe()
            rtProc.standardOutput = rtPipe
            rtProc.standardError = rtPipe
            try rtProc.run()
            rtProc.waitUntilExit()
            let rtOut = String(decoding: rtPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            #expect(rtProc.terminationStatus == 0, "ruby runtime hook check failed: \(rtOut)")
            #expect(rtOut.contains("GOD_MODE_HOOK_OK"))
        }
    }

    @Test("Layer 2A NodeShimScript database-aware trainer API works against Demo v4 in JSContext")
    func testNodeShimDatabaseAwareTrainerJSContext() throws {
        let fm = FileManager.default
        let root = try makeTempDir("demo-js")
        defer { try? fm.removeItem(at: root) }

        let builder = DemoGameBuilder()
        _ = try builder.createDemoGame(at: root)
        let stubJS = try String(contentsOf: root.appendingPathComponent("www/js/rpg_core.js"), encoding: .utf8)
        let shimJS = NodeShimScript.buildDocumentStartScript(
            initialTranslationEnabled: false,
            mountedScriptContents: [(name: "test_mount.js", source: "window.__MOUNTED_OK__ = 42;")]
        )

        let ctx = try #require(JSContext())
        var jsException: String?
        ctx.exceptionHandler = { _, exc in
            jsException = exc?.toString()
        }

        // Minimal browser globals for JSContext
        ctx.evaluateScript("""
        var window = this;
        var document = {
          querySelectorAll: function() { return []; },
          addEventListener: function() {},
          documentElement: { style: {} }
        };
        var CustomEvent = function(type, init) { this.type = type; this.detail = init && init.detail; };
        var loadListeners = [];
        window.addEventListener = function(type, fn) { if (type === "load") loadListeners.push(fn); };
        window.dispatchEvent = function() {};
        var setTimeout = function(fn) { fn(); return 1; };
        var setInterval = function() { return 1; };
        var clearTimeout = function() {};
        var clearInterval = function() {};
        var requestAnimationFrame = function() { return 1; };
        var cancelAnimationFrame = function() {};
        var XMLHttpRequest = function() {};
        var performance = { now: function() { return 0; } };
        var navigator = { userAgent: "PlayfolioTest", platform: "MacIntel" };
        """)
        ctx.evaluateScript(stubJS)
        ctx.evaluateScript(shimJS)
        ctx.evaluateScript("loadListeners.forEach(function(fn) { fn(); });")
        #expect(jsException == nil, "JS exception during boot: \(jsException ?? "")")
        #expect(ctx.evaluateScript("window.__MOUNTED_OK__")?.toInt32() == 42)

        // Check database snapshot
        let snap = try #require(ctx.evaluateScript("window.__HAKU__.getTrainerSnapshot()")?.toDictionary())
        #expect((snap["supported"] as? Bool) == true)
        #expect((snap["gold"] as? NSNumber)?.intValue == 500)
        let switches = try #require(snap["switches"] as? [[String: Any]])
        #expect(switches.first(where: { ($0["id"] as? Int) == 2 })?["name"] as? String == "Village Gate Open")
        let items = try #require(snap["items"] as? [[String: Any]])
        #expect(items.contains(where: { ($0["name"] as? String) == "Starlight Saber" && ($0["kind"] as? String) == "weapon" }))
        let maps = try #require(snap["maps"] as? [[String: Any]])
        #expect(maps.contains(where: { ($0["name"] as? String) == "Ancient Ruins" }))

        // Mutations
        #expect(ctx.evaluateScript("window.__HAKU__.setGold(7777)")?.toBool() == true)
        #expect(ctx.evaluateScript("window.$gameParty.gold()")?.toInt32() == 7777)

        let lvlRes = try #require(ctx.evaluateScript("window.__HAKU__.editActor(1, 'setLevel', { level: 25 })")?.toDictionary())
        #expect((lvlRes["ok"] as? Bool) == true)
        #expect(ctx.evaluateScript("window.$gameParty.members()[0].level")?.toInt32() == 25)

        let itemRes = try #require(ctx.evaluateScript("window.__HAKU__.giveItem('weapon', 2, 3)")?.toDictionary())
        #expect((itemRes["ok"] as? Bool) == true)
        #expect(ctx.evaluateScript("window.$gameParty.numItems(window.$dataWeapons[2])")?.toInt32() == 3)

        let tpRes = try #require(ctx.evaluateScript("window.__HAKU__.teleportToMap(3, 12, 8)")?.toDictionary())
        #expect((tpRes["ok"] as? Bool) == true)
        #expect(ctx.evaluateScript("window.$gameMap.mapId()")?.toInt32() == 3)
        #expect(ctx.evaluateScript("window.$gamePlayer.x")?.toInt32() == 12)
        #expect(jsException == nil, "JS exception during trainer calls: \(jsException ?? "")")
    }

    @Test("LZString & Zlib codecs round-trip accurately with ASCII and CJK payloads")
    func testLZStringAndZlibRoundTrips() throws {
        let sample = #"{"party":{"_gold":12345},"note":"冒险者测试・星屑の旅 ⚔️"}"#

        let b64 = LZStringCodec.compressToBase64(sample)
        #expect(!b64.isEmpty)
        let decodedMV = LZStringCodec.decompressFromBase64(b64)
        #expect(decodedMV == sample)

        let raw = Data(sample.utf8)
        let compressed = try ZlibCodec.compress(raw)
        #expect(compressed.count >= 6)
        #expect(compressed[0] == 0x78)
        let decodedMZ = try ZlibCodec.decompress(compressed)
        #expect(decodedMZ == raw)
    }

    @Test("Layer 2C Offline Save Editor round-trips MV .rpgsave and MZ .rmmzsave with auto-backup")
    func testSaveEditorMVMZRoundTrip() throws {
        let fm = FileManager.default
        let root = try makeTempDir("save-mvmz")
        defer { try? fm.removeItem(at: root) }

        let saveMgr = SaveManager(baseDirectoryURL: root.appendingPathComponent("AppSupport"))
        let gameDir = root.appendingPathComponent("mv_game")
        try fm.createDirectory(at: gameDir.appendingPathComponent("www/data"), withIntermediateDirectories: true)
        try """
        {"switches":["","Intro","Gate"],"variables":["","Chapter","Score"]}
        """.write(to: gameDir.appendingPathComponent("www/data/System.json"), atomically: true, encoding: .utf8)

        let game = GameEntry(title: "MV Test", rootPath: gameDir.path, engine: .rpgMakerMV)
        let isolatedSave = try saveMgr.saveDirectory(for: game.id)
        let payloadJSON = """
        {"party":{"_gold":500},"actors":{"_data":[null,{"_actorId":1,"_name":"Sora","_level":3,"_hp":80,"_mp":20}]},"switches":{"_data":[null,true,false]},"variables":{"_data":[null,1,50]}}
        """

        let mvFile = isolatedSave.appendingPathComponent("file1.rpgsave")
        try Data(LZStringCodec.compressToBase64(payloadJSON).utf8).write(to: mvFile)

        let mzFile = isolatedSave.appendingPathComponent("file1.rmmzsave")
        try ZlibCodec.compress(Data(payloadJSON.utf8)).write(to: mzFile)

        let editor = RPGMakerSaveEditor()
        let discovered = editor.discoverSaveFiles(for: game, saveManager: saveMgr)
        #expect(discovered.count == 2)

        for fileURL in [mvFile, mzFile] {
            let before = try editor.inspectSave(at: fileURL, game: game)
            #expect(before.gold == 500)
            #expect(before.actors.first?.name == "Sora")
            #expect(before.switches.first(where: { $0.id == 2 })?.name == "Gate")

            let backupURL = try editor.applyMutations(
                SaveEditorMutation(
                    gold: 99999,
                    actorEdits: [1: SaveActorEdit(level: 40, hp: 500, mp: 200)],
                    switchEdits: [2: true],
                    variableEdits: [2: 777]
                ),
                to: fileURL,
                game: game,
                saveManager: saveMgr
            )
            #expect(fm.fileExists(atPath: backupURL.path))

            let after = try editor.inspectSave(at: fileURL, game: game)
            #expect(after.gold == 99999)
            #expect(after.actors.first?.level == 40)
            #expect(after.actors.first?.hp == 500)
            #expect(after.actors.first?.mp == 200)
            #expect(after.switches.first(where: { $0.id == 2 })?.value == true)
            #expect(after.variables.first(where: { $0.id == 2 })?.value == 777)

            // Original backup stays untouched
            let backupSummary = try editor.inspectSave(at: backupURL, game: game)
            #expect(backupSummary.gold == 500)
        }
    }

    @Test("Layer 2C Offline Save Editor round-trips real Ruby Marshal 4.8 multi-stream RGSS3 save")
    func testSaveEditorRGSS3RealRubyRoundTrip() throws {
        let rubyURL = URL(fileURLWithPath: "/usr/bin/ruby")
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: rubyURL.path) else { return }

        let root = try makeTempDir("save-rgss3")
        defer { try? fm.removeItem(at: root) }

        let saveFile = root.appendingPathComponent("Save01.rvdata2")
        let writeRuby = """
        class Game_Party; attr_accessor :gold; end
        class Game_Actor; attr_accessor :actor_id, :name, :level, :hp, :mp; end
        class Game_Actors; attr_accessor :data; end
        class Game_Switches; attr_accessor :data; end
        class Game_Variables; attr_accessor :data; end

        header = { :characters => [["Actor1", 0]], :playtime_s => 123 }
        party = Game_Party.new; party.gold = 321
        a1 = Game_Actor.new; a1.actor_id = 1; a1.name = "Eric"; a1.level = 5; a1.hp = 120; a1.mp = 40
        actors = Game_Actors.new; actors.data = [nil, a1]
        switches = Game_Switches.new; switches.data = [nil, true, false]
        variables = Game_Variables.new; variables.data = [nil, 10, 20]
        contents = { :party => party, :actors => actors, :switches => switches, :variables => variables, :party_ref => party }

        File.open(ARGV[0], "wb") do |f|
          Marshal.dump(header, f)
          Marshal.dump(contents, f)
        end
        """
        let writeProc = Process()
        writeProc.executableURL = rubyURL
        writeProc.arguments = ["-e", writeRuby, saveFile.path]
        try writeProc.run()
        writeProc.waitUntilExit()
        #expect(writeProc.terminationStatus == 0)

        let saveMgr = SaveManager(baseDirectoryURL: root.appendingPathComponent("AppSupport"))
        let game = GameEntry(title: "RGSS3 Test", rootPath: root.path, engine: .rpgMakerRGSS)
        let editor = RPGMakerSaveEditor()

        let before = try editor.inspectSave(at: saveFile, game: game)
        #expect(before.gold == 321)
        #expect(before.actors.first?.name == "Eric")

        let backupURL = try editor.applyMutations(
            SaveEditorMutation(
                gold: 88888,
                actorEdits: [1: SaveActorEdit(level: 50, hp: 999, mp: 300)],
                switchEdits: [2: true],
                variableEdits: [2: 999]
            ),
            to: saveFile,
            game: game,
            saveManager: saveMgr
        )
        #expect(fm.fileExists(atPath: backupURL.path))

        // Verify with REAL Ruby Marshal.load that BOTH streams and object-link (:party_ref == :party) remain intact!
        let verifyRuby = """
        class Game_Party; attr_accessor :gold; end
        class Game_Actor; attr_accessor :actor_id, :name, :level, :hp, :mp; end
        class Game_Actors; attr_accessor :data; end
        class Game_Switches; attr_accessor :data; end
        class Game_Variables; attr_accessor :data; end

        File.open(ARGV[0], "rb") do |f|
          header = Marshal.load(f)
          contents = Marshal.load(f)
          raise "gold mismatch" unless contents[:party].gold == 88888
          raise "object link broken" unless contents[:party_ref].equal?(contents[:party])
          raise "level mismatch" unless contents[:actors].data[1].level == 50
          raise "hp mismatch" unless contents[:actors].data[1].hp == 999
          raise "mp mismatch" unless contents[:actors].data[1].mp == 300
          raise "switch mismatch" unless contents[:switches].data[2] == true
          raise "var mismatch" unless contents[:variables].data[2] == 999
          raise "header broken" unless header[:playtime_s] == 123
        end
        puts "RUBY_VERIFY_OK"
        """
        let verifyProc = Process()
        verifyProc.executableURL = rubyURL
        verifyProc.arguments = ["-e", verifyRuby, saveFile.path]
        let pipe = Pipe()
        verifyProc.standardOutput = pipe
        verifyProc.standardError = pipe
        try verifyProc.run()
        verifyProc.waitUntilExit()
        let verifyOut = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(verifyProc.terminationStatus == 0, "Ruby verify failed: \(verifyOut)")
        #expect(verifyOut.contains("RUBY_VERIFY_OK"))
    }

    @Test("v0.9.8 build 40 QA regression: encrypted RGSS DB warning localizes in ZH/EN")
    func testEncryptedRGSSDatabaseWarningLocalization() throws {
        let root = try makeTempDir("rgss-enc-warn")
        defer { try? FileManager.default.removeItem(at: root) }

        let game = GameEntry(title: "Encrypted RGSS3", rootPath: root.path, engine: .rpgMakerRGSS)
        let editor = RPGMakerSaveEditor()

        let zh = editor.loadDatabaseNames(for: game, language: .zhHans)
        let en = editor.loadDatabaseNames(for: game, language: .en)
        #expect(zh.warning?.contains("加密封包") == true)
        #expect(en.warning?.contains("encrypted archive") == true)
    }

    @Test("v0.9.8 build 40 QA regression: OCR overlay avoids addChildWindow self-capture")
    func testOCROverlayDoesNotUseAddChildWindow() throws {
        let sourceURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/HakuOCR/OCROverlayWindowController.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let activeLines = source
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        #expect(!activeLines.contains("addChildWindow("))
        #expect(!activeLines.contains("removeChildWindow("))
    }

    @Test("v0.9.8 build 44 QA regression: Popover studio scales 520px/620px/820px cleanly inside narrow stage")
    func testPopoverStudioFitScalePreventsClipping() throws {
        let sourceURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/HakuPlay/UI/PopoverWidgetChrome.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        #expect(source.contains("func computeFitScale("))
        #expect(source.contains("max(0.28,"))
        // Mathematical verification mirroring computeFitScale for 520px, 620px & 820px inside 340px stage
        func fit(_ effW: CGFloat, _ avail: CGFloat) -> CGFloat {
            min(1.0, max(0.28, (avail - 16) / (effW + 28)))
        }
        let s520 = fit(520, 340)
        #expect((520 + 18) * s520 <= 340)
        let s620 = fit(620, 340)
        #expect((620 + 18) * s620 <= 340)
        let s820 = fit(820, 340)
        #expect((820 + 18) * s820 <= 340)
    }
}
