import AppKit
import HakuCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
private final class AITroubleshooterViewModel: ObservableObject {
    @Published var selectedGameID: UUID?
    @Published var selectedSessionID: UUID?
    @Published var includeLog: Bool = true
    @Published var selectedSymptoms: Set<DiagnosticSymptom> = []
    @Published var userDescription: String = ""
    @Published var selectedTemplate: AIDiagnosticPromptTemplate = .guideMe
    @Published var viewingLogSession: StoredDiagnosticSession?
    @Published var pendingDeleteSession: StoredDiagnosticSession?
    @Published var showingPatchSheet: Bool = false
    @Published var rawPatchText: String = ""
    @Published var patchPreview: AIFixPatchPreview?
    @Published var patchError: String?

    // Cached off-main-thread log data so typing never triggers disk I/O in body.
    @Published var cachedSessionID: UUID?
    @Published var cachedLogText: String = ""
    @Published var cachedErrors: [String] = []
    @Published var isLoadingSessionLog: Bool = false
    @Published var copiedFeedbackActive: Bool = false
    @Published var showRawPromptPreview: Bool = false

    private var logLoadTask: Task<Void, Never>?
    private var copiedResetTask: Task<Void, Never>?

    func loadSessionIfNeeded(_ session: StoredDiagnosticSession?, force: Bool = false) {
        let targetID = session?.id
        if !force && targetID == cachedSessionID {
            return
        }
        logLoadTask?.cancel()
        cachedSessionID = targetID
        cachedLogText = ""
        cachedErrors = []

        guard let session else {
            isLoadingSessionLog = false
            return
        }
        let logURL = session.runtimeLogURL
        let errURL = session.errorsURL
        isLoadingSessionLog = true
        logLoadTask = Task.detached(priority: .userInitiated) { [weak self] in
            let logText: String = {
                guard let data = try? Data(contentsOf: logURL), !data.isEmpty else { return "" }
                return String(decoding: data.suffix(120_000), as: UTF8.self)
            }()
            let errs: [String] = {
                guard let data = try? Data(contentsOf: errURL),
                      let decoded = try? JSONDecoder().decode([String].self, from: data) else { return [] }
                return decoded
            }()
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.cachedSessionID == targetID else { return }
                self.cachedLogText = logText
                self.cachedErrors = errs
                self.isLoadingSessionLog = false
            }
        }
    }

    func flashCopiedFeedback() {
        copiedResetTask?.cancel()
        copiedFeedbackActive = true
        copiedResetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.copiedFeedbackActive = false
            }
        }
    }

    deinit {
        logLoadTask?.cancel()
        copiedResetTask?.cancel()
    }
}

/// Player-focused AI Troubleshooter in the Main Window.
/// Zero developer settings (MCP, --cli, local repo path, retention) live here.
struct AITroubleshooterView: View {
    @Environment(AppState.self) private var appState
    @StateObject private var vm = AITroubleshooterViewModel()

    private var lang: AppLanguage { appState.settings.appLanguage }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    private var gameChoices: [TroubleshooterGameGroup] {
        TroubleshooterGameGroup.build(
            games: appState.games,
            sessions: appState.recentDiagnosticSessions
        )
    }

    private var activeGameChoice: TroubleshooterGameGroup? {
        if let id = vm.selectedGameID,
           let matched = gameChoices.first(where: { $0.id == id }) {
            return matched
        }
        return gameChoices.first
    }

    private var selectedGameEntry: GameEntry? {
        guard let id = activeGameChoice?.id else { return nil }
        return appState.games.first(where: { $0.id == id })
    }

    private var sessionsForSelectedGame: [StoredDiagnosticSession] {
        guard let choice = activeGameChoice else { return [] }
        return appState.recentDiagnosticSessions
            .filter { choice.matchedGameIDs.contains($0.manifest.gameID) }
            .sorted { $0.manifest.startedAt > $1.manifest.startedAt }
    }

    private var selectedSession: StoredDiagnosticSession? {
        guard vm.includeLog else { return nil }
        let list = sessionsForSelectedGame
        if let id = vm.selectedSessionID,
           let matched = list.first(where: { $0.id == id }) {
            return matched
        }
        return list.first
    }

    private var orderedSymptoms: [DiagnosticSymptom] {
        DiagnosticSymptom.allCases.filter { vm.selectedSymptoms.contains($0) }
    }

    var body: some View {
        let currentSession = selectedSession
        let promptResult = appState.buildAIDiagnosticPrompt(
            template: vm.selectedTemplate,
            game: selectedGameEntry,
            session: currentSession,
            liveLogs: vm.cachedSessionID == currentSession?.id ? vm.cachedLogText : "",
            filteredErrors: vm.cachedSessionID == currentSession?.id ? vm.cachedErrors : [],
            userSymptoms: orderedSymptoms,
            userDescription: vm.userDescription,
            allowFallbackToLatestSession: false
        )

        VStack(alignment: .leading, spacing: 14) {
            if let proposal = appState.pendingMCPFixProposal {
                pendingProposalBanner(proposal)
            }

            // Plain-language intro & 4-step visual guide
            overviewBanner

            // Step 1: Pick Game (deduplicated) + Pick Specific Run Log
            gameAndLogCard

            // Step 2: Tell the LLM What Went Wrong
            userSymptomsCard

            // Step 3: Pick Audience, Read Plain Explanation & Copy Prompt
            promptStudioCard(promptResult: promptResult)

            // Step 4: One-Click Safe Fix Import
            applyFixCard
        }
        .onAppear {
            appState.refreshDiagnosticSessions()
            consumePendingJumpTarget()
            if vm.selectedGameID == nil {
                vm.selectedGameID = gameChoices.first?.id
            }
            vm.loadSessionIfNeeded(selectedSession, force: true)
        }
        .onChange(of: selectedSession?.id) { _, _ in
            vm.loadSessionIfNeeded(selectedSession)
        }
        .onChange(of: appState.pendingTroubleshooterGameID) { _, _ in
            consumePendingJumpTarget()
            vm.loadSessionIfNeeded(selectedSession, force: true)
        }
        .sheet(isPresented: $vm.showingPatchSheet) {
            patchImportSheet
        }
        .sheet(item: $vm.viewingLogSession) { session in
            StoredLogPreviewSheet(session: session)
        }
        .confirmationDialog(
            t("删除此条运行日志？", "Delete This Run Log?"),
            isPresented: Binding(
                get: { vm.pendingDeleteSession != nil },
                set: { if !$0 { vm.pendingDeleteSession = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = vm.pendingDeleteSession {
                Button(t("删除日志（不影响游戏与存档）", "Delete Log (Keep Game & Saves)"), role: .destructive) {
                    let wasSelected = (vm.selectedSessionID == target.id)
                    appState.deleteDiagnosticSession(target)
                    if wasSelected {
                        vm.selectedSessionID = nil
                    }
                    vm.pendingDeleteSession = nil
                }
                Button(t("取消", "Cancel"), role: .cancel) {
                    vm.pendingDeleteSession = nil
                }
            }
        } message: {
            if let target = vm.pendingDeleteSession {
                Text(t(
                    "将删除「\(target.manifest.gameTitle)」于 \(target.formattedExactTimestamp()) 的日志（\(RuntimeStorageManager.formatBytes(target.logFileSizeBytes))）。",
                    "Removes the log for \"\(target.manifest.gameTitle)\" from \(target.formattedExactTimestamp()) (\(RuntimeStorageManager.formatBytes(target.logFileSizeBytes)))."
                ))
            }
        }
    }

    // MARK: - Intro Banner (4-Step Guide)

    private var overviewBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lifepreserver.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(t("游戏遇到问题？4 步让大模型帮你排查", "Game Issue? Let an LLM Diagnose It in 4 Simple Steps"))
                        .font(.headline)
                    Text(t(
                        "打不开、黑屏、卡顿、无声音或乱码时不用懂代码：自动把电脑信息、游戏设置与已隐藏隐私的日志整理成一段话，复制给任意大模型即可定位原因并一键安全修复。",
                        "No coding needed for crashes, black screens, stutter, or audio glitches: Playfolio packages your Mac specs, game settings, and redacted logs into a single prompt for any LLM."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], alignment: .leading, spacing: 6) {
                stepGuidePill("1", t("选游戏与日志", "Pick game & log"))
                stepGuidePill("2", t("点选遇到的问题", "Tag symptoms"))
                stepGuidePill("3", t("复制发给大模型", "Copy to LLM"))
                stepGuidePill("4", t("粘贴回复一键修", "Apply safe fix"))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.18), lineWidth: 1)
        )
    }

    private func stepGuidePill(_ number: String, _ title: String) -> some View {
        HStack(spacing: 6) {
            Text(number)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.accentColor)
                .frame(width: 18, height: 18)
                .background(Color.accentColor.opacity(0.16), in: Circle())
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Step 1 Card

    private var gameAndLogCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Label(t("1. 选择出问题的游戏与运行日志", "1. Choose Game & Run Log"), systemImage: "doc.text.magnifyingglass")
                    .font(.headline)
                InfoHintButton(
                    title: t("日志如何管理", "How Logs Are Managed"),
                    message: t(
                        "每款游戏各自独立保存带时间戳的运行日志（默认保留 10 条、14 天自动清理、单文件上限 5 MB）。如需调整清理策略或管理开发者工具，请前往「设置 → 开发者与日志」。",
                        "Each game stores its own timestamped logs (default: 10 runs, 14-day expiry, 5 MB cap). Adjust retention or developer tools in Settings → Developer & Logs."
                    )
                )
                Spacer()
                Button {
                    appState.refreshDiagnosticSessions()
                    vm.loadSessionIfNeeded(selectedSession, force: true)
                } label: {
                    Label(t("刷新", "Refresh"), systemImage: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if gameChoices.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "gamecontroller")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("还没有可排查的游戏", "No Games to Diagnose Yet"))
                            .font(.callout.weight(.semibold))
                        Text(t("先导入并试运行一次游戏，出现异常时这里会自动捕获日志。", "Import and launch a game first; logs will appear here automatically."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(t("前往游戏库", "Open Library")) {
                        appState.showMainWindow(section: .allGames)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(12)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                gameAndLogSelectors
                selectedRunDigestStrip
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var gameAndLogSelectors: some View {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                // Row 1: Game Picker (Strictly deduplicated — one entry per game)
                GridRow {
                    Text(t("游戏", "Game"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 64, alignment: .leading)

                    Menu {
                        if gameChoices.isEmpty {
                            Text(t("游戏库为空，且暂无历史日志", "No games or diagnostic logs yet"))
                        } else {
                            ForEach(gameChoices) { choice in
                                let active = activeGameChoice?.id == choice.id
                                let suffix = gameChoiceSummarySuffix(choice)
                                Button {
                                    vm.selectedGameID = choice.id
                                    vm.selectedSessionID = nil
                                    vm.includeLog = true
                                } label: {
                                    if active { Label("\(choice.title)\(suffix)", systemImage: "checkmark") }
                                    else { Text("\(choice.title)\(suffix)") }
                                }
                                .accessibilityAddTraits(active ? .isSelected : [])
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "gamecontroller.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let choice = activeGameChoice {
                                Text(choice.title)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(1)
                                Text(gameChoiceSummarySuffix(choice))
                                    .font(.caption)
                                    .foregroundStyle(choice.hasRecentCrash ? Color.orange : Color.secondary)
                                    .lineLimit(1)
                            } else {
                                Text(t("暂无可选游戏", "No games available"))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                }

                // Row 2: Run Log Picker (scoped strictly to the chosen game)
                GridRow {
                    Text(t("运行日志", "Run Log"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 64, alignment: .leading)

                    HStack(spacing: 8) {
                        Menu {
                            let runs = sessionsForSelectedGame
                            if !runs.isEmpty {
                                ForEach(runs) { session in
                                    let active = vm.includeLog && selectedSession?.id == session.id
                                    Button {
                                        vm.includeLog = true
                                        vm.selectedSessionID = session.id
                                    } label: {
                                        if active { Label(runMenuLabel(for: session), systemImage: "checkmark") }
                                        else { Text(runMenuLabel(for: session)) }
                                    }
                                    .accessibilityAddTraits(active ? .isSelected : [])
                                }
                                Divider()
                            }
                            let configOnly = !vm.includeLog || runs.isEmpty
                            Button {
                                vm.includeLog = false
                                vm.selectedSessionID = nil
                            } label: {
                                if configOnly { Label(t("仅凭当前配置排查（不附带历史日志）", "Config only (no run log attached)"), systemImage: "checkmark") }
                                else { Text(t("仅凭当前配置排查（不附带历史日志）", "Config only (no run log attached)")) }
                            }
                            .accessibilityAddTraits(configOnly ? .isSelected : [])
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: selectedSession != nil ? "clock.fill" : "slider.horizontal.3")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let s = selectedSession {
                                    Circle()
                                        .fill(outcomeColor(s.outcome))
                                        .frame(width: 6.5, height: 6.5)
                                    Text(runMenuLabel(for: s))
                                        .font(.callout)
                                        .lineLimit(1)
                                } else {
                                    Text(sessionsForSelectedGame.isEmpty
                                        ? t("该游戏暂无运行日志（将仅附带当前配置）", "No run logs for this game yet (config only)")
                                        : t("仅凭当前配置排查（未附带历史日志）", "Config only (no run log attached)"))
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)

                        if let s = selectedSession {
                            Button {
                                vm.viewingLogSession = s
                            } label: {
                                Image(systemName: "doc.text")
                                    .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(t("查看完整日志内容", "View full log"))
                            .accessibilityLabel(t("查看完整日志", "View full log"))

                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([s.runtimeLogURL])
                            } label: {
                                Image(systemName: "folder")
                                    .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(t("在 Finder 中显示该日志文件", "Reveal log file in Finder"))
                            .accessibilityLabel(t("在 Finder 中显示日志", "Reveal log in Finder"))

                            Button(role: .destructive) {
                                vm.pendingDeleteSession = s
                            } label: {
                                Image(systemName: "trash")
                                    .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(s.outcome == .running)
                            .help(s.outcome == .running
                                ? t("运行中的日志暂不可删除", "Active session log cannot be deleted")
                                : t("删除此条运行日志", "Delete this run log"))
                            .accessibilityLabel(t("删除此条日志", "Delete this log"))
                        }
                    }
                }
            }
    }

    @ViewBuilder
    private var selectedRunDigestStrip: some View {
            // Compact Run Digest Strip (immediately shows what selecting a log changes)
            if let s = selectedSession {
                let errCount = (vm.cachedSessionID == s.id) ? vm.cachedErrors.count : 0
                VStack(alignment: .leading, spacing: 6) {
                    if case .crashed = s.outcome {
                        Label(
                            t("已自动选中最近一次异常退出日志，直接继续第 2 步即可。", "Latest crash log is selected automatically — continue to Step 2."),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                    }
                    HStack(spacing: 10) {
                        badgePill(text: s.outcome.localizedBadge(lang), color: outcomeColor(s.outcome))
                        Text(s.userFacingBackendName(lang))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(s.formattedDuration(lang))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        if vm.isLoadingSessionLog && vm.cachedSessionID == s.id {
                            Text(t("读取中...", "Loading..."))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(errCount > 0
                                ? t("\(errCount) 条报错", "\(errCount) error(s)")
                                : t("无报错记录", "No errors logged"))
                                .font(.caption2)
                                .foregroundStyle(errCount > 0 ? Color.orange : Color.secondary)
                        }
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(RuntimeStorageManager.formatBytes(s.logFileSizeBytes))
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(s.manifest.runtimeLogFileName)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            } else if sessionsForSelectedGame.isEmpty {
                Text(t("还没有运行过这款游戏，仍可在下方描述你想提前排查或调整的问题。", "No run logs yet for this game — describe your question below to generate a config-based prompt."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)
            }
    }

    // MARK: - Step 3 Card: User Symptoms & Free Description

    private var userSymptomsCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Label(t("2. 点选遇到的现象（可多选，也可直接打字说明）", "2. Tag Symptoms (Optional — Or Just Type)"), systemImage: "bubble.left.and.text.bubble.right.fill")
                    .font(.headline)
                InfoHintButton(
                    title: t("为什么填写现象很重要", "Why Symptoms Matter"),
                    message: t(
                        "黑屏、卡顿、无声音或操作失灵时，游戏往往不会崩溃报错（日志仍是正常退出）。你勾选的现象和补充说明会放在 Prompt 最顶部，让大模型优先围绕你实际看到的问题排查。",
                        "Issues like black screens, stutter, or missing audio rarely crash the process. Your checked tags and notes are placed at the very top of the Prompt so the LLM focuses on what you actually experienced."
                    )
                )
                Spacer()
                if !vm.selectedSymptoms.isEmpty || !vm.userDescription.isEmpty {
                    Button(t("清空描述", "Clear")) {
                        vm.selectedSymptoms.removeAll()
                        vm.userDescription = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(DiagnosticSymptom.allCases) { symptom in
                    let isSelected = vm.selectedSymptoms.contains(symptom)
                    Button {
                        if isSelected {
                            vm.selectedSymptoms.remove(symptom)
                        } else {
                            vm.selectedSymptoms.insert(symptom)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.caption)
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                            Image(systemName: symptom.systemImage)
                                .font(.system(size: 11))
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                            Text(symptom.localizedTitle(lang))
                                .font(.caption.weight(isSelected ? .semibold : .medium))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.045),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityValue(isSelected ? t("已选中", "Selected") : "")
                }
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $vm.userDescription)
                    .font(.callout)
                    .scrollContentBackground(.hidden)
                    .frame(height: 82)
                    .padding(6)

                if vm.userDescription.isEmpty {
                    Text(t(
                        "补充描述（可选）：例如「进入标题界面点击开始后黑屏，但背景音乐还在播放；调整窗口大小后依然没有画面」……",
                        "Optional details: e.g., \"Screen turns black right after clicking Start on the title screen, while BGM keeps playing...\""
                    ))
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 12)
                    .allowsHitTesting(false)
                }
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )

            Text(t("不确定选哪项？只勾最明显的 1–2 个，或用大白话写一句就行；这些内容会放在最前面提醒大模型。", "Unsure which tags to pick? Just check 1–2 obvious ones or write one plain sentence — they go right at the top of the prompt."))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Step 3 Card: Prompt Audience, Copy & Optional Preview

    private func promptStudioCard(promptResult: AIDiagnosticPromptResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Label(t("3. 选择发给谁，然后一键复制", "3. Choose Who to Ask & Copy"), systemImage: "wand.and.stars")
                    .font(.headline)
                Spacer()
                Text("Commit \(String(PlayfolioBrand.gitCommit.prefix(7)))")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .foregroundStyle(.secondary)
            }

            Picker("", selection: Binding(
                get: { vm.selectedTemplate },
                set: { vm.selectedTemplate = $0 }
            )) {
                ForEach(AIDiagnosticPromptTemplate.allCases) { template in
                    Text(template.shortTitle(lang)).tag(template)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize(horizontal: true, vertical: false)

            // Plain-language explanation card for the selected mode
            VStack(alignment: .leading, spacing: 6) {
                modeExplanationRow(icon: "paperplane.fill", title: t("发给谁", "Send to"), detail: vm.selectedTemplate.whoIsItFor(lang))
                modeExplanationRow(icon: "doc.plaintext.fill", title: t("附带内容", "Includes"), detail: vm.selectedTemplate.whatItIncludes(lang))
                modeExplanationRow(icon: "arrow.turn.down.right", title: t("下一步", "Next step"), detail: vm.selectedTemplate.nextStepHint(lang))
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.038), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )

            HStack(spacing: 8) {
                badgePill(text: t("已自动隐藏隐私密钥 ✓", "Secrets Redacted ✓"), color: .green)
                badgePill(text: "~\(promptResult.estimatedTokens) tokens", color: .secondary)
                if !vm.selectedSymptoms.isEmpty || !vm.userDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    badgePill(text: t("已置顶你的问题描述 ✓", "Your Notes Included ✓"), color: Color.accentColor)
                }
                if promptResult.truncatedLogLines > 0 {
                    badgePill(
                        text: t("已折叠 \(promptResult.truncatedLogLines) 行重复/过长日志", "Compacted \(promptResult.truncatedLogLines) lines"),
                        color: .orange
                    )
                }
                Spacer()
            }

            HStack(spacing: 8) {
                Button {
                    appState.copyAIDiagnosticPrompt(
                        template: vm.selectedTemplate,
                        game: selectedGameEntry,
                        session: selectedSession,
                        liveLogs: vm.cachedSessionID == selectedSession?.id ? vm.cachedLogText : "",
                        filteredErrors: vm.cachedSessionID == selectedSession?.id ? vm.cachedErrors : [],
                        userSymptoms: orderedSymptoms,
                        userDescription: vm.userDescription,
                        allowFallbackToLatestSession: false
                    )
                    vm.flashCopiedFeedback()
                } label: {
                    Label(
                        vm.copiedFeedbackActive
                            ? t("已复制到剪贴板 ✓", "Copied to Clipboard ✓")
                            : t("一键复制给大模型", "Copy for LLM"),
                        systemImage: vm.copiedFeedbackActive ? "checkmark.circle.fill" : "doc.on.doc.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)

                Button {
                    appState.exportDiagnosticBundle(
                        game: selectedGameEntry,
                        session: selectedSession,
                        liveLogs: vm.cachedSessionID == selectedSession?.id ? vm.cachedLogText : "",
                        userSymptoms: orderedSymptoms,
                        userDescription: vm.userDescription,
                        allowFallbackToLatestSession: false
                    )
                } label: {
                    Label(t("导出诊断包 (.zip)...", "Export Bundle (.zip)..."), systemImage: "archivebox.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                InfoHintButton(
                    title: t("什么时候用 .zip 诊断包？", "When to Export a .zip Bundle"),
                    message: t(
                        "普通排障只需要点左侧「一键复制给大模型」。仅当对方对话框限制粘贴长度，或你想把完整日志文件打包发给别人时，才需要导出 .zip。",
                        "For normal troubleshooting, just click Copy for LLM. Only export a .zip when a chat box limits paste length or you want to send raw log files to someone."
                    )
                )

                Spacer()
            }

            if vm.copiedFeedbackActive {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(t(
                        "已复制到剪贴板！现在打开 ChatGPT / Gemini / Claude / DeepSeek 粘贴发送即可。",
                        "Copied! Open ChatGPT, Gemini, Claude, or DeepSeek and paste it straight in."
                    ))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.11), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            DisclosureGroup(
                isExpanded: $vm.showRawPromptPreview
            ) {
                ScrollView {
                    Text(promptResult.prompt)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(height: 200)
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                )
                .padding(.top, 6)
            } label: {
                Text(t("查看即将发送的完整内容（可选）", "Preview Full Prompt (Optional)"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func modeExplanationRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.accentColor)
                .frame(width: 14, alignment: .center)
                .padding(.top, 2)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Step 4 Card: One-Click Safe Fix Import

    private var applyFixCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(t("4. 拿到大模型回复后：一键安全应用修复", "4. Got a Reply? Apply the Safe Fix in One Click"), systemImage: "checkmark.shield.fill")
                .font(.headline)

            Text(t(
                "如果大模型给出了修复代码，直接全选复制它的整段回复点下方按钮即可（无需手动截取 JSON）。所有高危字段会被自动拦截，应用后随时可按 ⌘Z 撤回，绝不改动原游戏文件。",
                "If the LLM returned a fix block, just copy its entire reply and click below (no manual trimming needed). Unsafe fields are automatically stripped, every change is undoable with ⌘Z, and original game files are never touched."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    let clip = NSPasteboard.general.string(forType: .string) ?? ""
                    vm.rawPatchText = clip
                    vm.patchError = nil
                    vm.patchPreview = nil
                    if clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        vm.patchError = t("剪贴板目前是空的。请先在大模型对话框里全选并复制它的回复，再点击这里。", "Your clipboard is empty. Copy the LLM reply first, then click here again.")
                    } else {
                        do {
                            vm.patchPreview = try appState.previewAIFixPatch(
                                rawInput: clip,
                                fallbackGameID: selectedGameEntry?.id,
                                sourceLabel: t("剪贴板自动读取", "Clipboard")
                            )
                        } catch {
                            vm.patchError = (error as? AIFixPatchError)?.localizedMessage(lang) ?? error.localizedDescription
                        }
                    }
                    vm.showingPatchSheet = true
                } label: {
                    Label(t("直接读取剪贴板并预览修复", "Read Clipboard & Preview Fix"), systemImage: "doc.on.clipboard.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)

                Button {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    vm.patchError = nil
                    vm.patchPreview = nil
                    vm.showingPatchSheet = true
                } label: {
                    Label(t("手动粘贴或导入 JSON 文件...", "Paste Manually / Import File..."), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Spacer()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Pending MCP Proposal Banner

    @ViewBuilder
    private func pendingProposalBanner(_ proposal: AIFixPatchPreview) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                .font(.title3)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(t(
                    "待审查：来自「\(proposal.sourceLabel)」的修复提案",
                    "Pending Review: Proposal from \(proposal.sourceLabel)"
                ))
                .font(.callout.weight(.semibold))
                Text(t(
                    "目标游戏：\(proposal.targetGameTitle) · \(proposal.diffs.count) 项变更（未自动应用）",
                    "Target: \(proposal.targetGameTitle) · \(proposal.diffs.count) change(s) (not yet applied)"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button(t("审查变更...", "Review Diff...")) {
                NSApp.keyWindow?.makeFirstResponder(nil)
                vm.patchPreview = proposal
                vm.patchError = nil
                vm.showingPatchSheet = true
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            Button(t("忽略", "Dismiss")) {
                appState.pendingMCPFixProposal = nil
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.4), lineWidth: 1)
        )
    }

    // MARK: - Safe Fix Patch Sheet

    private var patchImportSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("导入与审查大模型修复方案 (playfolio-fix.json)", "Import & Review LLM Fix Patch"))
                        .font(.headline)
                    Text(t(
                        "可直接粘贴大模型完整回复（自动提取 ```json 代码块）。危险字段会被强制拦截并告警，应用后仍可按 ⌘Z 一键撤回。",
                        "Paste a full LLM reply (```json block auto-extracted). Unsafe fields are stripped with warnings. Undoable with ⌘Z."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button(t("关闭", "Close")) {
                    vm.showingPatchSheet = false
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .keyboardShortcut(.escape, modifiers: [])
            }

            if vm.patchPreview == nil {
                HStack(spacing: 8) {
                    Button(t("从剪贴板粘贴", "Paste Clipboard")) {
                        if let str = NSPasteboard.general.string(forType: .string) {
                            vm.rawPatchText = str
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(t("从 JSON 文件导入...", "Import JSON File...")) {
                        let panel = NSOpenPanel()
                        panel.title = t("选择 playfolio-fix.json", "Choose playfolio-fix.json")
                        panel.allowedContentTypes = [.json, .plainText]
                        FilePanelPresenter.presentOpen(panel) { response, urls in
                            guard response == .OK, let url = urls.first,
                                  let data = try? Data(contentsOf: url) else { return }
                            Task { @MainActor in
                                vm.rawPatchText = String(decoding: data, as: UTF8.self)
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Spacer()
                }

                TextEditor(text: $vm.rawPatchText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(height: 190)
                    .padding(6)
                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                    )

                if let err = vm.patchError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Spacer()
                    Button(t("解析并预览 Diff", "Parse & Preview Diff")) {
                        do {
                            let preview = try appState.previewAIFixPatch(
                                rawInput: vm.rawPatchText,
                                fallbackGameID: selectedGameEntry?.id,
                                sourceLabel: t("手动粘贴", "Manual Paste")
                            )
                            vm.patchError = nil
                            vm.patchPreview = preview
                        } catch {
                            if let patchErr = error as? AIFixPatchError {
                                vm.patchError = patchErr.localizedMessage(lang)
                            } else {
                                vm.patchError = error.localizedDescription
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.rawPatchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else if let preview = vm.patchPreview {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(
                            t("目标游戏：\(preview.targetGameTitle)", "Target: \(preview.targetGameTitle)"),
                            systemImage: "gamecontroller.fill"
                        )
                        .font(.callout.weight(.semibold))
                        Spacer()
                        Text(preview.sourceLabel)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }

                    if let summary = preview.document.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let rationale = preview.document.rationale, !rationale.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t("大模型修改理由", "Why these changes"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(rationale)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    if !preview.rejectedFields.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "shield.slash.fill")
                                .foregroundStyle(.orange)
                            Text(t(
                                "已自动拦截并忽略不安全/未知字段：\(preview.rejectedFields.joined(separator: ", "))",
                                "Blocked unsafe or unknown fields: \(preview.rejectedFields.joined(separator: ", "))"
                            ))
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    ScrollView {
                        VStack(spacing: 6) {
                            if preview.diffs.isEmpty {
                                Text(t("未检测到与当前设置不同的安全字段变更。", "No effective changes detected against current settings."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 20)
                            } else {
                                ForEach(preview.diffs) { diff in
                                    HStack(spacing: 8) {
                                        Text(diff.localizedLabel(lang))
                                            .font(.caption.weight(.semibold))
                                            .frame(width: 170, alignment: .leading)
                                        Text(diff.beforeValue)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
                                        Image(systemName: "arrow.right")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        Text(diff.afterValue)
                                            .font(.system(size: 11, design: .monospaced).weight(.semibold))
                                            .foregroundStyle(.green)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                                        Spacer()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
                                }
                            }
                        }
                    }
                    .frame(height: 170)

                    let canLaunchAfterApply: Bool = {
                        !preview.diffs.isEmpty
                            && appState.games.contains(where: { $0.id == preview.targetGameID })
                            && !appState.isGameRunning(preview.targetGameID)
                    }()

                    HStack {
                        Button(t("返回编辑", "Back")) {
                            vm.patchPreview = nil
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        if canLaunchAfterApply {
                            Button(t("仅安全应用（可 ⌘Z 撤回）", "Apply Only (Undoable)")) {
                                applyPatchAndDismiss(preview, launchAfter: false)
                            }
                            .buttonStyle(.bordered)
                            .disabled(preview.diffs.isEmpty)

                            Button(t("安全应用并立即启动测试", "Apply & Launch Game")) {
                                applyPatchAndDismiss(preview, launchAfter: true)
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button(t("仅安全应用（可 ⌘Z 撤回）", "Apply Only (Undoable)")) {
                                applyPatchAndDismiss(preview, launchAfter: false)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(preview.diffs.isEmpty)
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 640)
        .preferredColorScheme(appState.settings.appAppearanceMode.colorScheme)
    }

    private func applyPatchAndDismiss(_ preview: AIFixPatchPreview, launchAfter: Bool) {
        let targetID = preview.targetGameID
        appState.applyAIFixPatch(preview)
        vm.patchPreview = nil
        vm.rawPatchText = ""
        vm.showingPatchSheet = false
        NSApp.keyWindow?.makeFirstResponder(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
        if launchAfter, let updatedGame = appState.games.first(where: { $0.id == targetID }) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                await appState.launch(updatedGame)
            }
        }
    }

    // MARK: - Helpers

    private func consumePendingJumpTarget() {
        if let gid = appState.pendingTroubleshooterGameID {
            let resolvedID = gameChoices.first(where: { $0.matchedGameIDs.contains(gid) })?.id ?? gid
            vm.selectedGameID = resolvedID
            vm.includeLog = true
            vm.selectedSessionID = appState.pendingTroubleshooterSessionID
            appState.pendingTroubleshooterGameID = nil
            appState.pendingTroubleshooterSessionID = nil
        }
    }

    private func gameChoiceSummarySuffix(_ choice: TroubleshooterGameGroup) -> String {
        let removedPrefixZh = choice.isInLibrary ? "" : "已移除 · "
        let removedPrefixEn = choice.isInLibrary ? "" : "Removed · "
        if choice.runCount == 0 {
            return t("（\(removedPrefixZh)暂无日志）", " (\(removedPrefixEn)no logs)")
        }
        if choice.hasRecentCrash {
            return t("（\(removedPrefixZh)\(choice.runCount) 条 · 最近异常）", " (\(removedPrefixEn)\(choice.runCount) · crashed)")
        }
        return t("（\(removedPrefixZh)\(choice.runCount) 条日志）", " (\(removedPrefixEn)\(choice.runCount) logs)")
    }

    private func runMenuLabel(for session: StoredDiagnosticSession) -> String {
        let time = session.formattedLocalTimestamp(lang)
        let dur = session.formattedDuration(lang)
        let status = session.outcome.localizedBadge(lang)
        let size = RuntimeStorageManager.formatBytes(session.logFileSizeBytes)
        return "\(time)（\(dur)）· \(status) · \(size)"
    }

    private func outcomeColor(_ outcome: DiagnosticSessionOutcome) -> Color {
        switch outcome {
        case .running: .green
        case .normalExit: .secondary
        case .stoppedByUser: .blue
        case .crashed: .red
        }
    }

    private func badgePill(text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }
}

private struct StoredLogPreviewSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let session: StoredDiagnosticSession

    private var lang: AppLanguage { appState.settings.appLanguage }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    var body: some View {
        let logText = appState.diagnosticsStore.readRuntimeLog(for: session, maxBytes: 256_000)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(session.manifest.gameTitle) — \(session.formattedExactTimestamp())")
                        .font(.headline)
                    Text("\(session.userFacingBackendName(lang)) · \(session.outcome.localizedBadge(lang)) · \(session.manifest.runtimeLogFileName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button(t("复制", "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(logText, forType: .string)
                    appState.showToast(t("已复制日志文件全文", "Copied log text"))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button(t("在 Finder 显示", "Reveal in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([session.runtimeLogURL])
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button(t("关闭", "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(14)

            Divider().opacity(0.35)

            ScrollView {
                Text(logText.isEmpty ? t("该次运行没有输出日志。", "No log output was recorded for this run.") : logText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(14)
            }
        }
        .frame(width: 720, height: 460)
        .preferredColorScheme(appState.settings.appAppearanceMode.colorScheme)
    }
}
