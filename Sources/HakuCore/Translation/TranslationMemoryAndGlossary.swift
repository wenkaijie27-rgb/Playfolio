import Foundation

// MARK: - Per-Game Glossary & Proper-Noun Protection

public struct GameGlossaryEntry: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var source: String
    public var target: String
    public var note: String
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        source: String,
        target: String,
        note: String = "",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.source = source
        self.target = target
        self.note = note
        self.isEnabled = isEnabled
    }
}

public enum GlossaryProtection {
    public static func protect(
        text: String,
        entries: [GameGlossaryEntry]
    ) -> (protectedText: String, replacements: [(token: String, target: String)]) {
        let active = entries
            .filter { $0.isEnabled && !$0.source.trimmingCharacters(in: .whitespaces).isEmpty && !$0.target.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.source.count > $1.source.count }
        guard !active.isEmpty, !text.isEmpty else {
            return (text, [])
        }
        var output = text
        var replacements: [(token: String, target: String)] = []
        for entry in active {
            let src = entry.source.trimmingCharacters(in: .whitespaces)
            guard output.contains(src) else { continue }
            let token = "PFTERM\(replacements.count)X"
            output = output.replacingOccurrences(of: src, with: token)
            replacements.append((token: token, target: entry.target.trimmingCharacters(in: .whitespaces)))
        }
        return (output, replacements)
    }

    public static func restore(
        in text: String,
        replacements: [(token: String, target: String)]
    ) -> String {
        guard !replacements.isEmpty else { return text }
        var output = text
        for item in replacements {
            output = output.replacingOccurrences(
                of: item.token,
                with: item.target,
                options: [.caseInsensitive]
            )
        }
        return output
    }

    public static func formatLLMPromptBlock(_ entries: [GameGlossaryEntry]) -> String {
        let active = entries.filter {
            $0.isEnabled
                && !$0.source.trimmingCharacters(in: .whitespaces).isEmpty
                && !$0.target.trimmingCharacters(in: .whitespaces).isEmpty
        }
        guard !active.isEmpty else { return "" }
        let lines = active.prefix(64).map { entry -> String in
            let notePart = entry.note.trimmingCharacters(in: .whitespaces)
            if notePart.isEmpty {
                return "- \(entry.source) => \(entry.target)"
            }
            return "- \(entry.source) => \(entry.target) (\(notePart))"
        }
        return "Mandatory glossary (keep names/terms consistent):\n" + lines.joined(separator: "\n")
    }

    public static func fingerprint(for entries: [GameGlossaryEntry]) -> String {
        let active = entries
            .filter { $0.isEnabled && !$0.source.isEmpty && !$0.target.isEmpty }
            .sorted { $0.source < $1.source }
        guard !active.isEmpty else { return "none" }
        var hash: UInt64 = 14_695_981_039_346_656_037
        for e in active {
            for b in "\(e.source)=\(e.target)|".utf8 {
                hash ^= UInt64(b)
                hash &*= 1_099_511_628_211
            }
        }
        return String(hash, radix: 16)
    }
}

public actor GameGlossaryStore {
    private let rootDirectory: URL
    private var memoryCache: [String: [GameGlossaryEntry]] = [:]

    public init(rootDirectory: URL? = nil) {
        if let rootDirectory {
            self.rootDirectory = rootDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.rootDirectory = appSupport
                .appendingPathComponent("HakuPlay", isDirectory: true)
                .appendingPathComponent("TranslationMemory", isDirectory: true)
                .appendingPathComponent("glossaries", isDirectory: true)
        }
    }

    private func scopeKey(for gameID: UUID?) -> String {
        gameID?.uuidString ?? "global"
    }

    private func fileURL(for key: String) -> URL {
        rootDirectory.appendingPathComponent("\(key).json", isDirectory: false)
    }

    public func entries(for gameID: UUID?) -> [GameGlossaryEntry] {
        let key = scopeKey(for: gameID)
        if let cached = memoryCache[key] { return cached }
        let url = fileURL(for: key)
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([GameGlossaryEntry].self, from: data) else {
            memoryCache[key] = []
            return []
        }
        memoryCache[key] = decoded
        return decoded
    }

    public func mergedActiveEntries(for gameID: UUID?) -> [GameGlossaryEntry] {
        var map: [String: GameGlossaryEntry] = [:]
        for entry in entries(for: nil) where entry.isEnabled {
            map[entry.source] = entry
        }
        if let gameID {
            for entry in entries(for: gameID) where entry.isEnabled {
                map[entry.source] = entry
            }
        }
        return map.values.sorted { $0.source.count > $1.source.count }
    }

    public func saveEntries(_ list: [GameGlossaryEntry], for gameID: UUID?) {
        let key = scopeKey(for: gameID)
        memoryCache[key] = list
        do {
            try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(list)
            try data.write(to: fileURL(for: key), options: .atomic)
        } catch {
            // Keep in-memory state responsive even on read-only path failure.
        }
    }

    public func upsertEntry(
        source: String,
        target: String,
        note: String = "",
        for gameID: UUID?
    ) -> [GameGlossaryEntry] {
        let cleanSrc = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDst = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSrc.isEmpty, !cleanDst.isEmpty else { return entries(for: gameID) }
        var list = entries(for: gameID)
        if let idx = list.firstIndex(where: { $0.source == cleanSrc }) {
            list[idx].target = cleanDst
            list[idx].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            list[idx].isEnabled = true
        } else {
            list.insert(
                GameGlossaryEntry(source: cleanSrc, target: cleanDst, note: note.trimmingCharacters(in: .whitespacesAndNewlines)),
                at: 0
            )
        }
        saveEntries(list, for: gameID)
        return list
    }

    public func importFromLocalizationEntries(_ incoming: [LocalizationGlossaryEntry], for gameID: UUID?) -> Int {
        var list = entries(for: gameID)
        var addedOrUpdated = 0
        for item in incoming {
            let src = item.source.trimmingCharacters(in: .whitespacesAndNewlines)
            let dst = item.target.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !src.isEmpty, !dst.isEmpty else { continue }
            if let idx = list.firstIndex(where: { $0.source == src }) {
                if list[idx].target != dst {
                    list[idx].target = dst
                    addedOrUpdated += 1
                }
            } else {
                list.append(GameGlossaryEntry(source: src, target: dst, note: item.category))
                addedOrUpdated += 1
            }
        }
        if addedOrUpdated > 0 {
            saveEntries(list, for: gameID)
        }
        return addedOrUpdated
    }

    public func exportToLocalizationEntries(for gameID: UUID?) -> [LocalizationGlossaryEntry] {
        entries(for: gameID).filter(\.isEnabled).map { entry in
            LocalizationGlossaryEntry(
                id: "glossary-\(entry.id.uuidString.prefix(8))",
                source: entry.source,
                category: entry.note.isEmpty ? "Glossary" : entry.note,
                target: entry.target
            )
        }
    }
}

// MARK: - Persistent Bounded LRU Translation Cache

public actor PersistentTranslationCache {
    private struct CachePayload: Codable {
        var order: [String]
        var entries: [String: String]
    }

    private let fileURL: URL
    private let maxEntries: Int
    private var entries: [String: String] = [:]
    private var order: [String] = []
    private var loaded = false
    private var isDirty = false
    private var flushTask: Task<Void, Never>?

    public init(fileURL: URL? = nil, maxEntries: Int = 4000) {
        self.maxEntries = max(1, maxEntries)
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.fileURL = appSupport
                .appendingPathComponent("HakuPlay", isDirectory: true)
                .appendingPathComponent("TranslationMemory", isDirectory: true)
                .appendingPathComponent("cache.json", isDirectory: false)
        }
    }

    public static func makeKey(
        engine: OnlineTranslationEngine,
        source: TranslationLanguageCode,
        target: TranslationLanguageCode,
        glossaryFingerprint: String,
        text: String
    ) -> String {
        "\(engine.rawValue)|\(source.rawValue)|\(target.rawValue)|\(glossaryFingerprint)|\(text)"
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? JSONDecoder().decode(CachePayload.self, from: data) else {
            return
        }
        self.entries = payload.entries
        self.order = payload.order.filter { payload.entries[$0] != nil }
    }

    public func lookup(key: String) -> String? {
        loadIfNeeded()
        guard let val = entries[key] else { return nil }
        // True LRU: move accessed key to most-recently-used position.
        if let idx = order.firstIndex(of: key) {
            order.remove(at: idx)
        }
        order.append(key)
        return val
    }

    public func store(key: String, value: String) {
        loadIfNeeded()
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if entries[key] != nil, let idx = order.firstIndex(of: key) {
            order.remove(at: idx)
        }
        order.append(key)
        entries[key] = trimmed
        if order.count > maxEntries {
            let overflow = order.count - maxEntries
            for oldKey in order.prefix(overflow) {
                entries.removeValue(forKey: oldKey)
            }
            order.removeFirst(overflow)
        }
        isDirty = true
        scheduleFlush()
    }

    public func count() -> Int {
        loadIfNeeded()
        return entries.count
    }

    public func clear() {
        loaded = true
        entries.removeAll()
        order.removeAll()
        isDirty = false
        flushTask?.cancel()
        flushTask = nil
        try? FileManager.default.removeItem(at: fileURL)
    }

    public func flushNow() {
        flushTask?.cancel()
        flushTask = nil
        guard isDirty else { return }
        isDirty = false
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(CachePayload(order: order, entries: entries))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Non-fatal persistence failure
        }
    }

    /// Best-effort synchronous flush for `applicationWillTerminate`.
    public nonisolated func flushSync(timeout: TimeInterval = 0.5) {
        let sem = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            await self.flushNow()
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + timeout)
    }

    private func scheduleFlush() {
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await self?.flushNow()
        }
    }
}

// MARK: - LLM Sliding Dialogue Context Buffer

public actor DialogueContextBuffer {
    public struct Turn: Sendable, Equatable {
        public let speaker: String?
        public let original: String
        public let translated: String
    }

    private var turns: [Turn] = []
    private let maxStoredTurns = 24

    public init() {}

    public func append(speaker: String?, original: String, translated: String) {
        let orig = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let trans = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !orig.isEmpty else { return }
        if let last = turns.last, last.original == orig {
            return
        }
        turns.append(Turn(speaker: speaker, original: orig, translated: trans))
        if turns.count > maxStoredTurns {
            turns.removeFirst(turns.count - maxStoredTurns)
        }
    }

    public func formattedContext(maxTurns: Int) -> String? {
        guard maxTurns > 0, !turns.isEmpty else { return nil }
        let slice = turns.suffix(min(maxTurns, 12))
        let lines = slice.map { turn -> String in
            let prefix = (turn.speaker?.isEmpty == false) ? "[\(turn.speaker!)] " : ""
            if turn.translated.isEmpty {
                return "\(prefix)\(turn.original)"
            }
            return "\(prefix)\(turn.original) -> \(turn.translated)"
        }
        return "Recent dialogue context (for pronoun/tone continuity only; translate ONLY the latest input):\n" + lines.joined(separator: "\n")
    }

    public func clear() {
        turns.removeAll()
    }
}

// MARK: - Live Dialogue History Entry

public struct LiveDialogueHistoryEntry: Identifiable, Sendable, Hashable {
    public let id: UUID
    public let timestamp: Date
    public let sourceKind: LiveInputSourceMode
    public let speaker: String?
    public let original: String
    public let translated: String
    public let secondaryTranslated: String?
    public let engineBadge: String
    public let secondaryEngineBadge: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        sourceKind: LiveInputSourceMode,
        speaker: String? = nil,
        original: String,
        translated: String,
        secondaryTranslated: String? = nil,
        engineBadge: String = "",
        secondaryEngineBadge: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.sourceKind = sourceKind
        self.speaker = speaker
        self.original = original
        self.translated = translated
        self.secondaryTranslated = secondaryTranslated
        self.engineBadge = engineBadge
        self.secondaryEngineBadge = secondaryEngineBadge
    }
}
