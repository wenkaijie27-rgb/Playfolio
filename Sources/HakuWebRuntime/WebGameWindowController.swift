import AppKit
import HakuCore
import SwiftUI
import WebKit

public struct WebTrainerActor: Identifiable, Sendable, Equatable {
    public let id: Int
    public var name: String
    public var level: Int
    public var hp: Int
    public var mhp: Int
    public var mp: Int
    public var mmp: Int
    public var atk: Int
    public var def: Int
    public var mat: Int
    public var mdf: Int
    public var agi: Int
    public var luk: Int
}

public struct WebTrainerSwitch: Identifiable, Sendable, Equatable {
    public let id: Int
    public var name: String
    public var value: Bool
}

public struct WebTrainerVariable: Identifiable, Sendable, Equatable {
    public let id: Int
    public var name: String
    public var value: Double
}

public enum WebTrainerItemKind: String, CaseIterable, Identifiable, Sendable {
    case item
    case weapon
    case armor

    public var id: String { rawValue }

    public func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .item: return L10n.t("物品", "Items", lang)
        case .weapon: return L10n.t("武器", "Weapons", lang)
        case .armor: return L10n.t("防具", "Armors", lang)
        }
    }
}

public struct WebTrainerItem: Identifiable, Sendable, Equatable {
    public let kind: WebTrainerItemKind
    public let itemId: Int
    public var name: String
    public var count: Int
    public var id: String { "\(kind.rawValue):\(itemId)" }
}

public struct WebTrainerMap: Identifiable, Sendable, Equatable {
    public let id: Int
    public var name: String
}

public enum WebTrainerTab: String, CaseIterable, Identifiable, Sendable {
    case quick
    case actors
    case items
    case flags
    case teleport

    public var id: String { rawValue }

    public func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .quick: return L10n.t("常用", "Quick", lang)
        case .actors: return L10n.t("角色", "Actors", lang)
        case .items: return L10n.t("背包", "Items", lang)
        case .flags: return L10n.t("开关/变量", "Flags", lang)
        case .teleport: return L10n.t("传送", "Teleport", lang)
        }
    }
}

@MainActor
@Observable
public final class WebHUDState {
    public var speedMultiplier: Double = 1.0
    public var volume: Double = 1.0
    public var isMuted: Bool = false
    public var upscaleFactor: HDUpscaleFactor = .off1x
    public var upscaleStyle: HDUpscaleStyle = .artworkAndText
    public var translationEnabled: Bool = false
    public var mtoolLoadedCount: Int = 0
    public var mtoolPendingCount: Int = 0
    public var goldDisplay: String = "—"
    public var partyHPDisplay: String = "—"
    public var noClipEnabled: Bool = false
    public var godModeEnabled: Bool = false
    public var oneHitKillEnabled: Bool = false
    public var noEncounterEnabled: Bool = false
    public var forceSaveEnabled: Bool = false
    public var goldMultiplier: Int = 1
    public var expMultiplier: Int = 1
    public var canOpenDebug: Bool = false
    public var inTitleOrLoading: Bool = false
    public var trainerSupported: Bool = false
    public var trainerTab: WebTrainerTab = .quick
    public var trainerActors: [WebTrainerActor] = []
    public var trainerSwitches: [WebTrainerSwitch] = []
    public var trainerVariables: [WebTrainerVariable] = []
    public var trainerItems: [WebTrainerItem] = []
    public var trainerMaps: [WebTrainerMap] = []
    public var currentMapId: Int = 0
    public var playerX: Int = 0
    public var playerY: Int = 0
    public var trainerItemCategory: WebTrainerItemKind = .item
    public var trainerItemQuery: String = ""
    public var trainerFlagSegmentIsSwitch: Bool = true
    public var trainerFlagQuery: String = ""
    public var trainerShowUnnamedFlags: Bool = false
    public var trainerMapQuery: String = ""
    public var trainerTeleportXText: String = "0"
    public var trainerTeleportYText: String = "0"
    public var trainerActorLevelDrafts: [Int: String] = [:]
    public var trainerVarDrafts: [Int: String] = [:]
    public var trainerFeedbackMessage: String = ""
    public var trainerFeedbackIsError: Bool = false
    public var statusNote: String = ""
    public var showSpeedPopover: Bool = false
    public var showVolumePopover: Bool = false
    public var showSnapshotsPopover: Bool = false
    public var showTrainerPopover: Bool = false
    public var customGoldText: String = "99999"
    public var variableIDText: String = "1"
    public var variableValueText: String = "0"
    public var switchIDText: String = "1"
    public var switchState: Bool = false
    public var snapshots: [SaveSnapshot] = []
    public var newSnapshotLabel: String = ""
    public var language: AppLanguage = .system
}

@MainActor
private final class TelemetryScriptHandler: NSObject, WKScriptMessageHandler {
    var onFPS: ((Double) -> Void)?
    var onReport: ((PresentationInfo) -> Void)?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let data = message.body as? [Int], data.count == 9,
           data.allSatisfy({ (0...65535).contains($0) }),
           let state = PresentationInfo.State(rawValue: data[0]) {
            onReport?(PresentationInfo(state: state, mode: data[1], limit: data[2],
                sourceWidth: data[3], sourceHeight: data[4], workWidth: data[5],
                workHeight: data[6], displayWidth: data[7], displayHeight: data[8]))
            return
        }
        guard let body = message.body as? [String: Any],
              let fps = (body["fps"] as? NSNumber)?.doubleValue,
              fps.isFinite, fps >= 0 else {
            return
        }
        onFPS?(fps)
    }
}

@MainActor
private final class DialogueScriptHandler: NSObject, WKScriptMessageHandler {
    var onDialogue: ((String?, String) -> Void)?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let text = body["text"] as? String else {
            return
        }
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let sp = (body["speaker"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        onDialogue?((sp?.isEmpty == false) ? sp : nil, cleaned)
    }
}

@MainActor
private final class LogScriptHandler: NSObject, WKScriptMessageHandler {
    var onLog: ((String) -> Void)?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let text = body["message"] as? String else {
            return
        }
        let level = (body["level"] as? String)?.uppercased() ?? "LOG"
        onLog?("[JS \(level)] \(text)\n")
    }
}

@MainActor
public final class WebGameWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    public let game: GameEntry
    private let saveDirectoryURL: URL
    private let snapshotManager = SaveSnapshotManager()
    private let schemeHandler: GameSchemeHandler
    private let webView: WKWebView
    private let hudState = WebHUDState()
    private let mtoolDictionary: MToolDictionary
    private let autoSnapshotBeforeTrainer: Bool
    private var didAutoSnapshotThisSession = false
    private let onOpenOCROverlay: (NSWindow?) -> Void
    private let onAudioSpeedChanged: ((Double, Double, Bool) -> Void)?
    private let onFPSMeasured: ((Double) -> Void)?
    private let onDiagnosticLog: (@Sendable (String) -> Void)?
    private let onLiveDialogue: (@Sendable (LiveDialogueEvent) -> Void)?
    private let onWindowClosed: (TimeInterval) -> Void
    private let enableDebugTestMode: Bool
    private let startedAt = Date()

    private var processingLimit: EnhancementLimit = .window
    private weak var activeFilePanel: NSSavePanel?
    public var currentSpeed: Double { hudState.speedMultiplier }
    public var currentVolume: Double { hudState.volume }
    public var currentMuted: Bool { hudState.isMuted }

    public init(
        game: GameEntry,
        saveDirectoryURL: URL,
        mtoolDictionary: MToolDictionary,
        initialSpeed: Double = 1.0,
        initialVolume: Double = 1.0,
        initialMuted: Bool = false,
        initialUpscaleFactor: HDUpscaleFactor = .off1x,
        initialUpscaleStyle: HDUpscaleStyle = .artworkAndText,
        initialLimit: EnhancementLimit = .window,
        onEnhancement: ((EnhancementMode) -> Void)? = nil,
        onPresentation: ((PresentationInfo) -> Void)? = nil,
        language: AppLanguage = .system,
        autoSnapshotBeforeTrainer: Bool = true,
        enableMissingImageGuard: Bool = true,
        enableAudioSiblingFallback: Bool = true,
        customUserScript: String? = nil,
        enableDebugTestMode: Bool = false,
        mountedScriptPaths: [String] = [],
        onOpenOCROverlay: @escaping (NSWindow?) -> Void,
        onAudioSpeedChanged: ((Double, Double, Bool) -> Void)? = nil,
        onFPSMeasured: ((Double) -> Void)? = nil,
        onDiagnosticLog: (@Sendable (String) -> Void)? = nil,
        onLiveDialogue: (@Sendable (LiveDialogueEvent) -> Void)? = nil,
        onWindowClosed: @escaping (TimeInterval) -> Void
    ) {
        self.processingLimit = initialLimit
        self.game = game
        self.saveDirectoryURL = saveDirectoryURL
        self.mtoolDictionary = mtoolDictionary
        self.autoSnapshotBeforeTrainer = autoSnapshotBeforeTrainer
        self.enableDebugTestMode = enableDebugTestMode
        self.onOpenOCROverlay = onOpenOCROverlay
        self.onAudioSpeedChanged = onAudioSpeedChanged
        self.onFPSMeasured = onFPSMeasured
        self.onDiagnosticLog = onDiagnosticLog
        self.onLiveDialogue = onLiveDialogue
        self.onWindowClosed = onWindowClosed

        self.hudState.speedMultiplier = min(5.0, max(0.5, initialSpeed))
        self.hudState.volume = min(1.0, max(0.0, initialVolume))
        self.hudState.isMuted = initialMuted
        self.hudState.upscaleFactor = initialUpscaleFactor
        self.hudState.upscaleStyle = initialUpscaleStyle
        self.hudState.language = language

        let hostArch = HardwareProfile.current().isAppleSilicon ? "arm64" : "x86_64"
        let manifestJSON: String = {
            let candidates = [
                game.rootURL.appendingPathComponent("www/package.json"),
                game.rootURL.appendingPathComponent("package.json")
            ]
            for url in candidates {
                if let raw = try? String(contentsOf: url, encoding: .utf8),
                   !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return raw
                }
            }
            return "{}"
        }()
        let entryRel = game.entryRelativePath ?? "index.html"
        let entryAbsPath = game.rootURL.appendingPathComponent(entryRel).path
        let loadedMountedScripts: [(name: String, source: String)] = mountedScriptPaths.compactMap { rawPath in
            guard rawPath.lowercased().hasSuffix(".js") else { return nil }
            let url = URL(fileURLWithPath: rawPath).standardizedFileURL
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = (attrs[.size] as? NSNumber)?.int64Value,
                  size > 0, size <= 2_000_000,
                  let source = try? String(contentsOf: url, encoding: .utf8) else {
                return nil
            }
            return (name: url.lastPathComponent, source: source)
        }
        let shimSource = NodeShimScript.buildDocumentStartScript(
            initialTranslationEnabled: false,
            initialSpeed: self.hudState.speedMultiplier,
            initialVolume: self.hudState.volume,
            initialMuted: self.hudState.isMuted,
            initialUpscaleFactor: self.hudState.upscaleFactor.rawValue,
            initialUpscaleFilter: UpscalePlanner.webFilterToken(
                factor: self.hudState.upscaleFactor,
                style: self.hudState.upscaleStyle
            ),
            hostArch: hostArch,
            manifestJSON: manifestJSON,
            entryFilename: entryAbsPath,
            gameRootPath: game.rootURL.path,
            customUserScript: customUserScript,
            mountedScriptContents: loadedMountedScripts
        )

        self.schemeHandler = GameSchemeHandler(
            gameRootURL: game.rootURL,
            entryRelativePath: game.entryRelativePath,
            saveDirectoryURL: saveDirectoryURL,
            mtoolDictionary: mtoolDictionary,
            enableMissingImageGuard: enableMissingImageGuard,
            enableAudioSiblingFallback: enableAudioSiblingFallback,
            shimScriptSource: shimSource,
            onDiagnosticLog: onDiagnosticLog
        )

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(schemeHandler, forURLScheme: GameSchemeHandler.scheme)
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        config.preferences.isElementFullscreenEnabled = true

        let userContent = WKUserContentController()
        let telemetryHandler = TelemetryScriptHandler()
        telemetryHandler.onFPS = onFPSMeasured
        telemetryHandler.onReport = onPresentation
        userContent.add(telemetryHandler, name: "hakuTelemetry")
        let logHandler = LogScriptHandler()
        logHandler.onLog = { line in
            onDiagnosticLog?(line)
        }
        userContent.add(logHandler, name: "hakuLog")
        let dialogueHandler = DialogueScriptHandler()
        let gameID = game.id
        let gameTitle = game.displayTitle
        dialogueHandler.onDialogue = { [onLiveDialogue] speaker, text in
            onLiveDialogue?(LiveDialogueEvent(
                gameID: gameID,
                gameTitle: gameTitle,
                engineLabel: "WKWebView",
                speaker: speaker,
                text: text
            ))
        }
        userContent.add(dialogueHandler, name: "hakuDialogue")
        config.userContentController = userContent
        onDiagnosticLog?("[WebRuntime] Loaded \(game.displayTitle) (entry: \(entryRel), arch: \(hostArch), missing-image guard: on, same-origin shim: on)\n")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isInspectable = true
        self.webView = webView

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1060, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "\(game.displayTitle) — \(PlayfolioBrand.name)"
        window.minSize = NSSize(width: 760, height: 500)
        window.center()

        super.init(window: window)
        window.delegate = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        reloadSnapshots()

        let rootView = WebRuntimeContainerView(
            title: game.displayTitle,
            webView: webView,
            hudState: hudState,
            onSpeedChange: { [weak self] mult in
                self?.applySpeed(mult)
            },
            onAudioChange: { [weak self] vol, muted in
                self?.applyAudio(volume: vol, muted: muted)
            },
            onToggleTranslation: { [weak self] enabled in
                self?.setTranslationEnabled(enabled)
            },
            onRefreshTrainer: { [weak self] in
                self?.refreshTrainer()
            },
            onSetGold: { [weak self] gold in
                self?.setGold(gold)
            },
            onSetVariable: { [weak self] id, val in
                self?.setVariable(id: id, value: val)
            },
            onSetSwitch: { [weak self] id, val in
                self?.setSwitch(id: id, value: val)
            },
            onHealParty: { [weak self] in
                self?.healParty()
            },
            onSetNoClip: { [weak self] enabled in
                self?.setNoClip(enabled)
            },
            onSetTrainerFlag: { [weak self] key, val in
                self?.setTrainerFlag(key: key, value: val)
            },
            onOpenNativeDebug: { [weak self] in
                self?.openNativeDebug()
            },
            onEditActor: { [weak self] actorId, op, payload in
                self?.editActor(actorId: actorId, op: op, payload: payload)
            },
            onGiveItem: { [weak self] kind, itemId, delta in
                self?.giveItem(kind: kind, itemId: itemId, delta: delta)
            },
            onTeleport: { [weak self] mapId, x, y in
                self?.teleportToMap(mapId: mapId, x: x, y: y)
            },
            onCreateSnapshot: { [weak self] label in
                self?.createSnapshot(label: label)
            },
            onRestoreSnapshot: { [weak self] snap in
                self?.restoreSnapshot(snap)
            },
            onDeleteSnapshot: { [weak self] snap in
                self?.deleteSnapshot(snap)
            },
            onRevealSaves: { [weak self] in
                guard let self else { return }
                NSWorkspace.shared.activateFileViewerSelecting([self.saveDirectoryURL])
            },
            onLoadMToolDict: { [weak self] in
                self?.pickMToolDictionary()
            },
            onExportMissingKeys: { [weak self] in
                self?.exportMissingMToolKeys()
            },
            onReload: { [weak self] in
                self?.loadEntry()
            },
            onToggleOCR: { [weak self] in
                self?.onOpenOCROverlay(self?.window)
            },
            onHDUpscalingChange: { [weak self] factor, style in
                if let onEnhancement { onEnhancement(EnhancementMode(factor, style)) }
                else { self?.applyHDUpscaling(factor: factor, style: style) }
            }
        )
        window.contentView = NSHostingView(rootView: rootView)

        Task {
            await preloadGameMToolDictionaryIfAvailable()
            loadEntry()
        }
    }

    public func updateLanguage(_ lang: AppLanguage) {
        hudState.language = lang
        if hudState.mtoolLoadedCount > 0 {
            hudState.statusNote = L10n.t("MTool 词典: \(hudState.mtoolLoadedCount) 条", "MTool: \(hudState.mtoolLoadedCount) entries", lang)
        }
    }

    private func safeEvaluate(_ body: String, completion: (@MainActor (Any?, Error?) -> Void)? = nil) {
        let wrapped = "(function(){ try { \(body) } catch(e) { return null; } })();"
        if let completion {
            webView.evaluateJavaScript(wrapped) { result, error in
                Task { @MainActor in
                    completion(result, error)
                }
            }
        } else {
            webView.evaluateJavaScript(wrapped, completionHandler: nil)
        }
    }

    public func applySpeed(_ multiplier: Double) {
        let clamped = (min(5.0, max(0.5, multiplier)) * 10.0).rounded() / 10.0
        hudState.speedMultiplier = clamped
        safeEvaluate("window.__HAKU__ && window.__HAKU__.setSpeed(\(clamped));")
        onAudioSpeedChanged?(hudState.speedMultiplier, hudState.volume, hudState.isMuted)
    }

    public func applyAudio(volume: Double, muted: Bool) {
        let clampedVol = min(1.0, max(0.0, volume))
        hudState.volume = clampedVol
        hudState.isMuted = muted
        safeEvaluate("window.__HAKU__ && window.__HAKU__.setAudio(\(clampedVol), \(muted ? "true" : "false"));")
        onAudioSpeedChanged?(hudState.speedMultiplier, hudState.volume, hudState.isMuted)
    }

    public func applyHDUpscaling(factor: HDUpscaleFactor, style: HDUpscaleStyle, limit: EnhancementLimit? = nil) {
        if let limit { processingLimit = limit }
        hudState.upscaleFactor = factor
        hudState.upscaleStyle = style
        let token = UpscalePlanner.webFilterToken(factor: factor, style: style)
        safeEvaluate("window.__HAKU__ && window.__HAKU__.setUpscale(\(factor.rawValue), '\(token)', \(processingLimit.rawValue));")
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        syncRuntimeStateToWebView()
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
        onDiagnosticLog?("[WebRuntime] Navigation failed (provisional): \(error.localizedDescription)\n")
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
        onDiagnosticLog?("[WebRuntime] Navigation failed: \(error.localizedDescription)\n")
    }

    private var webContentCrashTimestamps: [CFAbsoluteTime] = []

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let now = CFAbsoluteTimeGetCurrent()
        webContentCrashTimestamps = webContentCrashTimestamps.filter { now - $0 < 30.0 }
        if webContentCrashTimestamps.count >= 2 {
            onDiagnosticLog?("[WebRuntime] WebContent process crashed repeatedly (>2 times in 30s) — stopping auto-reload to avoid infinite loop.\n")
            return
        }
        webContentCrashTimestamps.append(now)
        onDiagnosticLog?("[WebRuntime] WebContent process terminated unexpectedly — reloading (\(webContentCrashTimestamps.count)/2)...\n")
        loadEntry()
    }

    // MARK: - WKUIDelegate (Non-Modal Sheets)

    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url?.absoluteString {
            onDiagnosticLog?("[WebRuntime] Blocked popup window request: \(url)\n")
        }
        return nil
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor () -> Void
    ) {
        guard let window, window.isVisible else {
            completionHandler()
            return
        }
        let alert = NSAlert()
        alert.messageText = game.displayTitle
        alert.informativeText = message
        alert.addButton(withTitle: L10n.t("确定", "OK", hudState.language))
        alert.beginSheetModal(for: window) { _ in
            completionHandler()
        }
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        guard let window, window.isVisible else {
            completionHandler(false)
            return
        }
        let alert = NSAlert()
        alert.messageText = game.displayTitle
        alert.informativeText = message
        alert.addButton(withTitle: L10n.t("确定", "OK", hudState.language))
        alert.addButton(withTitle: L10n.t("取消", "Cancel", hudState.language))
        alert.beginSheetModal(for: window) { response in
            completionHandler(response == .alertFirstButtonReturn)
        }
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (String?) -> Void
    ) {
        guard let window, window.isVisible else {
            completionHandler(defaultText)
            return
        }
        let alert = NSAlert()
        alert.messageText = game.displayTitle
        alert.informativeText = prompt
        alert.addButton(withTitle: L10n.t("确定", "OK", hudState.language))
        alert.addButton(withTitle: L10n.t("取消", "Cancel", hudState.language))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultText ?? ""
        alert.accessoryView = field
        alert.beginSheetModal(for: window) { response in
            completionHandler(response == .alertFirstButtonReturn ? field.stringValue : nil)
        }
    }

    private func syncRuntimeStateToWebView() {
        let speed = hudState.speedMultiplier
        let vol = hudState.volume
        let muted = hudState.isMuted
        let translate = hudState.translationEnabled
        let factor = hudState.upscaleFactor.rawValue
        let filter = UpscalePlanner.webFilterToken(
            factor: hudState.upscaleFactor,
            style: hudState.upscaleStyle
        )
        safeEvaluate("""
        if (window.__HAKU__) {
            window.__HAKU__.setSpeed(\(speed));
            window.__HAKU__.setAudio(\(vol), \(muted ? "true" : "false"));
            window.__HAKU__.setTranslationEnabled(\(translate ? "true" : "false"));
            window.__HAKU__.setUpscale(\(factor), "\(filter)", \(processingLimit.rawValue));
        }
        """) { [weak self] _, _ in
            self?.refreshTrainer()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func showAndFocus() {
        guard let window else {
            showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    public func windowWillClose(_ notification: Notification) {
        let elapsed = Date().timeIntervalSince(startedAt)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "hakuTelemetry")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "hakuLog")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "hakuDialogue")
        webView.stopLoading()
        onWindowClosed(elapsed)
    }

    private func loadEntry() {
        let entry = game.entryRelativePath ?? "index.html"
        let encoded = entry.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? entry
        let query = enableDebugTestMode ? "?test" : ""
        if let url = URL(string: "\(GameSchemeHandler.scheme)://game/\(encoded)\(query)") {
            webView.load(URLRequest(url: url))
        }
    }

    private func preloadGameMToolDictionaryIfAvailable() async {
        let candidatePaths: [String] = [
            game.mtoolDictionaryPath,
            game.rootURL.appendingPathComponent("ManualTransFile.json").path
        ].compactMap { $0 }

        for path in candidatePaths where FileManager.default.fileExists(atPath: path) {
            do {
                try await mtoolDictionary.load(from: URL(fileURLWithPath: path))
                await schemeHandler.refreshSyncTranslationCache()
                let count = await mtoolDictionary.count
                hudState.mtoolLoadedCount = count
                hudState.statusNote = L10n.t("MTool 词典: \(count) 条", "MTool: \(count) entries", hudState.language)
                break
            } catch {
                hudState.statusNote = L10n.t("MTool 加载失败: \(error.localizedDescription)", "MTool load error: \(error.localizedDescription)", hudState.language)
            }
        }
    }

    private func setTranslationEnabled(_ enabled: Bool) {
        hudState.translationEnabled = enabled
        safeEvaluate("window.__HAKU__ && window.__HAKU__.setTranslationEnabled(\(enabled ? "true" : "false"));")
        Task {
            hudState.mtoolPendingCount = await mtoolDictionary.untranslatedCount
        }
    }

    private func createPreTrainerBackupIfNeeded() {
        guard autoSnapshotBeforeTrainer, !didAutoSnapshotThisSession else { return }
        didAutoSnapshotThisSession = true
        _ = try? snapshotManager.createSnapshot(in: saveDirectoryURL, label: "Pre-Trainer Auto Backup", allowEmpty: false)
        reloadSnapshots()
    }

    private func reloadSnapshots() {
        hudState.snapshots = snapshotManager.listSnapshots(in: saveDirectoryURL)
    }

    private func createSnapshot(label: String) {
        let fallbackLabel = L10n.t("手动存档快照", "Manual Snapshot", hudState.language)
        let effective = label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackLabel : label
        do {
            _ = try snapshotManager.createSnapshot(in: saveDirectoryURL, label: effective, allowEmpty: true)
            hudState.newSnapshotLabel = ""
            reloadSnapshots()
            hudState.statusNote = L10n.t("已创建存档快照", "Snapshot created", hudState.language)
        } catch {
            hudState.statusNote = error.localizedDescription
        }
    }

    private func restoreSnapshot(_ snapshot: SaveSnapshot) {
        do {
            try snapshotManager.restoreSnapshot(snapshot, into: saveDirectoryURL)
            reloadSnapshots()
            let name = snapshot.localizedLabel(hudState.language)
            hudState.statusNote = L10n.t("已还原快照「\(name)」", "Restored \"\(name)\"", hudState.language)
        } catch {
            hudState.statusNote = error.localizedDescription
        }
    }

    private func deleteSnapshot(_ snapshot: SaveSnapshot) {
        try? snapshotManager.deleteSnapshot(snapshot, in: saveDirectoryURL)
        reloadSnapshots()
    }

    private func setTrainerFeedback(_ message: String, isError: Bool) {
        hudState.trainerFeedbackMessage = message
        hudState.trainerFeedbackIsError = isError
    }

    private func refreshTrainer() {
        safeEvaluate("return (window.__HAKU__ && window.__HAKU__.getTrainerSnapshot()) || null;") { [weak self] result, error in
            guard let self else { return }
            if let error {
                self.setTrainerFeedback(error.localizedDescription, isError: true)
                return
            }
            guard let dict = result as? [String: Any] else { return }
            let supported = (dict["supported"] as? Bool) ?? false
            let inTitle = (dict["inTitleOrLoading"] as? Bool) ?? !supported
            let gold = (dict["gold"] as? NSNumber)?.intValue ?? 0
            self.hudState.trainerSupported = supported
            self.hudState.inTitleOrLoading = inTitle
            self.hudState.goldDisplay = supported ? "\(gold) G" : "—"
            self.hudState.canOpenDebug = (dict["canOpenDebug"] as? Bool) ?? false
            self.hudState.currentMapId = (dict["currentMapId"] as? NSNumber)?.intValue ?? 0
            self.hudState.playerX = (dict["playerX"] as? NSNumber)?.intValue ?? 0
            self.hudState.playerY = (dict["playerY"] as? NSNumber)?.intValue ?? 0

            if let flags = dict["flags"] as? [String: Any] {
                self.hudState.godModeEnabled = (flags["godMode"] as? Bool) ?? false
                self.hudState.oneHitKillEnabled = (flags["oneHitKill"] as? Bool) ?? false
                self.hudState.noClipEnabled = (flags["noClip"] as? Bool) ?? false
                self.hudState.noEncounterEnabled = (flags["noEncounter"] as? Bool) ?? false
                self.hudState.forceSaveEnabled = (flags["forceSave"] as? Bool) ?? false
                self.hudState.goldMultiplier = (flags["goldMult"] as? NSNumber)?.intValue ?? 1
                self.hudState.expMultiplier = (flags["expMult"] as? NSNumber)?.intValue ?? 1
            }

            if let rawActors = dict["actors"] as? [[String: Any]] {
                let parsed = rawActors.map { a in
                    WebTrainerActor(
                        id: (a["id"] as? NSNumber)?.intValue ?? 0,
                        name: (a["name"] as? String) ?? "Actor",
                        level: (a["level"] as? NSNumber)?.intValue ?? 1,
                        hp: (a["hp"] as? NSNumber)?.intValue ?? 0,
                        mhp: (a["mhp"] as? NSNumber)?.intValue ?? 1,
                        mp: (a["mp"] as? NSNumber)?.intValue ?? 0,
                        mmp: (a["mmp"] as? NSNumber)?.intValue ?? 0,
                        atk: (a["atk"] as? NSNumber)?.intValue ?? 0,
                        def: (a["def"] as? NSNumber)?.intValue ?? 0,
                        mat: (a["mat"] as? NSNumber)?.intValue ?? 0,
                        mdf: (a["mdf"] as? NSNumber)?.intValue ?? 0,
                        agi: (a["agi"] as? NSNumber)?.intValue ?? 0,
                        luk: (a["luk"] as? NSNumber)?.intValue ?? 0
                    )
                }
                self.hudState.trainerActors = parsed
                if let first = parsed.first {
                    self.hudState.partyHPDisplay = "\(first.hp)/\(first.mhp)"
                } else {
                    self.hudState.partyHPDisplay = "—"
                }
                for actor in parsed {
                    if self.hudState.trainerActorLevelDrafts[actor.id] == nil {
                        self.hudState.trainerActorLevelDrafts[actor.id] = "\(actor.level)"
                    }
                }
            } else {
                self.hudState.trainerActors = []
                self.hudState.partyHPDisplay = "—"
            }

            if let rawSwitches = dict["switches"] as? [[String: Any]] {
                self.hudState.trainerSwitches = rawSwitches.compactMap { s in
                    guard let id = (s["id"] as? NSNumber)?.intValue else { return nil }
                    return WebTrainerSwitch(
                        id: id,
                        name: (s["name"] as? String) ?? "",
                        value: (s["value"] as? Bool) ?? false
                    )
                }
            }
            if let rawVars = dict["variables"] as? [[String: Any]] {
                let vars = rawVars.compactMap { v -> WebTrainerVariable? in
                    guard let id = (v["id"] as? NSNumber)?.intValue else { return nil }
                    return WebTrainerVariable(
                        id: id,
                        name: (v["name"] as? String) ?? "",
                        value: (v["value"] as? NSNumber)?.doubleValue ?? 0
                    )
                }
                self.hudState.trainerVariables = vars
                for v in vars {
                    self.hudState.trainerVarDrafts[v.id] = v.value.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(v.value))" : "\(v.value)"
                }
            }
            if let rawItems = dict["items"] as? [[String: Any]] {
                self.hudState.trainerItems = rawItems.compactMap { it in
                    guard let id = (it["id"] as? NSNumber)?.intValue,
                          let kindRaw = it["kind"] as? String,
                          let kind = WebTrainerItemKind(rawValue: kindRaw) else { return nil }
                    return WebTrainerItem(
                        kind: kind,
                        itemId: id,
                        name: (it["name"] as? String) ?? "",
                        count: (it["count"] as? NSNumber)?.intValue ?? 0
                    )
                }
            }
            if let rawMaps = dict["maps"] as? [[String: Any]] {
                self.hudState.trainerMaps = rawMaps.compactMap { mp in
                    guard let id = (mp["id"] as? NSNumber)?.intValue else { return nil }
                    return WebTrainerMap(id: id, name: (mp["name"] as? String) ?? "")
                }
            }
        }
    }

    private func setGold(_ amount: Int) {
        createPreTrainerBackupIfNeeded()
        safeEvaluate("return window.__HAKU__ ? window.__HAKU__.setGold(\(amount)) : false;") { [weak self] res, _ in
            guard let self else { return }
            let ok = (res as? Bool) ?? false
            self.setTrainerFeedback(
                ok ? L10n.t("已将金币设置为 \(amount) G", "Set Gold to \(amount) G", self.hudState.language)
                   : L10n.t("未能写入金币（当前画面尚未就绪）", "Could not update Gold (game scene not ready)", self.hudState.language),
                isError: !ok
            )
            self.refreshTrainer()
        }
    }

    private func setVariable(id: Int, value: Double) {
        createPreTrainerBackupIfNeeded()
        safeEvaluate("return window.__HAKU__ ? window.__HAKU__.setVariable(\(id), \(value)) : false;") { [weak self] res, _ in
            guard let self else { return }
            let ok = (res as? Bool) ?? false
            self.setTrainerFeedback(
                ok ? L10n.t("已写入变量 [\(id)]", "Updated Variable [\(id)]", self.hudState.language)
                   : L10n.t("写入变量失败", "Variable update failed", self.hudState.language),
                isError: !ok
            )
            self.refreshTrainer()
        }
    }

    private func setSwitch(id: Int, value: Bool) {
        createPreTrainerBackupIfNeeded()
        safeEvaluate("return window.__HAKU__ ? window.__HAKU__.setSwitch(\(id), \(value ? "true" : "false")) : false;") { [weak self] res, _ in
            guard let self else { return }
            let ok = (res as? Bool) ?? false
            self.setTrainerFeedback(
                ok ? L10n.t("开关 [\(id)] → \(value ? "ON" : "OFF")", "Switch [\(id)] → \(value ? "ON" : "OFF")", self.hudState.language)
                   : L10n.t("切换开关失败", "Switch update failed", self.hudState.language),
                isError: !ok
            )
            self.refreshTrainer()
        }
    }

    private func healParty() {
        createPreTrainerBackupIfNeeded()
        safeEvaluate("return window.__HAKU__ ? window.__HAKU__.healParty() : false;") { [weak self] res, _ in
            guard let self else { return }
            let ok = (res as? Bool) ?? false
            self.setTrainerFeedback(
                ok ? L10n.t("已恢复全队 HP/MP", "Party fully healed", self.hudState.language)
                   : L10n.t("全队恢复失败", "Heal failed", self.hudState.language),
                isError: !ok
            )
            self.refreshTrainer()
        }
    }

    private func setNoClip(_ enabled: Bool) {
        setTrainerFlag(key: "noClip", value: enabled ? "true" : "false")
    }

    private func setTrainerFlag(key: String, value: String) {
        createPreTrainerBackupIfNeeded()
        let safeKey = key.replacingOccurrences(of: "'", with: "")
        safeEvaluate("return window.__HAKU__ ? window.__HAKU__.setTrainerFlag('\(safeKey)', \(value)) : { ok: false, message: 'Bridge missing' };") { [weak self] res, _ in
            guard let self else { return }
            let dict = res as? [String: Any]
            let ok = (dict?["ok"] as? Bool) ?? false
            let msg = (dict?["message"] as? String) ?? ""
            self.setTrainerFeedback(msg.isEmpty ? (ok ? "OK" : "Failed") : msg, isError: !ok)
            self.refreshTrainer()
        }
    }

    private func openNativeDebug() {
        safeEvaluate("return window.__HAKU__ ? window.__HAKU__.openNativeDebug() : { ok: false, message: 'Bridge missing' };") { [weak self] res, _ in
            guard let self else { return }
            let dict = res as? [String: Any]
            let ok = (dict?["ok"] as? Bool) ?? false
            let msg = (dict?["message"] as? String) ?? ""
            self.setTrainerFeedback(msg, isError: !ok)
            if ok {
                self.hudState.showTrainerPopover = false
            }
        }
    }

    private func editActor(actorId: Int, op: String, payload: String) {
        createPreTrainerBackupIfNeeded()
        let safeOp = op.replacingOccurrences(of: "'", with: "")
        safeEvaluate("return window.__HAKU__ ? window.__HAKU__.editActor(\(actorId), '\(safeOp)', \(payload)) : { ok: false, message: 'Bridge missing' };") { [weak self] res, _ in
            guard let self else { return }
            let dict = res as? [String: Any]
            let ok = (dict?["ok"] as? Bool) ?? false
            let msg = (dict?["message"] as? String) ?? ""
            self.setTrainerFeedback(msg, isError: !ok)
            self.refreshTrainer()
        }
    }

    private func giveItem(kind: WebTrainerItemKind, itemId: Int, delta: Int) {
        createPreTrainerBackupIfNeeded()
        safeEvaluate("return window.__HAKU__ ? window.__HAKU__.giveItem('\(kind.rawValue)', \(itemId), \(delta)) : { ok: false, message: 'Bridge missing' };") { [weak self] res, _ in
            guard let self else { return }
            let dict = res as? [String: Any]
            let ok = (dict?["ok"] as? Bool) ?? false
            let msg = (dict?["message"] as? String) ?? ""
            self.setTrainerFeedback(msg, isError: !ok)
            self.refreshTrainer()
        }
    }

    private func teleportToMap(mapId: Int, x: Int, y: Int) {
        createPreTrainerBackupIfNeeded()
        safeEvaluate("return window.__HAKU__ ? window.__HAKU__.teleportToMap(\(mapId), \(x), \(y)) : { ok: false, message: 'Bridge missing' };") { [weak self] res, _ in
            guard let self else { return }
            let dict = res as? [String: Any]
            let ok = (dict?["ok"] as? Bool) ?? false
            let msg = (dict?["message"] as? String) ?? ""
            self.setTrainerFeedback(msg, isError: !ok)
            self.refreshTrainer()
        }
    }

    private func presentFilePanel(
        _ panel: NSSavePanel,
        completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void
    ) {
        if let existing = activeFilePanel {
            activeFilePanel = nil
            existing.cancel(nil)
            existing.orderOut(nil)
        }
        activeFilePanel = panel
        NSApp.activate(ignoringOtherApps: true)

        let finish: @MainActor (NSApplication.ModalResponse) -> Void = { [weak self] response in
            panel.orderOut(nil)
            if self?.activeFilePanel === panel {
                self?.activeFilePanel = nil
            }
            completion(response)
        }

        if let window, window.isVisible {
            panel.beginSheetModal(for: window) { response in
                Task { @MainActor in
                    finish(response)
                }
            }
        } else {
            panel.begin { response in
                Task { @MainActor in
                    finish(response)
                }
            }
        }
    }

    private func pickMToolDictionary() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("选择 MTool ManualTransFile.json", "Select MTool ManualTransFile.json", hudState.language)
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        presentFilePanel(panel) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await self.mtoolDictionary.load(from: url)
                    await self.schemeHandler.refreshSyncTranslationCache()
                    let count = await self.mtoolDictionary.count
                    self.hudState.mtoolLoadedCount = count
                    self.hudState.statusNote = L10n.t("已加载 \(count) 条词典", "Loaded \(count) entries", self.hudState.language)
                    self.setTranslationEnabled(true)
                } catch {
                    self.hudState.statusNote = L10n.t("加载失败: \(error.localizedDescription)", "Failed: \(error.localizedDescription)", self.hudState.language)
                }
            }
        }
    }

    private func exportMissingMToolKeys() {
        let panel = NSSavePanel()
        panel.title = L10n.t("导出 MTool ManualTransFile.json（含未翻译条目）", "Export MTool ManualTransFile.json (with untranslated lines)", hudState.language)
        panel.nameFieldStringValue = "ManualTransFile.json"
        panel.allowedContentTypes = [.json]
        presentFilePanel(panel) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await self.mtoolDictionary.save(to: url, includePendingUntranslated: true)
                    let pending = await self.mtoolDictionary.untranslatedCount
                    self.hudState.mtoolPendingCount = pending
                    self.hudState.statusNote = L10n.t("已导出 \(url.lastPathComponent)", "Exported \(url.lastPathComponent)", self.hudState.language)
                } catch {
                    self.hudState.statusNote = L10n.t("导出失败: \(error.localizedDescription)", "Export error: \(error.localizedDescription)", self.hudState.language)
                }
            }
        }
    }
}

private struct WebRuntimeContainerView: View {
    let title: String
    let webView: WKWebView
    @Bindable var hudState: WebHUDState
    let onSpeedChange: (Double) -> Void
    let onAudioChange: (Double, Bool) -> Void
    let onToggleTranslation: (Bool) -> Void
    let onRefreshTrainer: () -> Void
    let onSetGold: (Int) -> Void
    let onSetVariable: (Int, Double) -> Void
    let onSetSwitch: (Int, Bool) -> Void
    let onHealParty: () -> Void
    let onSetNoClip: (Bool) -> Void
    let onSetTrainerFlag: (String, String) -> Void
    let onOpenNativeDebug: () -> Void
    let onEditActor: (Int, String, String) -> Void
    let onGiveItem: (WebTrainerItemKind, Int, Int) -> Void
    let onTeleport: (Int, Int, Int) -> Void
    let onCreateSnapshot: (String) -> Void
    let onRestoreSnapshot: (SaveSnapshot) -> Void
    let onDeleteSnapshot: (SaveSnapshot) -> Void
    let onRevealSaves: () -> Void
    let onLoadMToolDict: () -> Void
    let onExportMissingKeys: () -> Void
    let onReload: () -> Void
    let onToggleOCR: () -> Void
    let onHDUpscalingChange: (HDUpscaleFactor, HDUpscaleStyle) -> Void

    private var lang: AppLanguage { hudState.language }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    private var speedText: String {
        if abs(hudState.speedMultiplier - hudState.speedMultiplier.rounded()) < 0.05 {
            return "\(Int(hudState.speedMultiplier.rounded()))x"
        }
        return String(format: "%.1fx", hudState.speedMultiplier)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .padding(.trailing, 2)

                // Fractional Speed Control Popover
                Button {
                    hudState.showSpeedPopover.toggle()
                } label: {
                    Label(speedText, systemImage: "gauge.with.needle")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(hudState.speedMultiplier != 1.0 ? Color.accentColor : .primary)
                .popover(isPresented: $hudState.showSpeedPopover) {
                    SpeedControlPopoverView(hudState: hudState, onSpeedChange: onSpeedChange)
                }

                // Volume / Mute Control Popover
                Button {
                    hudState.showVolumePopover.toggle()
                } label: {
                    Label(
                        hudState.isMuted ? t("静音", "Muted") : "\(Int((hudState.volume * 100).rounded()))%",
                        systemImage: hudState.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                    )
                    .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(hudState.isMuted ? .red : .primary)
                .popover(isPresented: $hudState.showVolumePopover) {
                    AudioControlPopoverView(hudState: hudState, onAudioChange: onAudioChange)
                }

                Toggle(isOn: Binding(
                    get: { hudState.translationEnabled },
                    set: { onToggleTranslation($0) }
                )) {
                    Label(
                        hudState.mtoolLoadedCount > 0 ? "MTool (\(hudState.mtoolLoadedCount))" : "MTool",
                        systemImage: "character.book.closed"
                    )
                    .font(.caption.weight(.medium))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)

                Menu {
                    Button(t("加载 ManualTransFile.json...", "Load ManualTransFile.json...")) { onLoadMToolDict() }
                    Button(t("导出未翻译词条 JSON...", "Export Missing Keys JSON...")) { onExportMissingKeys() }
                } label: {
                    Label(t("词典", "Dict"), systemImage: "doc.text")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    onRefreshTrainer()
                    hudState.showTrainerPopover.toggle()
                } label: {
                    Label(t("修改器", "Trainer"), systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .popover(isPresented: $hudState.showTrainerPopover) {
                    TrainerPopoverView(
                        hudState: hudState,
                        onRefresh: onRefreshTrainer,
                        onSetGold: onSetGold,
                        onSetVariable: onSetVariable,
                        onSetSwitch: onSetSwitch,
                        onHealParty: onHealParty,
                        onSetNoClip: onSetNoClip,
                        onSetTrainerFlag: onSetTrainerFlag,
                        onOpenNativeDebug: onOpenNativeDebug,
                        onEditActor: onEditActor,
                        onGiveItem: onGiveItem,
                        onTeleport: onTeleport
                    )
                }

                Button {
                    hudState.showSnapshotsPopover.toggle()
                } label: {
                    Label(t("快照", "Snapshots"), systemImage: "clock.arrow.circlepath")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .popover(isPresented: $hudState.showSnapshotsPopover) {
                    SaveSnapshotsPopoverView(
                        hudState: hudState,
                        onCreate: onCreateSnapshot,
                        onRestore: onRestoreSnapshot,
                        onDelete: onDeleteSnapshot,
                        onRevealFolder: onRevealSaves
                    )
                }

                Menu {
                    let selected = EnhancementMode(hudState.upscaleFactor, hudState.upscaleStyle)
                    ForEach(EnhancementMode.allCases) { mode in
                        Button((selected == mode ? "✓  " : "    ") + mode.title(lang)) {
                            onHDUpscalingChange(mode.factor, mode.style)
                        }.accessibilityAddTraits(selected == mode ? .isSelected : [])
                    }
                } label: {
                    Label(
                        EnhancementMode(hudState.upscaleFactor, hudState.upscaleStyle).title(lang, short: true),
                        systemImage: hudState.upscaleFactor.isEnabled ? "sparkles" : "sparkles.tv"
                    )
                    .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(hudState.upscaleFactor.isEnabled ? Color.accentColor : .primary)

                Spacer(minLength: 4)

                if !hudState.statusNote.isEmpty {
                    Text(hudState.statusNote)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Button {
                    onToggleOCR()
                } label: {
                    Label("Local OCR", systemImage: "text.viewfinder")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    onReload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(t("重新加载游戏", "Reload game"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.04))

            Divider()

            WebViewRepresentable(webView: webView)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct SpeedControlPopoverView: View {
    @Bindable var hudState: WebHUDState
    let onSpeedChange: (Double) -> Void

    private var lang: AppLanguage { hudState.language }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    private let presets: [Double] = [0.5, 1.0, 1.2, 1.5, 2.0, 3.0]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(t("游戏倍速调节", "Game Speed Multiplier"))
                    .font(.headline)
                Spacer()
                Text(String(format: "%.1fx", hudState.speedMultiplier))
                    .font(.system(.callout, design: .monospaced).weight(.bold))
                    .foregroundStyle(Color.accentColor)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(presets, id: \.self) { mult in
                    let active = abs(hudState.speedMultiplier - mult) < 0.05
                    let label = mult == 1.0 ? "1.0x" : String(format: "%.1fx", mult)
                    Button {
                        onSpeedChange(mult)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 10))
                                .foregroundStyle(active ? Color.black : Color.secondary)
                            Text(label)
                                .font(.caption.monospacedDigit().weight(active ? .bold : .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .foregroundStyle(active ? Color.black : Color.primary)
                        .background(
                            active ? Color.accentColor : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(active ? Color.clear : Color.primary.opacity(0.10), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityValue(active ? t("已选中", "Selected") : "")
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Slider(
                    value: Binding(
                        get: { hudState.speedMultiplier },
                        set: { onSpeedChange($0) }
                    ),
                    in: 0.5...5.0,
                    step: 0.1
                )
                HStack {
                    Text("0.5x")
                    Spacer()
                    Text(t("安全上限 5.0x · 防止音画/定时器漂移", "Safe cap 5.0x · keeps timers stable"))
                    Spacer()
                    Text("5.0x")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button(t("重置为 1.0x", "Reset 1.0x")) {
                    onSpeedChange(1.0)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 316)
    }
}

private struct AudioControlPopoverView: View {
    @Bindable var hudState: WebHUDState
    let onAudioChange: (Double, Bool) -> Void

    private var lang: AppLanguage { hudState.language }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(t("游戏音量与静音", "Game Audio & Mute"))
                    .font(.headline)
                Spacer()
                Text(hudState.isMuted ? t("已静音", "Muted") : "\(Int((hudState.volume * 100).rounded()))%")
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
                    .foregroundStyle(hudState.isMuted ? .red : .secondary)
            }

            Toggle(t("游戏窗口静音", "Mute Game Audio"), isOn: Binding(
                get: { hudState.isMuted },
                set: { onAudioChange(hudState.volume, $0) }
            ))
            .toggleStyle(.switch)

            HStack(spacing: 8) {
                Image(systemName: "speaker.fill")
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(
                        get: { hudState.volume },
                        set: { onAudioChange($0, false) }
                    ),
                    in: 0.0...1.0,
                    step: 0.05
                )
                Image(systemName: "speaker.wave.3.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 280)
    }
}

private struct SaveSnapshotsPopoverView: View {
    @Bindable var hudState: WebHUDState
    let onCreate: (String) -> Void
    let onRestore: (SaveSnapshot) -> Void
    let onDelete: (SaveSnapshot) -> Void
    let onRevealFolder: () -> Void

    private var lang: AppLanguage { hudState.language }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(t("存档时间线快照", "Save Snapshots"))
                    .font(.headline)
                Spacer()
                Button(t("打开存档目录", "Open Saves")) {
                    onRevealFolder()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            HStack(spacing: 6) {
                TextField(t("快照备注（可选）", "Snapshot label..."), text: $hudState.newSnapshotLabel)
                    .textFieldStyle(.roundedBorder)
                Button(t("创建快照", "Snapshot")) {
                    onCreate(hudState.newSnapshotLabel)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            Divider()

            if hudState.snapshots.isEmpty {
                Text(t("暂无存档快照。在游戏内存档后点击“创建快照”，即可随时回档。", "No snapshots yet. Save in-game and create a snapshot to roll back anytime."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(hudState.snapshots) { snap in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(snap.localizedLabel(lang))
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Text("\(snap.localizedFileCount(lang)) · \(snap.formattedSize) · \(snap.formattedCreatedAt(lang))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(t("还原", "Restore")) {
                                    onRestore(snap)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                Button {
                                    onDelete(snap)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(8)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(minHeight: 165, maxHeight: 280)
            }
        }
        .padding(14)
        .frame(width: 356)
    }
}

private struct TrainerPopoverView: View {
    @Bindable var hudState: WebHUDState
    let onRefresh: () -> Void
    let onSetGold: (Int) -> Void
    let onSetVariable: (Int, Double) -> Void
    let onSetSwitch: (Int, Bool) -> Void
    let onHealParty: () -> Void
    let onSetNoClip: (Bool) -> Void
    let onSetTrainerFlag: (String, String) -> Void
    let onOpenNativeDebug: () -> Void
    let onEditActor: (Int, String, String) -> Void
    let onGiveItem: (WebTrainerItemKind, Int, Int) -> Void
    let onTeleport: (Int, Int, Int) -> Void

    private var lang: AppLanguage { hudState.language }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(t("RPG Maker 实时修改器", "RPG Maker Live Trainer"))
                        .font(.headline)
                    Spacer()
                    Button {
                        onRefresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.mini)
                    .accessibilityLabel(t("刷新数据库状态", "Refresh trainer state"))
                }

                if !hudState.trainerFeedbackMessage.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: hudState.trainerFeedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(hudState.trainerFeedbackIsError ? .orange : .green)
                            .font(.caption2)
                        Text(hudState.trainerFeedbackMessage)
                            .font(.caption2)
                            .foregroundStyle(hudState.trainerFeedbackIsError ? .orange : .secondary)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            hudState.trainerFeedbackMessage = ""
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(t("清除提示", "Dismiss message"))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        (hudState.trainerFeedbackIsError ? Color.orange : Color.green).opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 7)
                    )
                }

                if hudState.trainerSupported {
                    Picker("", selection: $hudState.trainerTab) {
                        ForEach(WebTrainerTab.allCases) { tab in
                            Text(tab.localizedTitle(lang)).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Divider().opacity(0.35)

                    switch hudState.trainerTab {
                    case .quick:
                        quickTabContent
                    case .actors:
                        actorsTabContent
                    case .items:
                        itemsTabContent
                    case .flags:
                        flagsTabContent
                    case .teleport:
                        teleportTabContent
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(
                            t("当前画面尚未进入游玩状态", "Game scene is not ready yet"),
                            systemImage: "hourglass"
                        )
                        .font(.callout.weight(.medium))
                        Text(
                            t(
                                "在标题画面或读条时无法修改角色与背包；请进入地图或读档后点击右上角刷新按钮。",
                                "Actors, switches, variables, and items are unavailable on the title screen. Enter a map or load a save, then click Refresh."
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Button {
                            onRefresh()
                        } label: {
                            Label(t("立即重试", "Refresh Now"), systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 12)
                }
            }
            .padding(14)
            .frame(width: 440)
            .frame(minHeight: hudState.trainerSupported ? 495 : 180, maxHeight: 570)
        }
    }

    @ViewBuilder
    private var quickTabContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button {
                        onHealParty()
                    } label: {
                        Label(t("全队回满 (\(hudState.partyHPDisplay))", "Heal Party (\(hudState.partyHPDisplay))"), systemImage: "heart.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .tint(.green)

                    Spacer()

                    Button {
                        onOpenNativeDebug()
                    } label: {
                        Label(t("打开原生 F9 调试", "Open F9 Debug"), systemImage: "ladybug.fill")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!hudState.canOpenDebug)
                    .help(hudState.canOpenDebug
                          ? t("唤起引擎原生 Scene_Debug 界面", "Push native Scene_Debug window")
                          : t("当前游戏未暴露 Scene_Debug 对象", "Scene_Debug is not exposed by this game"))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("\(t("金币 · 当前", "Gold · Current")): \(hudState.goldDisplay)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        TextField("Gold", text: $hudState.customGoldText)
                            .textFieldStyle(.roundedBorder)
                        Button(t("设置", "Set")) {
                            if let val = Int(hudState.customGoldText) {
                                onSetGold(val)
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.small)
                        Button("+10k") {
                            let cur = Int(hudState.goldDisplay.replacingOccurrences(of: " G", with: "")) ?? 0
                            onSetGold(cur + 10_000)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                Divider().opacity(0.35)

                VStack(alignment: .leading, spacing: 7) {
                    trainerSwitchRow(
                        title: t("无敌模式（全队不扣血）", "God Mode (Party Invincible)"),
                        isOn: Binding(
                            get: { hudState.godModeEnabled },
                            set: { onSetTrainerFlag("godMode", $0 ? "true" : "false") }
                        )
                    )
                    trainerSwitchRow(
                        title: t("一击必杀（对敌人造成致命伤害）", "One-Hit Kill"),
                        isOn: Binding(
                            get: { hudState.oneHitKillEnabled },
                            set: { onSetTrainerFlag("oneHitKill", $0 ? "true" : "false") }
                        )
                    )
                    trainerSwitchRow(
                        title: t("穿墙通行（No-Clip）", "No-Clip (Walk Through Walls)"),
                        isOn: Binding(
                            get: { hudState.noClipEnabled },
                            set: { onSetNoClip($0) }
                        )
                    )
                    trainerSwitchRow(
                        title: t("关闭随机遇敌", "No Random Encounters"),
                        isOn: Binding(
                            get: { hudState.noEncounterEnabled },
                            set: { onSetTrainerFlag("noEncounter", $0 ? "true" : "false") }
                        )
                    )
                    trainerSwitchRow(
                        title: t("强制随时存档", "Force Save Anywhere"),
                        isOn: Binding(
                            get: { hudState.forceSaveEnabled },
                            set: { onSetTrainerFlag("forceSave", $0 ? "true" : "false") }
                        )
                    )
                }

                Divider().opacity(0.35)

                VStack(alignment: .leading, spacing: 6) {
                    Text(t("金币获取倍率", "Gold Gain Multiplier"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("", selection: Binding(
                        get: { hudState.goldMultiplier },
                        set: { onSetTrainerFlag("goldMult", "\($0)") }
                    )) {
                        ForEach([1, 2, 5, 10], id: \.self) { m in
                            Text("\(m)×").tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(t("经验获取倍率", "EXP Gain Multiplier"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("", selection: Binding(
                        get: { hudState.expMultiplier },
                        set: { onSetTrainerFlag("expMult", "\($0)") }
                    )) {
                        ForEach([1, 2, 5, 10], id: \.self) { m in
                            Text("\(m)×").tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func trainerSwitchRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .accessibilityLabel(title)
        }
    }

    @ViewBuilder
    private var actorsTabContent: some View {
        if hudState.trainerActors.isEmpty {
            Text(t("当前队伍暂无角色。", "No party actors found."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 12)
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(hudState.trainerActors) { actor in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("\(actor.name)  ·  Lv.\(actor.level)")
                                    .font(.callout.weight(.semibold))
                                Spacer()
                                Button(t("回满", "Heal")) {
                                    onEditActor(actor.id, "heal", "{}")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                            Text("HP \(actor.hp)/\(actor.mhp) · MP \(actor.mp)/\(actor.mmp)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text("ATK \(actor.atk) · DEF \(actor.def) · MAT \(actor.mat) · MDF \(actor.mdf) · AGI \(actor.agi) · LUK \(actor.luk)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                Text(t("等级:", "Lv:"))
                                    .font(.caption2)
                                TextField("Lv", text: Binding(
                                    get: { hudState.trainerActorLevelDrafts[actor.id] ?? "\(actor.level)" },
                                    set: { hudState.trainerActorLevelDrafts[actor.id] = $0 }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 54)
                                Button(t("应用", "Set")) {
                                    if let lv = Int(hudState.trainerActorLevelDrafts[actor.id] ?? "") {
                                        onEditActor(actor.id, "setLevel", "{ level: \(lv) }")
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                Spacer()
                                Button(t("ATK/DEF +50", "ATK/DEF +50")) {
                                    onEditActor(actor.id, "addParam", "{ paramId: 2, delta: 50 }")
                                    onEditActor(actor.id, "addParam", "{ paramId: 3, delta: 50 }")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                Button(t("MHP +500", "MHP +500")) {
                                    onEditActor(actor.id, "addParam", "{ paramId: 0, delta: 500 }")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                        .padding(10)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var itemsTabContent: some View {
        let query = hudState.trainerItemQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = hudState.trainerItems.filter { item in
            guard item.kind == hudState.trainerItemCategory else { return false }
            if query.isEmpty { return true }
            return item.name.lowercased().contains(query) || "\(item.itemId)".contains(query)
        }
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: $hudState.trainerItemCategory) {
                ForEach(WebTrainerItemKind.allCases) { kind in
                    Text(kind.localizedTitle(lang)).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            TextField(t("搜索名称或 ID...", "Search name or ID..."), text: $hudState.trainerItemQuery)
                .textFieldStyle(.roundedBorder)

            if filtered.isEmpty {
                Text(t("未找到匹配项（部分游戏可能尚未加载 $dataItems）。", "No matching items found."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(filtered.prefix(250)) { item in
                            HStack(spacing: 6) {
                                Text(String(format: "#%03d", item.itemId))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Text(item.name)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Text("×\(item.count)")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(item.count > 0 ? Color.accentColor : .secondary)
                                Button("+1") { onGiveItem(item.kind, item.itemId, 1) }
                                    .buttonStyle(.bordered).controlSize(.mini)
                                Button("+10") { onGiveItem(item.kind, item.itemId, 10) }
                                    .buttonStyle(.bordered).controlSize(.mini)
                                Button("+99") { onGiveItem(item.kind, item.itemId, 99) }
                                    .buttonStyle(.bordered).controlSize(.mini)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var flagsTabContent: some View {
        let query = hudState.trainerFlagQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("", selection: $hudState.trainerFlagSegmentIsSwitch) {
                    Text(t("开关", "Switches")).tag(true)
                    Text(t("变量", "Variables")).tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 190)
                Spacer()
                Toggle(t("显示未命名", "Unnamed"), isOn: $hudState.trainerShowUnnamedFlags)
                    .toggleStyle(.checkbox)
                    .font(.caption2)
            }
            TextField(t("按名称或 ID 搜索...", "Search by name or ID..."), text: $hudState.trainerFlagQuery)
                .textFieldStyle(.roundedBorder)

            if hudState.trainerFlagSegmentIsSwitch {
                let list = hudState.trainerSwitches.filter { sw in
                    if !hudState.trainerShowUnnamedFlags && sw.name.isEmpty && !sw.value { return false }
                    if query.isEmpty { return true }
                    return sw.name.lowercased().contains(query) || "\(sw.id)".contains(query)
                }
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(list.prefix(300)) { sw in
                            HStack(spacing: 8) {
                                Text(String(format: "#%03d", sw.id))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Text(sw.name.isEmpty ? t("(未命名)", "(unnamed)") : sw.name)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { sw.value },
                                    set: { onSetSwitch(sw.id, $0) }
                                ))
                                .toggleStyle(.switch)
                                .labelsHidden()
                                .controlSize(.mini)
                                .accessibilityLabel("\(sw.name.isEmpty ? "Switch \(sw.id)" : sw.name)")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            } else {
                let list = hudState.trainerVariables.filter { vr in
                    if !hudState.trainerShowUnnamedFlags && vr.name.isEmpty && vr.value == 0 { return false }
                    if query.isEmpty { return true }
                    return vr.name.lowercased().contains(query) || "\(vr.id)".contains(query)
                }
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(list.prefix(300)) { vr in
                            HStack(spacing: 6) {
                                Text(String(format: "#%03d", vr.id))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Text(vr.name.isEmpty ? t("(未命名)", "(unnamed)") : vr.name)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                TextField("0", text: Binding(
                                    get: { hudState.trainerVarDrafts[vr.id] ?? "\(Int(vr.value))" },
                                    set: { hudState.trainerVarDrafts[vr.id] = $0 }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.caption.monospacedDigit())
                                .frame(width: 72)
                                Button(t("写入", "Set")) {
                                    if let val = Double(hudState.trainerVarDrafts[vr.id] ?? "") {
                                        onSetVariable(vr.id, val)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var teleportTabContent: some View {
        let query = hudState.trainerMapQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = hudState.trainerMaps.filter { mp in
            query.isEmpty || mp.name.lowercased().contains(query) || "\(mp.id)".contains(query)
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(t("当前位置：", "Current:"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("Map #\(hudState.currentMapId) (\(hudState.playerX), \(hudState.playerY))")
                    .font(.caption.monospacedDigit())
                Spacer()
                Text("X:")
                    .font(.caption2)
                TextField("0", text: $hudState.trainerTeleportXText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 44)
                Text("Y:")
                    .font(.caption2)
                TextField("0", text: $hudState.trainerTeleportYText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 44)
            }
            TextField(t("搜索地图名称或 ID...", "Search map name or ID..."), text: $hudState.trainerMapQuery)
                .textFieldStyle(.roundedBorder)

            if filtered.isEmpty {
                Text(t("未获取到地图列表（$dataMapInfos）。", "No maps found in $dataMapInfos."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(filtered.prefix(250)) { mp in
                            HStack(spacing: 8) {
                                Text(String(format: "#%03d", mp.id))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Text(mp.name)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Button(t("传送", "Warp")) {
                                    let tx = Int(hudState.trainerTeleportXText) ?? 0
                                    let ty = Int(hudState.trainerTeleportYText) ?? 0
                                    onTeleport(mp.id, tx, ty)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
        }
    }
}

private struct WebViewRepresentable: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView {
        webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
