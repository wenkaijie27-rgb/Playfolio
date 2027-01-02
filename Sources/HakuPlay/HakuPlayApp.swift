import AppKit
import HakuCore
import HakuOCR
import SwiftUI

@MainActor
final class HakuAppDelegate: NSObject, NSApplicationDelegate {
    let appState = AppState()
    private var statusBarController: StatusBarController?
    private var settingsWindowController: SettingsWindowController?
    private let hotKeyManager = GlobalHotKeyManager()
    private var menuSyncObservers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        let settingsController = SettingsWindowController(appState: appState)
        self.settingsWindowController = settingsController
        appState.openSettingsAction = { [weak settingsController] tab, anchor in
            settingsController?.show(tab: tab, scrollTo: anchor)
        }

        let controller = StatusBarController(appState: appState)
        self.statusBarController = controller
        appState.applyAppearanceAndHoverStyle()
        controller.syncPinnedMenuBarItems()
        appState.onSessionsChanged = { [weak controller] in
            controller?.updateBadge()
            controller?.syncPinnedMenuBarItems()
        }
        appState.onPopoverLayoutChanged = { [weak controller] in
            controller?.applyLayoutFromSettings()
        }
        appState.onMenuBarPinsChanged = { [weak controller] in
            controller?.syncPinnedMenuBarItems()
        }
        appState.onLanguageChanged = { [weak self, weak controller, weak settingsController] in
            controller?.updateBadge()
            controller?.applyLayoutFromSettings()
            controller?.syncPinnedMenuBarItems()
            settingsController?.syncLanguage()
            self?.syncStandardMainMenuTitlesSoon(for: self?.appState.lang ?? .system)
        }
        appState.onAppearanceChanged = { [weak controller, weak settingsController] in
            controller?.syncAppearance()
            controller?.syncPinnedMenuBarItems()
            settingsController?.syncAppearance()
        }

        _ = hotKeyManager.registerDefaultOCRHotKey { [weak self] in
            self?.appState.toggleOCROverlay()
        }

        NSApp.activate(ignoringOtherApps: true)
        syncStandardMainMenuTitlesSoon(for: appState.lang)
        let nc = NotificationCenter.default
        menuSyncObservers.append(
            nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.syncStandardMainMenuTitlesSoon(for: self.appState.lang)
                }
            }
        )
        menuSyncObservers.append(
            nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.syncStandardMainMenuTitles(for: self.appState.lang)
                }
            }
        )
    }

    private func syncStandardMainMenuTitlesSoon(for lang: AppLanguage) {
        syncStandardMainMenuTitles(for: lang)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            self?.syncStandardMainMenuTitles(for: lang)
            try? await Task.sleep(for: .milliseconds(280))
            self?.syncStandardMainMenuTitles(for: lang)
        }
    }

    private func syncStandardMainMenuTitles(for lang: AppLanguage) {
        guard let items = NSApp.mainMenu?.items, items.count > 1 else { return }
        let isZh = L10n.t("zh", "en", lang) == "zh"
        let mappings: [(en: String, zh: String)] = [
            ("File", "文件"),
            ("Edit", "编辑"),
            ("View", "显示"),
            ("Window", "窗口"),
            ("Help", "帮助")
        ]
        for item in items.dropFirst() {
            let current = item.title
            for pair in mappings {
                if current == pair.en || current == pair.zh {
                    let target = isZh ? pair.zh : pair.en
                    item.title = target
                    item.submenu?.title = target
                    break
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if appState.activeSessions.contains(where: \.isRunning) {
            return false
        }
        return !appState.settings.keepResidentInMenuBar
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = appState.activeSessions.filter(\.isRunning)
        let activeDownloads = appState.downloadManager.activeTaskCount
        let shouldConfirmGames = !running.isEmpty && appState.settings.confirmQuitWithRunningGames
        let shouldConfirmDownloads = activeDownloads > 0

        guard shouldConfirmGames || shouldConfirmDownloads else {
            return .terminateNow
        }

        let lang = appState.lang
        let gameList = running.prefix(5).map { "• \($0.game.displayTitle)" }.joined(separator: "\n")
        let moreSuffix = running.count > 5 ? "\n• \(L10n.t("另有 \(running.count - 5) 款...", "and \(running.count - 5) more...", lang))" : ""

        let alert = NSAlert()
        alert.alertStyle = .warning
        if shouldConfirmGames && shouldConfirmDownloads {
            alert.messageText = L10n.t(
                "仍有 \(running.count) 款游戏运行中、\(activeDownloads) 个下载任务进行中",
                "\(running.count) game(s) running and \(activeDownloads) download(s) active",
                lang
            )
            alert.informativeText = L10n.t(
                "退出 \(PlayfolioBrand.name) 将结束这些游戏并暂停下载任务：\n\(gameList)\(moreSuffix)",
                "Quitting \(PlayfolioBrand.name) will stop these games and interrupt active downloads:\n\(gameList)\(moreSuffix)",
                lang
            )
            alert.addButton(withTitle: L10n.t("仍然退出", "Quit Anyway", lang))
        } else if shouldConfirmDownloads {
            alert.messageText = L10n.t(
                "仍有 \(activeDownloads) 个游戏下载任务进行中",
                "\(activeDownloads) game download(s) are still in progress",
                lang
            )
            alert.informativeText = L10n.t(
                "现在退出将中断当前下载（直链任务可在下次重新开始，网页拦截任务需重新点击下载）。",
                "Quitting now will interrupt active downloads.",
                lang
            )
            alert.addButton(withTitle: L10n.t("中断并退出", "Interrupt & Quit", lang))
        } else {
            alert.messageText = L10n.t(
                "仍有 \(running.count) 款游戏正在运行",
                "\(running.count) game(s) are still running",
                lang
            )
            alert.informativeText = L10n.t(
                "退出 \(PlayfolioBrand.name) 将同时结束这些游戏及其兼容层进程，未保存的进度可能会丢失：\n\(gameList)\(moreSuffix)",
                "Quitting \(PlayfolioBrand.name) will also terminate these games and their runtime processes. Unsaved progress may be lost:\n\(gameList)\(moreSuffix)",
                lang
            )
            alert.addButton(withTitle: L10n.t("退出并结束游戏", "Quit & Stop Games", lang))
        }
        alert.addButton(withTitle: L10n.t("取消", "Cancel", lang))

        if let hostWindow = NSApp.windows.first(where: { $0.isVisible && !$0.isMiniaturized && $0.level == .normal }) ?? NSApp.mainWindow {
            NSApp.activate(ignoringOtherApps: true)
            alert.beginSheetModal(for: hostWindow) { response in
                NSApp.reply(toApplicationShouldTerminate: response == .alertFirstButtonReturn)
            }
        } else {
            // Resident mode with no visible window: present non-modal sheet on a lightweight anchor panel
            NSApp.activate(ignoringOtherApps: true)
            let helperPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            helperPanel.level = .floating
            helperPanel.isOpaque = false
            helperPanel.backgroundColor = .clear
            helperPanel.center()
            helperPanel.makeKeyAndOrderFront(nil)
            alert.beginSheetModal(for: helperPanel) { response in
                helperPanel.orderOut(nil)
                NSApp.reply(toApplicationShouldTerminate: response == .alertFirstButtonReturn)
            }
        }
        return .terminateLater
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            appState.showMainWindow()
            return false
        }
        return true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let lang = appState.lang
        let menu = NSMenu()
        let libraryItem = NSMenuItem(
            title: L10n.t("打开游戏库", "Open Library", lang),
            action: #selector(dockOpenLibrary),
            keyEquivalent: ""
        )
        libraryItem.target = self
        menu.addItem(libraryItem)

        let ocrTitle = appState.isOCROverlayVisible
            ? L10n.t("隐藏实时翻译浮窗", "Hide Live Translator", lang)
            : L10n.t("显示实时翻译浮窗", "Show Live Translator", lang)
        let ocrItem = NSMenuItem(title: ocrTitle, action: #selector(dockToggleOCR), keyEquivalent: "")
        ocrItem.target = self
        menu.addItem(ocrItem)

        let settingsItem = NSMenuItem(
            title: L10n.t("设置...", "Settings...", lang),
            action: #selector(dockOpenSettings),
            keyEquivalent: ""
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let running = appState.activeSessions.filter(\.isRunning)
        if !running.isEmpty {
            menu.addItem(.separator())
            for session in running.prefix(6) {
                let item = NSMenuItem(
                    title: L10n.t("切到：\(session.game.displayTitle)", "Focus: \(session.game.displayTitle)", lang),
                    action: #selector(dockFocusSession(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = session.id
                menu.addItem(item)
            }
        }
        return menu
    }

    @objc private func dockOpenLibrary() {
        appState.showMainWindow(section: .allGames)
    }

    @objc private func dockToggleOCR() {
        appState.toggleOCROverlay()
    }

    @objc private func dockOpenSettings() {
        appState.openSettings(.general)
    }

    @objc private func dockFocusSession(_ sender: NSMenuItem) {
        guard let sessionID = sender.representedObject as? UUID,
              let session = appState.activeSessions.first(where: { $0.id == sessionID }) else { return }
        appState.focusSession(session)
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager.unregisterAll()
        appState.localMCPServer.stop()
        appState.terminateAllRunningProcessesSynchronously()
        appState.settings.flushPersistence()
        appState.diagnosticsStore.flushSync()
    }
}

@main
@MainActor
enum PlayfolioEntryPoint {
    static func main() {
        if PlayfolioCLIRunner.shouldHandle(arguments: CommandLine.arguments) {
            let code = PlayfolioCLIRunner.run(arguments: CommandLine.arguments)
            Foundation.exit(code)
        }
        PlayfolioApp.main()
    }
}

struct PlayfolioApp: App {
    @NSApplicationDelegateAdaptor(HakuAppDelegate.self) private var appDelegate

    private var appState: AppState { appDelegate.appState }
    private func t(_ zh: String, _ en: String) -> String { appState.t(zh, en) }

    private var checkUpdatesLabel: String {
        if case .available(let release) = appState.appUpdateManager.state {
            return t("检查更新...（v\(release.version.formatted)）", "Check for Updates... (v\(release.version.formatted))")
        }
        return t("检查更新...", "Check for Updates...")
    }

    var body: some Scene {
        Window(PlayfolioBrand.name, id: "main") {
            MainWindowHost(appState: appState)
                .frame(minWidth: 840, minHeight: 580)
        }
        .defaultSize(width: 1060, height: 700)
        .windowResizability(.contentMinSize)
        .windowStyle(.automatic)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(checkUpdatesLabel) {
                    appState.checkForAppUpdatesInteractive()
                }
                .keyboardShortcut("u", modifiers: [.command, .option])
            }

            CommandGroup(replacing: .appSettings) {
                Button(t("设置...", "Settings...")) {
                    appState.openSettings(.general)
                }
                .keyboardShortcut(",", modifiers: [.command])

                Button(t("自定义菜单栏弹窗...", "Customize Menu Bar Popover...")) {
                    appState.openSettings(.menuBarPopover)
                }
                .keyboardShortcut(",", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .newItem) {
                Button(t("导入游戏文件夹...", "Import Game Folder...")) {
                    appState.pickAndImportFolder()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button(t("导入游戏压缩包 (.zip / .7z / .rar)...", "Import Game Archive (.zip / .7z / .rar)...")) {
                    appState.pickAndImportArchive()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button(t("发现免费游戏 / URL 导入", "Discover Games & URL Import")) {
                    appState.showMainWindow(section: .discover)
                }
                .keyboardShortcut("d", modifiers: [.command])

                Divider()

                Button(t("导出设置备份...", "Export Settings Backup...")) {
                    appState.exportSettingsBackup(includeAPIKey: false)
                }

                Button(t("从备份恢复设置...", "Import Settings Backup...")) {
                    appState.importSettingsBackup()
                }

                Divider()

                Button(t("创建内置试玩 Demo 游戏", "Create Built-in Playable Demo Game")) {
                    Task { await appState.createAndImportDemoGame() }
                }
            }

            CommandGroup(replacing: .undoRedo) {
                Button(
                    appState.configUndoManager.nextUndoTitle(appState.lang).map {
                        t("撤回：\($0)", "Undo: \($0)")
                    } ?? t("撤回", "Undo")
                ) {
                    if NSApp.keyWindow?.firstResponder is NSTextView {
                        NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                    } else {
                        appState.undoConfigurationChange()
                    }
                }
                .keyboardShortcut("z", modifiers: [.command])

                Button(
                    appState.configUndoManager.nextRedoTitle(appState.lang).map {
                        t("重做：\($0)", "Redo: \($0)")
                    } ?? t("重做", "Redo")
                ) {
                    if NSApp.keyWindow?.firstResponder is NSTextView {
                        NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
                    } else {
                        appState.redoConfigurationChange()
                    }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
            }

            CommandGroup(after: .textEditing) {
                Divider()
                Button(t("在设置中搜索...", "Search Settings...")) {
                    appState.openSettings(focusSearch: true)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            }

            CommandMenu(t("前往", "Go")) {
                Button(t("全部游戏", "All Games")) {
                    appState.showMainWindow(section: .allGames)
                }
                .keyboardShortcut("1", modifiers: [.command])

                Button(t("收藏夹", "Favorites")) {
                    appState.showMainWindow(section: .favorites)
                }
                .keyboardShortcut("2", modifiers: [.command])

                Button(t("发现 / 下载", "Discover")) {
                    appState.showMainWindow(section: .discover)
                }
                .keyboardShortcut("3", modifiers: [.command])

                Button(t("运行时管理", "Runtime Manager")) {
                    appState.showMainWindow(section: .runtimes)
                }
                .keyboardShortcut("4", modifiers: [.command])

                Button(t("大模型与翻译工作台", "LLM & Translation")) {
                    appState.showMainWindow(section: .aiStudio)
                }
                .keyboardShortcut("5", modifiers: [.command])

                Divider()

                Menu(t("外观模式", "Appearance")) {
                    Picker(t("外观模式", "Appearance"), selection: Binding(
                        get: { appState.settings.appAppearanceMode },
                        set: { mode in
                            appState.recordSettingsChange(scope: .appearanceAndPopover, titleZh: "切换外观模式", titleEn: "Change Appearance Mode") {
                                appState.settings.appAppearanceMode = mode
                                appState.applyAppearanceAndHoverStyle()
                            }
                        }
                    )) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            Text(mode.localizedTitle(appState.lang)).tag(mode)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }

            CommandMenu(t("工具", "Tools")) {
                Button(t("切换 Local OCR 悬浮窗", "Toggle Local OCR Overlay")) {
                    appState.toggleOCROverlay()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

                Button(t("原生游戏汉化工坊...", "Native Localization Studio...")) {
                    appState.openAIStudio(.nativeLocalization)
                }

                Button(t("大模型排障助手...", "LLM Troubleshooter...")) {
                    appState.openAITroubleshooter()
                }

                Button(t("RPG Maker 离线存档编辑器...", "RPG Maker Offline Save Editor...")) {
                    appState.openSaveEditor()
                }
                .disabled(!appState.games.contains(where: { $0.engine.isRPGMaker }))

                Button(t("全部运行中游戏静音 / 恢复", "Mute / Unmute All Games")) {
                    appState.toggleMuteAllRunningSessions()
                }
                .keyboardShortcut("m", modifiers: [.command, .option])

                Button(t("检查运行时组件更新...", "Check Runtime Updates...")) {
                    appState.showMainWindow(section: .runtimes)
                    Task { await appState.checkForRuntimeUpdates() }
                }

                Divider()

                Button(t("打开诊断日志目录", "Open Diagnostics Folder")) {
                    appState.revealDiagnosticsFolderInFinder()
                }

                Button(t("欢迎引导向导...", "Welcome Guide...")) {
                    appState.showingOnboarding = true
                    appState.showMainWindow()
                }

                if let repoURL = URL(string: "https://github.com/\(appState.appUpdateManager.repositorySlug)/releases") {
                    Button(t("访问 GitHub 发布页...", "Open GitHub Releases...")) {
                        NSWorkspace.shared.open(repoURL)
                    }
                }
            }

            CommandGroup(replacing: .help) {
                Button(t("欢迎引导向导...", "Welcome Guide...")) {
                    appState.showingOnboarding = true
                    appState.showMainWindow()
                }

                Button(t("大模型排障助手...", "LLM Troubleshooter...")) {
                    appState.openAITroubleshooter()
                }

                Button(t("打开诊断日志目录", "Open Diagnostics Folder")) {
                    appState.revealDiagnosticsFolderInFinder()
                }

                Divider()

                if let repoURL = URL(string: "https://github.com/\(appState.appUpdateManager.repositorySlug)") {
                    Button(t("Playfolio GitHub 文档与发布页...", "Playfolio GitHub Docs & Releases...")) {
                        NSWorkspace.shared.open(repoURL)
                    }
                }
            }
        }
    }
}

private struct MainWindowHost: View {
    @Environment(\.openWindow) private var openWindow
    let appState: AppState

    var body: some View {
        ContentView()
            .environment(appState)
            .preferredColorScheme(appState.settings.appAppearanceMode.colorScheme)
            .onAppear {
                appState.openMainWindowAction = {
                    openWindow(id: "main")
                }
            }
            .task {
                await appState.bootstrap()
            }
    }
}
