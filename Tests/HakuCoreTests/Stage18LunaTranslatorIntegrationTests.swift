import Foundation
import Testing
@testable import HakuCore
@testable import HakuWebRuntime

@Suite("Stage 18 — LunaTranslator Core Integrations (Zero Bundled Models)")
struct Stage18LunaTranslatorIntegrationTests {
    @Test("LiveTextProcessor strips ruby brackets, engine control codes, merges soft breaks, normalizes width, and deduplicates")
    func testLiveTextProcessor() {
        let raw = #"\C[2]{恵麻/えま}さん、｜明日《あした》は\V[1]Ｇ[r]１２３だ！"# + "\nまた来てね[p]"
        let processed = LiveTextProcessor.process(raw)
        #expect(!processed.contains("{"))
        #expect(!processed.contains("《"))
        #expect(!processed.contains("\\C[2]"))
        #expect(!processed.contains("\\V[1]"))
        #expect(!processed.contains("[r]"))
        #expect(!processed.contains("[p]"))
        #expect(processed.contains("恵麻"))
        #expect(processed.contains("明日"))
        #expect(processed.contains("123"))
        #expect(!processed.contains("\n"))

        let noisy = LiveTextProcessor.process("ああああいいいい", options: TextProcessingOptions(deduplicateRepeatedChars: true))
        #expect(noisy == "あい")

        // Custom regex rule
        let custom = LiveTextProcessor.process(
            "HP:999 / MP:50",
            options: TextProcessingOptions(customRules: [TextReplacementRule(pattern: #"\d+"#, replacement: "#", isRegex: true)])
        )
        #expect(custom == "HP:# / MP:#")
    }

    @Test("Levenshtein similarity and typewriter incremental extension detection")
    func testSimilarityAndTypewriterDetection() {
        let exact = LiveTextProcessor.normalizedLevenshteinSimilarity("こんにちは世界", "こんにちは世界")
        #expect(exact == 1.0)
        let close = LiveTextProcessor.normalizedLevenshteinSimilarity("こんにちは、冒険者さん。", "こんにちは、冒険者さん!")
        #expect(close > 0.88)
        let diff = LiveTextProcessor.normalizedLevenshteinSimilarity("おはよう", "さようなら")
        #expect(diff < 0.5)

        #expect(LiveTextProcessor.isIncrementalTypewriterExtension(previous: "よろしく", current: "よろしくお願いします"))
        #expect(!LiveTextProcessor.isIncrementalTypewriterExtension(previous: "おはよう", current: "こんにちは"))
    }

    @Test("GlossaryProtection shields proper nouns, restores targets, and persists per-game overrides")
    func testGlossaryProtectionAndStore() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("playfolio-glossary-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = GameGlossaryStore(rootDirectory: tmp)
        let gameID = UUID()

        _ = await store.upsertEntry(source: "アリス", target: "爱丽丝（全局）", for: nil)
        _ = await store.upsertEntry(source: "アリス", target: "爱丽丝", note: "主角", for: gameID)
        _ = await store.upsertEntry(source: "星屑の村", target: "星屑村", for: gameID)

        let merged = await store.mergedActiveEntries(for: gameID)
        #expect(merged.count == 2)
        #expect(merged.first(where: { $0.source == "アリス" })?.target == "爱丽丝")

        let shielded = GlossaryProtection.protect(text: "アリスは星屑の村に着いた。", entries: merged)
        #expect(!shielded.protectedText.contains("アリス"))
        #expect(!shielded.protectedText.contains("星屑の村"))
        let restored = GlossaryProtection.restore(in: "Translated \(shielded.protectedText)", replacements: shielded.replacements)
        #expect(restored.contains("爱丽丝"))
        #expect(restored.contains("星屑村"))

        let promptBlock = GlossaryProtection.formatLLMPromptBlock(merged)
        #expect(promptBlock.contains("アリス => 爱丽丝"))
        #expect(promptBlock.contains("主角"))
    }

    @Test("PersistentTranslationCache stores, reloads from disk, and clears cleanly")
    func testPersistentTranslationCache() async {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("playfolio-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let file = tmpDir.appendingPathComponent("cache.json")

        let cache = PersistentTranslationCache(fileURL: file, maxEntries: 500)
        let key = PersistentTranslationCache.makeKey(engine: .appleNative, source: .japanese, target: .zhHans, glossaryFingerprint: "none", text: "こんにちは")
        await cache.store(key: key, value: "你好")
        await cache.flushNow()
        #expect(await cache.count() == 1)

        let reloaded = PersistentTranslationCache(fileURL: file, maxEntries: 500)
        #expect(await reloaded.lookup(key: key) == "你好")

        await reloaded.clear()
        #expect(await reloaded.count() == 0)
    }

    @Test("DialogueContextBuffer maintains bounded sliding context")
    func testDialogueContextBuffer() async {
        let buf = DialogueContextBuffer()
        await buf.append(speaker: "Alice", original: "おはよう", translated: "早上好")
        await buf.append(speaker: "Bob", original: "今日は晴れだ", translated: "今天晴天")
        let ctx = await buf.formattedContext(maxTurns: 2)
        #expect(ctx != nil)
        #expect(ctx?.contains("[Alice] おはよう -> 早上好") == true)
        #expect(ctx?.contains("[Bob] 今日は晴れだ -> 今天晴天") == true)
        await buf.clear()
        #expect(await buf.formattedContext(maxTurns: 2) == nil)
    }

    @Test("RGSSDialogueHookGenerator passes real ruby -c syntax check and emits valid JSONL")
    func testRGSSDialogueHookRubySyntaxAndRuntime() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("playfolio-rgss-hook-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let written = try RGSSDialogueHookGenerator.writeScript(to: tmp)

        let syntax = Process()
        syntax.executableURL = URL(fileURLWithPath: "/usr/bin/ruby")
        syntax.arguments = ["-c", written.scriptURL.path]
        let outPipe = Pipe()
        syntax.standardOutput = outPipe
        syntax.standardError = outPipe
        try syntax.run()
        syntax.waitUntilExit()
        #expect(syntax.terminationStatus == 0)

        // Execute emit test with real Ruby
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/usr/bin/ruby")
        run.arguments = [
            "-e",
            "load ARGV[0]; PlayfolioDialogueHook.emit(\"こんにちは\\n世界\", \"アリス\")",
            written.scriptURL.path
        ]
        var env = ProcessInfo.processInfo.environment
        env[RGSSDialogueHookGenerator.logPathEnvKey] = written.logURL.path
        run.environment = env
        try run.run()
        run.waitUntilExit()
        #expect(run.terminationStatus == 0)

        let jsonl = try String(contentsOf: written.logURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let data = try #require(jsonl.data(using: .utf8))
        let parsed = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(parsed["speaker"] as? String == "アリス")
        #expect((parsed["text"] as? String)?.contains("こんにちは") == true)
    }

    @Test("NativeTextAnalyzer tokenizes Japanese text with Hiragana furigana")
    func testNativeJapaneseTokenization() {
        let tokens = NativeTextAnalyzer.tokenize("冒険者の村", language: .japanese, includeJapaneseFurigana: true)
        #expect(!tokens.isEmpty)
        let wordTokens = tokens.filter(\.isWord)
        #expect(!wordTokens.isEmpty)
        #expect(wordTokens.contains(where: { ($0.reading ?? "").isEmpty == false }))
    }

    @Test("NodeShimScript includes hakuDialogue bridge and TranslationSettings decodes legacy payloads")
    func testNodeShimDialogueHookAndSettingsCompat() throws {
        let shim = NodeShimScript.buildDocumentStartScript(initialTranslationEnabled: false)
        #expect(shim.contains("hakuDialogue"))
        #expect(shim.contains("emitHakuDialogue"))
        #expect(shim.contains("speakerName"))

        // Legacy v1/v2 JSON without Stage 2 fields decodes seamlessly with sensible defaults
        let legacyJSON = Data(#"{"engine":"appleNative","sourceLanguage":"auto","targetLanguageCode":"zhHans","settingsSchemaVersion":2}"#.utf8)
        let decoded = try JSONDecoder().decode(TranslationSettings.self, from: legacyJSON)
        #expect(decoded.enablePersistentCache == true)
        #expect(decoded.llmContextWindowSize == 6)
        #expect(decoded.textProcessing.stripRubyBrackets == true)
        #expect(decoded.secondaryComparisonEngine == nil)
        #expect(decoded.defaultInputSourceMode == .windowOCR)

        // New Stage 2 search entries are discoverable in Chinese and English
        #expect(SettingsSearchCatalog.search("缓存", includeAdvanced: false).contains(where: { $0.id == .textProcessingAndMemory }))
        #expect(SettingsSearchCatalog.search("tts", includeAdvanced: false).contains(where: { $0.id == .languageLearningAndTTS }))
        #expect(SettingsSearchCatalog.search("假名", includeAdvanced: false).contains(where: { $0.id == .languageLearningAndTTS }))
    }
}
