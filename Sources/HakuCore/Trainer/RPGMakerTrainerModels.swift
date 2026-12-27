import Foundation

public struct RPGMakerTrainerConfig: Codable, Sendable, Hashable {
    public var enableNativeDebugMode: Bool
    public var enableMkxpCheatMenu: Bool
    public var mountedScriptPaths: [String]

    public init(
        enableNativeDebugMode: Bool = false,
        enableMkxpCheatMenu: Bool = false,
        mountedScriptPaths: [String] = []
    ) {
        self.enableNativeDebugMode = enableNativeDebugMode
        self.enableMkxpCheatMenu = enableMkxpCheatMenu
        self.mountedScriptPaths = mountedScriptPaths
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.enableNativeDebugMode = try c.decodeIfPresent(Bool.self, forKey: .enableNativeDebugMode) ?? false
        self.enableMkxpCheatMenu = try c.decodeIfPresent(Bool.self, forKey: .enableMkxpCheatMenu) ?? false
        self.mountedScriptPaths = try c.decodeIfPresent([String].self, forKey: .mountedScriptPaths) ?? []
    }

    public var isEmpty: Bool {
        !enableNativeDebugMode && !enableMkxpCheatMenu && mountedScriptPaths.isEmpty
    }

    /// Returns a machine-portable copy for backup export, stripping local `mountedScriptPaths`.
    public func portableCopyForBackup() -> RPGMakerTrainerConfig? {
        guard enableNativeDebugMode || enableMkxpCheatMenu else { return nil }
        return RPGMakerTrainerConfig(
            enableNativeDebugMode: enableNativeDebugMode,
            enableMkxpCheatMenu: enableMkxpCheatMenu,
            mountedScriptPaths: []
        )
    }
}

public enum RPGMakerTrainerScriptError: LocalizedError, Sendable {
    case unsupportedExtension(expected: String, actual: String)
    case sourceMissing(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedExtension(let expected, let actual):
            return "Unsupported trainer script extension '.\(actual)' (expected '.\(expected)')."
        case .sourceMissing(let path):
            return "Trainer script not found: \(path)"
        }
    }
}

public enum RPGMakerTrainerScriptStore {
    public static let folderName = "trainer_scripts"

    public static func managedScriptsDirectory(
        for gameID: UUID,
        saveManager: SaveManager = SaveManager()
    ) throws -> URL {
        let dir = try saveManager.configDirectory(for: gameID)
            .appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.standardizedFileURL
    }

    /// Imports a copy of a third-party trainer script into `Configs/<gameID>/trainer_scripts/`.
    /// Never mutates the source file or original game directory.
    public static func importScript(
        from sourceURL: URL,
        for gameID: UUID,
        expectedExtension: String,
        saveManager: SaveManager = SaveManager()
    ) throws -> URL {
        let fm = FileManager.default
        let stdSource = sourceURL.standardizedFileURL
        guard fm.fileExists(atPath: stdSource.path) else {
            throw RPGMakerTrainerScriptError.sourceMissing(stdSource.path)
        }
        let expected = expectedExtension.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let actual = stdSource.pathExtension.lowercased()
        guard actual == expected else {
            throw RPGMakerTrainerScriptError.unsupportedExtension(expected: expected, actual: actual)
        }

        let targetDir = try managedScriptsDirectory(for: gameID, saveManager: saveManager)
        let rawBase = stdSource.deletingPathExtension().lastPathComponent
        let sanitizedBase = sanitizeFilename(rawBase.isEmpty ? "trainer_script" : rawBase)
        var candidate = targetDir.appendingPathComponent("\(sanitizedBase).\(expected)")
        var suffix = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = targetDir.appendingPathComponent("\(sanitizedBase)-\(suffix).\(expected)")
            suffix += 1
        }

        try fm.copyItem(at: stdSource, to: candidate)
        return candidate.standardizedFileURL
    }

    /// Deletes a script ONLY if it resides inside this game's managed `trainer_scripts/` directory.
    public static func removeManagedScriptIfOwned(
        path: String,
        for gameID: UUID,
        saveManager: SaveManager = SaveManager()
    ) {
        let fm = FileManager.default
        guard let dir = try? managedScriptsDirectory(for: gameID, saveManager: saveManager) else { return }
        let target = URL(fileURLWithPath: path).standardizedFileURL
        guard target.path.hasPrefix(dir.path + "/") else { return }
        try? fm.removeItem(at: target)
    }

    private static func sanitizeFilename(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-."))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let collapsed = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "._-"))
        return collapsed.isEmpty ? "trainer_script" : String(collapsed.prefix(80))
    }
}
