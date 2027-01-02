import Foundation

public struct SaveManager: Sendable {
    public let baseDirectoryURL: URL
    public var customRuntimesRootURL: URL?
    public var customGamesRootURL: URL?

    public init(baseDirectoryURL: URL? = nil, customRuntimesRootURL: URL? = nil, customGamesRootURL: URL? = nil) {
        if let baseDirectoryURL {
            self.baseDirectoryURL = baseDirectoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.baseDirectoryURL = appSupport.appendingPathComponent("HakuPlay", isDirectory: true)
        }
        self.customRuntimesRootURL = customRuntimesRootURL
        self.customGamesRootURL = customGamesRootURL
    }

    public var savesRootURL: URL {
        baseDirectoryURL.appendingPathComponent("Saves", isDirectory: true)
    }

    public var configsRootURL: URL {
        baseDirectoryURL.appendingPathComponent("Configs", isDirectory: true)
    }

    public var importedGamesRootURL: URL {
        if let customGamesRootURL {
            return customGamesRootURL.standardizedFileURL
        }
        return baseDirectoryURL.appendingPathComponent("Games", isDirectory: true)
    }

    public func downloadsStagingDirectory(for installRoot: URL? = nil) -> URL {
        let root = (installRoot ?? importedGamesRootURL).standardizedFileURL
        return root.appendingPathComponent(".playfolio-downloads", isDirectory: true)
    }

    public var runtimesRootURL: URL {
        if let customRuntimesRootURL {
            return customRuntimesRootURL.standardizedFileURL
        }
        return baseDirectoryURL.appendingPathComponent("Runtimes", isDirectory: true)
    }

    public var winePrefixesRootURL: URL {
        baseDirectoryURL.appendingPathComponent("WinePrefixes", isDirectory: true)
    }

    public var dxmtRootURL: URL {
        runtimesRootURL.appendingPathComponent("dxmt", isDirectory: true)
    }

    public var diagnosticsRootURL: URL {
        baseDirectoryURL.appendingPathComponent("Diagnostics", isDirectory: true)
    }

    public var backupsRootURL: URL {
        baseDirectoryURL.appendingPathComponent("Backups", isDirectory: true)
    }

    public var translatedGamesRootURL: URL {
        baseDirectoryURL.appendingPathComponent("TranslatedGames", isDirectory: true)
    }

    public var coversRootURL: URL {
        baseDirectoryURL.appendingPathComponent("Covers", isDirectory: true)
    }

    public func saveDirectory(for gameID: UUID) throws -> URL {
        let dir = savesRootURL.appendingPathComponent(gameID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public func configDirectory(for gameID: UUID) throws -> URL {
        let dir = configsRootURL.appendingPathComponent(gameID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public func managedRuntimeDirectory(for backend: RuntimeBackend) throws -> URL {
        let dir = runtimesRootURL.appendingPathComponent(backend.rawValue, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
