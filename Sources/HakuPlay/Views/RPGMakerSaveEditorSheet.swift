import AppKit
import HakuCore
import SwiftUI

private enum SaveEditorTab: String, CaseIterable, Identifiable {
    case overview
    case switches
    case variables

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .overview: return L10n.t("金币与角色", "Gold & Actors", lang)
        case .switches: return L10n.t("开关", "Switches", lang)
        case .variables: return L10n.t("变量", "Variables", lang)
        }
    }
}

@MainActor
private final class SaveEditorViewModel: ObservableObject {
    @Published var game: GameEntry
    @Published var discoveredFiles: [DiscoveredSaveFile] = []
    @Published var selectedFileURL: URL?
    @Published var summary: EditableSaveSummary?
    @Published var activeTab: SaveEditorTab = .overview
    @Published var goldDraft: String = "0"
    @Published var actorDrafts: [Int: (level: String, hp: String, mp: String)] = [:]
    @Published var switchEdits: [Int: Bool] = [:]
    @Published var variableDrafts: [Int: String] = [:]
    @Published var variableEdits: [Int: Int64] = [:]
    @Published var searchQuery: String = ""
    @Published var showUnnamed: Bool = false
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var lastBackupURL: URL?
    @Published var statusMessage: String?

    private let editor = RPGMakerSaveEditor()
    private let saveManager: SaveManager

    init(game: GameEntry, saveManager: SaveManager) {
        self.game = game
        self.saveManager = saveManager
    }

    var isDirty: Bool {
        guard let summary else { return false }
        if let g = Int64(goldDraft), g != summary.gold { return true }
        for actor in summary.actors {
            if let d = actorDrafts[actor.id] {
                if let lv = Int64(d.level), lv != actor.level { return true }
                if let hp = Int64(d.hp), hp != actor.hp { return true }
                if let mp = Int64(d.mp), mp != actor.mp { return true }
            }
        }
        if !switchEdits.isEmpty { return true }
        if !variableEdits.isEmpty { return true }
        return false
    }

    func refreshDiscovery(language: AppLanguage) {
        let files = editor.discoverSaveFiles(for: game, saveManager: saveManager)
        discoveredFiles = files
        if let current = selectedFileURL, FileManager.default.fileExists(atPath: current.path) {
            loadFile(current, language: language)
        } else if let first = files.first {
            loadFile(first.url, language: language)
        } else {
            selectedFileURL = nil
            summary = nil
            errorMessage = nil
        }
    }

    func loadFile(_ url: URL, language: AppLanguage) {
        selectedFileURL = url.standardizedFileURL
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        lastBackupURL = nil
        switchEdits = [:]
        variableEdits = [:]

        let targetGame = game
        let ed = editor
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let loaded = try ed.inspectSave(at: url, game: targetGame, language: language)
                await MainActor.run {
                    guard let self else { return }
                    self.summary = loaded
                    self.goldDraft = "\(loaded.gold)"
                    var aDrafts: [Int: (level: String, hp: String, mp: String)] = [:]
                    for actor in loaded.actors {
                        aDrafts[actor.id] = ("\(actor.level)", "\(actor.hp)", "\(actor.mp)")
                    }
                    self.actorDrafts = aDrafts
                    var vDrafts: [Int: String] = [:]
                    for v in loaded.variables {
                        vDrafts[v.id] = "\(v.value)"
                    }
                    self.variableDrafts = vDrafts
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    self.summary = nil
                    self.errorMessage = error.localizedDescription
                    self.isLoading = false
                }
            }
        }
    }

    func saveChanges(lang: AppLanguage) {
        guard let url = selectedFileURL, let summary else { return }
        var mutation = SaveEditorMutation()
        var invalidFields: [String] = []

        let cleanedGold = goldDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanedGold.isEmpty {
            if let parsedGold = Int64(cleanedGold) {
                if parsedGold != summary.gold {
                    mutation.gold = parsedGold
                }
            } else {
                invalidFields.append(L10n.t("金币", "Gold", lang))
            }
        }
        for actor in summary.actors {
            guard let draft = actorDrafts[actor.id] else { continue }
            var edit = SaveActorEdit()
            let lvText = draft.level.trimmingCharacters(in: .whitespacesAndNewlines)
            let hpText = draft.hp.trimmingCharacters(in: .whitespacesAndNewlines)
            let mpText = draft.mp.trimmingCharacters(in: .whitespacesAndNewlines)
            if !lvText.isEmpty {
                if let lv = Int64(lvText) { if lv != actor.level { edit.level = lv } }
                else { invalidFields.append("\(actor.name) Lv") }
            }
            if !hpText.isEmpty {
                if let hp = Int64(hpText) { if hp != actor.hp { edit.hp = hp } }
                else { invalidFields.append("\(actor.name) HP") }
            }
            if !mpText.isEmpty {
                if let mp = Int64(mpText) { if mp != actor.mp { edit.mp = mp } }
                else { invalidFields.append("\(actor.name) MP") }
            }
            if edit.level != nil || edit.hp != nil || edit.mp != nil {
                mutation.actorEdits[actor.id] = edit
            }
        }
        if !invalidFields.isEmpty {
            errorMessage = L10n.t(
                "以下字段必须是整数（请移除逗号或非数字字符）：\(invalidFields.joined(separator: "、"))",
                "The following fields must be valid integers (remove commas or symbols): \(invalidFields.joined(separator: ", "))",
                lang
            )
            return
        }
        mutation.switchEdits = switchEdits
        mutation.variableEdits = variableEdits

        guard !mutation.isEmpty else {
            statusMessage = L10n.t("未检测到待保存的改动。", "No pending changes to save.", lang)
            return
        }

        isLoading = true
        errorMessage = nil
        statusMessage = nil
        let targetGame = game
        let ed = editor
        let sm = saveManager
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let backup = try ed.applyMutations(mutation, to: url, game: targetGame, saveManager: sm)
                let reloaded = try ed.inspectSave(at: url, game: targetGame, language: lang)
                await MainActor.run {
                    guard let self else { return }
                    self.summary = reloaded
                    self.goldDraft = "\(reloaded.gold)"
                    var aDrafts: [Int: (level: String, hp: String, mp: String)] = [:]
                    for actor in reloaded.actors {
                        aDrafts[actor.id] = ("\(actor.level)", "\(actor.hp)", "\(actor.mp)")
                    }
                    self.actorDrafts = aDrafts
                    self.switchEdits = [:]
                    self.variableEdits = [:]
                    var vDrafts: [Int: String] = [:]
                    for v in reloaded.variables {
                        vDrafts[v.id] = "\(v.value)"
                    }
                    self.variableDrafts = vDrafts
                    self.lastBackupURL = backup
                    self.statusMessage = L10n.t("已自动备份并保存修改（已通过二次读回校验）。", "Backed up, saved, and re-verified integrity.", lang)
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    self.errorMessage = error.localizedDescription
                    self.isLoading = false
                }
            }
        }
    }
}

struct RPGMakerSaveEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: SaveEditorViewModel

    init(game: GameEntry, saveManager: SaveManager) {
        _model = StateObject(wrappedValue: SaveEditorViewModel(game: game, saveManager: saveManager))
    }

    private func t(_ zh: String, _ en: String) -> String { appState.t(zh, en) }

    private var rpgMakerGames: [GameEntry] {
        appState.games.filter { $0.engine.isRPGMaker }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("RPG Maker 离线存档编辑器", "RPG Maker Offline Save Editor"))
                        .font(.title3.weight(.semibold))
                    Text("\(model.game.displayTitle) · \(model.game.engine.shortBadge)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if rpgMakerGames.count > 1 {
                    Menu {
                        Picker("", selection: Binding(
                            get: { model.game.id },
                            set: { newID in
                                guard let item = rpgMakerGames.first(where: { $0.id == newID }) else { return }
                                model.game = item
                                model.selectedFileURL = nil
                                model.refreshDiscovery(language: appState.lang)
                            }
                        )) {
                            ForEach(rpgMakerGames) { item in
                                Text(item.displayTitle).tag(item.id)
                            }
                        }
                        .labelsHidden()
                    } label: {
                        Label(t("切换游戏", "Switch Game"), systemImage: "arrow.left.arrow.right")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    model.refreshDiscovery(language: appState.lang)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(t("刷新存档列表", "Refresh save files"))

                Button(t("关闭", "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(16)

            Divider().opacity(0.35)

            // File Selector & Target Path Assurance (Gate E7)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Menu {
                        if model.discoveredFiles.isEmpty {
                            Text(t("未自动发现存档文件", "No save files detected"))
                        } else {
                            ForEach(model.discoveredFiles) { file in
                                let selected = model.selectedFileURL?.path == file.url.path
                                Button {
                                    model.loadFile(file.url, language: appState.lang)
                                } label: {
                                    let title = "\(file.displayName) · \(file.sourceLocation.localizedLabel(appState.lang)) · \(file.format.localizedBadge(appState.lang))"
                                    if selected {
                                        Label(title, systemImage: "checkmark")
                                    } else {
                                        Text(title)
                                    }
                                }
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.fill")
                            Text(model.selectedFileURL?.lastPathComponent ?? t("未选择存档文件", "Select Save File..."))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))

                    Button {
                        pickCustomSaveFile()
                    } label: {
                        Label(t("选择其他存档...", "Browse Save..."), systemImage: "folder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if let fmt = model.summary?.format {
                        Text(fmt.localizedBadge(appState.lang))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.16), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }

                    Spacer()
                }

                if let url = model.selectedFileURL {
                    HStack(spacing: 6) {
                        Image(systemName: "shield.checkmark.fill")
                            .font(.caption2)
                            .foregroundStyle(.green)
                        Text(t("目标文件：\(url.path)（保存前将自动备份至 Playfolio 隔离目录并校验完整性）",
                               "Target: \(url.path) (auto-backed up & re-verified before finalizing)"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.025))

            Divider().opacity(0.35)

            // Errors & Status (Gate C3: strictly separated from data)
            if let error = model.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button(t("重试", "Retry")) {
                        if let u = model.selectedFileURL { model.loadFile(u, language: appState.lang) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.09))
            }

            if let msg = model.statusMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(msg)
                        .font(.caption)
                    Spacer()
                    if let backup = model.lastBackupURL {
                        Button(t("在 Finder 显示备份", "Reveal Backup")) {
                            NSWorkspace.shared.activateFileViewerSelecting([backup])
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.green.opacity(0.09))
            }

            // Main Body
            if model.isLoading {
                Spacer()
                ProgressView(t("正在读取与校验存档...", "Loading & verifying save..."))
                Spacer()
            } else if let summary = model.summary {
                VStack(alignment: .leading, spacing: 10) {
                    if !summary.warnings.isEmpty {
                        ForEach(summary.warnings, id: \.self) { warn in
                            Label(warn, systemImage: "info.circle")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 10) {
                        Picker("", selection: $model.activeTab) {
                            ForEach(SaveEditorTab.allCases) { tab in
                                Text(tab.localizedTitle(appState.lang)).tag(tab)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 340)
                        Spacer()
                        if model.activeTab != .overview {
                            Toggle(t("显示未命名", "Show Unnamed"), isOn: $model.showUnnamed)
                                .toggleStyle(.checkbox)
                                .font(.caption2)
                        }
                    }

                    if model.activeTab != .overview {
                        TextField(t("搜索名称或 ID...", "Search name or ID..."), text: $model.searchQuery)
                            .textFieldStyle(.roundedBorder)
                    }

                    switch model.activeTab {
                    case .overview:
                        overviewTab(summary)
                    case .switches:
                        switchesTab(summary)
                    case .variables:
                        variablesTab(summary)
                    }
                }
                .padding(16)
            } else {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "externaldrive.badge.questionmark")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(t("尚未发现此游戏的 RPG Maker 存档文件", "No RPG Maker save files found for this game yet"))
                        .font(.headline)
                    Text(t("支持 .rpgsave (MV)、.rmmzsave (MZ) 与 .rvdata2 / .rvdata / .rxdata (RGSS)，也覆盖 Micro-Wine 游戏存档。",
                           "Supports .rpgsave (MV), .rmmzsave (MZ), and .rvdata2 / .rvdata / .rxdata (RGSS), including Micro-Wine saves."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        pickCustomSaveFile()
                    } label: {
                        Label(t("手动选择存档文件...", "Choose Save File..."), systemImage: "folder")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(24)
                Spacer()
            }

            Divider().opacity(0.35)

            // Footer
            HStack {
                if model.isDirty {
                    Label(t("有未保存的修改", "Unsaved changes"), systemImage: "circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Text(t("修改后请点击右侧按钮写入（先自动备份）", "Changes are written only when you click Save"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(t("取消", "Cancel")) { dismiss() }
                    .buttonStyle(.bordered)
                Button(t("保存修改（先自动备份）", "Save Changes (Auto-Backup)")) {
                    model.saveChanges(lang: appState.lang)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.summary == nil || !model.isDirty || model.isLoading)
            }
            .padding(16)
        }
        .frame(width: 680, height: 560)
        .preferredColorScheme(appState.settings.appAppearanceMode.colorScheme)
        .onAppear {
            model.refreshDiscovery(language: appState.lang)
        }
        .onChange(of: appState.lang) { _, newLang in
            if let current = model.selectedFileURL {
                model.loadFile(current, language: newLang)
            }
        }
    }

    @ViewBuilder
    private func overviewTab(_ summary: EditableSaveSummary) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text(t("队伍金币 (Gold)", "Party Gold"))
                        .font(.callout.weight(.semibold))
                    Spacer()
                    TextField("0", text: $model.goldDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.callout.monospacedDigit())
                        .frame(width: 140)
                    Button("+100,000") {
                        let cur = Int64(model.goldDraft) ?? summary.gold
                        model.goldDraft = "\(cur + 100_000)"
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(12)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))

                Text(t("角色列表 (\(summary.actors.count))", "Actors (\(summary.actors.count))"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if summary.actors.isEmpty {
                    Text(t("存档中未读取到角色数据。", "No actor entries found in this save."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(summary.actors) { actor in
                        let currentDraft = model.actorDrafts[actor.id] ?? ("\(actor.level)", "\(actor.hp)", "\(actor.mp)")
                        HStack(spacing: 10) {
                            Text("#\(actor.id) \(actor.name)")
                                .font(.callout.weight(.medium))
                                .frame(minWidth: 140, alignment: .leading)
                                .lineLimit(1)
                            Spacer()
                            fieldChip("Lv", text: Binding(
                                get: { model.actorDrafts[actor.id]?.level ?? currentDraft.level },
                                set: { v in
                                    var d = model.actorDrafts[actor.id] ?? currentDraft
                                    d.level = v
                                    model.actorDrafts[actor.id] = d
                                }
                            ))
                            fieldChip("HP", text: Binding(
                                get: { model.actorDrafts[actor.id]?.hp ?? currentDraft.hp },
                                set: { v in
                                    var d = model.actorDrafts[actor.id] ?? currentDraft
                                    d.hp = v
                                    model.actorDrafts[actor.id] = d
                                }
                            ))
                            fieldChip("MP", text: Binding(
                                get: { model.actorDrafts[actor.id]?.mp ?? currentDraft.mp },
                                set: { v in
                                    var d = model.actorDrafts[actor.id] ?? currentDraft
                                    d.mp = v
                                    model.actorDrafts[actor.id] = d
                                }
                            ))
                        }
                        .padding(10)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func switchesTab(_ summary: EditableSaveSummary) -> some View {
        let q = model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = summary.switches.filter { sw in
            let effective = model.switchEdits[sw.id] ?? sw.value
            if !model.showUnnamed && sw.name.isEmpty && !effective { return false }
            if q.isEmpty { return true }
            return sw.name.lowercased().contains(q) || "\(sw.id)".contains(q)
        }
        ScrollView {
            LazyVStack(spacing: 5) {
                ForEach(filtered.prefix(400)) { sw in
                    let effective = model.switchEdits[sw.id] ?? sw.value
                    HStack(spacing: 8) {
                        Text(String(format: "#%03d", sw.id))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(sw.name.isEmpty ? t("(未命名)", "(unnamed)") : sw.name)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { effective },
                            set: { newVal in
                                if newVal == sw.value {
                                    model.switchEdits.removeValue(forKey: sw.id)
                                } else {
                                    model.switchEdits[sw.id] = newVal
                                }
                            }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.mini)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }

    @ViewBuilder
    private func variablesTab(_ summary: EditableSaveSummary) -> some View {
        let q = model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = summary.variables.filter { vr in
            let effective = model.variableEdits[vr.id] ?? vr.value
            if !model.showUnnamed && vr.name.isEmpty && effective == 0 { return false }
            if q.isEmpty { return true }
            return vr.name.lowercased().contains(q) || "\(vr.id)".contains(q)
        }
        ScrollView {
            LazyVStack(spacing: 5) {
                ForEach(filtered.prefix(400)) { vr in
                    HStack(spacing: 8) {
                        Text(String(format: "#%03d", vr.id))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(vr.name.isEmpty ? t("(未命名)", "(unnamed)") : vr.name)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        TextField("0", text: Binding(
                            get: { model.variableDrafts[vr.id] ?? "\(vr.value)" },
                            set: { text in
                                model.variableDrafts[vr.id] = text
                                if let parsed = Int64(text) {
                                    if parsed == vr.value {
                                        model.variableEdits.removeValue(forKey: vr.id)
                                    } else {
                                        model.variableEdits[vr.id] = parsed
                                    }
                                }
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospacedDigit())
                        .frame(width: 96)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }

    @ViewBuilder
    private func fieldChip(_ label: String, text: Binding<String>) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField(label, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.caption.monospacedDigit())
                .frame(width: 64)
        }
    }

    private func pickCustomSaveFile() {
        let panel = NSOpenPanel()
        panel.title = t("选择 RPG Maker 存档文件", "Select RPG Maker Save File")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = t(
            "支持 .rpgsave、.rmmzsave、.rvdata2、.rvdata、.rxdata",
            "Supports .rpgsave, .rmmzsave, .rvdata2, .rvdata, .rxdata"
        )
        FilePanelPresenter.presentOpen(panel) { response, urls in
            guard response == .OK, let url = urls.first else { return }
            model.loadFile(url, language: appState.lang)
        }
    }
}
