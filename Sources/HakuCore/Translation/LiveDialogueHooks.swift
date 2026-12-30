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

/// Lightweight async JSONL tailer for mkxp-z direct dialogue output (stops cleanly when session ends).
@MainActor
public final class LiveDialogueFileTailer {
    private let fileURL: URL
    private let gameID: UUID
    private let gameTitle: String
    private let engineLabel: String
    private let onEvent: (LiveDialogueEvent) -> Void
    private var tailTask: Task<Void, Never>?
    private var offset: UInt64 = 0

    public init(
        fileURL: URL,
        gameID: UUID,
        gameTitle: String,
        engineLabel: String = "mkxp-z",
        onEvent: @escaping (LiveDialogueEvent) -> Void
    ) {
        self.fileURL = fileURL
        self.gameID = gameID
        self.gameTitle = gameTitle
        self.engineLabel = engineLabel
        self.onEvent = onEvent
    }

    public func start() {
        stop()
        offset = 0
        tailTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                self.pollOnce()
                try? await Task.sleep(for: .milliseconds(160))
            }
        }
    }

    public func stop() {
        tailTask?.cancel()
        tailTask = nil
    }

    public func pollOnce() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let fileSize = (attrs[.size] as? NSNumber)?.uint64Value else {
            return
        }
        if fileSize < offset {
            offset = 0
        }
        guard fileSize > offset,
              let handle = try? FileHandle(forReadingFrom: fileURL) else {
            return
        }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: offset)
            let data = try handle.readToEnd() ?? Data()
            offset += UInt64(data.count)
            guard !data.isEmpty,
                  let text = String(data: data, encoding: .utf8) else { return }
            for rawLine in text.components(separatedBy: "\n") {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !line.isEmpty,
                      let lineData = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                      let dialogue = obj["text"] as? String else {
                    continue
                }
                let trimmed = dialogue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let speaker = (obj["speaker"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                onEvent(LiveDialogueEvent(
                    gameID: gameID,
                    gameTitle: gameTitle,
                    engineLabel: engineLabel,
                    speaker: (speaker?.isEmpty == false) ? speaker : nil,
                    text: trimmed
                ))
            }
        } catch {
            // Transient read errors ignored cleanly
        }
    }
}
