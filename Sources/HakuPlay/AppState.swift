import AppKit
import HakuCore
import HakuOCR
import HakuWebRuntime
import SwiftUI
import UniformTypeIdentifiers

public enum SidebarSection: Hashable {
    case allGames
    case favorites
    case discover
    case engine(GameEngine)
    case runtimes
    case aiStudio
}

public enum AIStudioTab: String, CaseIterable, Identifiable, Sendable {
    case liveTranslation
    case diagnosticsLLM
    case nativeLocalization

    public var id: String { rawValue }

    public func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .liveTranslation: L10n.t("实时翻译与词典", "Live Translation & MTool", lang)
        case .diagnosticsLLM: L10n.t("大模型排障助手", "LLM Troubleshooter", lang)
        case .nativeLocalization: L10n.t("原生游戏汉化", "Native Localization", lang)
        }
    }

    public var systemImage: String {
        switch self {
        case .liveTranslation: "text.viewfinder"
        case .diagnosticsLLM: "wand.and.stars"
        case .nativeLocalization: "doc.text.magnifyingglass"
        }
    }
}

public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case general
    case updatesAndPermissions
    case menuBarPopover
    case gameplayDisplay
    case translationOCR
    case backupReset
    case advancedRuntimes
    case diagnosticsAI

    public var id: String { rawValue }

    public static let foundationTabs: [SettingsTab] = [.general, .updatesAndPermissions, .menuBarPopover]
    public static let experienceTabs: [SettingsTab] = [.gameplayDisplay, .translationOCR, .backupReset]
    public static let advancedTabs: [SettingsTab] = [.advancedRuntimes, .diagnosticsAI]

    public static func visibleTabs(showAdvanced: Bool) -> [SettingsTab] {
        foundationTabs + experienceTabs + advancedTabs
    }

    public func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .general: L10n.t("通用", "General", lang)
        case .updatesAndPermissions: L10n.t("更新与权限", "Updates & Access", lang)
        case .menuBarPopover: L10n.t("菜单栏与弹窗", "Menu Bar & Popover", lang)
        case .gameplayDisplay: L10n.t("游玩与画质", "Gameplay & Display", lang)
        case .translationOCR: L10n.t("在线翻译", "Online Translation", lang)
        case .backupReset: L10n.t("备份与恢复", "Backup & Reset", lang)
        case .advancedRuntimes: L10n.t("引擎高级默认", "Engine Defaults", lang)
        case .diagnosticsAI: L10n.t("开发者与日志", "Developer & Logs", lang)
        }
    }

    public var systemImage: String {
        switch self {
        case .general: "gearshape.fill"
        case .updatesAndPermissions: "arrow.down.app.fill"
        case .menuBarPopover: "menubar.rectangle"
        case .gameplayDisplay: "gamecontroller.fill"
        case .translationOCR: "globe"
        case .backupReset: "externaldrive.badge.timemachine"
        case .advancedRuntimes: "cpu.fill"
        case .diagnosticsAI: "wrench.and.screwdriver.fill"
        }
    }

    public func resetSummaryItems(_ lang: AppLanguage) -> [String] {
        switch self {
        case .general:
            [
                L10n.t("界面语言（恢复跟随系统）", "Interface language (System)", lang),
                L10n.t("外观模式与按钮悬停动效", "Appearance mode & hover style", lang),
                L10n.t("关闭主窗后台常驻与退出确认", "Menu bar resident & quit confirmation", lang)
            ]
        case .updatesAndPermissions:
            [
                L10n.t("自动检查与自动下载更新开关", "Auto-check & auto-download updates", lang),
                L10n.t("清除已跳过的版本记录", "Clear skipped update version", lang)
            ]
        case .menuBarPopover:
            [
                L10n.t("弹窗组件布局、跨度与尺寸", "Popover widgets, spans & size", lang),
                L10n.t("顶部状态栏钉选指标与显示时机", "Pinned menu bar items & visibility rule", lang)
            ]
        case .gameplayDisplay:
            [
                L10n.t("新游戏默认倍速、音量与静音", "Default launch speed, volume & mute", lang),
                L10n.t("修改器前自动存档快照开关", "Auto-snapshot before Trainer edits", lang),
                L10n.t("默认画面增强模式与上限", "Default enhancement mode & limit", lang),
                L10n.t("游戏控制栏与运行态弹层布局", "Session bar & popup layout", lang)
            ]
        case .translationOCR:
            [
                L10n.t("默认在线翻译引擎与语种", "Default online translation engine & languages", lang),
                L10n.t("文本清洗、缓存、上下文窗口与双引擎对照", "Text processing, cache, context window & dual comparison", lang),
                L10n.t("零模型分词、假名与系统朗读设置", "Word lookup, Furigana & system TTS settings", lang)
            ]
        case .backupReset:
            [
                L10n.t("本页仅管理外部备份与自动检查点", "This pane manages backups & checkpoints", lang),
                L10n.t("不会删除已有检查点文件", "Existing checkpoint files remain intact", lang)
            ]
        case .advancedRuntimes:
            [
                L10n.t("9 大运行时底层全局默认开关", "Global defaults across all 9 runtimes", lang)
            ]
        case .diagnosticsAI:
            [
                L10n.t("诊断日志保留策略（10 条 / 14 天 / 5 MB）", "Log retention policy (10 runs / 14d / 5 MB)", lang),
                L10n.t("隐藏单游戏配置中的自定义环境变量与注入脚本", "Hide custom env & UserJS in Game Config", lang),
                L10n.t("清除本机源码仓库路径", "Clear local source repo path", lang),
                L10n.t("关闭本地只读 MCP 服务", "Disable local read-only MCP server", lang)
            ]
        }
    }
}

/// Lock-protected read-only snapshot shared with LocalMCPServer's background queue.
private final class MCPReadSnapshotBox: @unchecked Sendable {
    private let lock = NSLock()
    private var games: [GameEntry] = []
    private var runtimeDefaults: GlobalRuntimeDefaults = GlobalRuntimeDefaults()
    private var language: AppLanguage = .zhHans
    private var runtimeExecutables: [RuntimeBackend: URL] = [:]

    func update(
        games: [GameEntry],
        runtimeDefaults: GlobalRuntimeDefaults,
        language: AppLanguage,
        runtimeExecutables: [RuntimeBackend: URL]
    ) {
        lock.withLock {
            self.games = games
            self.runtimeDefaults = runtimeDefaults
            self.language = language
            self.runtimeExecutables = runtimeExecutables
        }
    }

    func snapshotGames() -> [GameEntry] {
        lock.withLock { games }
    }

    func snapshotPreview(for game: GameEntry, saveManager: SaveManager, launcher: RuntimeLauncher) -> ResolvedLaunchPreview {
        let (defaults, lang, execURL) = lock.withLock {
            (runtimeDefaults, language, runtimeExecutables[game.preferredBackend])
        }
        let saveDir = (try? saveManager.saveDirectory(for: game.id)) ?? saveManager.savesRootURL
        let cfgDir = (try? saveManager.configDirectory(for: game.id)) ?? saveManager.configsRootURL
        return launcher.previewLaunchSummary(
            for: game,
            runtimeURL: execURL,
            saveDirectoryURL: saveDir,
            configDirectoryURL: cfgDir,
            runtimeDefaults: defaults,
            lang: lang
        )
    }
}

@MainActor
@Observable
public final class AppState {
    public var games: [GameEntry] = [] {
        didSet { syncMCPReadSnapshot() }
    }
    public var missingGamePaths: Set<UUID> = []
    public var libraryLoadCorruptBackupPath: String?
    public var pendingBatchRelocatePrompt: (oldPrefix: String, newPrefix: String, count: Int)?
    public var isRelocatingRuntimes: Bool = false
    public var resolvedRuntimes: [ResolvedRuntime] = []
    private var resolvedRuntimeMap: [RuntimeBackend: ResolvedRuntime] = [:]
    public var totalManagedRuntimeBytes: Int64 = 0
    public var microWineStatus: MicroWineStatus = MicroWineStatus()
    public var dxmtInstallState: RuntimeInstallState = .idle
    public var selectedSidebar: SidebarSection = .allGames
    public var selectedAIStudioTab: AIStudioTab = .liveTranslation
    public var selectedSettingsTab: SettingsTab = .general
    public var isSettingsWindowVisible: Bool = false
    public var focusSettingsSearchTrigger: Int = 0
    public var searchText: String = ""
    public var selectedGameID: UUID?
    public var inspectingGame: GameEntry?
    public var saveEditorTargetGame: GameEntry?
    public var viewingSessionLogs: RunningSession?
    public var activeDiagnostic: LaunchDiagnosticReport?
    public var sessionDiagnostics: [UUID: LaunchDiagnosticReport] = [:]
    public var showingInstallLog: Bool = false
    public var installLogText: String = ""
    public var showingOnboarding: Bool = false

    // BYOS Game Discovery, Direct URL & Multi-Volume Downloads
    public var discoveredItems: [DiscoveredGameItem] = []
    public var isFetchingSources: Bool = false
    public var isLoadingMoreSources: Bool = false
    public var canLoadMoreDiscoverItems: Bool = false
    public var lastDiscoverRefreshAt: Date?
    public var sourceFetchError: String?
    public var discoverSearchFocusTick: Int = 0
    public var directDownloadProgress: Double?
    public var directDownloadDetail: String = ""
    public let downloadManager = GameDownloadManager()
    public let inAppWebDownloadCoordinator = InAppWebDownloadCoordinator()
    public var itchConnectedProfile: ItchUserProfile?
    public var hasStoredItchAPIKey: Bool = false
    public var isVerifyingItchKey: Bool = false
    public var itchKeyError: String?
    public var storeUpdatesByGameID: [UUID: DiscoveredGameItem] = [:]
    private let itchKeyStore: ItchAPIKeyStoring = ItchKeychainStore.shared
    private var discoverSourcePages: [String: Int] = [:]
    public var activeSessions: [RunningSession] = [] {
        didSet {
            syncTelemetrySessions()
            onSessionsChanged?()
            onMenuBarPinsChanged?()
        }
    }

    public var isBusy: Bool = false
    public var busyMessage: String = ""
    public var bannerError: String?
    public var toastMessage: String?
    public var toastActionTitle: String?
    public var toastAction: (@MainActor () -> Void)?
    public var settingsInlineNotice: String?
    public var isOCROverlayVisible: Bool = false
    public var translationAvailabilityRefreshTick: Int = 0

    public let parallaxStore = ParallaxHoverStore()

    public var translationSettings: TranslationSettings {
        didSet {
            persistTranslationSettings()
            ocrController?.updateTranslationSettings(translationSettings)
        }
    }

    public let settings = AppSettings(persistenceDebounceSeconds: 0.15)
    public let diagnosticsStore: SessionDiagnosticsStore
    public let checkpointManager = SettingsCheckpointManager()
    public let configUndoManager = AppConfigurationUndoManager()
    public var recentCheckpoints: [SettingsCheckpointInfo] = []
    public var recentDiagnosticSessions: [StoredDiagnosticSession] = []
    public var diagnosticStorageStats: DiagnosticStorageStats = DiagnosticStorageStats()
    public var pendingTroubleshooterGameID: UUID?
    public var pendingTroubleshooterSessionID: UUID?
    public var settingsSearchQuery: String = ""
    public var pendingSettingsScrollTarget: String?
    public var selectedAdvancedEngineID: String?
    public var localMCPStatus: LocalMCPStatus = LocalMCPStatus()
    public var localMCPAuthToken: String = ""
    public var pendingMCPFixProposal: AIFixPatchPreview?
    public let localMCPServer: LocalMCPServer
    private let mcpSnapshotBox = MCPReadSnapshotBox()
    public let popoverStudio = PopoverStudioState()
    public let saveSnapshotManager = SaveSnapshotManager()
    public let saveArchiveCodec = SaveArchiveCodec()
    public let communityFeedManager = CommunityFeedManager()
    public let nativeLocalizationEngine = NativeLocalizationEngine()
    public let hardwareProfile = HardwareProfile.current()
    public let libraryStore = GameLibraryStore()
    public var saveManager: SaveManager
    public var runtimeRegistry: RuntimeRegistry
    public var storageManager: RuntimeStorageManager
    public var installManager: RuntimeInstallManager
    public let updateChecker: RuntimeUpdateChecker
    public let localSigningManager = LocalSigningManager()
    public let appUpdateManager: AppUpdateManager
    public var microWineManager: MicroWineManager
    public let telemetryMonitor = GameTelemetryMonitor()
    public let permissionsManager = SystemPermissionsManager()
    public var selectedControlSessionID: UUID?

    private let fingerprinter = EngineFingerprinter()
    private let archiveExtractor = SmartArchiveExtractor()
    private let launcher: RuntimeLauncher
    public let sharedMToolDictionary = MToolDictionary()
    public let glossaryStore = GameGlossaryStore()
    public let translationCache = PersistentTranslationCache()
    public var translationCacheCount: Int = 0

    private var webControllers: [UUID: WebGameWindowController] = [:]
    private var dialogueTailers: [UUID: LiveDialogueFileTailer] = [:]
    private var trackedAuxiliaryPIDs: Set<pid_t> = []
    private var notificationObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var lastLiveDiagnosticScanBySession: [UUID: CFAbsoluteTime] = [:]
    private var ocrController: OCROverlayWindowController?
    private var dxmtInstallTask: Task<Void, Never>?
    private var directDownloadTask: Task<Void, Never>?
    private var hasBootstrapped = false

    public var openMainWindowAction: (() -> Void)?
    public var openSettingsAction: ((SettingsTab?, String?) -> Void)?
    public var onSessionsChanged: (() -> Void)?
    public var onPopoverLayoutChanged: (() -> Void)?
    public var onMenuBarPinsChanged: (() -> Void)?
    public var onLanguageChanged: (() -> Void)?
    public var onAppearanceChanged: (() -> Void)?

    public var lang: AppLanguage { settings.appLanguage }
    public func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    private static let translationSettingsDefaultsKey = "HakuPlay.TranslationSettings"

    public init() {
        let customRuntimesStr = settings.customRuntimesRootPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let customRuntimesURL = customRuntimesStr.isEmpty ? nil : URL(fileURLWithPath: customRuntimesStr, isDirectory: true)
        let customGamesStr = settings.defaultGamesInstallPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let customGamesURL = customGamesStr.isEmpty ? nil : URL(fileURLWithPath: customGamesStr, isDirectory: true)
        let saveMgr = SaveManager(customRuntimesRootURL: customRuntimesURL, customGamesRootURL: customGamesURL)
        let hw = HardwareProfile.current()
        let initialPolicy = DiagnosticRetentionPolicy(
            maxSessionsPerGame: settings.diagnosticLogMaxSessionsPerGame,
            maxAgeDays: settings.diagnosticLogMaxAgeDays,
            maxLogSizeMB: settings.diagnosticLogMaxSizeMB
        )
        let diagStore = SessionDiagnosticsStore(rootURL: saveMgr.diagnosticsRootURL, policy: initialPolicy)
        let localLauncher = RuntimeLauncher()
        let snapBox = self.mcpSnapshotBox
        let updateMgr = AppUpdateManager()
        self.saveManager = saveMgr
        self.runtimeRegistry = RuntimeRegistry(runtimesRootURL: saveMgr.runtimesRootURL)
        self.storageManager = RuntimeStorageManager(runtimesRootURL: saveMgr.runtimesRootURL)
        self.installManager = RuntimeInstallManager(registry: RuntimeRegistry(runtimesRootURL: saveMgr.runtimesRootURL), hardware: hw)
        self.updateChecker = RuntimeUpdateChecker(hardware: hw)
        self.microWineManager = MicroWineManager(saveManager: saveMgr, hardware: hw)
        self.diagnosticsStore = diagStore
        self.launcher = localLauncher
        self.appUpdateManager = updateMgr
        self.localMCPServer = LocalMCPServer(
            appVersion: updateMgr.currentVersion.formatted,
            diagnosticsStore: diagStore,
            gamesProvider: { snapBox.snapshotGames() },
            previewBuilder: { game in
                snapBox.snapshotPreview(for: game, saveManager: saveMgr, launcher: localLauncher)
            }
        )
        self.localMCPAuthToken = self.localMCPServer.authToken
        if let data = UserDefaults.standard.data(forKey: Self.translationSettingsDefaultsKey),
           let decoded = try? JSONDecoder().decode(TranslationSettings.self, from: data) {
            self.translationSettings = decoded
        } else {
            self.translationSettings = TranslationSettings()
        }
        self.inAppWebDownloadCoordinator.downloadManager = self.downloadManager
        self.downloadManager.onDownloadReadyForImport = { [weak self] taskID, fileURL, destRoot, title in
            Task { @MainActor [weak self] in
                await self?.importDownloadedArchive(taskID: taskID, archiveURL: fileURL, destinationRoot: destRoot, suggestedTitle: title)
            }
        }
        self.loadItchKeyStatusOnLaunch()
        self.parallaxStore.hoverStyle = settings.buttonHoverStyle
        self.parallaxStore.hoverStyle = settings.buttonHoverStyle
        self.telemetryMonitor.onTelemetryUpdated = { [weak self] in
            self?.onMenuBarPinsChanged?()
        }
        self.localMCPServer.setCallbacks(
            onProposalReceived: { [weak self] proposal in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.pendingMCPFixProposal = proposal
                    self.showToast(self.t(
                        "收到来自本地 MCP 的修复提案：\(proposal.targetGameTitle)（待审查）",
                        "Received fix proposal from Local MCP for \(proposal.targetGameTitle) (review required)"
                    ))
                }
            },
            onStatusChanged: { [weak self] status in
                Task { @MainActor [weak self] in
                    self?.localMCPStatus = status
                }
            }
        )
        syncMCPReadSnapshot()
        let nc = NotificationCenter.default
        notificationObservers.append(
            nc.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.permissionsManager.refresh()
                    self?.translationAvailabilityRefreshTick &+= 1
                    await self?.refreshMissingGamePaths()
                }
            }
        )
        notificationObservers.append(
            nc.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.settings.flushPersistence()
                    self?.diagnosticsStore.flushAsync()
                }
            }
        )
        let wsNC = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            wsNC.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.refreshMissingGamePaths()
                    await self?.refreshRuntimes()
                }
            }
        )
        workspaceObservers.append(
            wsNC.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.refreshMissingGamePaths()
                    await self?.refreshRuntimes()
                }
            }
        )
    }

    public var selectedControlSession: RunningSession? {
        let running = activeSessions.filter(\.isRunning)
        if let id = selectedControlSessionID,
           let matched = running.first(where: { $0.id == id }) {
            return matched
        }
        return running.first
    }

    public func selectControlSession(_ sessionID: UUID) {
        selectedControlSessionID = sessionID
        onMenuBarPinsChanged?()
    }

    public func cycleSelectedControlSession() {
        let running = activeSessions.filter(\.isRunning)
        guard !running.isEmpty else {
            selectedControlSessionID = nil
            return
        }
        if let currentID = selectedControlSessionID,
           let idx = running.firstIndex(where: { $0.id == currentID }) {
            let nextIdx = (idx + 1) % running.count
            selectedControlSessionID = running[nextIdx].id
        } else {
            selectedControlSessionID = running[0].id
        }
        onMenuBarPinsChanged?()
    }

    public func toggleMuteAllRunningSessions() {
        let audioSessions = activeSessions.filter { $0.isRunning && $0.supportsLiveAudio }
        guard !audioSessions.isEmpty else {
            applyLiveWebBoost(muted: !settings.defaultStartMuted)
            return
        }
        let targetMuted = audioSessions.contains { !$0.isMuted }
        for s in audioSessions {
            updateSessionControl(s, muted: targetMuted)
        }
    }

    public func syncTelemetrySessions() {
        let running = activeSessions.filter(\.isRunning)
        if let sid = selectedControlSessionID, !running.contains(where: { $0.id == sid }) {
            selectedControlSessionID = running.first?.id
        } else if selectedControlSessionID == nil {
            selectedControlSessionID = running.first?.id
        }
        let tracked = running
            .map { session in
                GameTelemetryMonitor.TrackedSession(
                    id: session.id,
                    title: session.game.displayTitle,
                    backend: session.backend,
                    pid: session.processIdentifier,
                    controlChannel: session.controlChannel
                )
            }
        telemetryMonitor.syncRunningSessions(tracked)
    }

    public func notifyMenuBarPinsChanged() {
        syncPopoverStudioFromSettings(force: true)
        onMenuBarPinsChanged?()
    }

    public func applyAppearanceAndHoverStyle() {
        AppearanceManager.apply(settings.appAppearanceMode)
        parallaxStore.hoverStyle = settings.buttonHoverStyle
        ocrController?.updateAppearance(settings.appAppearanceMode.nsAppearance)
        onAppearanceChanged?()
    }

    public func runningSession(for gameID: UUID) -> RunningSession? {
        activeSessions.first { $0.isRunning && $0.game.id == gameID }
    }

    public func isGameRunning(_ gameID: UUID) -> Bool {
        runningSession(for: gameID) != nil
    }

    public func bootstrap() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        syncPopoverStudioFromSettings(force: true)
        if !settings.hasCompletedOnboarding {
            showingOnboarding = true
        }
        await reloadLibrary()
        await refreshRuntimes(repairPermissions: true)
        localSigningManager.refreshSignatureStatus()
        refreshCheckpoints()
        if settings.enableLocalMCPServer {
            syncLocalMCPServerState()
        }
        appUpdateManager.checkIfDue(settings: settings)
    }

    public func syncPopoverStudioFromSettings(force: Bool = false) {
        popoverStudio.syncFromSettings(
            widgets: settings.popoverWidgets,
            spans: settings.resolvedWidgetSpansMap(),
            pinnedItems: settings.pinnedMenuBarItems,
            width: settings.popoverCustomWidth,
            height: settings.popoverCustomHeight,
            force: force
        )
    }

    public func setAppLanguage(_ newLang: AppLanguage) {
        settings.appLanguage = newLang
        for controller in webControllers.values {
            controller.updateLanguage(newLang)
        }
        ocrController?.updateLanguage(newLang)
        onLanguageChanged?()
    }

    public func notifyPopoverLayoutChanged() {
        onPopoverLayoutChanged?()
        onMenuBarPinsChanged?()
    }

    public func openSaveEditor(for game: GameEntry? = nil) {
        if let game {
            saveEditorTargetGame = game
        } else if let first = games.first(where: { $0.engine.isRPGMaker }) {
            saveEditorTargetGame = first
        }
        showMainWindow()
    }

    public func openSettings(_ tab: SettingsTab? = nil, scrollTo anchor: String? = nil, focusSearch: Bool = false) {
        if let tab {
            selectedSettingsTab = tab
            if tab == .menuBarPopover {
                syncPopoverStudioFromSettings(force: true)
            }
        }
        if let anchor {
            pendingSettingsScrollTarget = anchor
        }
        if focusSearch {
            focusSettingsSearchTrigger &+= 1
        } else {
            settingsSearchQuery = ""
        }
        openSettingsAction?(tab, anchor)
    }

    public func openAIStudio(_ tab: AIStudioTab = .liveTranslation) {
        selectedAIStudioTab = tab
        showMainWindow(section: .aiStudio)
    }

    public func openAITroubleshooter(gameID: UUID? = nil, sessionID: UUID? = nil) {
        pendingTroubleshooterGameID = gameID
        pendingTroubleshooterSessionID = sessionID
        selectedAIStudioTab = .diagnosticsLLM
        refreshDiagnosticSessions()
        showMainWindow(section: .aiStudio)
    }

    public func activeGameWindowHints() -> (pids: Set<pid_t>, webWindowNumbers: Set<Int>) {
        var pids: Set<pid_t> = []
        for session in activeSessions where session.isRunning {
            if let pid = session.processIdentifier, pid > 0 {
                pids.insert(pid)
            }
            if let gamePID = session.controlChannel?.readTelemetry().gamePID, gamePID > 0 {
                pids.insert(gamePID)
            }
        }
        let webWinNums = Set(webControllers.values.compactMap { $0.window?.windowNumber })
        return (pids, webWinNums)
    }

    public func checkForAppUpdatesInteractive() {
        openSettings(.updatesAndPermissions, scrollTo: "section-updates")
        checkForAppUpdate(userInitiated: true)
    }

    public func showMainWindow(section: SidebarSection? = nil) {
        if let section {
            selectedSidebar = section
        }
        if let existing = NSApp.windows.first(where: {
            $0.identifier?.rawValue.contains("main") == true || $0.title == PlayfolioBrand.name
        }) {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        openMainWindowAction?()
        NSApp.activate(ignoringOtherApps: true)
    }

    public var filteredGames: [GameEntry] {
        let base: [GameEntry]
        switch selectedSidebar {
        case .allGames:
            base = games
        case .favorites:
            base = games.filter(\.isFavorite)
        case .engine(let engine):
            base = games.filter { $0.engine == engine }
        case .runtimes, .aiStudio, .discover:
            base = games
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.title.lowercased().contains(query) ||
            $0.engine.displayName.lowercased().contains(query) ||
            ($0.subEngineDetail?.lowercased().contains(query) ?? false)
        }
    }

    public func reloadLibrary() async {
        libraryLoadCorruptBackupPath = await libraryStore.currentLoadError()
        var loaded = await libraryStore.games()
        var healedAny = false
        let scanner = fingerprinter
        for idx in loaded.indices {
            let game = loaded[idx]
            guard (game.engine == .rpgMakerMV || game.engine == .rpgMakerMZ),
                  game.preferredBackend == .nwjs,
                  game.warnings.contains(where: { $0.contains("Detected native Node.js plugin reference (child_process)") }) else {
                continue
            }
            if let fresh = try? await Task.detached(priority: .utility, operation: {
                try scanner.detect(at: game.rootURL)
            }).value, fresh.recommendedBackend == .wkWebView {
                var updated = game
                updated.preferredBackend = .wkWebView
                updated.warnings = fresh.warnings
                loaded[idx] = updated
                try? await libraryStore.addOrUpdate(updated)
                healedAny = true
            }
        }
        games = loaded
        await refreshMissingGamePaths()
        refreshStoreUpdateBadges()
        if healedAny {
            onMenuBarPinsChanged?()
        }
    }

    public func refreshMissingGamePaths() async {
        // Attempt zero-config two-tier auto-healing first (file-ID bookmark + mounted SSD unambiguous scan)
        let searchRoots = gatherAutoHealSearchRoots()
        let healed = (try? await libraryStore.autoHealMissingPaths(searchRoots: searchRoots)) ?? []
        if !healed.isEmpty {
            games = await libraryStore.games()
            let first = healed[0].displayTitle
            if healed.count == 1 {
                showToast(t("已自动找回移动后的游戏位置：「\(first)」", "Automatically relocated \"\(first)\""))
            } else {
                showToast(t("已自动找回 \(healed.count) 款移动后的游戏位置", "Automatically relocated \(healed.count) moved game(s)"))
            }
        }

        let snapshot = games.map { ($0.id, $0.rootPath) }
        let missing = await Task.detached(priority: .utility) { () -> Set<UUID> in
            let fm = FileManager.default
            var result: Set<UUID> = []
            for (id, path) in snapshot {
                if !fm.fileExists(atPath: path) {
                    result.insert(id)
                }
            }
            return result
        }.value
        if missingGamePaths != missing {
            missingGamePaths = missing
        }
    }

    public func gatherAutoHealSearchRoots() -> [URL] {
        var roots: [URL] = [builtInGamesRootURL(), effectiveGamesInstallRootURL()]
        for raw in settings.savedGameStoragePaths {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                roots.append(URL(fileURLWithPath: trimmed, isDirectory: true))
            }
        }
        for ext in StorageVolumeInspector.discoverMountedExternalVolumes() {
            let suggestedURL = URL(fileURLWithPath: ext.path, isDirectory: true)
            roots.append(suggestedURL)
            roots.append(suggestedURL.deletingLastPathComponent())
        }
        var seen: Set<String> = []
        return roots.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    public func registerSavedStoragePath(_ path: String) {
        let std = URL(fileURLWithPath: path).standardizedFileURL.path
        let builtIn = builtInGamesRootURL().standardizedFileURL.path
        guard std != builtIn, !std.isEmpty else { return }
        if !settings.savedGameStoragePaths.contains(std) {
            recordSettingsChange(scope: .general, titleZh: "记住外置游戏存储位置", titleEn: "Save Game Storage Location") {
                settings.savedGameStoragePaths.append(std)
            }
        }
    }

    public func pickCustomStorageFolderForSelection(onSelected: @escaping @MainActor (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = t("选择游戏安装目录", "Choose Games Install Folder")
        panel.prompt = t("使用此目录", "Use This Folder")
        panel.message = t("选择用于存放新下载游戏的文件夹（支持外置 SSD，自动保存为常用位置）", "Choose a folder for downloaded games (external SSD supported; saved for reuse)")
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard let self, response == .OK, let url = urls.first else { return }
            let std = url.standardizedFileURL.path
            self.registerSavedStoragePath(std)
            onSelected(std)
        }
    }

    public func moveGameFolderToAnotherLocation(for game: GameEntry) {
        guard runningSession(for: game.id) == nil else {
            bannerError = t("请先停止运行中的游戏，再移动其目录。", "Stop the running game before moving its folder.")
            return
        }
        guard FileManager.default.fileExists(atPath: game.rootPath) else {
            relocateGameFolder(for: game)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = t("移动游戏至其他磁盘", "Move Game to Another Drive")
        panel.prompt = t("移动到此目录", "Move Here")
        panel.message = t("选择目标父目录，Playfolio 会安全复制、更新路径与文件书签，并将旧目录移至废纸篓（完整保留存档与配置）。", "Pick a target parent folder. Playfolio copies safely, updates path & bookmark, and trashes the old copy (saves & settings preserved).")
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard let self, response == .OK, let parentURL = urls.first else { return }
            Task { await self.performMoveGame(game, toParent: parentURL) }
        }
    }

    private func performMoveGame(_ game: GameEntry, toParent parentURL: URL) async {
        let srcURL = game.rootURL.standardizedFileURL
        let folderName = srcURL.lastPathComponent
        let destURL = parentURL.standardizedFileURL.appendingPathComponent(folderName, isDirectory: true)
        guard srcURL.path != destURL.path else { return }
        guard !destURL.path.hasPrefix(srcURL.path + "/") else {
            bannerError = t("不能将游戏目录移动到它自己的子目录内。", "Cannot move a game folder into its own subfolder.")
            return
        }
        guard !FileManager.default.fileExists(atPath: destURL.path) else {
            bannerError = t("目标位置已存在同名目录：\(destURL.path)", "A folder with the same name already exists at \(destURL.path)")
            return
        }

        isBusy = true
        busyMessage = t("正在安全移动「\(game.displayTitle)」至 \(parentURL.lastPathComponent)...", "Moving \"\(game.displayTitle)\" to \(parentURL.lastPathComponent)...")
        defer { isBusy = false; busyMessage = "" }

        do {
            try await Task.detached(priority: .userInitiated) {
                let fm = FileManager.default
                try fm.copyItem(at: srcURL, to: destURL)
                guard fm.fileExists(atPath: destURL.path) else {
                    throw NSError(domain: "Playfolio", code: 1, userInfo: [NSLocalizedDescriptionKey: "Copied directory missing after transfer."])
                }
            }.value

            try await libraryStore.relocateGame(
                id: game.id,
                newRootPath: destURL.path,
                preserveExistingEntryIfMissing: true
            )
            // Move old folder to Trash safely (reversible!)
            try? FileManager.default.trashItem(at: srcURL, resultingItemURL: nil)
            await reloadLibrary()
            showToast(t("已将「\(game.displayTitle)」移动至 \(parentURL.lastPathComponent)（旧目录已移入废纸篓）", "Moved \"\(game.displayTitle)\" to \(parentURL.lastPathComponent) (old copy moved to Trash)"))
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func rebuildRuntimeManagersForCurrentStorageRoot() {
        let trimmed = settings.customRuntimesRootPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let customURL = trimmed.isEmpty ? nil : URL(fileURLWithPath: trimmed, isDirectory: true)
        saveManager.customRuntimesRootURL = customURL
        let newRoot = saveManager.runtimesRootURL
        let newRegistry = RuntimeRegistry(runtimesRootURL: newRoot)
        runtimeRegistry = newRegistry
        storageManager = RuntimeStorageManager(runtimesRootURL: newRoot)
        installManager = RuntimeInstallManager(registry: newRegistry, hardware: hardwareProfile)
        microWineManager = MicroWineManager(saveManager: saveManager, hardware: hardwareProfile)
    }

    public func relocateManagedRuntimesStorage(to newRootURL: URL, moveExisting: Bool) async {
        let stdDest = newRootURL.standardizedFileURL
        let stdSrc = saveManager.runtimesRootURL.standardizedFileURL
        guard stdDest.path != stdSrc.path else { return }
        guard !activeSessions.contains(where: { $0.isRunning && $0.backend != .wkWebView }) else {
            bannerError = t("请先停止运行中的外置引擎游戏，再迁移运行时存储目录。", "Please stop running external-runtime games before moving managed runtimes.")
            return
        }

        isRelocatingRuntimes = true
        defer { isRelocatingRuntimes = false }

        do {
            let resultCount = try await Task.detached(priority: .userInitiated) { () -> Int in
                let fm = FileManager.default
                try fm.createDirectory(at: stdDest, withIntermediateDirectories: true)
                guard fm.fileExists(atPath: stdSrc.path) else { return 0 }
                let items = try fm.contentsOfDirectory(at: stdSrc, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                var moved = 0
                for item in items {
                    let target = stdDest.appendingPathComponent(item.lastPathComponent)
                    if fm.fileExists(atPath: target.path) {
                        continue
                    }
                    try fm.copyItem(at: item, to: target)
                    moved += 1
                }
                if moveExisting {
                    for item in items {
                        let target = stdDest.appendingPathComponent(item.lastPathComponent)
                        if fm.fileExists(atPath: target.path) {
                            try? fm.removeItem(at: item)
                        }
                    }
                }
                return moved
            }.value

            recordSettingsChange(scope: .advancedRuntime, titleZh: "迁移运行时目录", titleEn: "Relocate Runtimes Folder") {
                settings.customRuntimesRootPath = stdDest.path
            }
            rebuildRuntimeManagersForCurrentStorageRoot()
            await refreshRuntimes(forceRecalculateSizes: true)
            showToast(t("已切换运行时目录至 \(stdDest.lastPathComponent)（同步 \(resultCount) 项）", "Switched runtimes folder to \(stdDest.lastPathComponent) (\(resultCount) synced)"))
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func relocateGameFolder(for game: GameEntry) {
        let panel = NSOpenPanel()
        panel.title = t("重新定位「\(game.displayTitle)」游戏目录", "Relocate Folder for \"\(game.displayTitle)\"")
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard response == .OK, let url = urls.first else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.applyGameRelocation(game: game, newURL: url)
            }
        }
    }

    public func applyGameRelocation(game: GameEntry, newURL: URL) async {
        let scanner = fingerprinter
        let resolvedFolder = newURL.hasDirectoryPath ? newURL : newURL.deletingLastPathComponent()
        let detected = await Task.detached(priority: .userInitiated) {
            try? scanner.detect(at: newURL)
        }.value

        let oldRootURL = URL(fileURLWithPath: game.rootPath).standardizedFileURL
        let newRootURL = resolvedFolder.standardizedFileURL

        do {
            let updated = try await libraryStore.relocateGame(
                id: game.id,
                newRootPath: newRootURL.path,
                updatedEntryRelativePath: detected?.entryRelativePath,
                updatedIconRelativePath: detected?.iconRelativePath
            )
            await reloadLibrary()
            if inspectingGame?.id == updated.id {
                inspectingGame = updated
            }
            showToast(t("已更新「\(updated.displayTitle)」路径（存档、时长与配置完整保留）", "Relocated \"\(updated.displayTitle)\" (saves, playtime & settings preserved)"))

            // Check if sibling missing games moved together under the same new parent folder.
            let oldParent = oldRootURL.deletingLastPathComponent().path
            let newParent = newRootURL.deletingLastPathComponent().path
            if oldParent != newParent {
                let candidates = games.filter { $0.id != game.id && missingGamePaths.contains($0.id) }
                let matchingCount = candidates.filter { g in
                    let p = URL(fileURLWithPath: g.rootPath).standardizedFileURL.path
                    guard p.hasPrefix(oldParent + "/") else { return false }
                    let rel = String(p.dropFirst(oldParent.count + 1))
                    let mapped = URL(fileURLWithPath: newParent).appendingPathComponent(rel).path
                    return FileManager.default.fileExists(atPath: mapped)
                }.count
                if matchingCount > 0 {
                    pendingBatchRelocatePrompt = (oldPrefix: oldParent, newPrefix: newParent, count: matchingCount)
                }
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func confirmPendingBatchRelocate() async {
        guard let req = pendingBatchRelocatePrompt else { return }
        pendingBatchRelocatePrompt = nil
        do {
            let count = try await libraryStore.batchRelocatePrefix(oldPrefix: req.oldPrefix, newPrefix: req.newPrefix)
            await reloadLibrary()
            showToast(t("已批量更新 \(count) 款同目录游戏路径 ✓", "Batch-relocated \(count) sibling game(s) ✓"))
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func refreshRuntimes(repairPermissions: Bool = false, forceRecalculateSizes: Bool = false) async {
        let custom = await libraryStore.customRuntimePaths()
        let storage = self.storageManager
        let registry = self.runtimeRegistry
        let wineMgr = self.microWineManager

        let snapshot = await Task.detached(priority: .userInitiated) {
            if repairPermissions {
                storage.repairAllManagedRuntimes()
            }
            let resolved = registry.resolveAll(customPaths: custom, forceRecalculateSizes: forceRecalculateSizes)
            let wineExe = resolved.first(where: { $0.descriptor.id == .microWine })?.executableURL
            let wineStatus = wineMgr.inspectStatus(wineExecutableURL: wineExe)
            let managedBytes = resolved
                .filter(\.isManagedByHakuPlay)
                .reduce(Int64(0)) { $0 + $1.diskSizeBytes } + wineStatus.dxmtBytes
            return (resolved, wineStatus, managedBytes)
        }.value

        resolvedRuntimes = snapshot.0
        resolvedRuntimeMap = Dictionary(uniqueKeysWithValues: snapshot.0.map { ($0.descriptor.id, $0) })
        microWineStatus = snapshot.1
        totalManagedRuntimeBytes = snapshot.2
    }

    public func openInstallLog() {
        reloadInstallLog()
        showingInstallLog = true
    }

    public func reloadInstallLog() {
        let logURL = storageManager.installLogURL
        let fm = FileManager.default
        if !fm.fileExists(atPath: logURL.path) {
            storageManager.appendInstallLog("\(PlayfolioBrand.name) runtime installer log initialized.")
        }
        installLogText = (try? String(contentsOf: logURL, encoding: .utf8)) ?? "Unable to read installer log."
    }

    public func revealInstallLogInFinder() {
        let logURL = storageManager.installLogURL
        let fm = FileManager.default
        if !fm.fileExists(atPath: logURL.path) {
            storageManager.appendInstallLog("\(PlayfolioBrand.name) runtime installer log initialized.")
        }
        NSWorkspace.shared.activateFileViewerSelecting([logURL])
    }

    public func resolvedRuntime(for backend: RuntimeBackend) -> ResolvedRuntime? {
        resolvedRuntimeMap[backend] ?? resolvedRuntimes.first { $0.descriptor.id == backend }
    }

    // MARK: - Runtime Governance (Install, Update Check, Reveal, Uninstall)

    public func installRuntime(_ backend: RuntimeBackend, autoLaunchGame: GameEntry? = nil) {
        installManager.install(backend: backend) { [weak self] in
            guard let self else { return }
            await self.refreshRuntimes()
            await self.updateChecker.checkAll(resolvedRuntimes: self.resolvedRuntimes)
            self.showToast(self.t("已安装 \(backend.shortBadgeName)", "Installed \(backend.shortBadgeName)"))
            if let game = autoLaunchGame {
                await self.launch(game)
            }
        }
    }

    public func cancelRuntimeInstall(_ backend: RuntimeBackend) {
        installManager.cancelInstall(for: backend)
    }

    public func checkForRuntimeUpdates() async {
        if resolvedRuntimes.isEmpty {
            await refreshRuntimes()
        }
        await updateChecker.checkAll(resolvedRuntimes: resolvedRuntimes)
        let updates = updateChecker.availableUpdateCount
        if updates > 0 {
            showToast(t("发现 \(updates) 个运行时可更新", "Found \(updates) runtime update(s)"))
        } else {
            showToast(t("已检测全部运行时 · 均为最新版", "Checked all runtimes · Up to date"))
        }
    }

    public func checkSingleRuntimeUpdate(for backend: RuntimeBackend) async {
        if resolvedRuntimes.isEmpty {
            await refreshRuntimes()
        }
        guard let resolved = resolvedRuntime(for: backend) else { return }
        await updateChecker.checkSingle(resolvedRuntime: resolved)
        if case .updateAvailable(_, let latest) = updateChecker.status(for: backend) {
            showToast(t("\(backend.shortBadgeName) 有新版本: \(latest)", "Update available for \(backend.shortBadgeName): \(latest)"))
        } else if case .upToDate(let latest) = updateChecker.status(for: backend) {
            showToast(t("\(backend.shortBadgeName) 已是最新版 (\(latest))", "\(backend.shortBadgeName) is up to date (\(latest))"))
        } else if case .failed(let raw) = updateChecker.status(for: backend) {
            let reason = RuntimeUpdateChecker.localizedFailureSummary(for: raw, lang: lang)
            showToast(t("\(backend.shortBadgeName) 检查失败：\(reason)", "\(backend.shortBadgeName) check failed: \(reason)"))
        }
    }

    public func revealRuntimeInFinder(_ resolved: ResolvedRuntime) {
        if let url = resolved.revealURL ?? storageManager.revealURL(for: resolved) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            openRuntimesFolder()
        }
    }

    public func uninstallRuntime(_ backend: RuntimeBackend, moveToTrash: Bool) async {
        let storage = storageManager
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try storage.uninstall(backend: backend, moveToTrash: moveToTrash)
            }.value
            await refreshRuntimes()
            await updateChecker.checkAll(resolvedRuntimes: resolvedRuntimes)
            let verb = result.movedToTrash ? t("已移至废纸篓：", "Moved to Trash: ") : t("已彻底卸载：", "Removed: ")
            let suffix = t("（释放 \(result.formattedReclaimedSize)）", " (reclaimed \(result.formattedReclaimedSize))")
            showToast("\(verb)\(backend.shortBadgeName)\(suffix)")
        } catch {
            bannerError = error.localizedDescription
        }
    }

    // MARK: - Tier 3 Micro-Wine Container & DXMT Actions

    public func installDXMT() {
        guard dxmtInstallTask == nil else { return }
        dxmtInstallState = .fetchingMetadata
        let wineMgr = microWineManager

        dxmtInstallTask = Task { [weak self] in
            guard let self else { return }
            defer { self.dxmtInstallTask = nil }
            do {
                let version = try await wineMgr.installDXMT { [weak self] progress, detail in
                    Task { @MainActor [weak self] in
                        guard let self, self.dxmtInstallTask != nil else { return }
                        self.dxmtInstallState = .downloading(progress: progress, detail: detail)
                    }
                }
                self.dxmtInstallState = .installed(wineMgr.dxmtRootURL)
                await self.refreshRuntimes()
                self.showToast("Installed DXMT \(version) (Direct3D 10/11 → Metal)")
            } catch {
                let nsError = error as NSError
                let isCancel = error is CancellationError
                    || Task.isCancelled
                    || (error as? URLError)?.code == .cancelled
                    || (nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled)
                if isCancel {
                    self.dxmtInstallState = .idle
                } else {
                    self.dxmtInstallState = .failed(error.localizedDescription)
                }
            }
        }
    }

    public func cancelDXMTInstall() {
        dxmtInstallTask?.cancel()
        dxmtInstallTask = nil
        dxmtInstallState = .idle
    }

    public func uninstallDXMT(moveToTrash: Bool = true) async {
        let mgr = microWineManager
        do {
            let reclaimed = try await Task.detached(priority: .userInitiated) {
                try mgr.uninstallDXMT(moveToTrash: moveToTrash)
            }.value
            dxmtInstallState = .idle
            await refreshRuntimes()
            showToast("Removed DXMT (reclaimed \(RuntimeStorageManager.formatBytes(reclaimed)))")
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func initializeDefaultWinePrefix() async {
        guard let wineExe = resolvedRuntime(for: .microWine)?.executableURL else {
            bannerError = LaunchError.runtimeNotInstalled(.microWine).localizedDescription
            return
        }
        isBusy = true
        busyMessage = "Initializing Micro-Wine container (CJK fonts & Shift-JIS)..."
        defer { isBusy = false; busyMessage = "" }
        do {
            let cfg = WineGameConfig()
            try await microWineManager.provisionPrefixIfNeeded(
                prefixURL: microWineManager.defaultPrefixURL,
                wineExecutable: wineExe,
                config: cfg,
                useDXMT: microWineManager.shouldUseDXMT(config: cfg),
                forceReapply: true
            )
            await refreshRuntimes()
            showToast("Micro-Wine container & CJK fonts verified")
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func resetDefaultWinePrefix() async {
        let wineExe = resolvedRuntime(for: .microWine)?.executableURL
        let mgr = microWineManager
        let prefix = mgr.defaultPrefixURL
        do {
            try await Task.detached(priority: .userInitiated) {
                try mgr.resetPrefix(at: prefix, wineExecutable: wineExe)
            }.value
            await refreshRuntimes()
            showToast(t("已重置 Micro-Wine 容器前缀", "Reset Micro-Wine container prefix"))
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func openWinePrefixDriveC(for game: GameEntry? = nil) {
        let prefixURL = game.map { microWineManager.prefixURL(for: $0) } ?? microWineManager.defaultPrefixURL
        let driveC = prefixURL.appendingPathComponent("drive_c", isDirectory: true)
        let target = FileManager.default.fileExists(atPath: driveC.path) ? driveC : prefixURL
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }

    public func openWineConfig(for game: GameEntry? = nil) {
        guard let wineExe = resolvedRuntime(for: .microWine)?.executableURL else {
            bannerError = LaunchError.runtimeNotInstalled(.microWine).localizedDescription
            return
        }
        let prefixURL = game.map { microWineManager.prefixURL(for: $0) } ?? microWineManager.defaultPrefixURL
        do {
            let pid = try microWineManager.launchWinecfg(prefixURL: prefixURL, wineExecutable: wineExe)
            if pid > 1 {
                trackedAuxiliaryPIDs.insert(pid)
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func killWineServer(for game: GameEntry? = nil) {
        guard let wineExe = resolvedRuntime(for: .microWine)?.executableURL else { return }
        let prefixURL = game.map { microWineManager.prefixURL(for: $0) } ?? microWineManager.defaultPrefixURL
        let mgr = microWineManager
        Task.detached(priority: .userInitiated) {
            mgr.killWineserver(prefixURL: prefixURL, wineExecutable: wineExe)
        }
        showToast(t("正在停止 wineserver（\(prefixURL.lastPathComponent)）", "Stopping wineserver for \(prefixURL.lastPathComponent)"))
    }

    // MARK: - Import Workflows (Single Game & Batch Folder Scan)

    public func pickAndImportFolder() {
        let panel = NSOpenPanel()
        panel.title = t("导入游戏文件夹、.exe 或 .swf", "Import Game Folder(s), .exe, or .swf")
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        var types: [UTType] = [.folder]
        if let swfType = UTType(filenameExtension: "swf") { types.append(swfType) }
        if let exeType = UTType(filenameExtension: "exe") { types.append(exeType) }
        panel.allowedContentTypes = types
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard response == .OK else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                for url in urls {
                    await self.importURL(url)
                }
            }
        }
    }

    public func pickAndImportArchive() {
        let panel = NSOpenPanel()
        panel.title = t("导入游戏压缩包（自动识别 Shift-JIS/GBK 编码）", "Import Game Archive (Auto Shift-JIS/GBK Decoding)")
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.zip]
        if let sevenZ = UTType(filenameExtension: "7z") { types.append(sevenZ) }
        if let rar = UTType(filenameExtension: "rar") { types.append(rar) }
        panel.allowedContentTypes = types
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard response == .OK, let url = urls.first else { return }
            Task { @MainActor [weak self] in
                await self?.importURL(url)
            }
        }
    }

    public func importURL(_ url: URL) async {
        let ext = url.pathExtension.lowercased()
        if ["zip", "7z", "rar"].contains(ext) {
            await importArchive(at: url)
            return
        }

        isBusy = true
        busyMessage = "Scanning \(url.lastPathComponent)..."
        defer { isBusy = false; busyMessage = "" }

        do {
            let scanner = fingerprinter
            let results = try await Task.detached(priority: .userInitiated) {
                try scanner.scanBatch(at: url)
            }.value
            var lastImported: GameEntry?
            for result in results {
                let entry = makeGameEntry(from: result)
                try await libraryStore.addOrUpdate(entry)
                lastImported = entry
            }
            await reloadLibrary()
            if let last = lastImported {
                selectedGameID = last.id
                if results.count == 1 {
                    let ready = resolvedRuntime(for: last.preferredBackend)?.isAvailable ?? false
                    let hint = ready ? "\(last.preferredBackend.shortBadgeName) ready" : "Install \(last.preferredBackend.shortBadgeName) in 1 click"
                    showToast("Imported \"\(last.displayTitle)\" (\(last.engine.shortBadge) · \(hint))")
                } else {
                    showToast("Imported \(results.count) games from \"\(url.lastPathComponent)\"")
                }
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    private func importArchive(at archiveURL: URL) async {
        let installRoot = effectiveGamesInstallRootURL()
        if !StorageVolumeInspector.isPathVolumeMounted(installRoot.path) {
            bannerError = t(
                "默认游戏安装盘未连接：\(installRoot.path)。请先插入外置硬盘或在「设置 → 通用」切换安装目录。",
                "Default games volume is not mounted: \(installRoot.path). Reconnect the drive or change the install folder in Settings → General."
            )
            return
        }

        isBusy = true
        busyMessage = t(
            "正在解压 \(archiveURL.lastPathComponent)（自动检测 Shift-JIS/GBK/UTF-8）...",
            "Extracting \(archiveURL.lastPathComponent) (detecting Shift-JIS/GBK/UTF-8)..."
        )
        defer { isBusy = false; busyMessage = "" }

        let baseName = archiveURL.deletingPathExtension().lastPathComponent
        let dest = installRoot.appendingPathComponent("\(baseName)-\(UUID().uuidString.prefix(6))", isDirectory: true)

        do {
            let extractor = archiveExtractor
            let extractResult = try await Task.detached(priority: .userInitiated) {
                try extractor.extract(archiveURL: archiveURL, to: dest)
            }.value

            let scanner = fingerprinter
            let results = try await Task.detached(priority: .userInitiated) {
                try scanner.scanBatch(at: extractResult.destinationURL)
            }.value
            var lastEntry: GameEntry?
            for fingerprint in results {
                let entry = makeGameEntry(from: fingerprint)
                try await libraryStore.addOrUpdate(entry)
                lastEntry = entry
            }
            await reloadLibrary()
            if let last = lastEntry {
                selectedGameID = last.id
                if results.count == 1 {
                    showToast("Extracted \(extractResult.extractedFileCount) files (\(extractResult.detectedFilenameEncoding)) → \"\(last.displayTitle)\"")
                } else {
                    showToast("Extracted & imported \(results.count) games (\(extractResult.detectedFilenameEncoding))")
                }
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    private func makeGameEntry(from result: FingerprintResult) -> GameEntry {
        let mtoolPath = result.resolvedRootURL.appendingPathComponent("ManualTransFile.json")
        let hasMTool = FileManager.default.fileExists(atPath: mtoolPath.path)
        return GameEntry(
            title: result.suggestedTitle,
            rootPath: result.resolvedRootURL.path,
            engine: result.engine,
            subEngineDetail: result.subEngineDetail,
            preferredBackend: result.recommendedBackend,
            entryRelativePath: result.entryRelativePath,
            iconRelativePath: result.iconRelativePath,
            encodingPreference: result.suggestedEncoding,
            mtoolDictionaryPath: hasMTool ? mtoolPath.path : nil,
            warnings: result.warnings,
            rootBookmarkData: GameEntry.createBookmarkData(for: result.resolvedRootURL)
        )
    }

    public func createAndImportDemoGame() async {
        let demoDir = saveManager.importedGamesRootURL.appendingPathComponent("HakuPlay-Demo-RPG", isDirectory: true)
        do {
            _ = try DemoGameBuilder().createDemoGame(at: demoDir)
            await importURL(demoDir)
        } catch {
            bannerError = error.localizedDescription
        }
    }

    // MARK: - Launch & Session Management

    public func launch(_ requestedGame: GameEntry) async {
        do {
            // Check path existence FIRST (attempting zero-config auto-heal before alerting user!)
            var launchGame = requestedGame
            if !FileManager.default.fileExists(atPath: launchGame.rootPath) {
                let healed = (try? await libraryStore.autoHealMissingPaths(searchRoots: gatherAutoHealSearchRoots())) ?? []
                if let match = healed.first(where: { $0.id == launchGame.id }) {
                    launchGame = match
                    games = await libraryStore.games()
                    showToast(t("已自动找回移动后的游戏位置：「\(launchGame.displayTitle)」", "Auto-relocated \"\(launchGame.displayTitle)\""))
                }
            }
            guard FileManager.default.fileExists(atPath: launchGame.rootPath) else {
                await refreshMissingGamePaths()
                let isExternal = launchGame.rootPath.hasPrefix("/Volumes/")
                let msg = isExternal
                    ? t("找不到「\(launchGame.displayTitle)」所在的外置磁盘路径，请插入磁盘或重新定位目录。", "External volume path for \"\(launchGame.displayTitle)\" is unavailable. Reconnect the drive or relocate the folder.")
                    : t("找不到「\(launchGame.displayTitle)」的游戏目录（可能已被移动或重命名）。", "Game folder for \"\(launchGame.displayTitle)\" could not be found (it may have been moved or renamed).")
                showToast(msg, actionTitle: t("重新定位...", "Relocate...")) { [weak self] in
                    self?.relocateGameFolder(for: launchGame)
                }
                return
            }
            let game = launchGame

            // Silently refresh built-in Demo RPG assets (e.g. HP / Audio / NoClip) if upgraded from an older build
            _ = DemoGameBuilder().upgradeDemoGameIfNeeded(at: game.rootURL)

            let saveDir = try saveManager.saveDirectory(for: game.id)
            let configDir = try saveManager.configDirectory(for: game.id)
            let customPaths = await libraryStore.customRuntimePaths()
            let resolved = runtimeRegistry.resolve(
                game.preferredBackend,
                customPath: customPaths[game.preferredBackend],
                includeDiskSize: false
            )

            let sessionID = UUID()
            let companionDylibURL = SessionControlChannel.locateCompanionDylib()
            let controlChannel: SessionControlChannel? = (
                SessionControlChannel.supportsCompanionInjection(backend: game.preferredBackend) && companionDylibURL != nil
            ) ? SessionControlChannel(sessionID: sessionID, renderEnabled: !game.usesNativeWineWindow) : nil

            let activeWinePrefixes = Set(
                activeSessions
                    .filter { $0.isRunning && $0.backend == .microWine }
                    .compactMap(\.activeWinePrefixPath)
            )
            let resolvedConfig = GameLaunchConfigResolver.resolve(
                game: game,
                globalEnhancementMode: settings.enhancementMode ?? .original,
                globalEnhancementLimit: settings.enhancementLimit,
                globalSpeed: settings.defaultGameSpeed,
                globalVolume: settings.defaultGameVolume,
                globalStartMuted: settings.defaultStartMuted,
                runtimeDefaults: settings.runtimeDefaults
            )
            let wineMgr = self.microWineManager
            let allGamesSnap = self.games
            let rtDefaultsSnap = self.settings.runtimeDefaults
            let containerInspection: WineContainerInspection? = (game.preferredBackend == .microWine)
                ? await Task.detached(priority: .userInitiated) {
                    wineMgr.inspectContainer(
                        for: game,
                        allGames: allGamesSnap,
                        activePrefixPaths: activeWinePrefixes,
                        runtimeDefaults: rtDefaultsSnap
                    )
                }.value
                : nil
            let effectivePrefixURL = containerInspection?.resolvedPrefixURL

            let localLauncher = self.launcher
            let localSaveMgr = self.saveManager
            let localHW = self.hardwareProfile
            let shmPath = controlChannel?.fileURL.path
            let runtimeExeURL = resolved.executableURL
            let plan: LaunchPlan
            do {
                plan = try await Task.detached(priority: .userInitiated) {
                    try localLauncher.buildLaunchPlan(
                        for: game,
                        runtimeURL: runtimeExeURL,
                        saveDirectoryURL: saveDir,
                        configDirectoryURL: configDir,
                        hardware: localHW,
                        saveManager: localSaveMgr,
                        sessionID: sessionID,
                        controlSHMPath: shmPath,
                        companionDylibURL: companionDylibURL,
                        winePrefixOverrideURL: effectivePrefixURL,
                        runtimeDefaults: rtDefaultsSnap
                    )
                }.value
            } catch {
                controlChannel?.closeAndCleanup()
                throw error
            }

            let dxmtInspection: MicroWineManager.DXMTConfigInspection? = (plan.backend == .microWine)
                ? microWineManager.inspectDXMTConfig(
                    config: resolvedConfig.wineConfig,
                    gameRootURL: game.rootURL,
                    useDXMT: microWineManager.shouldUseDXMT(config: resolvedConfig.wineConfig, game: game)
                )
                : nil
            let dxmtSwapchainFactor: Double? = (dxmtInspection?.isSwapchainUpscalingActive == true)
                ? dxmtInspection?.effectiveFactor
                : nil

            let initialSpeed = resolvedConfig.speed
            let initialVolume = resolvedConfig.volume
            let initialMuted = resolvedConfig.startMuted
            let hasGameDisplayOverride = game.enhancementModeOverride != nil || game.enhancementLimitOverride != nil
            let initialHDFactor: HDUpscaleFactor
            let initialHDStyle: HDUpscaleStyle
            let initialLimit = resolvedConfig.enhancementLimit
            if game.usesNativeWineWindow || dxmtSwapchainFactor != nil {
                initialHDFactor = .off1x
                initialHDStyle = resolvedConfig.enhancementMode.style
            } else if !hasGameDisplayOverride && settings.enhancementMode == nil {
                initialHDFactor = settings.defaultUpscaleFactor
                initialHDStyle = settings.upscaleStyle
            } else {
                initialHDFactor = resolvedConfig.enhancementMode.factor
                initialHDStyle = resolvedConfig.enhancementMode.style
            }
            controlChannel?.updateControl(
                speed: initialSpeed,
                volume: initialVolume,
                muted: initialMuted,
                upscaleMode: initialHDStyle.companionModeCode(factor: initialHDFactor),
                upscaleScaleFactor: initialHDFactor.floatScale,
                limitWidth: UInt32(dxmtSwapchainFactor != nil ? 0 : initialLimit.rawValue)
            )

            if plan.backend == .microWine, let wineExe = resolved.executableURL {
                let prefixURL = effectivePrefixURL ?? microWineManager.prefixURL(for: game)
                let cloneMgr = self.microWineManager
                if !cloneMgr.isPrefixProvisioned(at: prefixURL) {
                    _ = await Task.detached(priority: .userInitiated) {
                        cloneMgr.cloneDefaultPrefixIfPossible(to: prefixURL, activePrefixPaths: activeWinePrefixes)
                    }.value
                }
                let alreadyBooted = microWineManager.isPrefixProvisioned(at: prefixURL)
                let needsUpgrade = microWineManager.needsPrefixUpgrade(at: prefixURL)
                let needsRegistrySync = alreadyBooted && microWineManager.needsManagedRegistrySync(at: prefixURL, config: resolvedConfig.wineConfig)
                let sharedIsBusy = (prefixURL == microWineManager.defaultPrefixURL) && activeWinePrefixes.contains(prefixURL.path)
                if (!alreadyBooted || needsUpgrade || needsRegistrySync) && !sharedIsBusy {
                    isBusy = true
                    busyMessage = alreadyBooted
                        ? "Upgrading Micro-Wine CJK fonts & registry..."
                        : "Initializing Micro-Wine container (CJK fonts & Shift-JIS)..."
                    defer { isBusy = false; busyMessage = "" }
                    try await microWineManager.provisionPrefixIfNeeded(
                        prefixURL: prefixURL,
                        wineExecutable: wineExe,
                        config: resolvedConfig.wineConfig,
                        useDXMT: microWineManager.shouldUseDXMT(config: resolvedConfig.wineConfig, game: game)
                    )
                    await refreshRuntimes()
                }
            }

            if plan.usesEmbeddedWebRuntime {
                controlChannel?.closeAndCleanup()
                if let existing = webControllers[game.id] {
                    existing.showAndFocus()
                    return
                }

                let dict = MToolDictionary()
                let session = RunningSession(id: sessionID, game: game, backend: .wkWebView)
                session.speedMultiplier = initialSpeed
                session.volume = initialVolume
                session.isMuted = initialMuted
                session.upscaleFactor = initialHDFactor
                session.upscaleStyle = initialHDStyle
                session.enhancementLimit = initialLimit
                session.supportsLiveSpeed = true
                session.supportsLiveAudio = true
                let webManifest = SessionDiagnosticManifest(
                    sessionID: sessionID,
                    appVersion: appUpdateManager.currentVersion.formatted,
                    appEdition: hardwareProfile.editionLabel,
                    hardware: hardwareProfile,
                    gameID: game.id,
                    gameTitle: game.displayTitle,
                    gameEngine: game.engine.rawValue,
                    gameRootPath: game.rootURL.path,
                    saveDirectoryPath: saveDir.path,
                    backend: RuntimeBackend.wkWebView.rawValue,
                    executablePath: nil,
                    arguments: [],
                    workingDirectoryPath: game.rootURL.path,
                    environment: [:],
                    launchNotes: ["Embedded WKWebView runtime"]
                )
                diagnosticsStore.beginSession(manifest: webManifest)
                let diagStore = diagnosticsStore
                session.onRawLogChunk = { chunk in
                    diagStore.appendLog(sessionID: sessionID, chunk: chunk)
                }
                activeSessions.append(session)

                let controller = WebGameWindowController(
                    game: game,
                    saveDirectoryURL: saveDir,
                    mtoolDictionary: dict,
                    initialSpeed: initialSpeed,
                    initialVolume: initialVolume,
                    initialMuted: initialMuted,
                    initialUpscaleFactor: initialHDFactor,
                    initialUpscaleStyle: initialHDStyle,
                    initialLimit: initialLimit,
                    onEnhancement: { [weak self, weak session] mode in
                        guard let session else { return }
                        self?.updateSessionControl(session, upscaleFactor: mode.factor, upscaleStyle: mode.style)
                    },
                    onPresentation: { [weak session] info in
                        guard let session, info.mode == session.enhancement.rawValue,
                              info.limit == session.enhancementLimit.rawValue else { return }
                        session.webPresentation = info
                    },
                    language: settings.appLanguage,
                    autoSnapshotBeforeTrainer: settings.autoSnapshotBeforeTrainer,
                    enableMissingImageGuard: resolvedConfig.webEnableMissingImageGuard,
                    enableAudioSiblingFallback: resolvedConfig.webEnableAudioSiblingFallback,
                    customUserScript: resolvedConfig.webCustomUserScript,
                    enableDebugTestMode: resolvedConfig.enableNativeDebugMode,
                    mountedScriptPaths: resolvedConfig.mountedTrainerScripts,
                    onOpenOCROverlay: { [weak self] anchorWindow in
                        self?.toggleOCROverlay(anchorWindow: anchorWindow)
                    },
                    onAudioSpeedChanged: { [weak self] speed, volume, muted in
                        session.speedMultiplier = speed
                        session.volume = volume
                        session.isMuted = muted
                        self?.onPopoverLayoutChanged?()
                        self?.onMenuBarPinsChanged?()
                    },
                    onFPSMeasured: { [weak self] fps in
                        self?.telemetryMonitor.reportLiveFPS(sessionID: session.id, fps: fps, source: .webRuntimeRAF)
                    },
                    onDiagnosticLog: { [weak session] line in
                        Task { @MainActor in
                            session?.appendLog(line)
                        }
                    },
                    onLiveDialogue: { [weak self] event in
                        Task { @MainActor [weak self] in
                            self?.ocrController?.ingestLiveDialogue(event)
                        }
                    },
                    onWindowClosed: { [weak self] elapsed in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            let errors = LaunchDiagnosticsAnalyzer.filterLogNoise(session.logs)
                                .filter { $0.lowercased().contains("error") || $0.lowercased().contains("failed") || $0.lowercased().contains("blocked") }
                            self.diagnosticsStore.finishSession(
                                sessionID: session.id,
                                exitCode: 0,
                                wasTerminatedByUser: true,
                                filteredErrors: errors
                            )
                            session.markEmbeddedClosed()
                            self.webControllers.removeValue(forKey: game.id)
                            self.activeSessions.removeAll { $0.id == session.id }
                            try? await self.libraryStore.recordSessionPlayTime(id: game.id, elapsed: elapsed)
                            await self.reloadLibrary()
                        }
                    }
                )
                webControllers[game.id] = controller
                controller.showAndFocus()
                return
            }

            // Auto-prune stale exited sessions for the same game on relaunch
            let staleIDs = activeSessions.filter { !$0.isRunning && $0.game.id == game.id }.map(\.id)
            activeSessions.removeAll { !$0.isRunning && $0.game.id == game.id }
            for sid in staleIDs { sessionDiagnostics.removeValue(forKey: sid) }

            let session = RunningSession(id: sessionID, game: game, backend: plan.backend)
            session.controlChannel = controlChannel
            session.activeWinePrefixPath = effectivePrefixURL?.path
            session.wineExecutableURL = resolved.executableURL
            session.dxmtSwapchainUpscalingFactor = dxmtSwapchainFactor
            session.speedMultiplier = initialSpeed
            session.volume = initialVolume
            session.isMuted = initialMuted
            session.upscaleFactor = initialHDFactor
            session.upscaleStyle = initialHDStyle
            session.enhancementLimit = initialLimit
            session.supportsLiveSpeed = (controlChannel != nil)
            session.supportsLiveAudio = (controlChannel != nil)
            session.onProcessStarted = { [weak self] _ in
                self?.syncTelemetrySessions()
            }
            let resolvedExe = resolved.executableURL
            session.onLogsAppended = { [weak self] currentLogs in
                guard let self,
                      !session.wasTerminatedByUser,
                      self.sessionDiagnostics[session.id] == nil else { return }
                let now = CFAbsoluteTimeGetCurrent()
                let lastScan = self.lastLiveDiagnosticScanBySession[session.id] ?? 0
                let hasUrgentKeyword = currentLogs.contains("dyld[") || currentLogs.contains("Library not loaded") || currentLogs.contains("err:seh")
                guard hasUrgentKeyword || (now - lastScan) >= 2.0 else { return }
                self.lastLiveDiagnosticScanBySession[session.id] = now
                let sid = session.id
                let backendCopy = plan.backend
                Task.detached(priority: .utility) { [weak self] in
                    guard let report = LaunchDiagnosticsAnalyzer.analyze(
                        game: game,
                        backend: backendCopy,
                        exitCode: nil,
                        logs: currentLogs,
                        wineExecutableURL: resolvedExe,
                        sessionID: sid
                    ) else { return }
                    await MainActor.run {
                        guard let self,
                              !session.wasTerminatedByUser,
                              self.sessionDiagnostics[sid] == nil else { return }
                        self.sessionDiagnostics[sid] = report
                        if self.activeDiagnostic == nil {
                            self.activeDiagnostic = report
                        }
                    }
                }
            }
            let extManifest = SessionDiagnosticManifest(
                sessionID: sessionID,
                appVersion: appUpdateManager.currentVersion.formatted,
                appEdition: hardwareProfile.editionLabel,
                hardware: hardwareProfile,
                gameID: game.id,
                gameTitle: game.displayTitle,
                gameEngine: game.engine.rawValue,
                gameRootPath: game.rootURL.path,
                saveDirectoryPath: saveDir.path,
                backend: plan.backend.rawValue,
                executablePath: plan.executableURL?.path,
                arguments: plan.arguments,
                workingDirectoryPath: plan.workingDirectoryURL.path,
                environment: plan.environment,
                winePrefixPath: effectivePrefixURL?.path,
                generatedConfigPath: plan.generatedConfigURL?.path,
                launchNotes: plan.notes
            )
            diagnosticsStore.beginSession(manifest: extManifest)
            let extDiagStore = diagnosticsStore
            session.onRawLogChunk = { chunk in
                extDiagStore.appendLog(sessionID: sessionID, chunk: chunk)
            }
            activeSessions.append(session)

            do {
                try session.startProcess(plan: plan) { [weak self] elapsed in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if let tailer = self.dialogueTailers.removeValue(forKey: sessionID) {
                            tailer.stop()
                        }
                        self.lastLiveDiagnosticScanBySession.removeValue(forKey: sessionID)
                        self.syncTelemetrySessions()
                        self.onSessionsChanged?()
                        self.onMenuBarPinsChanged?()
                        let filteredErrs = LaunchDiagnosticsAnalyzer.filterLogNoise(session.logs)
                            .filter { $0.lowercased().contains("error") || $0.lowercased().contains("err:") || $0.lowercased().contains("failed") || $0.lowercased().contains("exception") || $0.lowercased().contains("dyld") }
                        self.diagnosticsStore.finishSession(
                            sessionID: session.id,
                            exitCode: session.exitCode,
                            wasTerminatedByUser: session.wasTerminatedByUser,
                            filteredErrors: filteredErrs
                        )
                        if !session.wasTerminatedByUser, let code = session.exitCode, code != 0 {
                            if let report = LaunchDiagnosticsAnalyzer.analyze(
                                game: game,
                                backend: plan.backend,
                                exitCode: code,
                                logs: session.logs,
                                wineExecutableURL: resolvedExe,
                                sessionID: session.id
                            ) {
                                self.sessionDiagnostics[session.id] = report
                                self.activeDiagnostic = report
                            }
                        }
                        try? await self.libraryStore.recordSessionPlayTime(id: game.id, elapsed: elapsed)
                        await self.reloadLibrary()
                    }
                }
                syncTelemetrySessions()
                if let logURL = plan.liveDialogueLogURL {
                    let tailer = LiveDialogueFileTailer(
                        fileURL: logURL,
                        gameID: game.id,
                        gameTitle: game.displayTitle,
                        engineLabel: plan.backend.shortBadgeName
                    ) { [weak self] event in
                        self?.ocrController?.ingestLiveDialogue(event)
                    }
                    tailer.start()
                    dialogueTailers[sessionID] = tailer
                }
            } catch {
                controlChannel?.closeAndCleanup()
                session.controlChannel = nil
                activeSessions.removeAll { $0.id == session.id }
                throw error
            }

            showToast(t("已通过 \(plan.backend.shortBadgeName) 启动「\(game.displayTitle)」", "Launched \(game.displayTitle) via \(plan.backend.shortBadgeName)"))
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func performDiagnosticAction(_ action: DiagnosticQuickAction, for report: LaunchDiagnosticReport) async {
        let currentGame = games.first(where: { $0.id == report.game.id }) ?? report.game

        switch action {
        case .switchBackendAndRelaunch(let newBackend):
            activeDiagnostic = nil
            if let sid = report.sessionID,
               let running = activeSessions.first(where: { $0.id == sid && $0.isRunning }) {
                running.terminate()
            }
            var updated = currentGame
            updated.preferredBackend = newBackend
            await updateGame(updated)
            if resolvedRuntime(for: newBackend)?.isAvailable == true {
                await launch(updated)
            } else if RuntimeInstallCatalog.canAutoInstall(newBackend) {
                selectedSidebar = .runtimes
                installRuntime(newBackend, autoLaunchGame: updated)
            } else {
                selectedSidebar = .runtimes
            }

        case .upgradeMicroWineToCX:
            activeDiagnostic = nil
            if let sid = report.sessionID,
               let running = activeSessions.first(where: { $0.id == sid && $0.isRunning }) {
                running.terminate()
            }
            var updated = currentGame
            updated.preferredBackend = .microWine
            await updateGame(updated)
            selectedSidebar = .runtimes
            installRuntime(.microWine, autoLaunchGame: updated)

        case .switchLocaleAndRelaunch(let locale):
            activeDiagnostic = nil
            if let sid = report.sessionID,
               let running = activeSessions.first(where: { $0.id == sid && $0.isRunning }) {
                running.terminate()
            }
            var updated = currentGame
            updated.localePreset = locale
            await updateGame(updated)
            await launch(updated)

        case .switchWineGraphicsAndRelaunch(let gfx):
            activeDiagnostic = nil
            if let sid = report.sessionID,
               let running = activeSessions.first(where: { $0.id == sid && $0.isRunning }) {
                running.terminate()
            }
            var updated = currentGame
            var wineCfg = updated.wineConfig ?? WineGameConfig()
            wineCfg.graphicsBackend = gfx
            updated.wineConfig = wineCfg
            await updateGame(updated)
            await launch(updated)

        case .openGameSettings:
            activeDiagnostic = nil
            inspectingGame = currentGame

        case .openRuntimeManager:
            activeDiagnostic = nil
            selectedSidebar = .runtimes

        case .viewFullLogs:
            activeDiagnostic = nil
            if let sid = report.sessionID,
               let session = activeSessions.first(where: { $0.id == sid }) {
                viewingSessionLogs = session
            } else if let latest = activeSessions.last(where: { $0.game.id == currentGame.id }) {
                viewingSessionLogs = latest
            }

        case .revealGameFolder:
            NSWorkspace.shared.activateFileViewerSelecting([currentGame.rootURL])
        }
    }

    public func stopSession(_ session: RunningSession) {
        if let tailer = dialogueTailers.removeValue(forKey: session.id) {
            tailer.stop()
        }
        if session.backend == .wkWebView {
            if let wc = webControllers[session.game.id] {
                wc.window?.close()
            } else {
                session.markEmbeddedClosed()
                activeSessions.removeAll { $0.id == session.id }
            }
        } else {
            let sharedPrefixByOther = session.backend == .microWine && session.activeWinePrefixPath != nil && activeSessions.contains {
                $0.id != session.id && $0.isRunning && $0.backend == .microWine && $0.activeWinePrefixPath == session.activeWinePrefixPath
            }
            session.terminate(gracefulTimeout: 1.2, forceKillWineserver: session.backend == .microWine && !sharedPrefixByOther, synchronously: false)
        }
    }

    public func focusSession(_ session: RunningSession) {
        selectedControlSessionID = session.id
        if session.backend == .wkWebView {
            webControllers[session.game.id]?.showAndFocus()
        } else {
            let pid = session.controlChannel?.readTelemetry().gamePID ?? session.processIdentifier
            if let pid, let app = NSRunningApplication(processIdentifier: pid) {
                app.activate(options: [.activateAllWindows])
            }
        }
    }

    public func dismissSession(_ session: RunningSession) {
        activeSessions.removeAll { $0.id == session.id }
        sessionDiagnostics.removeValue(forKey: session.id)
    }

    public func clearExitedSessions() {
        let exitedIDs = activeSessions.filter { !$0.isRunning }.map(\.id)
        activeSessions.removeAll { !$0.isRunning }
        for sid in exitedIDs { sessionDiagnostics.removeValue(forKey: sid) }
    }

    public func terminateAllRunningProcesses() {
        terminateAllRunningProcessesSynchronously()
    }

    public func terminateAllRunningProcessesSynchronously() {
        for (_, tailer) in dialogueTailers {
            tailer.stop()
        }
        dialogueTailers.removeAll()

        // Flush translation cache synchronously (best-effort) before exiting.
        translationCache.flushSync()

        // Record diagnostics & playtime for running WKWebView games and close their windows.
        for session in activeSessions where session.isRunning && session.backend == .wkWebView {
            let elapsed = Date().timeIntervalSince(session.startedAt)
            diagnosticsStore.finishSession(
                sessionID: session.id,
                exitCode: 0,
                wasTerminatedByUser: true,
                filteredErrors: []
            )
            session.markEmbeddedClosed()
            webControllers.removeValue(forKey: session.game.id)?.window?.close()
            let store = libraryStore
            let gameID = session.game.id
            let sem = DispatchSemaphore(value: 0)
            Task.detached {
                try? await store.recordSessionPlayTime(id: gameID, elapsed: elapsed)
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 0.5)
        }

        // Collect all unique active Wine prefixes so each wineserver is stopped cleanly once.
        var winePrefixesToKill: [String: URL] = [:]
        for session in activeSessions where session.isRunning && session.backend != .wkWebView {
            if session.backend == .microWine,
               let prefixPath = session.activeWinePrefixPath,
               let wineExe = session.wineExecutableURL {
                winePrefixesToKill[prefixPath] = wineExe
            }
            let elapsed = Date().timeIntervalSince(session.startedAt)
            diagnosticsStore.finishSession(
                sessionID: session.id,
                exitCode: nil,
                wasTerminatedByUser: true,
                filteredErrors: []
            )
            session.terminate(gracefulTimeout: 1.0, forceKillWineserver: false, synchronously: true)
            let store = libraryStore
            let gameID = session.game.id
            let sem = DispatchSemaphore(value: 0)
            Task.detached {
                try? await store.recordSessionPlayTime(id: gameID, elapsed: elapsed)
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 0.3)
        }

        // Stop every Wine prefix server used during this run (and force-kill if still alive).
        for (prefixPath, wineExe) in winePrefixesToKill {
            ProcessTreeTerminator.runWineserverKill(
                prefixURL: URL(fileURLWithPath: prefixPath),
                wineExecutable: wineExe,
                force: false
            )
            ProcessTreeTerminator.runWineserverKill(
                prefixURL: URL(fileURLWithPath: prefixPath),
                wineExecutable: wineExe,
                force: true
            )
        }

        if !trackedAuxiliaryPIDs.isEmpty {
            ProcessTreeTerminator.terminateAuxiliaryPIDsSync(trackedAuxiliaryPIDs)
            trackedAuxiliaryPIDs.removeAll()
        }
    }

    public func updateGame(_ updated: GameEntry) async {
        do {
            try await libraryStore.addOrUpdate(updated)
            await reloadLibrary()
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func saveSessionEnhancementAsGameDefault(_ session: RunningSession) async {
        var updated = games.first(where: { $0.id == session.game.id }) ?? session.game
        updated.enhancementModeOverride = session.enhancement
        updated.enhancementLimitOverride = session.enhancementLimit
        await updateGame(updated)
        showToast(t(
            "已将「\(session.enhancement.title(lang))」保存为本游戏默认",
            "Saved \"\(session.enhancement.title(lang))\" as default for this game"
        ))
    }

    public func toggleFavorite(_ game: GameEntry) async {
        var copy = game
        copy.isFavorite.toggle()
        await updateGame(copy)
    }

    public func removeGame(_ game: GameEntry) async {
        do {
            try await libraryStore.remove(id: game.id)
            await reloadLibrary()
            if selectedGameID == game.id { selectedGameID = nil }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func locateRuntimeBinary(for backend: RuntimeBackend) {
        let panel = NSOpenPanel()
        panel.title = t("定位 \(backend.displayName)（.app 或可执行文件）", "Locate \(backend.displayName) (.app or executable)")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard response == .OK, let url = urls.first else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                try? await self.libraryStore.setCustomRuntimePath(url.path, for: backend)
                await self.refreshRuntimes()
                self.showToast("Updated path for \(backend.shortBadgeName)")
            }
        }
    }

    public func clearRuntimeBinary(for backend: RuntimeBackend) {
        Task {
            try? await libraryStore.setCustomRuntimePath(nil, for: backend)
            await refreshRuntimes()
        }
    }

    public func openRuntimesFolder() {
        try? FileManager.default.createDirectory(at: saveManager.runtimesRootURL, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([saveManager.runtimesRootURL])
    }

    public func refreshTranslationCacheCount() async {
        translationCacheCount = await translationCache.count()
    }

    public func clearTranslationCache() async {
        await translationCache.clear()
        await ocrController?.clearTranslatorOnlineCaches()
        translationCacheCount = 0
        showToast(t("已清空持久化与内存翻译缓存", "Cleared persistent & in-memory translation cache"))
    }

    public func toggleOCROverlay(anchorWindow: NSWindow? = nil) {
        if ocrController == nil {
            ocrController = OCROverlayWindowController(
                mtoolDictionary: sharedMToolDictionary,
                translationSettings: translationSettings,
                glossaryStore: glossaryStore,
                persistentCache: translationCache,
                language: settings.appLanguage,
                activeGameWindowHintsProvider: { [weak self] in
                    self?.activeGameWindowHints() ?? ([], [])
                }
            )
            ocrController?.onVisibilityChanged = { [weak self] visible in
                self?.isOCROverlayVisible = visible
                self?.onMenuBarPinsChanged?()
            }
            ocrController?.onSettingsMutated = { [weak self] updated in
                self?.translationSettings = updated
            }
            ocrController?.updateAppearance(settings.appAppearanceMode.nsAppearance)
        } else {
            ocrController?.updateLanguage(settings.appLanguage)
        }
        let targetAnchor = anchorWindow ?? NSApp.keyWindow ?? NSApp.mainWindow
        ocrController?.toggleVisibility(relativeTo: targetAnchor)
    }

    public func loadSharedMToolDictionary() {
        let panel = NSOpenPanel()
        panel.title = t("加载全局 MTool ManualTransFile.json 词典", "Load Global MTool ManualTransFile.json for OCR")
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard response == .OK, let url = urls.first else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await self.sharedMToolDictionary.load(from: url)
                    let count = await self.sharedMToolDictionary.count
                    self.showToast("Loaded \(count) MTool dictionary entries for OCR")
                } catch {
                    self.bannerError = error.localizedDescription
                }
            }
        }
    }

    public func exportSharedMToolDictionary() {
        let panel = NSSavePanel()
        panel.title = t("导出共享 MTool ManualTransFile.json 词典", "Export Shared MTool ManualTransFile.json")
        panel.nameFieldStringValue = "ManualTransFile.json"
        panel.allowedContentTypes = [.json]
        FilePanelPresenter.presentSave(panel) { [weak self] response, url in
            guard response == .OK, let url else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await self.sharedMToolDictionary.save(to: url, includePendingUntranslated: true)
                    self.showToast("Exported \(url.lastPathComponent)")
                } catch {
                    self.bannerError = error.localizedDescription
                }
            }
        }
    }

    public func checkForAppUpdate(userInitiated: Bool = true) {
        appUpdateManager.checkForUpdates(settings: settings, userInitiated: userInitiated)
    }

    public func downloadAndPrepareAppUpdate(_ release: AppReleaseInfo) {
        appUpdateManager.downloadAndPrepareUpdate(release: release, settings: settings)
    }

    public func installAndRelaunchAppUpdate() {
        appUpdateManager.installAndRelaunch(language: lang)
    }

    public func applyPersistentLocalSigning() {
        localSigningManager.applyPersistentLocalSignature(language: lang) { [weak self] success in
            guard let self, success else { return }
            self.showToast(self.t(
                "持久化签名已就绪，以后自动更新不再需要重新授权录屏权限",
                "Persistent signing enabled — Screen Recording & Accessibility stay granted across updates",
            ))
        }
    }

    public func exportSigningCertificateP12(passphrase: String) {
        let panel = NSSavePanel()
        panel.title = t("导出加密签名证书 (.p12)", "Export Encrypted Signing Certificate (.p12)")
        panel.nameFieldStringValue = "Playfolio-Local-Signing.p12"
        panel.allowedContentTypes = [UTType(filenameExtension: "p12") ?? .data]
        FilePanelPresenter.presentSave(panel) { [weak self] response, url in
            guard response == .OK, let url else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.localSigningManager.exportSigningIdentityP12(to: url, passphrase: passphrase, language: self.lang) { success in
                    if success {
                        self.flashSettingsNotice(self.t("已导出 .p12 签名证书", "Exported .p12 signing cert"))
                    }
                }
            }
        }
    }

    public func importSigningCertificateP12(passphrase: String) {
        let panel = NSOpenPanel()
        panel.title = t("导入签名证书 (.p12)", "Import Signing Certificate (.p12)")
        panel.allowedContentTypes = [UTType(filenameExtension: "p12") ?? .data]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard response == .OK, let url = urls.first else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.localSigningManager.importSigningIdentityP12(from: url, passphrase: passphrase, language: self.lang) { success in
                    if success {
                        self.flashSettingsNotice(self.t("已导入 .p12 并重签", "Imported .p12 & re-signed"))
                    }
                }
            }
        }
    }

    // MARK: - Transactional Configuration Undo/Redo, Checkpoints & Undoable Resets

    public func currentConfigurationState() -> AppConfigurationState {
        AppConfigurationState(settings: settings.makeSnapshot(), translation: translationSettings)
    }

    public func applyConfigurationState(_ state: AppConfigurationState) {
        let prevRuntimesRoot = settings.customRuntimesRootPath
        settings.applySnapshot(state.settings)
        settings.flushPersistence()
        if settings.customRuntimesRootPath != prevRuntimesRoot {
            rebuildRuntimeManagersForCurrentStorageRoot()
            Task { await refreshRuntimes() }
        }
        translationSettings = state.translation
        if let restoredGames = state.gameEntrySnapshots, !restoredGames.isEmpty {
            for restored in restoredGames {
                if let idx = games.firstIndex(where: { $0.id == restored.id }) {
                    games[idx] = restored
                }
                Task { try? await libraryStore.addOrUpdate(restored) }
            }
        }
        for controller in webControllers.values {
            controller.updateLanguage(settings.appLanguage)
        }
        ocrController?.updateLanguage(settings.appLanguage)
        applyAppearanceAndHoverStyle()
        syncPopoverStudioFromSettings(force: true)
        syncDiagnosticRetentionPolicy()
        syncMCPReadSnapshot()
        syncLocalMCPServerState()
        notifyPopoverLayoutChanged()
        onLanguageChanged?()
    }

    public func recordSettingsChange(
        scope: ConfigUndoScope,
        coalesceKey: String? = nil,
        titleZh: String,
        titleEn: String,
        notifyInline: Bool = false,
        mutate: () -> Void
    ) {
        let before = currentConfigurationState()
        mutate()
        let after = currentConfigurationState()
        configUndoManager.record(
            scope: scope,
            coalesceKey: coalesceKey,
            titleZh: titleZh,
            titleEn: titleEn,
            before: before,
            after: after
        )
        if notifyInline && before != after {
            flashSettingsNotice(t("已更新：\(titleZh) · 可按 ⌘Z 撤回", "Updated: \(titleEn) · Undo with ⌘Z"))
            if !settingsSearchQuery.isEmpty {
                DispatchQueue.main.async {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                }
            }
        }
    }

    public func undoConfigurationChange() {
        guard let entry = configUndoManager.undo() else { return }
        applyConfigurationState(entry.before)
        let msg = t("已撤回：\(entry.titleZh)", "Undid: \(entry.titleEn)")
        if isSettingsWindowVisible {
            flashSettingsNotice(msg)
        } else {
            showToast(msg)
        }
    }

    public func redoConfigurationChange() {
        guard let entry = configUndoManager.redo() else { return }
        applyConfigurationState(entry.after)
        let msg = t("已重做：\(entry.titleZh)", "Redid: \(entry.titleEn)")
        if isSettingsWindowVisible {
            flashSettingsNotice(msg)
        } else {
            showToast(msg)
        }
    }

    public func refreshCheckpoints() {
        recentCheckpoints = checkpointManager.listCheckpoints()
    }

    private func createAutoCheckpoint(reason: String) {
        let envelope = HakuPlayBackupEnvelope(
            appEdition: hardwareProfile.editionLabel,
            appVersion: appUpdateManager.currentVersion.formatted,
            settings: settings.makeSnapshot(),
            translation: TranslationBackupSnapshot(from: translationSettings, includeAPIKey: false),
            gameRecipes: games.isEmpty ? nil : games.map(GameRecipeBackup.init(from:))
        )
        _ = try? checkpointManager.saveCheckpoint(reason: reason, envelope: envelope)
        refreshCheckpoints()
    }

    public func restoreCheckpoint(_ info: SettingsCheckpointInfo) {
        do {
            createAutoCheckpoint(reason: t("恢复检查点前自动保存", "Auto-backup before checkpoint restore"))
            let envelope = try checkpointManager.loadCheckpoint(info)
            let before = currentConfigurationState()
            settings.applySnapshot(envelope.settings)
            settings.flushPersistence()
            if let trans = envelope.translation {
                translationSettings = trans.applying(to: translationSettings)
            }
            let recipes = envelope.gameRecipes
            if let recipes, !recipes.isEmpty, !games.isEmpty {
                var byID: [UUID: GameRecipeBackup] = [:]
                for recipe in recipes {
                    if let gid = recipe.gameID { byID[gid] = recipe }
                }
                var updatedList: [GameEntry] = []
                for idx in games.indices {
                    let g = games[idx]
                    if let match = byID[g.id] ?? recipes.first(where: { $0.title == g.title && $0.engine == g.engine }) {
                        var copy = g
                        match.apply(to: &copy)
                        games[idx] = copy
                        updatedList.append(copy)
                    }
                }
                if !updatedList.isEmpty {
                    let store = libraryStore
                    Task {
                        for entry in updatedList {
                            try? await store.addOrUpdate(entry)
                        }
                    }
                }
            }
            let after = currentConfigurationState()
            configUndoManager.record(
                scope: .allSettings,
                titleZh: "恢复检查点「\(info.reason)」",
                titleEn: "Restore checkpoint \"\(info.reason)\"",
                before: before,
                after: after
            )
            applyConfigurationState(after)
            flashSettingsNotice(t("已恢复检查点（可 ⌘Z 撤回）", "Checkpoint restored (undo with ⌘Z)"))
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func resetSettingsTabToDefaults(_ tab: SettingsTab) {
        let scope: ConfigUndoScope
        let zhLabel: String
        let enLabel: String
        switch tab {
        case .general:
            scope = .general
            zhLabel = "恢复「通用」默认设置"
            enLabel = "Reset General settings to defaults"
        case .updatesAndPermissions:
            scope = .general
            zhLabel = "恢复「更新与权限」默认设置"
            enLabel = "Reset Updates & Access to defaults"
        case .menuBarPopover:
            scope = .appearanceAndPopover
            zhLabel = "恢复「菜单栏与弹窗」默认设置"
            enLabel = "Reset Menu Bar & Popover to defaults"
        case .gameplayDisplay:
            scope = .gameplayAndBoost
            zhLabel = "恢复「游玩与画质」默认设置"
            enLabel = "Reset Gameplay & Display defaults"
        case .translationOCR:
            scope = .translationAndOCR
            zhLabel = "恢复「翻译与 OCR」默认设置"
            enLabel = "Reset Translation & OCR defaults"
        case .backupReset:
            flashSettingsNotice(t("请使用「恢复全部默认设置」或从自动检查点还原", "Use Reset All Settings or restore a checkpoint"))
            return
        case .advancedRuntimes:
            scope = .advancedRuntime
            zhLabel = "恢复「引擎高级默认」设置"
            enLabel = "Reset Engine Defaults"
        case .diagnosticsAI:
            scope = .advancedRuntime
            zhLabel = "恢复「开发者与日志」默认设置"
            enLabel = "Reset Developer & Logs defaults"
        }
        createAutoCheckpoint(reason: zhLabel)
        recordSettingsChange(scope: scope, titleZh: zhLabel, titleEn: enLabel) {
            switch tab {
            case .general:
                settings.resetGeneralCoreToDefaults(preservingOnboarding: true)
            case .updatesAndPermissions:
                settings.resetUpdatesToDefaults()
            case .menuBarPopover:
                settings.resetMenuBarPopoverToDefaults()
            case .gameplayDisplay:
                settings.resetGameplayDisplayOnlyToDefaults()
            case .translationOCR:
                translationSettings = TranslationSettings()
            case .backupReset:
                break
            case .advancedRuntimes:
                settings.runtimeDefaults = GlobalRuntimeDefaults()
                settings.flushPersistence()
            case .diagnosticsAI:
                settings.resetDeveloperAndLogsToDefaults()
            }
        }
        applyConfigurationState(currentConfigurationState())
        flashSettingsNotice(t("已恢复「\(tab.localizedTitle(lang))」默认设置 · 可按 ⌘Z 撤回", "Reset \(tab.localizedTitle(lang)) to defaults · Undo with ⌘Z"))
    }

    public func resetAllSettingsToDefaults() {
        createAutoCheckpoint(reason: "一键恢复全部默认设置前")
        recordSettingsChange(
            scope: .allSettings,
            titleZh: "一键恢复全部默认设置",
            titleEn: "Reset all settings to defaults"
        ) {
            settings.resetAllToDefaults(preservingOnboarding: true)
            translationSettings = TranslationSettings()
        }
        applyConfigurationState(currentConfigurationState())
        flashSettingsNotice(t("已恢复全部默认设置（游戏与存档已保留）· 可按 ⌘Z 撤回", "All settings reset (games & saves kept) · Undo with ⌘Z"))
    }

    public func previewLaunchSummary(for game: GameEntry) -> ResolvedLaunchPreview {
        let saveDir = (try? saveManager.saveDirectory(for: game.id)) ?? saveManager.savesRootURL
        let cfgDir = (try? saveManager.configDirectory(for: game.id)) ?? saveManager.configsRootURL
        return launcher.previewLaunchSummary(
            for: game,
            runtimeURL: resolvedRuntime(for: game.preferredBackend)?.executableURL,
            saveDirectoryURL: saveDir,
            configDirectoryURL: cfgDir,
            runtimeDefaults: settings.runtimeDefaults,
            lang: lang
        )
    }

    public func revealDiagnosticsFolderInFinder() {
        try? FileManager.default.createDirectory(at: diagnosticsStore.rootURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(diagnosticsStore.rootURL)
    }

    public func revealTranslatedGamesFolder() {
        try? FileManager.default.createDirectory(at: saveManager.translatedGamesRootURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(saveManager.translatedGamesRootURL)
    }

    @discardableResult
    public func registerTranslatedGameClone(
        from sourceGame: GameEntry,
        clonedURL: URL,
        targetLanguage: TranslationLanguageCode
    ) async -> GameEntry? {
        var cloned = GameEntry(
            title: "\(sourceGame.displayTitle) [\(targetLanguage.localizedName(lang))]",
            rootPath: clonedURL.path,
            engine: sourceGame.engine,
            subEngineDetail: sourceGame.subEngineDetail,
            preferredBackend: sourceGame.preferredBackend,
            entryRelativePath: sourceGame.entryRelativePath,
            iconRelativePath: sourceGame.iconRelativePath,
            localePreset: sourceGame.localePreset,
            encodingPreference: sourceGame.encodingPreference,
            customArguments: sourceGame.customArguments,
            customEnvironment: sourceGame.customEnvironment,
            mtoolDictionaryPath: sourceGame.mtoolDictionaryPath.map { _ in
                let dictURL = clonedURL.appendingPathComponent("ManualTransFile.json")
                return FileManager.default.fileExists(atPath: dictURL.path) ? dictURL.path : ""
            }.flatMap { $0.isEmpty ? nil : $0 },
            warnings: [],
            wineConfig: sourceGame.wineConfig,
            defaultSpeed: sourceGame.defaultSpeed,
            defaultVolume: sourceGame.defaultVolume,
            startMuted: sourceGame.startMuted,
            enhancementModeOverride: sourceGame.enhancementModeOverride,
            enhancementLimitOverride: sourceGame.enhancementLimitOverride,
            engineOverrides: sourceGame.engineOverrides,
            isFavorite: false
        )
        let manualURL = clonedURL.appendingPathComponent("ManualTransFile.json")
        if cloned.mtoolDictionaryPath == nil && FileManager.default.fileExists(atPath: manualURL.path) {
            cloned.mtoolDictionaryPath = manualURL.path
        }
        do {
            try await libraryStore.addOrUpdate(cloned)
            await reloadLibrary()
            showToast(t("已生成无损汉化副本并加入游戏库：\(cloned.displayTitle)", "Created translated clone in Library: \(cloned.displayTitle)"))
            return cloned
        } catch {
            bannerError = error.localizedDescription
            return nil
        }
    }

    // MARK: - Phase 14D: Diagnostics, AI Prompt Studio, Fix Patches & Local MCP

    public func syncMCPReadSnapshot() {
        var execMap: [RuntimeBackend: URL] = [:]
        for (backend, resolved) in resolvedRuntimeMap {
            if let url = resolved.executableURL {
                execMap[backend] = url
            }
        }
        mcpSnapshotBox.update(
            games: games,
            runtimeDefaults: settings.runtimeDefaults,
            language: lang,
            runtimeExecutables: execMap
        )
    }

    public func refreshDiagnosticSessions() {
        let store = diagnosticsStore
        Task.detached(priority: .utility) { [weak self] in
            let sessions = store.listRecentSessions(limit: 200)
            let stats = store.storageStats()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.recentDiagnosticSessions = sessions
                self.diagnosticStorageStats = stats
            }
        }
    }

    public func syncDiagnosticRetentionPolicy() {
        let policy = DiagnosticRetentionPolicy(
            maxSessionsPerGame: settings.diagnosticLogMaxSessionsPerGame,
            maxAgeDays: settings.diagnosticLogMaxAgeDays,
            maxLogSizeMB: settings.diagnosticLogMaxSizeMB
        )
        diagnosticsStore.updateRetentionPolicy(policy, pruneImmediately: true)
        refreshDiagnosticSessions()
    }

    public func deleteDiagnosticSession(_ session: StoredDiagnosticSession) {
        if diagnosticsStore.deleteSession(session) {
            refreshDiagnosticSessions()
            showToast(t("已删除该条运行日志", "Deleted diagnostic log"))
        } else {
            showToast(t("运行中的会话日志无法删除", "Cannot delete an active session log"))
        }
    }

    public func pruneExpiredDiagnosticLogs() {
        let policy = DiagnosticRetentionPolicy(
            maxSessionsPerGame: settings.diagnosticLogMaxSessionsPerGame,
            maxAgeDays: settings.diagnosticLogMaxAgeDays,
            maxLogSizeMB: settings.diagnosticLogMaxSizeMB
        )
        diagnosticsStore.updateRetentionPolicy(policy, pruneImmediately: false)
        let removed = diagnosticsStore.pruneNow()
        refreshDiagnosticSessions()
        flashSettingsNotice(removed > 0
            ? t("已清理 \(removed) 条过期或超额日志", "Cleaned up \(removed) expired or excess log(s)")
            : t("当前没有需要清理的旧日志", "No old logs need cleanup"))
    }

    public func clearAllDiagnosticLogs() {
        let removed = diagnosticsStore.clearAllSessions()
        refreshDiagnosticSessions()
        flashSettingsNotice(t("已清空 \(removed) 条历史日志（运行中游戏不受影响）", "Cleared \(removed) archived log(s) (active games untouched)"))
    }

    public func syncLocalMCPServerState() {
        syncMCPReadSnapshot()
        let shouldRun = settings.enableLocalMCPServer
        if shouldRun {
            localMCPServer.start()
        } else {
            localMCPServer.stop()
        }
        localMCPStatus = localMCPServer.status
        localMCPAuthToken = localMCPServer.authToken
    }

    @discardableResult
    public func rotateLocalMCPToken() -> String {
        let token = localMCPServer.rotateToken()
        localMCPAuthToken = token
        flashSettingsNotice(t("已重置 MCP 访问令牌", "Rotated MCP bearer token"))
        return token
    }

    public func buildAIDiagnosticPrompt(
        template: AIDiagnosticPromptTemplate,
        game: GameEntry? = nil,
        session: StoredDiagnosticSession? = nil,
        liveLogs: String? = nil,
        filteredErrors: [String] = [],
        userSymptoms: [DiagnosticSymptom] = [],
        userDescription: String = "",
        allowFallbackToLatestSession: Bool = true
    ) -> AIDiagnosticPromptResult {
        let resolvedSession: StoredDiagnosticSession? = session ?? (allowFallbackToLatestSession ? (recentDiagnosticSessions.first ?? diagnosticsStore.latestSession()) : nil)
        let resolvedGame: GameEntry? = game ?? resolvedSession.flatMap { s in
            games.first(where: { $0.id == s.manifest.gameID })
        } ?? (allowFallbackToLatestSession ? games.first : nil)
        let preview = resolvedGame.map { previewLaunchSummary(for: $0) }
        let localRepo = settings.localSourceRepoPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let ctx = AIDiagnosticContext(
            game: resolvedGame,
            session: resolvedSession,
            liveLogText: liveLogs,
            filteredErrors: filteredErrors,
            resolvedPreview: preview,
            hardware: hardwareProfile,
            appVersion: appUpdateManager.currentVersion.formatted,
            appBuild: PlayfolioBrand.buildNumber,
            gitCommit: PlayfolioBrand.gitCommit,
            gitRepoURL: PlayfolioBrand.gitRepoURL,
            appBundlePath: Bundle.main.bundlePath,
            diagnosticsRootPath: diagnosticsStore.rootURL.path,
            runtimesRootPath: saveManager.runtimesRootURL.path,
            savesRootPath: saveManager.savesRootURL.path,
            localSourceRepoPath: localRepo.isEmpty ? nil : localRepo,
            userSymptoms: userSymptoms,
            userDescription: userDescription,
            language: lang
        )
        return AIDiagnosticPromptBuilder.build(template: template, context: ctx)
    }

    public func copyAIDiagnosticPrompt(
        template: AIDiagnosticPromptTemplate,
        game: GameEntry? = nil,
        session: StoredDiagnosticSession? = nil,
        liveLogs: String? = nil,
        filteredErrors: [String] = [],
        userSymptoms: [DiagnosticSymptom] = [],
        userDescription: String = "",
        allowFallbackToLatestSession: Bool = true
    ) {
        let result = buildAIDiagnosticPrompt(
            template: template,
            game: game,
            session: session,
            liveLogs: liveLogs,
            filteredErrors: filteredErrors,
            userSymptoms: userSymptoms,
            userDescription: userDescription,
            allowFallbackToLatestSession: allowFallbackToLatestSession
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result.prompt, forType: .string)
        let msg = t(
            "已复制大模型排障 Prompt（~\(result.estimatedTokens) tokens · 已脱敏）",
            "Copied LLM diagnostic prompt (~\(result.estimatedTokens) tokens · redacted)"
        )
        if isSettingsWindowVisible {
            flashSettingsNotice(msg)
        } else {
            showToast(msg)
        }
    }

    public func exportDiagnosticBundle(
        game: GameEntry? = nil,
        session: StoredDiagnosticSession? = nil,
        liveLogs: String? = nil,
        userSymptoms: [DiagnosticSymptom] = [],
        userDescription: String = "",
        allowFallbackToLatestSession: Bool = true
    ) {
        let panel = NSSavePanel()
        panel.title = t("导出脱敏诊断包 (.zip)", "Export Redacted Diagnostic Bundle (.zip)")
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmm"
        panel.nameFieldStringValue = "Playfolio-Diagnostics-\(df.string(from: Date())).zip"
        panel.allowedContentTypes = [.zip]
        FilePanelPresenter.presentSave(panel) { [weak self] response, url in
            guard response == .OK, let url else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let resolvedSession = session ?? (allowFallbackToLatestSession ? (self.recentDiagnosticSessions.first ?? self.diagnosticsStore.latestSession()) : nil)
                let resolvedGame: GameEntry? = game ?? resolvedSession.flatMap { s in
                    self.games.first(where: { $0.id == s.manifest.gameID })
                } ?? (allowFallbackToLatestSession ? self.games.first : nil)
                let preview = resolvedGame.map { self.previewLaunchSummary(for: $0) }
                let localRepo = self.settings.localSourceRepoPath.trimmingCharacters(in: .whitespacesAndNewlines)
                let ctx = AIDiagnosticContext(
                    game: resolvedGame,
                    session: resolvedSession,
                    liveLogText: liveLogs,
                    filteredErrors: [],
                    resolvedPreview: preview,
                    hardware: self.hardwareProfile,
                    appVersion: self.appUpdateManager.currentVersion.formatted,
                    appBuild: PlayfolioBrand.buildNumber,
                    gitCommit: PlayfolioBrand.gitCommit,
                    gitRepoURL: PlayfolioBrand.gitRepoURL,
                    appBundlePath: Bundle.main.bundlePath,
                    diagnosticsRootPath: self.diagnosticsStore.rootURL.path,
                    runtimesRootPath: self.saveManager.runtimesRootURL.path,
                    savesRootPath: self.saveManager.savesRootURL.path,
                    localSourceRepoPath: localRepo.isEmpty ? nil : localRepo,
                    userSymptoms: userSymptoms,
                    userDescription: userDescription,
                    language: self.lang
                )
                let diagStoreCopy = self.diagnosticsStore
                do {
                    _ = try await Task.detached(priority: .userInitiated) {
                        try AIDiagnosticPromptBuilder.exportDiagnosticBundle(context: ctx, store: diagStoreCopy, to: url)
                    }.value
                    self.showToast(self.t("已导出诊断包：\(url.lastPathComponent)", "Exported bundle: \(url.lastPathComponent)"))
                } catch {
                    self.bannerError = error.localizedDescription
                }
            }
        }
    }

    public func previewAIFixPatch(
        rawInput: String,
        fallbackGameID: UUID? = nil,
        sourceLabel: String = "Manual Paste"
    ) throws -> AIFixPatchPreview {
        try AIFixPatchCodec.parseAndPreview(
            rawInput: rawInput,
            games: games,
            fallbackGameID: fallbackGameID,
            sourceLabel: sourceLabel
        )
    }

    public func applyAIFixPatch(_ preview: AIFixPatchPreview) {
        guard let idx = games.firstIndex(where: { $0.id == preview.targetGameID }) else {
            bannerError = t("未找到目标游戏：\(preview.targetGameTitle)", "Target game not found: \(preview.targetGameTitle)")
            return
        }
        let oldGame = games[idx]
        let updatedGame = AIFixPatchCodec.apply(preview: preview, to: oldGame)
        createAutoCheckpoint(reason: "应用大模型修复方案前 (\(oldGame.displayTitle))")
        let before = AppConfigurationState(
            settings: settings.makeSnapshot(),
            translation: translationSettings,
            gameEntrySnapshots: [oldGame]
        )
        games[idx] = updatedGame
        Task { try? await libraryStore.addOrUpdate(updatedGame) }
        let after = AppConfigurationState(
            settings: settings.makeSnapshot(),
            translation: translationSettings,
            gameEntrySnapshots: [updatedGame]
        )
        configUndoManager.record(
            scope: .advancedRuntime,
            titleZh: "应用大模型修复「\(oldGame.displayTitle)」(\(preview.diffs.count) 项)",
            titleEn: "Apply LLM fix to \"\(oldGame.displayTitle)\" (\(preview.diffs.count) changes)",
            before: before,
            after: after
        )
        if pendingMCPFixProposal?.id == preview.id {
            pendingMCPFixProposal = nil
        }
        syncMCPReadSnapshot()
        let fixMessage = t(
            "已应用 \(preview.diffs.count) 项安全修复 · 可按 ⌘Z 撤回",
            "Applied \(preview.diffs.count) safe fix(es) · Undo with ⌘Z"
        )
        flashSettingsNotice(fixMessage)
        showToast(
            fixMessage,
            duration: 6.5,
            actionTitle: t("撤回", "Undo")
        ) { [weak self] in
            self?.undoConfigurationChange()
        }
    }

    public func revealBackupsFolderInFinder() {
        try? FileManager.default.createDirectory(at: checkpointManager.directoryURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(checkpointManager.directoryURL)
    }

    public func flashSettingsNotice(_ message: String) {
        settingsInlineNotice = message
        Task {
            try? await Task.sleep(for: .seconds(4.5))
            if settingsInlineNotice == message {
                settingsInlineNotice = nil
            }
        }
    }

    public func exportSettingsBackup(includeAPIKey: Bool = false) {
        let panel = NSSavePanel()
        panel.title = t("导出 \(PlayfolioBrand.name) 配置备份", "Export \(PlayfolioBrand.name) Settings Backup")
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd"
        panel.nameFieldStringValue = "\(PlayfolioBrand.name)-Backup-\(df.string(from: Date())).json"
        panel.allowedContentTypes = [.json]
        FilePanelPresenter.presentSave(panel) { [weak self] response, url in
            guard response == .OK, let url else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let data = try self.settings.exportBackupData(
                        edition: self.hardwareProfile.editionLabel,
                        appVersion: self.appUpdateManager.currentVersion.formatted,
                        translationSettings: self.translationSettings,
                        includeAPIKey: includeAPIKey,
                        games: self.games
                    )
                    try data.write(to: url, options: .atomic)
                    let msg = self.t("已导出配置备份：\(url.lastPathComponent)", "Exported settings backup: \(url.lastPathComponent)")
                    if self.isSettingsWindowVisible {
                        self.flashSettingsNotice(msg)
                    } else {
                        self.showToast(msg)
                    }
                } catch {
                    self.bannerError = error.localizedDescription
                }
            }
        }
    }

    public func importSettingsBackup() {
        let panel = NSOpenPanel()
        panel.title = t("从备份文件恢复 \(PlayfolioBrand.name) 设置", "Import \(PlayfolioBrand.name) Settings Backup")
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard response == .OK, let url = urls.first else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    self.createAutoCheckpoint(reason: self.t("导入外部备份前自动保存", "Auto-backup before importing settings backup"))
                    let beforeState = self.currentConfigurationState()
                    let data = try Data(contentsOf: url)
                    var updatedTranslation = self.translationSettings
                    let importOut = try self.settings.importBackupData(
                        data,
                        translationSettings: &updatedTranslation,
                        existingGames: self.games
                    )
                    self.translationSettings = updatedTranslation
                    let afterState = self.currentConfigurationState()
                    self.configUndoManager.record(
                        scope: .allSettings,
                        titleZh: "导入设置备份「\(url.lastPathComponent)」",
                        titleEn: "Import backup \"\(url.lastPathComponent)\"",
                        before: beforeState,
                        after: afterState
                    )
                    for game in importOut.updatedGames {
                        try? await self.libraryStore.addOrUpdate(game)
                    }
                    await self.reloadLibrary()
                    self.syncPopoverStudioFromSettings(force: true)
                    self.notifyPopoverLayoutChanged()
                    self.setAppLanguage(self.settings.appLanguage)
                    self.applyAppearanceAndHoverStyle()
                    let msg = importOut.result.summaryText(lang: self.lang)
                    if self.isSettingsWindowVisible {
                        self.flashSettingsNotice(msg)
                    } else {
                        self.showToast(msg)
                    }
                } catch {
                    self.bannerError = error.localizedDescription
                }
            }
        }
    }

    public func mergeSharedMToolDictionary() {
        let panel = NSOpenPanel()
        panel.title = t("合并社区或补丁 ManualTransFile.json 词典", "Merge Community / Patch ManualTransFile.json")
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard response == .OK, let url = urls.first else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let added = try await self.sharedMToolDictionary.mergeFromFile(at: url, overwriteExisting: false)
                    let total = await self.sharedMToolDictionary.count
                    self.showToast("Merged +\(added) entries (total \(total)) into OCR dictionary")
                } catch {
                    self.bannerError = error.localizedDescription
                }
            }
        }
    }

    public func commitCommunityDictionaryMerge(
        _ entries: [String: String],
        strategy: MToolMergeStrategy
    ) async -> MToolMergeResult {
        let result = await sharedMToolDictionary.applyMerge(incoming: entries, strategy: strategy)
        showToast(t(
            "已合并词典：新增 \(result.addedCount) 条，覆盖 \(result.overwrittenCount) 条，跳过冲突 \(result.skippedConflictCount) 条（共 \(result.totalCountAfter) 条）",
            "Merged dictionary: +\(result.addedCount) added, \(result.overwrittenCount) updated, \(result.skippedConflictCount) skipped (\(result.totalCountAfter) total)"
        ))
        return result
    }

    public func applyCommunityRecipe(
        _ recipe: CommunityCompatibilityRecipe,
        toGameID gameID: UUID,
        overwriteExisting: Bool
    ) async -> [String] {
        guard var game = games.first(where: { $0.id == gameID }) else { return [] }
        let applied = communityFeedManager.applyRecipe(recipe, to: &game, overwriteExistingOverrides: overwriteExisting)
        guard !applied.isEmpty else {
            showToast(t("没有需要变更的安全字段（保留了现有覆盖设置）", "No safe fields changed (existing overrides preserved)"))
            return []
        }
        await updateGame(game)
        showToast(t(
            "已向「\(game.displayTitle)」应用 \(applied.count) 项兼容设置",
            "Applied \(applied.count) safe setting(s) to \"\(game.displayTitle)\""
        ))
        return applied
    }

    public func pickLocalCommunityFeedFile(onPicked: @escaping @MainActor (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.title = t("选择本地 JSON 订阅文件", "Select Local JSON Feed File")
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        FilePanelPresenter.presentOpen(panel) { response, urls in
            guard response == .OK, let url = urls.first else { return }
            onPicked(url)
        }
    }

    public func showToast(
        _ message: String,
        duration: Double = 3.5,
        actionTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        toastMessage = message
        toastActionTitle = actionTitle
        toastAction = action
        Task {
            try? await Task.sleep(for: .seconds(duration))
            if toastMessage == message {
                toastMessage = nil
                toastActionTitle = nil
                toastAction = nil
            }
        }
    }

    public func dismissToast() {
        toastMessage = nil
        toastActionTitle = nil
        toastAction = nil
    }

    // MARK: - Live Gameplay Boost & Save Snapshots

    public func updateSessionControl(
        _ session: RunningSession,
        speed: Double? = nil,
        volume: Double? = nil,
        muted: Bool? = nil,
        upscaleFactor: HDUpscaleFactor? = nil,
        upscaleStyle: HDUpscaleStyle? = nil,
        limit: EnhancementLimit? = nil
    ) {
        selectedControlSessionID = session.id
        if let speed {
            session.speedMultiplier = AppSettings.clampSpeed(speed)
        }
        if let volume {
            session.volume = AppSettings.clampVolume(volume)
        }
        if let muted {
            session.isMuted = muted
        }
        if let limit { session.enhancementLimit = limit }
        if session.isDXMTSwapchainUpscalingActive {
            session.upscaleFactor = .off1x
        } else if let upscaleFactor, session.allowsEnhancement {
            session.upscaleFactor = upscaleFactor
        }
        if let upscaleStyle {
            session.upscaleStyle = upscaleStyle
        }

        if session.backend == .wkWebView, let controller = webControllers[session.game.id] {
            if speed != nil {
                controller.applySpeed(session.speedMultiplier)
            }
            if volume != nil || muted != nil {
                controller.applyAudio(volume: session.volume, muted: session.isMuted)
            }
            if upscaleFactor != nil || upscaleStyle != nil || limit != nil {
                session.webPresentation = nil
                controller.applyHDUpscaling(factor: session.upscaleFactor, style: session.upscaleStyle, limit: session.enhancementLimit)
            }
        } else if let channel = session.controlChannel {
            channel.updateControl(
                speed: session.speedMultiplier,
                volume: session.volume,
                muted: session.isMuted,
                upscaleMode: session.upscaleStyle.companionModeCode(factor: session.upscaleFactor),
                upscaleScaleFactor: session.upscaleFactor.floatScale, limitWidth: UInt32(session.enhancementLimit.rawValue)
            )
        }
        onMenuBarPinsChanged?()
    }

    public func applyLiveWebBoost(speed: Double? = nil, volume: Double? = nil, muted: Bool? = nil) {
        if let speed {
            settings.defaultGameSpeed = speed
        }
        if let volume {
            settings.defaultGameVolume = volume
        }
        if let muted {
            settings.defaultStartMuted = muted
        }
        onMenuBarPinsChanged?()
    }

    public func listSaveSnapshots(for game: GameEntry) -> [SaveSnapshot] {
        guard let dir = try? saveManager.saveDirectory(for: game.id) else { return [] }
        return saveSnapshotManager.listSnapshots(in: dir)
    }

    public func exportSaveArchive(for game: GameEntry, includeSnapshots: Bool = true) {
        guard let saveDir = try? saveManager.saveDirectory(for: game.id) else {
            bannerError = t("无法定位该游戏的隔离存档目录。", "Unable to locate isolated save directory.")
            return
        }
        let panel = NSSavePanel()
        panel.title = t("导出便携存档归档", "Export Portable Save Archive")
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd"
        let safeTitle = game.displayTitle
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        panel.nameFieldStringValue = "\(safeTitle.isEmpty ? "Game" : safeTitle)-Saves-\(df.string(from: Date())).\(SaveArchiveCodec.fileExtension)"
        panel.allowedContentTypes = [.zip]
        FilePanelPresenter.presentSave(panel) { [weak self] response, url in
            guard response == .OK, let url else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let codec = self.saveArchiveCodec
                let appVer = self.appUpdateManager.currentVersion.formatted
                do {
                    let manifest = try await Task.detached(priority: .userInitiated) {
                        try codec.exportArchive(
                            from: saveDir,
                            game: game,
                            appVersion: appVer,
                            includeSnapshots: includeSnapshots,
                            to: url
                        )
                    }.value
                    self.showToast(self.t(
                        "已导出归档：\(url.lastPathComponent)（\(manifest.saveFileCount) 个存档，\(manifest.snapshotCount) 个快照）",
                        "Exported \(url.lastPathComponent) (\(manifest.saveFileCount) save files, \(manifest.snapshotCount) snapshots)"
                    ))
                } catch {
                    self.bannerError = error.localizedDescription
                }
            }
        }
    }

    public func inspectSaveArchiveForImport(
        for game: GameEntry,
        onInspected: @escaping @MainActor (SaveArchiveInspection) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.title = t("选择便携存档归档 (.playfolio-save.zip)", "Select Portable Save Archive (.playfolio-save.zip)")
        panel.allowedContentTypes = [.zip]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard response == .OK, let url = urls.first else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let codec = self.saveArchiveCodec
                do {
                    let inspection = try await Task.detached(priority: .userInitiated) {
                        try codec.inspectArchive(at: url, targetGame: game)
                    }.value
                    onInspected(inspection)
                } catch {
                    self.bannerError = error.localizedDescription
                }
            }
        }
    }

    public func commitSaveArchiveImport(
        _ inspection: SaveArchiveInspection,
        for game: GameEntry,
        mode: SaveArchiveImportMode
    ) -> [SaveSnapshot] {
        guard let dir = try? saveManager.saveDirectory(for: game.id) else {
            return []
        }
        do {
            let result = try saveArchiveCodec.importArchive(
                at: inspection.archiveURL,
                into: dir,
                mode: mode,
                snapshotManager: saveSnapshotManager
            )
            if mode == .replaceCurrentSaves {
                showToast(t(
                    "已导入 \(result.importedSaveFiles) 个存档文件并合并 \(result.importedSnapshots) 个历史快照（已自动备份原存档）",
                    "Imported \(result.importedSaveFiles) save file(s) & merged \(result.importedSnapshots) snapshot(s) (auto-backup created)"
                ))
            } else {
                showToast(t(
                    "已将归档存为新快照（不改动当前存档），并合并 \(result.importedSnapshots) 个历史快照",
                    "Saved archive as a new snapshot (live saves untouched) & merged \(result.importedSnapshots) snapshot(s)"
                ))
            }
        } catch {
            bannerError = error.localizedDescription
        }
        return saveSnapshotManager.listSnapshots(in: dir)
    }

    public func createSaveSnapshot(for game: GameEntry, label: String) -> [SaveSnapshot] {
        guard let dir = try? saveManager.saveDirectory(for: game.id) else { return [] }
        do {
            _ = try saveSnapshotManager.createSnapshot(in: dir, label: label, allowEmpty: true)
            showToast(t("已创建存档快照", "Created save snapshot"))
        } catch {
            bannerError = error.localizedDescription
        }
        return saveSnapshotManager.listSnapshots(in: dir)
    }

    public func restoreSaveSnapshot(_ snapshot: SaveSnapshot, for game: GameEntry) -> [SaveSnapshot] {
        guard let dir = try? saveManager.saveDirectory(for: game.id) else { return [] }
        do {
            try saveSnapshotManager.restoreSnapshot(snapshot, into: dir)
            let name = snapshot.localizedLabel(lang)
            showToast(t("已还原存档快照「\(name)」", "Restored snapshot \"\(name)\""))
        } catch {
            bannerError = error.localizedDescription
        }
        return saveSnapshotManager.listSnapshots(in: dir)
    }

    public func deleteSaveSnapshot(_ snapshot: SaveSnapshot, for game: GameEntry) -> [SaveSnapshot] {
        guard let dir = try? saveManager.saveDirectory(for: game.id) else { return [] }
        do {
            try saveSnapshotManager.deleteSnapshot(snapshot, in: dir)
        } catch {
            bannerError = error.localizedDescription
        }
        return saveSnapshotManager.listSnapshots(in: dir)
    }

    // MARK: - BYOS Game Discovery & Direct URL Import

    public func toggleCatalogSource(id: String) {
        guard let idx = settings.catalogSources.firstIndex(where: { $0.id == id }) else { return }
        settings.catalogSources[idx].isEnabled.toggle()
        let toggledSource = settings.catalogSources[idx]

        if toggledSource.isEnabled {
            if toggledSource.kind != .webPortal {
                Task { [weak self] in
                    await self?.refreshEnabledSources()
                }
            }
        } else {
            discoverSourcePages[id] = nil
            discoveredItems.removeAll { $0.sourceID == id }
            if !settings.catalogSources.contains(where: { $0.isEnabled && $0.kind != .webPortal }) {
                discoveredItems.removeAll()
                canLoadMoreDiscoverItems = false
                sourceFetchError = nil
                lastDiscoverRefreshAt = nil
            }
        }
    }

    public func addCustomCatalogSource(name: String, kind: GameSourceKind, urlString: String, tag: String) {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedURLString: String
        if kind == .githubReleases {
            guard let normalized = GameSourceParser.normalizeGitHubReleasesEndpoint(trimmedURL) else {
                bannerError = t("请输入有效的 GitHub 仓库地址（如 owner/repo 或 https://github.com/owner/repo）", "Enter a valid GitHub repo (e.g. owner/repo or https://github.com/owner/repo).")
                return
            }
            resolvedURLString = "https://github.com/\(normalized.repoSlug)"
        } else {
            guard URL(string: trimmedURL) != nil, !trimmedURL.isEmpty else {
                bannerError = t("请输入有效的 HTTP/HTTPS 地址", "Please enter a valid HTTP/HTTPS URL.")
                return
            }
            resolvedURLString = trimmedURL
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultName: String = {
            if kind == .githubReleases, let slug = GameSourceParser.normalizeGitHubReleasesEndpoint(resolvedURLString)?.repoSlug {
                return slug
            }
            return URL(string: resolvedURLString)?.host ?? "Custom Source"
        }()
        let source = GameCatalogSource(
            name: cleanName.isEmpty ? defaultName : cleanName,
            kind: kind,
            urlString: resolvedURLString,
            summary: resolvedURLString,
            tag: tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (kind == .githubReleases ? "GitHub" : "Custom") : tag,
            isBuiltInPreset: false,
            isEnabled: true
        )
        settings.catalogSources.append(source)
        showToast(t("已添加自定义源「\(source.name)」", "Added source \"\(source.name)\""))
    }

    public func removeCatalogSource(id: String) {
        settings.catalogSources.removeAll { $0.id == id && !$0.isBuiltInPreset }
        discoverSourcePages[id] = nil
        discoveredItems.removeAll { $0.sourceID == id }
        if !settings.catalogSources.contains(where: { $0.isEnabled && $0.kind != .webPortal }) {
            canLoadMoreDiscoverItems = false
            sourceFetchError = nil
        }
    }

    public func refreshEnabledSources() async {
        let feedSources = settings.catalogSources.filter { $0.isEnabled && $0.kind != .webPortal }
        guard !feedSources.isEmpty else {
            discoveredItems = []
            discoverSourcePages = [:]
            canLoadMoreDiscoverItems = false
            sourceFetchError = nil
            lastDiscoverRefreshAt = nil
            return
        }

        isFetchingSources = true
        sourceFetchError = nil
        defer { isFetchingSources = false }

        var collected: [DiscoveredGameItem] = []
        var seenURLs: Set<String> = []
        var errors: [String] = []
        var anyHasMore = false
        var nextPages: [String: Int] = [:]

        await withTaskGroup(of: (String, String, Result<DiscoveredFeedPage, Error>).self) { group in
            for src in feedSources {
                group.addTask {
                    do {
                        let page = try await GameSourceParser.fetchPage(for: src, page: 1)
                        return (src.id, src.name, .success(page))
                    } catch {
                        return (src.id, src.name, .failure(error))
                    }
                }
            }
            for await (srcID, name, result) in group {
                switch result {
                case .success(let page):
                    nextPages[srcID] = page.page
                    if page.hasMore { anyHasMore = true }
                    for item in page.items {
                        if seenURLs.insert(item.pageURL.absoluteString).inserted {
                            collected.append(item)
                        }
                    }
                case .failure(let err):
                    if let sourceErr = err as? GameSourceError {
                        errors.append("\(name): \(sourceErr.localizedDescription(lang))")
                    } else {
                        errors.append("\(name): \(err.localizedDescription)")
                    }
                }
            }
        }

        discoverSourcePages = nextPages
        discoveredItems = collected
        canLoadMoreDiscoverItems = anyHasMore
        lastDiscoverRefreshAt = Date()
        refreshStoreUpdateBadges()
        if !errors.isEmpty {
            sourceFetchError = errors.joined(separator: " · ")
        }
    }

    public func loadMoreDiscoverItems() async {
        guard !isFetchingSources && !isLoadingMoreSources && canLoadMoreDiscoverItems else { return }
        let eligibleSources = settings.catalogSources.filter { src in
            guard src.isEnabled && src.kind != .webPortal else { return false }
            let nextPage = (discoverSourcePages[src.id] ?? 1) + 1
            return GameSourceParser.paginatedURL(for: src, page: nextPage) != nil
        }
        guard !eligibleSources.isEmpty else {
            canLoadMoreDiscoverItems = false
            return
        }

        isLoadingMoreSources = true
        defer { isLoadingMoreSources = false }

        var existingURLs = Set(discoveredItems.map { $0.pageURL.absoluteString })
        var appended: [DiscoveredGameItem] = []
        var anyHasMore = false
        var errors: [String] = []

        let pagesSnapshot = discoverSourcePages
        await withTaskGroup(of: (String, String, Result<DiscoveredFeedPage, Error>).self) { group in
            for src in eligibleSources {
                let nextPage = (pagesSnapshot[src.id] ?? 1) + 1
                group.addTask {
                    do {
                        let page = try await GameSourceParser.fetchPage(for: src, page: nextPage)
                        return (src.id, src.name, .success(page))
                    } catch {
                        return (src.id, src.name, .failure(error))
                    }
                }
            }
            for await (srcID, name, result) in group {
                switch result {
                case .success(let page):
                    discoverSourcePages[srcID] = page.page
                    var newCount = 0
                    for item in page.items {
                        if existingURLs.insert(item.pageURL.absoluteString).inserted {
                            appended.append(item)
                            newCount += 1
                        }
                    }
                    if page.hasMore && newCount > 0 {
                        anyHasMore = true
                    }
                case .failure(let err):
                    if let sourceErr = err as? GameSourceError {
                        errors.append("\(name): \(sourceErr.localizedDescription(lang))")
                    } else {
                        errors.append("\(name): \(err.localizedDescription)")
                    }
                }
            }
        }

        if !appended.isEmpty {
            discoveredItems.append(contentsOf: appended)
        }
        canLoadMoreDiscoverItems = anyHasMore
        refreshStoreUpdateBadges()
        if !errors.isEmpty {
            sourceFetchError = errors.joined(separator: " · ")
        }
    }

    public func translateDiscoverDescription(_ text: String) async throws -> OnlineTranslationResult {
        let translator = UnifiedOnlineTranslator(settings: translationSettings)
        return try await translator.translate(text, sourceOverride: .auto)
    }

    public func downloadAndImportDirectURL(_ urlString: String, destinationRootPath: String? = nil) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            bannerError = t("请输入以 http:// 或 https:// 开头的直链 URL", "Please enter a valid http:// or https:// download URL.")
            return
        }
        enqueueDirectDownload(
            url: url,
            title: nil,
            fileName: nil,
            pageURL: nil,
            coverImageURL: nil,
            destinationRootPath: destinationRootPath,
            expectedBytes: nil,
            authHeader: nil
        )
    }

    public func cancelDirectDownload() {
        directDownloadTask?.cancel()
        directDownloadTask = nil
        directDownloadProgress = nil
        directDownloadDetail = ""
    }

    // MARK: - Multi-Volume Storage & Unified Download Pipeline (Stage D2)

    public func builtInGamesRootURL() -> URL {
        saveManager.baseDirectoryURL.appendingPathComponent("Games", isDirectory: true)
    }

    public func effectiveGamesInstallRootURL(overridePath: String? = nil) -> URL {
        let raw = (overridePath ?? settings.defaultGamesInstallPath).trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            return builtInGamesRootURL()
        }
        return URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
    }

    public func rebuildStorageRootForGames() {
        let trimmed = settings.defaultGamesInstallPath.trimmingCharacters(in: .whitespacesAndNewlines)
        saveManager.customGamesRootURL = trimmed.isEmpty ? nil : URL(fileURLWithPath: trimmed, isDirectory: true)
    }

    public func storageLocations() -> [StorageVolumeStatus] {
        StorageVolumeInspector.inspectLocations(
            defaultPath: settings.defaultGamesInstallPath,
            savedPaths: settings.savedGameStoragePaths,
            builtInDefaultURL: builtInGamesRootURL()
        )
    }

    public func setDefaultGamesInstallPath(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let std = trimmed.isEmpty ? "" : URL(fileURLWithPath: trimmed).standardizedFileURL.path
        recordSettingsChange(scope: .general, titleZh: "切换默认游戏安装目录", titleEn: "Change Default Games Folder") {
            settings.defaultGamesInstallPath = std
            if !std.isEmpty && std != builtInGamesRootURL().standardizedFileURL.path {
                if !settings.savedGameStoragePaths.contains(std) {
                    settings.savedGameStoragePaths.append(std)
                }
            }
            rebuildStorageRootForGames()
        }
    }

    public func removeSavedGameStoragePath(_ path: String) {
        let std = URL(fileURLWithPath: path).standardizedFileURL.path
        recordSettingsChange(scope: .general, titleZh: "移除常用存储位置", titleEn: "Remove Storage Location") {
            settings.savedGameStoragePaths.removeAll { URL(fileURLWithPath: $0).standardizedFileURL.path == std }
            if !settings.defaultGamesInstallPath.isEmpty &&
                URL(fileURLWithPath: settings.defaultGamesInstallPath).standardizedFileURL.path == std {
                settings.defaultGamesInstallPath = ""
                rebuildStorageRootForGames()
            }
        }
    }

    public func pickDefaultGamesInstallFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = t("选择游戏安装目录", "Choose Games Install Folder")
        panel.prompt = t("设为默认安装目录", "Set as Default")
        panel.message = t("选择用于下载和存放游戏的目标文件夹（支持外置 SSD）", "Choose a folder to download and store games (external SSD supported)")
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard let self, response == .OK, let url = urls.first else { return }
            self.setDefaultGamesInstallPath(url.path)
            self.showToast(self.t("已设为默认安装目录：\(url.lastPathComponent)", "Default install folder set: \(url.lastPathComponent)"))
        }
    }

    public func addSavedGameStorageFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = t("添加常用游戏存储位置", "Add Game Storage Location")
        panel.prompt = t("添加存储位置", "Add Location")
        panel.message = t("添加常用内置或外置 SSD 目录，下载游戏时可随时切换", "Add an internal or external SSD location to choose during downloads")
        FilePanelPresenter.presentOpen(panel) { [weak self] response, urls in
            guard let self, response == .OK, let url = urls.first else { return }
            let std = url.standardizedFileURL.path
            self.recordSettingsChange(scope: .general, titleZh: "添加常用存储位置", titleEn: "Add Storage Location") {
                if !self.settings.savedGameStoragePaths.contains(std) && std != self.builtInGamesRootURL().standardizedFileURL.path {
                    self.settings.savedGameStoragePaths.append(std)
                }
            }
            self.showToast(self.t("已添加存储位置：\(url.lastPathComponent)", "Added storage location: \(url.lastPathComponent)"))
        }
    }

    // MARK: - Store Update Badges & Cover Backfill (Stage D3)

    public func refreshStoreUpdateBadges() {
        guard !discoveredItems.isEmpty, !games.isEmpty else {
            storeUpdatesByGameID = [:]
            return
        }
        var found: [UUID: DiscoveredGameItem] = [:]
        for item in discoveredItems {
            guard let installed = DiscoverLibraryMatcher.matchInstalledGame(for: item, in: games) else { continue }
            if DiscoverLibraryMatcher.hasAvailableUpdate(item: item, installed: installed) {
                found[installed.id] = item
            }
        }
        storeUpdatesByGameID = found
    }

    public func openStoreItemFromLibrary(for gameID: UUID) {
        selectedSidebar = .discover
    }

    private func persistCoverImageIfAvailable(from remoteURL: URL?, for gameID: UUID) async -> String? {
        guard let remoteURL, let scheme = remoteURL.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        let coversDir = saveManager.coversRootURL
        return await Task.detached(priority: .utility) {
            var req = URLRequest(url: remoteURL)
            req.timeoutInterval = 12
            req.setValue("Mozilla/5.0 Playfolio/0.9", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  !data.isEmpty,
                  data.count <= 8 * 1024 * 1024 else {
                return nil
            }
            let fm = FileManager.default
            try? fm.createDirectory(at: coversDir, withIntermediateDirectories: true)
            let ext = remoteURL.pathExtension.lowercased()
            let safeExt = ["png", "jpg", "jpeg", "webp", "gif"].contains(ext) ? ext : "img"
            let dest = coversDir.appendingPathComponent("\(gameID.uuidString).\(safeExt)")
            do {
                try data.write(to: dest, options: .atomic)
                return dest.path
            } catch {
                return nil
            }
        }.value
    }

    @discardableResult
    public func enqueueDirectDownload(
        url: URL,
        title: String? = nil,
        fileName: String? = nil,
        pageURL: URL? = nil,
        coverImageURL: URL? = nil,
        destinationRootPath: String? = nil,
        expectedBytes: Int64? = nil,
        authHeader: String? = nil,
        sourceGameID: String? = nil,
        sourceVersionTag: String? = nil,
        sourceUpdatedAt: Date? = nil,
        updatingGameID: UUID? = nil
    ) -> UUID? {
        let destRoot = effectiveGamesInstallRootURL(overridePath: destinationRootPath)
        switch StorageVolumeInspector.checkSpace(at: destRoot, expectedBytes: expectedBytes ?? 0) {
        case .unmounted(let path):
            bannerError = t(
                "找不到目标磁盘路径：\(path)。请先插入外置硬盘或选择其他安装目录。",
                "Target volume is not mounted: \(path). Reconnect the drive or choose another folder."
            )
            return nil
        case .insufficientSpace(let available, let required):
            let availStr = ByteCountFormatter.string(fromByteCount: available, countStyle: .file)
            let reqStr = ByteCountFormatter.string(fromByteCount: required, countStyle: .file)
            bannerError = t(
                "目标磁盘空间不足（剩余 \(availStr)，建议至少 \(reqStr)）。",
                "Not enough space on target drive (\(availStr) free, \(reqStr) recommended)."
            )
            return nil
        case .ok:
            break
        }

        let id = downloadManager.enqueueHTTPDownload(
            url: url,
            title: title,
            fileName: fileName,
            pageURL: pageURL,
            coverImageURL: coverImageURL,
            destinationRoot: destRoot,
            expectedBytes: expectedBytes,
            authHeader: authHeader,
            sourceGameID: sourceGameID,
            sourceVersionTag: sourceVersionTag,
            sourceUpdatedAt: sourceUpdatedAt,
            updatingGameID: updatingGameID
        )
        let label = title ?? fileName ?? url.lastPathComponent
        showToast(t("已加入下载队列：「\(label)」", "Queued download: \"\(label)\""))
        return id
    }

    public func startItchUploadDownload(
        game: DiscoveredGameItem,
        gameID: Int,
        upload: DiscoveredGameUploadPreview,
        destinationRootPath: String? = nil,
        updatingGameID: UUID? = nil
    ) async -> Bool {
        guard let uploadID = upload.itchUploadID else {
            bannerError = t("该版本缺少官方上传 ID，请改用「应用内下载 / 选择版本」。", "This build lacks an official upload ID. Use In-App Download instead.")
            return false
        }
        guard let apiKey = currentItchAPIKey() else {
            bannerError = t("请先在「设置 → 通用 → itch.io 账号连接」配置 API Key，或使用「应用内下载 / 选择版本」。", "Add your itch.io API key in Settings → General, or use In-App Download.")
            return false
        }
        do {
            let resolved = try await ItchAPIClient.resolveDownloadURL(gameID: gameID, uploadID: uploadID, apiKey: apiKey)
            let queued = enqueueDirectDownload(
                url: resolved.url,
                title: "\(game.title) · \(upload.name)",
                fileName: upload.name,
                pageURL: game.pageURL,
                coverImageURL: game.coverImageURL,
                destinationRootPath: destinationRootPath,
                expectedBytes: upload.sizeBytes,
                authHeader: resolved.authHeader,
                sourceGameID: game.canonicalSourceGameID,
                sourceVersionTag: game.versionTag,
                sourceUpdatedAt: game.updatedAtDate ?? game.publishedAtDate,
                updatingGameID: updatingGameID
            )
            return queued != nil
        } catch {
            if let apiErr = error as? ItchAPIError {
                bannerError = apiErr.localizedDescription(lang)
            } else {
                bannerError = error.localizedDescription
            }
            return false
        }
    }

    public func importDownloadedArchive(
        taskID: UUID,
        archiveURL: URL,
        destinationRoot: URL,
        suggestedTitle: String
    ) async {
        let fm = FileManager.default
        let taskMeta = downloadManager.tasks.first(where: { $0.id == taskID })
        let ext = archiveURL.pathExtension.lowercased()
        let baseName = GameDownloadManager.sanitizeFileName(archiveURL.deletingPathExtension().lastPathComponent)
        let shortID = String(UUID().uuidString.prefix(6))
        let targetDir = destinationRoot.standardizedFileURL.appendingPathComponent("\(baseName)-\(shortID)", isDirectory: true)
        let keepArchive = settings.keepDownloadedArchivesAfterImport

        do {
            let extractResult: ArchiveExtractionResult?
            if ["zip", "7z", "rar"].contains(ext) {
                downloadManager.updateStage(id: taskID, stage: .extracting, progress: 1.0)
                let extractor = archiveExtractor
                extractResult = try await Task.detached(priority: .userInitiated) {
                    try extractor.extract(archiveURL: archiveURL, to: targetDir)
                }.value
            } else {
                // Single runnable file (e.g. .exe / .swf)
                try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
                let destFile = targetDir.appendingPathComponent(archiveURL.lastPathComponent)
                try fm.moveItem(at: archiveURL, to: destFile)
                extractResult = nil
            }

            downloadManager.updateStage(id: taskID, stage: .importing, progress: 1.0)
            let scanRoot = extractResult?.destinationURL ?? targetDir
            let scanner = fingerprinter
            let results = try await Task.detached(priority: .userInitiated) {
                try scanner.scanBatch(at: scanRoot)
            }.value

            guard !results.isEmpty else {
                downloadManager.updateStage(id: taskID, stage: .failed(t("未在压缩包内识别出可运行游戏", "No runnable game detected inside archive")))
                return
            }

            var lastEntry: GameEntry?
            var didInPlaceUpdate = false

            if let updatingID = taskMeta?.updatingGameID,
               let fp = results.first {
                let savedCover = await persistCoverImageIfAvailable(from: taskMeta?.coverImageURL, for: updatingID)
                if let updated = try? await libraryStore.applyInPlaceUpdate(
                    id: updatingID,
                    newRootPath: fp.resolvedRootURL.path,
                    updatedEngine: fp.engine,
                    updatedSubEngineDetail: fp.subEngineDetail,
                    updatedEntryRelativePath: fp.entryRelativePath,
                    updatedIconRelativePath: fp.iconRelativePath,
                    sourcePageURL: taskMeta?.pageURL?.absoluteString,
                    sourceGameID: taskMeta?.sourceGameID,
                    sourceVersionTag: taskMeta?.sourceVersionTag,
                    sourceUpdatedAt: taskMeta?.sourceUpdatedAt ?? Date(),
                    coverImagePath: savedCover
                ) {
                    lastEntry = updated
                    didInPlaceUpdate = true
                }
            }

            if !didInPlaceUpdate {
                for fp in results {
                    var entry = makeGameEntry(from: fp)
                    if let page = taskMeta?.pageURL?.absoluteString {
                        entry.sourcePageURL = page
                    }
                    entry.sourceGameID = taskMeta?.sourceGameID
                    entry.sourceVersionTag = taskMeta?.sourceVersionTag
                    entry.sourceUpdatedAt = taskMeta?.sourceUpdatedAt ?? (taskMeta?.pageURL != nil ? Date() : nil)
                    if results.count == 1,
                       let savedCover = await persistCoverImageIfAvailable(from: taskMeta?.coverImageURL, for: entry.id) {
                        entry.coverImagePath = savedCover
                    }
                    try await libraryStore.addOrUpdate(entry)
                    lastEntry = entry
                }
            }

            await reloadLibrary()

            // Cleanup or preserve original downloaded archive per user preference
            if fm.fileExists(atPath: archiveURL.path) {
                if keepArchive {
                    let archivesDir = destinationRoot.standardizedFileURL.appendingPathComponent("Archives", isDirectory: true)
                    try? fm.createDirectory(at: archivesDir, withIntermediateDirectories: true)
                    let savedArchive = archivesDir.appendingPathComponent(archiveURL.lastPathComponent)
                    if !fm.fileExists(atPath: savedArchive.path) {
                        try? fm.moveItem(at: archiveURL, to: savedArchive)
                    }
                } else {
                    try? fm.removeItem(at: archiveURL)
                }
            }

            downloadManager.updateStage(id: taskID, stage: .completed(gameID: lastEntry?.id), progress: 1.0)
            if let last = lastEntry {
                let message = didInPlaceUpdate
                    ? t("已更新「\(last.displayTitle)」（已保留存档与兼容配置）", "Updated \"\(last.displayTitle)\" (saves & settings preserved)")
                    : t("已下载并导入「\(last.displayTitle)」", "Downloaded & imported \"\(last.displayTitle)\"")
                showToast(
                    message,
                    duration: 6.0,
                    actionTitle: t("立即启动", "Play Now")
                ) { [weak self] in
                    Task { await self?.launch(last) }
                }
            }
        } catch {
            downloadManager.updateStage(id: taskID, stage: .failed(error.localizedDescription))
            bannerError = "\(suggestedTitle): \(error.localizedDescription)"
        }
    }

    // MARK: - Optional itch.io API Key (Keychain Only)

    public func currentItchAPIKey() -> String? {
        itchKeyStore.loadAPIKey()
    }

    public func loadItchKeyStatusOnLaunch() {
        let key = itchKeyStore.loadAPIKey()
        hasStoredItchAPIKey = (key != nil)
        guard let key else {
            itchConnectedProfile = nil
            return
        }
        Task { [weak self] in
            if let profile = try? await ItchAPIClient.verifyAPIKey(key) {
                await MainActor.run {
                    self?.itchConnectedProfile = profile
                    self?.itchKeyError = nil
                }
            }
        }
    }

    public func saveAndVerifyItchAPIKey(_ rawKey: String) async {
        let clean = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            itchKeyError = t("请输入有效的 itch.io API Key", "Please enter a valid itch.io API key.")
            return
        }
        isVerifyingItchKey = true
        itchKeyError = nil
        defer { isVerifyingItchKey = false }

        do {
            let profile = try await ItchAPIClient.verifyAPIKey(clean)
            try itchKeyStore.saveAPIKey(clean)
            itchConnectedProfile = profile
            hasStoredItchAPIKey = true
            showToast(t("已连接 itch.io 账号：\(profile.label) ✓", "Connected itch.io: \(profile.label) ✓"))
        } catch {
            if let apiErr = error as? ItchAPIError {
                itchKeyError = apiErr.localizedDescription(lang)
            } else {
                itchKeyError = error.localizedDescription
            }
        }
    }

    public func removeItchAPIKey() {
        do {
            try itchKeyStore.deleteAPIKey()
            itchConnectedProfile = nil
            hasStoredItchAPIKey = false
            itchKeyError = nil
            showToast(t("已移除本机钥匙串中的 itch.io API Key", "Removed itch.io API key from Keychain"))
        } catch {
            itchKeyError = error.localizedDescription
        }
    }

    private func persistTranslationSettings() {
        if let data = try? JSONEncoder().encode(translationSettings) {
            UserDefaults.standard.set(data, forKey: Self.translationSettingsDefaultsKey)
        }
    }
}
