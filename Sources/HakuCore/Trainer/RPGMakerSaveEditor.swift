import Foundation

public enum SaveFormatKind: String, Sendable, Equatable {
    case mvRpgSave
    case mzRmmzSave
    case rgssMarshal

    public func localizedBadge(_ lang: AppLanguage) -> String {
        switch self {
        case .mvRpgSave: return "MV (.rpgsave)"
        case .mzRmmzSave: return "MZ (.rmmzsave)"
        case .rgssMarshal: return "RGSS (Marshal 4.8)"
        }
    }
}

public enum SaveSourceLocation: String, Sendable, Equatable {
    case isolatedSaveDir
    case mkxpDataDir
    case gameFolder
    case customPicked

    public func localizedLabel(_ lang: AppLanguage) -> String {
        switch self {
        case .isolatedSaveDir: return L10n.t("隔离存档目录", "Isolated Saves", lang)
        case .mkxpDataDir: return L10n.t("mkxp-z 存档目录", "mkxp-z Saves", lang)
        case .gameFolder: return L10n.t("游戏原目录", "Game Folder", lang)
        case .customPicked: return L10n.t("手动选择", "Custom File", lang)
        }
    }
}

public struct DiscoveredSaveFile: Identifiable, Sendable, Equatable {
    public var id: String { url.standardizedFileURL.path }
    public let url: URL
    public let displayName: String
    public let format: SaveFormatKind
    public let sourceLocation: SaveSourceLocation
    public let modifiedAt: Date
    public let sizeBytes: Int64
}

public struct EditableSaveActor: Identifiable, Sendable, Equatable {
    public let id: Int
    public var name: String
    public var level: Int64
    public var hp: Int64
    public var mp: Int64
}

public struct EditableSaveSwitch: Identifiable, Sendable, Equatable {
    public let id: Int
    public var name: String
    public var value: Bool
}

public struct EditableSaveVariable: Identifiable, Sendable, Equatable {
    public let id: Int
    public var name: String
    public var value: Int64
}

public struct EditableSaveSummary: Sendable, Equatable {
    public let fileURL: URL
    public let format: SaveFormatKind
    public var gold: Int64
    public var actors: [EditableSaveActor]
    public var switches: [EditableSaveSwitch]
    public var variables: [EditableSaveVariable]
    public var warnings: [String]
}

public struct SaveActorEdit: Sendable, Equatable {
    public var level: Int64?
    public var hp: Int64?
    public var mp: Int64?

    public init(level: Int64? = nil, hp: Int64? = nil, mp: Int64? = nil) {
        self.level = level
        self.hp = hp
        self.mp = mp
    }
}

public struct SaveEditorMutation: Sendable, Equatable {
    public var gold: Int64?
    public var actorEdits: [Int: SaveActorEdit]
    public var switchEdits: [Int: Bool]
    public var variableEdits: [Int: Int64]

    public init(
        gold: Int64? = nil,
        actorEdits: [Int: SaveActorEdit] = [:],
        switchEdits: [Int: Bool] = [:],
        variableEdits: [Int: Int64] = [:]
    ) {
        self.gold = gold
        self.actorEdits = actorEdits
        self.switchEdits = switchEdits
        self.variableEdits = variableEdits
    }

    public var isEmpty: Bool {
        gold == nil && actorEdits.isEmpty && switchEdits.isEmpty && variableEdits.isEmpty
    }
}

public enum RPGMakerSaveEditorError: LocalizedError, Sendable {
    case unsupportedFormat(String)
    case decodeFailed(String)
    case backupFailed(String)
    case verificationFailed(String)
    case missingCoreObjects

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let name):
            return "Unsupported save format: \(name)"
        case .decodeFailed(let detail):
            return "Could not decode save file: \(detail)"
        case .backupFailed(let detail):
            return "Auto-backup failed before save edit (write aborted safely): \(detail)"
        case .verificationFailed(let detail):
            return "Post-write integrity verification failed: \(detail)"
        case .missingCoreObjects:
            return "Save file does not contain recognizable RPG Maker party/switch/variable data."
        }
    }
}

public struct RPGMakerSaveEditor: Sendable {
    private static let supportedExtensions: [String: SaveFormatKind] = [
        "rpgsave": .mvRpgSave,
        "rmmzsave": .mzRmmzSave,
        "rvdata2": .rgssMarshal,
        "rvdata": .rgssMarshal,
        "rxdata": .rgssMarshal
    ]

    public init() {}

    public static func detectFormat(for url: URL) -> SaveFormatKind? {
        supportedExtensions[url.pathExtension.lowercased()]
    }

    public func discoverSaveFiles(
        for game: GameEntry,
        saveManager: SaveManager = SaveManager()
    ) -> [DiscoveredSaveFile] {
        let fm = FileManager.default
        var candidates: [(url: URL, source: SaveSourceLocation)] = []

        let isolatedDir = saveManager.savesRootURL.appendingPathComponent(game.id.uuidString, isDirectory: true)
        candidates.append((isolatedDir, .isolatedSaveDir))
        candidates.append((isolatedDir.appendingPathComponent("save", isDirectory: true), .isolatedSaveDir))

        let mkxpDir = saveManager.baseDirectoryURL.appendingPathComponent(game.id.uuidString, isDirectory: true)
        candidates.append((mkxpDir, .mkxpDataDir))

        candidates.append((game.rootURL.appendingPathComponent("save", isDirectory: true), .gameFolder))
        candidates.append((game.rootURL.appendingPathComponent("www/save", isDirectory: true), .gameFolder))
        candidates.append((game.rootURL, .gameFolder))

        var seenPaths = Set<String>()
        var results: [DiscoveredSaveFile] = []

        for (dir, source) in candidates {
            guard fm.fileExists(atPath: dir.path),
                  let items = try? fm.contentsOfDirectory(
                      at: dir,
                      includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
                      options: [.skipsHiddenFiles]
                  ) else {
                continue
            }
            for item in items {
                let lowerName = item.lastPathComponent.lowercased()
                // Skip RPG Maker MV/MZ config/global metadata files that aren't gameplay slots.
                if lowerName == "config.rpgsave" || lowerName == "global.rpgsave"
                    || lowerName == "config.rmmzsave" || lowerName == "global.rmmzsave" {
                    continue
                }
                guard let format = Self.detectFormat(for: item) else { continue }
                let vals = try? item.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])
                guard vals?.isRegularFile == true else { continue }
                let stdPath = item.standardizedFileURL.path
                guard seenPaths.insert(stdPath).inserted else { continue }
                results.append(DiscoveredSaveFile(
                    url: item.standardizedFileURL,
                    displayName: item.lastPathComponent,
                    format: format,
                    sourceLocation: source,
                    modifiedAt: vals?.contentModificationDate ?? .distantPast,
                    sizeBytes: Int64(vals?.fileSize ?? 0)
                ))
            }
        }

        return results.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    public func loadDatabaseNames(for game: GameEntry, language: AppLanguage = .system) -> (
        switches: [Int: String],
        variables: [Int: String],
        actors: [Int: String],
        warning: String?
    ) {
        let fm = FileManager.default
        if game.engine == .rpgMakerMV || game.engine == .rpgMakerMZ {
            let sysCandidates = [
                game.rootURL.appendingPathComponent("www/data/System.json"),
                game.rootURL.appendingPathComponent("data/System.json")
            ]
            let actorCandidates = [
                game.rootURL.appendingPathComponent("www/data/Actors.json"),
                game.rootURL.appendingPathComponent("data/Actors.json")
            ]
            var swNames: [Int: String] = [:]
            var varNames: [Int: String] = [:]
            var actorNames: [Int: String] = [:]

            if let sysURL = sysCandidates.first(where: { fm.fileExists(atPath: $0.path) }),
               let data = try? Data(contentsOf: sysURL),
               let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                if let switches = obj["switches"] as? [Any] {
                    for (idx, val) in switches.enumerated() where idx > 0 {
                        if let name = val as? String, !name.isEmpty { swNames[idx] = name }
                    }
                }
                if let vars = obj["variables"] as? [Any] {
                    for (idx, val) in vars.enumerated() where idx > 0 {
                        if let name = val as? String, !name.isEmpty { varNames[idx] = name }
                    }
                }
            }
            if let actorURL = actorCandidates.first(where: { fm.fileExists(atPath: $0.path) }),
               let data = try? Data(contentsOf: actorURL),
               let arr = (try? JSONSerialization.jsonObject(with: data)) as? [Any] {
                for (idx, val) in arr.enumerated() where idx > 0 {
                    if let dict = val as? [String: Any], let name = dict["name"] as? String, !name.isEmpty {
                        actorNames[idx] = name
                    }
                }
            }
            return (swNames, varNames, actorNames, nil)
        }

        if game.engine == .rpgMakerRGSS {
            let extCandidates = ["rvdata2", "rvdata", "rxdata"]
            var swNames: [Int: String] = [:]
            var varNames: [Int: String] = [:]
            var actorNames: [Int: String] = [:]
            var foundLoose = false

            for ext in extCandidates {
                let sysURL = game.rootURL.appendingPathComponent("Data/System.\(ext)")
                if fm.fileExists(atPath: sysURL.path),
                   let data = try? Data(contentsOf: sysURL),
                   let doc = try? RubyMarshalCodec.decode(data) {
                    foundLoose = true
                    for iv in doc.ivars(of: doc.root) {
                        if iv.name == "@switches", case .array(let items) = iv.value {
                            for (i, _) in items.enumerated() where i > 0 {
                                if let s = doc.stringValue(at: [iv.index, i]), !s.isEmpty { swNames[i] = s }
                            }
                        } else if iv.name == "@variables", case .array(let items) = iv.value {
                            for (i, _) in items.enumerated() where i > 0 {
                                if let s = doc.stringValue(at: [iv.index, i]), !s.isEmpty { varNames[i] = s }
                            }
                        }
                    }
                    let actorsURL = game.rootURL.appendingPathComponent("Data/Actors.\(ext)")
                    if fm.fileExists(atPath: actorsURL.path),
                       let aData = try? Data(contentsOf: actorsURL),
                       let aDoc = try? RubyMarshalCodec.decode(aData),
                       case .array(let items) = aDoc.root {
                        for (i, node) in items.enumerated() where i > 0 {
                            for aiv in aDoc.ivars(of: node) where aiv.name == "@name" {
                                if let nm = aDoc.stringValue(at: [i, aiv.index]), !nm.isEmpty {
                                    actorNames[i] = nm
                                }
                            }
                        }
                    }
                    break
                }
            }
            let warning = foundLoose ? nil : L10n.t(
                "游戏数据库位于加密封包 (.rgss*a) 中，开关、变量与角色暂按编号显示。",
                "Game database is packed in an encrypted archive (.rgss*a); switch/variable/actor IDs are shown without names.",
                language
            )
            return (swNames, varNames, actorNames, warning)
        }

        return ([:], [:], [:], nil)
    }

    public func inspectSave(at url: URL, game: GameEntry?, language: AppLanguage = .system) throws -> EditableSaveSummary {
        guard let format = Self.detectFormat(for: url) else {
            throw RPGMakerSaveEditorError.unsupportedFormat(url.lastPathComponent)
        }
        let db: (switches: [Int: String], variables: [Int: String], actors: [Int: String], warning: String?) = game.map { loadDatabaseNames(for: $0, language: language) } ?? ([:], [:], [:], nil)
        let rawData = try Data(contentsOf: url)

        var warnings: [String] = []
        if let dbWarn = db.warning { warnings.append(dbWarn) }

        switch format {
        case .mvRpgSave, .mzRmmzSave:
            let jsonObject = try decodeMVMZJSON(data: rawData, format: format)
            guard let party = jsonObject["party"] as? [String: Any] else {
                throw RPGMakerSaveEditorError.missingCoreObjects
            }
            let gold = Int64((party["_gold"] as? NSNumber)?.int64Value ?? 0)

            var actors: [EditableSaveActor] = []
            if let actorsDict = jsonObject["actors"] as? [String: Any],
               let rawActors = actorsDict["_data"] as? [Any] {
                for (idx, item) in rawActors.enumerated() where idx > 0 {
                    guard let dict = item as? [String: Any] else { continue }
                    let actorId = (dict["_actorId"] as? NSNumber)?.intValue ?? idx
                    let rawName = (dict["_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    let name = rawName ?? db.actors[actorId] ?? "Actor #\(actorId)"
                    actors.append(EditableSaveActor(
                        id: actorId,
                        name: name,
                        level: (dict["_level"] as? NSNumber)?.int64Value ?? 1,
                        hp: (dict["_hp"] as? NSNumber)?.int64Value ?? 0,
                        mp: (dict["_mp"] as? NSNumber)?.int64Value ?? 0
                    ))
                }
            }

            var switches: [EditableSaveSwitch] = []
            if let swDict = jsonObject["switches"] as? [String: Any],
               let rawSw = swDict["_data"] as? [Any] {
                let maxId = max(rawSw.count - 1, db.switches.keys.max() ?? 0, 50)
                let capped = min(maxId, 10000)
                for id in 1...capped {
                    let val: Bool = (id < rawSw.count) ? ((rawSw[id] as? Bool) ?? false) : false
                    let name = db.switches[id] ?? ""
                    if !name.isEmpty || val || id <= 50 {
                        switches.append(EditableSaveSwitch(id: id, name: name, value: val))
                    }
                }
            }

            var variables: [EditableSaveVariable] = []
            if let vDict = jsonObject["variables"] as? [String: Any],
               let rawVars = vDict["_data"] as? [Any] {
                let maxId = max(rawVars.count - 1, db.variables.keys.max() ?? 0, 50)
                let capped = min(maxId, 10000)
                for id in 1...capped {
                    let val: Int64 = (id < rawVars.count) ? ((rawVars[id] as? NSNumber)?.int64Value ?? 0) : 0
                    let name = db.variables[id] ?? ""
                    if !name.isEmpty || val != 0 || id <= 50 {
                        variables.append(EditableSaveVariable(id: id, name: name, value: val))
                    }
                }
            }

            return EditableSaveSummary(
                fileURL: url.standardizedFileURL,
                format: format,
                gold: gold,
                actors: actors,
                switches: switches,
                variables: variables,
                warnings: warnings
            )

        case .rgssMarshal:
            let docs = try RubyMarshalCodec.decodeStream(rawData)
            let locator = locateRGSSObjects(in: docs)
            guard let partyLoc = locator.party else {
                throw RPGMakerSaveEditorError.missingCoreObjects
            }
            let partyDoc = docs[partyLoc.docIndex]
            let gold = readFixnum(partyDoc, path: partyLoc.goldPath) ?? 0

            var actors: [EditableSaveActor] = []
            if let actorsLoc = locator.actors {
                let aDoc = docs[actorsLoc.docIndex]
                if case .array(let items) = aDoc.node(at: actorsLoc.dataArrayPath) {
                    for (idx, item) in items.enumerated() where idx > 0 {
                        guard aDoc.className(of: item) != nil else { continue }
                        let ivs = aDoc.ivars(of: item)
                        let actorId = ivs.first(where: { $0.name == "@actor_id" }).flatMap { fixnumValue($0.value) }.map(Int.init) ?? idx
                        let nameIdx = ivs.first(where: { $0.name == "@name" })?.index
                        let rawName = nameIdx.flatMap { aDoc.stringValue(at: actorsLoc.dataArrayPath + [idx, $0]) }
                        let name = (rawName?.isEmpty == false ? rawName : nil) ?? db.actors[actorId] ?? "Actor #\(actorId)"
                        let lv = ivs.first(where: { $0.name == "@level" }).flatMap { fixnumValue($0.value) } ?? 1
                        let hp = ivs.first(where: { $0.name == "@hp" }).flatMap { fixnumValue($0.value) } ?? 0
                        let mp = ivs.first(where: { $0.name == "@mp" || $0.name == "@sp" }).flatMap { fixnumValue($0.value) } ?? 0
                        actors.append(EditableSaveActor(id: actorId, name: name, level: lv, hp: hp, mp: mp))
                    }
                }
            }

            var switches: [EditableSaveSwitch] = []
            if let swLoc = locator.switches {
                let swDoc = docs[swLoc.docIndex]
                if case .array(let items) = swDoc.node(at: swLoc.dataArrayPath) {
                    let maxId = min(max(items.count - 1, db.switches.keys.max() ?? 0, 50), 10000)
                    for id in 1...maxId {
                        let val: Bool = {
                            guard id < items.count, case .bool(let b) = items[id] else { return false }
                            return b
                        }()
                        let name = db.switches[id] ?? ""
                        if !name.isEmpty || val || id <= 50 {
                            switches.append(EditableSaveSwitch(id: id, name: name, value: val))
                        }
                    }
                }
            }

            var variables: [EditableSaveVariable] = []
            if let varLoc = locator.variables {
                let vDoc = docs[varLoc.docIndex]
                if case .array(let items) = vDoc.node(at: varLoc.dataArrayPath) {
                    let maxId = min(max(items.count - 1, db.variables.keys.max() ?? 0, 50), 10000)
                    for id in 1...maxId {
                        let val: Int64 = (id < items.count) ? (fixnumValue(items[id]) ?? 0) : 0
                        let name = db.variables[id] ?? ""
                        if !name.isEmpty || val != 0 || id <= 50 {
                            variables.append(EditableSaveVariable(id: id, name: name, value: val))
                        }
                    }
                }
            }

            return EditableSaveSummary(
                fileURL: url.standardizedFileURL,
                format: format,
                gold: gold,
                actors: actors,
                switches: switches,
                variables: variables,
                warnings: warnings
            )
        }
    }

    /// Creates a mandatory backup, applies mutations atomically, and re-parses the saved file to verify integrity.
    @discardableResult
    public func applyMutations(
        _ mutation: SaveEditorMutation,
        to url: URL,
        game: GameEntry,
        saveManager: SaveManager = SaveManager()
    ) throws -> URL {
        guard let format = Self.detectFormat(for: url) else {
            throw RPGMakerSaveEditorError.unsupportedFormat(url.lastPathComponent)
        }
        let stdURL = url.standardizedFileURL

        // Step 1: Mandatory backup inside Playfolio's isolated save directory (never skip!).
        let backupURL: URL
        do {
            let isolatedSaveDir = try saveManager.saveDirectory(for: game.id)
            let snapshotMgr = SaveSnapshotManager()
            _ = try? snapshotMgr.createSnapshot(in: isolatedSaveDir, label: "Pre-Save-Editor Auto Backup", allowEmpty: false)

            let backupRoot = isolatedSaveDir.appendingPathComponent(".haku_save_editor_backups", isDirectory: true)
            try FileManager.default.createDirectory(at: backupRoot, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let stamp = formatter.string(from: Date())
            backupURL = backupRoot.appendingPathComponent("\(stamp)-\(stdURL.lastPathComponent)")
            if FileManager.default.fileExists(atPath: backupURL.path) {
                try FileManager.default.removeItem(at: backupURL)
            }
            try FileManager.default.copyItem(at: stdURL, to: backupURL)
            guard FileManager.default.fileExists(atPath: backupURL.path) else {
                throw RPGMakerSaveEditorError.backupFailed("Backup file was not created.")
            }
        } catch let err as RPGMakerSaveEditorError {
            throw err
        } catch {
            throw RPGMakerSaveEditorError.backupFailed(error.localizedDescription)
        }

        // Step 2: Mutate in memory and write atomically.
        let originalData = try Data(contentsOf: stdURL)
        let encodedData: Data

        switch format {
        case .mvRpgSave, .mzRmmzSave:
            var jsonObject = try decodeMVMZJSON(data: originalData, format: format)
            if let gold = mutation.gold {
                var party = (jsonObject["party"] as? [String: Any]) ?? [:]
                party["_gold"] = max(0, gold)
                jsonObject["party"] = party
            }
            if !mutation.actorEdits.isEmpty,
               var actorsDict = jsonObject["actors"] as? [String: Any],
               var rawActors = actorsDict["_data"] as? [Any] {
                for idx in 1..<rawActors.count {
                    guard var dict = rawActors[idx] as? [String: Any] else { continue }
                    let actorId = (dict["_actorId"] as? NSNumber)?.intValue ?? idx
                    if let edit = mutation.actorEdits[actorId] {
                        if let lv = edit.level { dict["_level"] = max(1, lv) }
                        if let hp = edit.hp { dict["_hp"] = max(0, hp) }
                        if let mp = edit.mp { dict["_mp"] = max(0, mp) }
                        rawActors[idx] = dict
                    }
                }
                actorsDict["_data"] = rawActors
                jsonObject["actors"] = actorsDict
            }
            if !mutation.switchEdits.isEmpty {
                var swDict = (jsonObject["switches"] as? [String: Any]) ?? [:]
                var rawSw = (swDict["_data"] as? [Any]) ?? []
                for (id, value) in mutation.switchEdits where id >= 1 {
                    if id >= rawSw.count {
                        rawSw.append(contentsOf: repeatElement(NSNull(), count: id - rawSw.count + 1))
                    }
                    rawSw[id] = value
                }
                swDict["_data"] = rawSw
                jsonObject["switches"] = swDict
            }
            if !mutation.variableEdits.isEmpty {
                var vDict = (jsonObject["variables"] as? [String: Any]) ?? [:]
                var rawVars = (vDict["_data"] as? [Any]) ?? []
                for (id, value) in mutation.variableEdits where id >= 1 {
                    if id >= rawVars.count {
                        rawVars.append(contentsOf: repeatElement(NSNull(), count: id - rawVars.count + 1))
                    }
                    rawVars[id] = value
                }
                vDict["_data"] = rawVars
                jsonObject["variables"] = vDict
            }
            encodedData = try encodeMVMZJSON(jsonObject, format: format)

        case .rgssMarshal:
            let docs = try RubyMarshalCodec.decodeStream(originalData)
            let locator = locateRGSSObjects(in: docs)
            guard let partyLoc = locator.party else {
                throw RPGMakerSaveEditorError.missingCoreObjects
            }
            if let gold = mutation.gold {
                docs[partyLoc.docIndex].setFixnum(max(0, gold), at: partyLoc.goldPath)
            }
            if !mutation.actorEdits.isEmpty, let actorsLoc = locator.actors {
                let aDoc = docs[actorsLoc.docIndex]
                if case .array(let items) = aDoc.node(at: actorsLoc.dataArrayPath) {
                    for (idx, item) in items.enumerated() where idx > 0 {
                        let ivs = aDoc.ivars(of: item)
                        let actorId = ivs.first(where: { $0.name == "@actor_id" }).flatMap { fixnumValue($0.value) }.map(Int.init) ?? idx
                        guard let edit = mutation.actorEdits[actorId] else { continue }
                        if let lv = edit.level, let iv = ivs.first(where: { $0.name == "@level" }) {
                            aDoc.setFixnum(max(1, lv), at: actorsLoc.dataArrayPath + [idx, iv.index])
                        }
                        if let hp = edit.hp, let iv = ivs.first(where: { $0.name == "@hp" }) {
                            aDoc.setFixnum(max(0, hp), at: actorsLoc.dataArrayPath + [idx, iv.index])
                        }
                        if let mp = edit.mp, let iv = ivs.first(where: { $0.name == "@mp" || $0.name == "@sp" }) {
                            aDoc.setFixnum(max(0, mp), at: actorsLoc.dataArrayPath + [idx, iv.index])
                        }
                    }
                }
            }
            if !mutation.switchEdits.isEmpty, let swLoc = locator.switches {
                for (id, val) in mutation.switchEdits where id >= 1 {
                    docs[swLoc.docIndex].setArrayElementBool(val, arrayPath: swLoc.dataArrayPath, index: id)
                }
            }
            if !mutation.variableEdits.isEmpty, let varLoc = locator.variables {
                for (id, val) in mutation.variableEdits where id >= 1 {
                    docs[varLoc.docIndex].setArrayElementFixnum(val, arrayPath: varLoc.dataArrayPath, index: id)
                }
            }
            encodedData = RubyMarshalCodec.encodeStream(docs)
        }

        try encodedData.write(to: stdURL, options: .atomic)

        // Step 3: Post-write integrity verification with automatic rollback on failure.
        do {
            _ = try inspectSave(at: stdURL, game: game)
        } catch {
            // Roll back original save file from backup so it is never left corrupted on disk.
            let fm = FileManager.default
            if fm.fileExists(atPath: backupURL.path) {
                if let backupData = try? Data(contentsOf: backupURL) {
                    try? backupData.write(to: stdURL, options: .atomic)
                }
            }
            throw RPGMakerSaveEditorError.verificationFailed(error.localizedDescription)
        }

        return backupURL
    }

    // MARK: - Helpers

    private func decodeMVMZJSON(data: Data, format: SaveFormatKind) throws -> [String: Any] {
        let jsonData: Data
        switch format {
        case .mvRpgSave:
            guard let text = String(data: data, encoding: .utf8),
                  let decompressed = LZStringCodec.decompressFromBase64(text),
                  let raw = decompressed.data(using: .utf8) else {
                throw RPGMakerSaveEditorError.decodeFailed("LZString Base64 decompression failed.")
            }
            jsonData = raw
        case .mzRmmzSave:
            let decompressed = try ZlibCodec.decompress(data)
            jsonData = decompressed
        case .rgssMarshal:
            throw RPGMakerSaveEditorError.unsupportedFormat("rgss")
        }
        guard let obj = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw RPGMakerSaveEditorError.decodeFailed("Root JSON value is not an object.")
        }
        return obj
    }

    private func encodeMVMZJSON(_ object: [String: Any], format: SaveFormatKind) throws -> Data {
        let jsonData = try JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])
        switch format {
        case .mvRpgSave:
            let jsonString = String(decoding: jsonData, as: UTF8.self)
            let b64 = LZStringCodec.compressToBase64(jsonString)
            return Data(b64.utf8)
        case .mzRmmzSave:
            return try ZlibCodec.compress(jsonData)
        case .rgssMarshal:
            throw RPGMakerSaveEditorError.unsupportedFormat("rgss")
        }
    }

    private struct RGSSObjectLocator {
        var party: (docIndex: Int, goldPath: [Int])?
        var actors: (docIndex: Int, dataArrayPath: [Int])?
        var switches: (docIndex: Int, dataArrayPath: [Int])?
        var variables: (docIndex: Int, dataArrayPath: [Int])?
    }

    private func locateRGSSObjects(in docs: [RubyMarshalDocument]) -> RGSSObjectLocator {
        var locator = RGSSObjectLocator()

        func inspectCandidate(docIndex: Int, doc: RubyMarshalDocument, path: [Int], node: RubyMarshalNode) {
            guard let cls = doc.className(of: node) else { return }
            let ivs = doc.ivars(of: node)
            if cls == "Game_Party", locator.party == nil,
               let goldIv = ivs.first(where: { $0.name == "@gold" }) {
                locator.party = (docIndex, path + [goldIv.index])
            } else if cls == "Game_Actors", locator.actors == nil,
                      let dataIv = ivs.first(where: { $0.name == "@data" }) {
                locator.actors = (docIndex, path + [dataIv.index])
            } else if cls == "Game_Switches", locator.switches == nil,
                      let dataIv = ivs.first(where: { $0.name == "@data" }) {
                locator.switches = (docIndex, path + [dataIv.index])
            } else if cls == "Game_Variables", locator.variables == nil,
                      let dataIv = ivs.first(where: { $0.name == "@data" }) {
                locator.variables = (docIndex, path + [dataIv.index])
            }
        }

        for (docIdx, doc) in docs.enumerated() {
            // Case A: XP / VX top-level stream objects
            inspectCandidate(docIndex: docIdx, doc: doc, path: [], node: doc.root)

            // Case B: VX Ace contents Hash ({ :party => Game_Party, :actors => Game_Actors, ... })
            if case .hash(let pairs) = doc.root {
                for (pairIdx, pair) in pairs.enumerated() {
                    let valPath = [pairIdx * 2 + 1]
                    inspectCandidate(docIndex: docIdx, doc: doc, path: valPath, node: pair.1)
                }
            }
        }
        return locator
    }

    private func fixnumValue(_ node: RubyMarshalNode) -> Int64? {
        if case .fixnum(let v) = node { return v }
        return nil
    }

    private func readFixnum(_ doc: RubyMarshalDocument, path: [Int]) -> Int64? {
        guard let node = doc.node(at: path) else { return nil }
        return fixnumValue(node)
    }
}
