import Foundation

public enum LiveInputSourceMode: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case windowOCR
    case engineHook
    case clipboard

    public var id: String { rawValue }

    public func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .windowOCR: return L10n.t("窗口 OCR", "Window OCR", lang)
        case .engineHook: return L10n.t("引擎直出", "Engine Hook", lang)
        case .clipboard: return L10n.t("剪贴板", "Clipboard", lang)
        }
    }

    public var systemImage: String {
        switch self {
        case .windowOCR: return "text.viewfinder"
        case .engineHook: return "bolt.horizontal.circle"
        case .clipboard: return "doc.on.clipboard"
        }
    }
}

public struct LiveDialogueEvent: Sendable, Equatable {
    public let gameID: UUID?
    public let gameTitle: String
    public let engineLabel: String
    public let speaker: String?
    public let text: String
    public let timestamp: Date

    public init(
        gameID: UUID? = nil,
        gameTitle: String,
        engineLabel: String,
        speaker: String? = nil,
        text: String,
        timestamp: Date = Date()
    ) {
        self.gameID = gameID
        self.gameTitle = gameTitle
        self.engineLabel = engineLabel
        self.speaker = speaker
        self.text = text
        self.timestamp = timestamp
    }
}

/// Lightweight async JSONL tailer for mkxp-z direct dialogue output.
/// Reads on a background queue and preserves incomplete trailing UTF-8/JSONL lines until `\n` arrives.
public final class LiveDialogueFileTailer: @unchecked Sendable {
    private let fileURL: URL
    private let gameID: UUID
    private let gameTitle: String
    private let engineLabel: String
    private let onEvent: @MainActor (LiveDialogueEvent) -> Void
    private let stateLock = NSLock()
    private var tailTask: Task<Void, Never>?
    private var offset: UInt64 = 0
    private var pendingBytes = Data()

    public init(
        fileURL: URL,
        gameID: UUID,
        gameTitle: String,
        engineLabel: String = "mkxp-z",
        onEvent: @escaping @MainActor (LiveDialogueEvent) -> Void
    ) {
        self.fileURL = fileURL
        self.gameID = gameID
        self.gameTitle = gameTitle
        self.engineLabel = engineLabel
        self.onEvent = onEvent
    }

    public func start() {
        stop()
        stateLock.withLock {
            offset = 0
            pendingBytes.removeAll(keepingCapacity: false)
        }
        let task = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let events = self.pollEvents()
                if !events.isEmpty {
                    let cb = self.onEvent
                    await MainActor.run {
                        for event in events {
                            cb(event)
                        }
                    }
                }
                try? await Task.sleep(for: .milliseconds(160))
            }
        }
        stateLock.withLock { tailTask = task }
    }

    public func stop() {
        let task = stateLock.withLock { () -> Task<Void, Never>? in
            let t = tailTask
            tailTask = nil
            return t
        }
        task?.cancel()
    }

    public func pollOnce() {
        let events = pollEvents()
        guard !events.isEmpty else { return }
        let cb = onEvent
        Task { @MainActor in
            for event in events {
                cb(event)
            }
        }
    }

    public func pollEvents() -> [LiveDialogueEvent] {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let fileSize = (attrs[.size] as? NSNumber)?.uint64Value else {
            return []
        }

        let startOffset: UInt64 = stateLock.withLock {
            if fileSize < offset {
                offset = 0
                pendingBytes.removeAll(keepingCapacity: false)
            }
            return offset
        }

        guard fileSize > startOffset,
              let handle = try? FileHandle(forReadingFrom: fileURL) else {
            return []
        }
        defer { try? handle.close() }

        do {
            try handle.seek(toOffset: startOffset)
            let chunk = try handle.readToEnd() ?? Data()
            guard !chunk.isEmpty else { return [] }

            let completeLines: [Data] = stateLock.withLock {
                offset += UInt64(chunk.count)
                pendingBytes.append(chunk)
                let newline: UInt8 = 0x0A
                var extracted: [Data] = []
                while let nlIndex = pendingBytes.firstIndex(of: newline) {
                    let line = pendingBytes.subdata(in: 0..<nlIndex)
                    extracted.append(line)
                    pendingBytes.removeSubrange(0...nlIndex)
                }
                // Guard against unbounded memory if a non-JSONL file without newlines is written.
                if pendingBytes.count > 256 * 1024 {
                    pendingBytes.removeAll(keepingCapacity: false)
                }
                return extracted
            }

            var events: [LiveDialogueEvent] = []
            for lineData in completeLines {
                guard let raw = String(data: lineData, encoding: .utf8) else { continue }
                let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !line.isEmpty,
                      let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                      let dialogue = obj["text"] as? String else {
                    continue
                }
                let trimmed = dialogue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let speaker = (obj["speaker"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                events.append(LiveDialogueEvent(
                    gameID: gameID,
                    gameTitle: gameTitle,
                    engineLabel: engineLabel,
                    speaker: (speaker?.isEmpty == false) ? speaker : nil,
                    text: trimmed
                ))
            }
            return events
        } catch {
            return []
        }
    }
}
