import AppKit
import Foundation

/// Lightweight clipboard watcher for LunaTranslator-style zero-permission live translation.
/// Runs ONLY while active in Clipboard mode and stops immediately on switch/hide (Gate I1).
@MainActor
public final class ClipboardTextMonitor {
    private var watchTask: Task<Void, Never>?
    private var lastChangeCount: Int = 0
    private var ignoredText: String?
    private let onTextCopied: (String) -> Void

    public init(onTextCopied: @escaping (String) -> Void) {
        self.onTextCopied = onTextCopied
    }

    public var isRunning: Bool {
        watchTask != nil
    }

    public func ignoreNextText(_ text: String) {
        ignoredText = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func start() {
        stop()
        lastChangeCount = NSPasteboard.general.changeCount
        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let self else { break }
                self.pollOnce()
            }
        }
    }

    public func stop() {
        watchTask?.cancel()
        watchTask = nil
    }

    private func pollOnce() {
        let pb = NSPasteboard.general
        let currentCount = pb.changeCount
        guard currentCount != lastChangeCount else { return }
        lastChangeCount = currentCount
        guard let raw = pb.string(forType: .string) else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 4000 else { return }
        if let ignored = ignoredText, ignored == trimmed {
            ignoredText = nil
            return
        }
        onTextCopied(trimmed)
    }
}
