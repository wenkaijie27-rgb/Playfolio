import AppKit
import CoreGraphics
import HakuCore
import SwiftUI
@preconcurrency import Translation

public enum OCROverlayAppleTaskMode: Sendable {
    case prepareOnly
    case translate(String, startTime: CFAbsoluteTime, generation: UInt64, protectedText: String, replacements: [(token: String, target: String)], glossaryFingerprint: String, source: TranslationLanguageCode, target: TranslationLanguageCode)
}

@MainActor
@Observable
public final class OCROverlayState {
    public var preset: OCRLanguagePreset = .auto
    public var engine: OnlineTranslationEngine = .appleNative
    public var targetLanguage: TranslationLanguageCode = .zhHans
    public var inputMode: LiveInputSourceMode = .windowOCR
    public var liveTranslationEnabled: Bool = true
    public var captureRegion: WindowCaptureRegion = .fullWindow
    public var dockToGame: Bool = true
    public var availableWindows: [CaptureTargetWindow] = []
    public var selectedWindowID: CGWindowID?
    public var needsApplePackPrompt: Bool = false
    public var isPreparingApplePack: Bool = false
    public var appleTaskConfiguration: TranslationSession.Configuration?
    public var appleTaskMode: OCROverlayAppleTaskMode?
    public var speakerName: String = ""
    public var hookedGameTitle: String = ""
    public var hookedEngineLabel: String = ""
    public var activeGameID: UUID?
    public var recognizedText: String = ""
    public var translatedText: String = ""
    public var secondaryTranslatedText: String = ""
    public var secondaryEngineBadge: String = ""
    public var translationError: String = ""
    public var translationHint: String = ""
    public var isTranslating: Bool = false
    public var statusText: String = ""
    public var lastOCRBadge: String = ""
    public var lastTranslationBadge: String = ""
    public var isScanning: Bool = false
    public var autoWatch: Bool = false
    public var hasScreenPermission: Bool = true
    public var clickThroughEnabled: Bool = false
    public var showHistory: Bool = false
    public var historySearchQuery: String = ""
    public var historyEntries: [LiveDialogueHistoryEntry] = []
    public var wordLookupMode: Bool = false
    public var analyzedTokens: [AnalyzedToken] = []
    public var selectedWord: String = ""
    public var selectedWordDefinition: String = ""
    public var enableInteractiveWordLookup: Bool = true
    public var enableJapaneseFurigana: Bool = true
    public var enableSystemTTS: Bool = false
    public var ttsSpeakOriginal: Bool = false
    public var isSpeaking: Bool = false
    public var language: AppLanguage = .system

    public var selectedWindow: CaptureTargetWindow? {
        guard let id = selectedWindowID else { return nil }
        return availableWindows.first(where: { $0.id == id })
    }

    public var hasCustomRegion: Bool {
        if case .custom = captureRegion { return true }
        return false
    }
}

/// Borderless single-surface Liquid Glass panel with smooth edge/corner drag resizing.
@MainActor
private final class GlassTranslatorPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    let minPanelSize = NSSize(width: 336, height: 280)
    let maxPanelSize = NSSize(width: 680, height: 860)
    private var isResizing = false
    private var activeCursorPushed = false

    private enum ResizeEdge {
        case none, left, right, bottom, top, bottomLeft, bottomRight, topLeft, topRight

        var cursor: NSCursor {
            switch self {
            case .none: .arrow
            case .left, .right: .resizeLeftRight
            case .top, .bottom: .resizeUpDown
            case .bottomLeft, .bottomRight, .topLeft, .topRight: .crosshair
            }
        }
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .mouseMoved:
            if !isResizing {
                let edge = detectEdge(atWindowPoint: event.locationInWindow)
                updateCursor(for: edge)
            }
            super.sendEvent(event)
        case .mouseExited:
            if !isResizing {
                updateCursor(for: .none)
            }
            super.sendEvent(event)
        case .leftMouseDown:
            let edge = detectEdge(atWindowPoint: event.locationInWindow)
            if edge != .none {
                trackResizeDrag(edge: edge)
                return
            }
            super.sendEvent(event)
        default:
            super.sendEvent(event)
        }
    }

    private func detectEdge(atWindowPoint pt: NSPoint) -> ResizeEdge {
        guard let bounds = contentView?.bounds, bounds.width > 60, bounds.height > 60 else {
            return .none
        }
        let edgeInset: CGFloat = 6.0
        let cornerInset: CGFloat = 14.0

        let nearLeft = pt.x >= -1 && pt.x <= edgeInset
        let nearRight = pt.x >= bounds.width - edgeInset && pt.x <= bounds.width + 1
        let nearBottom = pt.y >= -1 && pt.y <= edgeInset
        let nearTop = pt.y >= bounds.height - edgeInset && pt.y <= bounds.height + 1

        if pt.x >= bounds.width - cornerInset && pt.y <= cornerInset { return .bottomRight }
        if pt.x <= cornerInset && pt.y <= cornerInset { return .bottomLeft }
        if pt.x >= bounds.width - cornerInset && pt.y >= bounds.height - cornerInset { return .topRight }
        if pt.x <= cornerInset && pt.y >= bounds.height - cornerInset { return .topLeft }
        if nearLeft { return .left }
        if nearRight { return .right }
        if nearBottom { return .bottom }
        if nearTop { return .top }
        return .none
    }

    private func updateCursor(for edge: ResizeEdge) {
        if edge == .none {
            if activeCursorPushed {
                NSCursor.pop()
                activeCursorPushed = false
            }
        } else {
            if activeCursorPushed {
                NSCursor.pop()
            }
            edge.cursor.push()
            activeCursorPushed = true
        }
    }

    private func trackResizeDrag(edge: ResizeEdge) {
        isResizing = true
        updateCursor(for: edge)
        let startMouse = NSEvent.mouseLocation
        let startFrame = self.frame
        var latestFrame = startFrame
        var didResize = false

        while let nextEvent = NSApp.nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp],
            until: .distantFuture,
            inMode: .eventTracking,
            dequeue: true
        ) {
            if nextEvent.type == .leftMouseUp { break }
            let curMouse = NSEvent.mouseLocation
            let dx = curMouse.x - startMouse.x
            let dy = curMouse.y - startMouse.y
            var newFrame = startFrame

            switch edge {
            case .left:
                let w = max(minPanelSize.width, min(maxPanelSize.width, startFrame.width - dx))
                newFrame.origin.x = startFrame.maxX - w
                newFrame.size.width = w
            case .right:
                newFrame.size.width = max(minPanelSize.width, min(maxPanelSize.width, startFrame.width + dx))
            case .bottom:
                let h = max(minPanelSize.height, min(maxPanelSize.height, startFrame.height - dy))
                newFrame.origin.y = startFrame.maxY - h
                newFrame.size.height = h
            case .top:
                newFrame.size.height = max(minPanelSize.height, min(maxPanelSize.height, startFrame.height + dy))
            case .bottomLeft:
                let w = max(minPanelSize.width, min(maxPanelSize.width, startFrame.width - dx))
                let h = max(minPanelSize.height, min(maxPanelSize.height, startFrame.height - dy))
                newFrame.origin.x = startFrame.maxX - w
                newFrame.origin.y = startFrame.maxY - h
                newFrame.size = NSSize(width: w, height: h)
            case .bottomRight:
                let w = max(minPanelSize.width, min(maxPanelSize.width, startFrame.width + dx))
                let h = max(minPanelSize.height, min(maxPanelSize.height, startFrame.height - dy))
                newFrame.origin.y = startFrame.maxY - h
                newFrame.size = NSSize(width: w, height: h)
            case .topLeft:
                let w = max(minPanelSize.width, min(maxPanelSize.width, startFrame.width - dx))
                let h = max(minPanelSize.height, min(maxPanelSize.height, startFrame.height + dy))
                newFrame.origin.x = startFrame.maxX - w
                newFrame.size = NSSize(width: w, height: h)
            case .topRight:
                let w = max(minPanelSize.width, min(maxPanelSize.width, startFrame.width + dx))
                let h = max(minPanelSize.height, min(maxPanelSize.height, startFrame.height + dy))
                newFrame.size = NSSize(width: w, height: h)
            case .none:
                break
            }

            latestFrame = newFrame
            didResize = true
            setFrame(newFrame, display: true)
        }

        if didResize {
            setFrame(latestFrame, display: true)
        }
        isResizing = false
        updateCursor(for: .none)
    }
}

@MainActor
public final class OCROverlayWindowController: NSWindowController, NSWindowDelegate {
    public let state = OCROverlayState()
    public var onVisibilityChanged: ((Bool) -> Void)?
    public var onSettingsMutated: ((TranslationSettings) -> Void)?

    private let ocrEngine = LocalOCREngine()
    private let capturer = ScreenRegionCapturer()
    private let regionSelector = WindowRegionSelectorController()
    private let mtoolDictionary: MToolDictionary
    private let glossaryStore: GameGlossaryStore?
    private let persistentCache: PersistentTranslationCache?
    private let contextBuffer = DialogueContextBuffer()
    private let speechService = NativeSpeechService()
    private var clipboardMonitor: ClipboardTextMonitor?
    private let activeGameWindowHintsProvider: () -> (pids: Set<pid_t>, webWindowNumbers: Set<Int>)
    private var translator: UnifiedOnlineTranslator
    private var translationSettings: TranslationSettings

    private var watchTask: Task<Void, Never>?
    private var dockFollowTask: Task<Void, Never>?
    private var clickThroughMonitor: Any?
    private var clickThroughLocalMonitor: Any?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var parentWindowObservers: [NSObjectProtocol] = []

    isolated deinit {
        if let m = clickThroughMonitor { NSEvent.removeMonitor(m) }
        if let m = clickThroughLocalMonitor { NSEvent.removeMonitor(m) }
        let wsNC = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers { wsNC.removeObserver(token) }
        let nc = NotificationCenter.default
        for token in parentWindowObservers { nc.removeObserver(token) }
        watchTask?.cancel()
        dockFollowTask?.cancel()
    }

    private var isSessionOpen = false
    private var boundOwnerPID: pid_t?
    private weak var attachedParentWindow: NSWindow?
    private var lastRecognizedText: String = ""
    private var lastFrameFingerprint: UInt64 = 0
    private var pendingStableFingerprint: UInt64 = 0
    private var pendingTypewriterText: String = ""
    private var lastDockedGameFrame: CGRect = .zero
    private var activeScanGeneration: UInt64 = 0

    public init(
        mtoolDictionary: MToolDictionary,
        translationSettings: TranslationSettings,
        glossaryStore: GameGlossaryStore? = nil,
        persistentCache: PersistentTranslationCache? = nil,
        language: AppLanguage = .system,
        activeGameWindowHintsProvider: @escaping () -> (pids: Set<pid_t>, webWindowNumbers: Set<Int>) = { ([], []) }
    ) {
        self.mtoolDictionary = mtoolDictionary
        self.glossaryStore = glossaryStore
        self.persistentCache = persistentCache
        self.translationSettings = translationSettings
        self.activeGameWindowHintsProvider = activeGameWindowHintsProvider
        self.translator = UnifiedOnlineTranslator(settings: translationSettings, persistentCache: persistentCache)

        let initialRect = NSRect(x: 240, y: 180, width: 428, height: 468)
        let panel = GlassTranslatorPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = L10n.t("\(PlayfolioBrand.name) 实时翻译", "\(PlayfolioBrand.name) Live Translator", language)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.hasShadow = true
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false
        panel.minSize = panel.minPanelSize
        panel.maxSize = panel.maxPanelSize

        super.init(window: panel)
        panel.delegate = self

        speechService.onSpeakingStateChanged = { [weak self] speaking in
            self?.state.isSpeaking = speaking
        }

        state.language = language
        state.engine = translationSettings.engine
        state.targetLanguage = translationSettings.targetLanguageCode
        state.inputMode = translationSettings.defaultInputSourceMode
        state.liveTranslationEnabled = translationSettings.enableLiveOCRTranslation
        state.enableInteractiveWordLookup = translationSettings.enableInteractiveWordLookup
        state.enableJapaneseFurigana = translationSettings.enableJapaneseFurigana
        state.enableSystemTTS = translationSettings.enableSystemTTS
        state.ttsSpeakOriginal = translationSettings.ttsSpeakOriginal
        state.preset = Self.preset(for: translationSettings.sourceLanguage)
        state.statusText = Self.defaultIdleStatus(language)
        state.hasScreenPermission = capturer.hasPermission()

        self.clipboardMonitor = ClipboardTextMonitor { [weak self] copied in
            guard let self, self.isSessionOpen, self.state.inputMode == .clipboard else { return }
            self.ingestExternalText(copied, sourceKind: .clipboard, speaker: nil, engineBadge: L10n.t("剪贴板", "Clipboard", self.state.language))
        }

        let rootView = SideBySideTranslatorView(
            state: state,
            onChangeInputMode: { [weak self] mode in
                self?.setInputMode(mode)
            },
            onRefreshWindows: { [weak self] in
                Task { await self?.refreshTargetWindows(autoSelectGame: false, focusSelected: false) }
            },
            onSelectWindow: { [weak self] windowID in
                self?.selectTargetWindow(windowID, focusTarget: true)
            },
            onStartRegionSelection: { [weak self] in
                self?.beginInteractiveRegionSelection()
            },
            onFlashRegionHighlight: { [weak self] in
                self?.flashCurrentRegionHighlight()
            },
            onResetFullWindow: { [weak self] in
                self?.resetToFullWindow()
            },
            onToggleDock: { [weak self] enabled in
                self?.setDockToGame(enabled)
            },
            onRefreshScan: { [weak self] in
                self?.refreshCurrentInput()
            },
            onToggleAutoWatch: { [weak self] enabled in
                self?.setAutoWatch(enabled)
            },
            onToggleClickThrough: { [weak self] enabled in
                self?.setClickThrough(enabled)
            },
            onToggleHistory: { [weak self] in
                self?.state.showHistory.toggle()
            },
            onClearHistory: { [weak self] in
                self?.state.historyEntries.removeAll()
                Task { await self?.contextBuffer.clear() }
            },
            onToggleWordLookupMode: { [weak self] in
                self?.toggleWordLookupMode()
            },
            onSelectToken: { [weak self] token in
                self?.lookupWord(token)
            },
            onSpeakOriginal: { [weak self] in
                self?.toggleSpeak(original: true)
            },
            onSpeakTranslation: { [weak self] in
                self?.toggleSpeak(original: false)
            },
            onChangePreset: { [weak self] newPreset in
                self?.applyPreset(newPreset)
            },
            onChangeEngine: { [weak self] newEngine in
                self?.applyEngine(newEngine)
            },
            onChangeTarget: { [weak self] newTarget in
                self?.applyTargetLanguage(newTarget)
            },
            onToggleLiveTranslation: { [weak self] enabled in
                self?.applyLiveTranslation(enabled)
            },
            onRequestApplePack: { [weak self] in
                self?.triggerApplePackInstall()
            },
            onApplePackPrepared: { [weak self] in
                guard let self else { return }
                self.state.isPreparingApplePack = false
                self.state.needsApplePackPrompt = false
                self.state.appleTaskMode = nil
                self.state.appleTaskConfiguration = nil
                Task {
                    await self.translator.invalidateAppleSessions()
                    await self.scanOnce(force: true, bypassCooldown: true)
                }
            },
            onAppleTranslationCompleted: { [weak self] translatedText, elapsedMs in
                guard let self else { return }
                let capturedMode = self.state.appleTaskMode
                self.state.isTranslating = false
                self.state.translationError = ""
                self.state.translationHint = ""
                self.state.needsApplePackPrompt = false
                self.state.appleTaskMode = nil
                self.state.appleTaskConfiguration = nil

                var finalOutput = translatedText
                var origText = self.state.recognizedText
                if case .translate(let original, _, let gen, _, let replacements, let fp, let src, let dst) = capturedMode {
                    guard gen == self.activeScanGeneration else { return }
                    origText = original
                    finalOutput = GlossaryProtection.restore(in: translatedText, replacements: replacements)
                    if self.translationSettings.enablePersistentCache, let cache = self.persistentCache {
                        let key = PersistentTranslationCache.makeKey(
                            engine: .appleNative,
                            source: src,
                            target: dst,
                            glossaryFingerprint: fp,
                            text: original
                        )
                        Task { await cache.store(key: key, value: finalOutput) }
                    }
                    if let secEngine = self.translationSettings.secondaryComparisonEngine,
                       secEngine != .appleNative {
                        Task { @MainActor [weak self] in
                            guard let self, gen == self.activeScanGeneration else { return }
                            let glossary = await self.glossaryStore?.mergedActiveEntries(for: self.state.activeGameID) ?? []
                            if let secRes = try? await self.translator.translate(
                                original,
                                sourceOverride: src,
                                context: nil,
                                glossaryEntries: glossary,
                                bypassCooldown: false
                            ), let secText = secRes.secondaryText, !secText.isEmpty {
                                self.state.secondaryTranslatedText = secText
                                self.state.secondaryEngineBadge = secEngine.localizedShortBadge(self.state.language)
                            }
                        }
                    }
                }
                self.state.translatedText = finalOutput
                let badge = OnlineTranslationEngine.appleNative.localizedShortBadge(self.state.language)
                self.state.lastTranslationBadge = "\(badge) · \(elapsedMs) ms"
                self.state.statusText = L10n.t("已完成翻译", "Translated", self.state.language)
                self.recordHistoryAndContext(original: origText, translated: finalOutput, secondary: nil, badge: badge, secondaryBadge: nil)
                if self.state.enableSystemTTS && !self.state.ttsSpeakOriginal {
                    self.speechService.speak(finalOutput, language: self.state.targetLanguage, rate: self.translationSettings.ttsSpeechRate)
                }
            },
            onAppleTranslationFailed: { [weak self] errMsg in
                guard let self else { return }
                self.state.isTranslating = false
                self.state.isPreparingApplePack = false
                self.state.translatedText = ""
                self.state.translationError = errMsg
                self.state.appleTaskMode = nil
                self.state.appleTaskConfiguration = nil
                self.state.needsApplePackPrompt = true
                self.state.statusText = errMsg
            },
            onCopyText: { [weak self] text, label in
                self?.copyToClipboard(text, label: label)
            },
            onRequestPermission: { [weak self] in
                self?.requestPermission()
            },
            onClose: { [weak self] in
                self?.hide()
            }
        )

        let hostingController = NSHostingController(rootView: rootView)
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
        hostingController.view.autoresizingMask = [.width, .height]

        // Single native macOS 26/27 Liquid Glass surface (zero double border, zero orphaned titlebar chrome).
        let glassView = NSGlassEffectView(frame: NSRect(origin: .zero, size: initialRect.size))
        glassView.style = .regular
        glassView.cornerRadius = 20
        glassView.autoresizingMask = [.width, .height]
        hostingController.view.frame = glassView.bounds
        glassView.contentView = hostingController.view
        panel.contentView = glassView

        registerWorkspaceObservers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func updateAppearance(_ appearance: NSAppearance?) {
        window?.appearance = appearance
    }

    private func registerWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        let ownPID = ProcessInfo.processInfo.processIdentifier

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let activatedPID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                Task { @MainActor [weak self] in
                    guard let self, self.isSessionOpen, let boundPID = self.boundOwnerPID, boundPID != ownPID else {
                        return
                    }
                    if activatedPID == boundPID {
                        self.showBoundPanelTemporarily()
                    } else if activatedPID != ownPID {
                        self.pauseAndHideForInactiveTarget()
                    }
                }
            }
        )

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didHideApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let hiddenPID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                Task { @MainActor [weak self] in
                    guard let self, self.isSessionOpen, let boundPID = self.boundOwnerPID, hiddenPID == boundPID else {
                        return
                    }
                    self.pauseAndHideForInactiveTarget()
                }
            }
        )

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let termPID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                Task { @MainActor [weak self] in
                    guard let self, let boundPID = self.boundOwnerPID, termPID == boundPID else {
                        return
                    }
                    self.boundOwnerPID = nil
                    self.state.selectedWindowID = nil
                    self.hide()
                }
            }
        )
    }

    private func showBoundPanelTemporarily() {
        guard let panel = window, isSessionOpen else { return }
        if let wid = state.selectedWindowID, state.dockToGame {
            dockBesideBoundWindow(windowID: wid, force: true)
            startDockFollowLoop()
        }
        panel.orderFrontRegardless()
        if state.autoWatch {
            startAutoWatchLoop()
        }
    }

    private func pauseAndHideForInactiveTarget() {
        stopDockFollowLoop()
        watchTask?.cancel()
        watchTask = nil
        window?.orderOut(nil)
    }

    private static func preset(for source: TranslationLanguageCode) -> OCRLanguagePreset {
        switch source {
        case .auto: return .auto
        case .japanese: return .japanese
        case .english: return .english
        case .korean: return .korean
        case .zhHans: return .simplifiedChinese
        case .zhHant: return .traditionalChinese
        }
    }

    public func updateLanguage(_ lang: AppLanguage) {
        let prevDefaultZh = Self.defaultIdleStatus(.zhHans)
        let prevDefaultEn = Self.defaultIdleStatus(.en)
        state.language = lang
        window?.title = L10n.t("\(PlayfolioBrand.name) 实时翻译", "\(PlayfolioBrand.name) Live Translator", lang)
        if state.statusText.isEmpty || state.statusText == prevDefaultZh || state.statusText == prevDefaultEn {
            state.statusText = Self.defaultIdleStatus(lang)
        }
    }

    private static func defaultIdleStatus(_ lang: AppLanguage) -> String {
        L10n.t(
            "选择窗口后自动切焦并共进退，默认识别全窗口。",
            "Select a window to focus and follow together. Defaults to full window.",
            lang
        )
    }

    public func clearTranslatorOnlineCaches() async {
        await translator.clearOnlineCaches()
    }

    public func updateTranslationSettings(_ newSettings: TranslationSettings) {
        self.translationSettings = newSettings
        state.engine = newSettings.engine
        state.targetLanguage = newSettings.targetLanguageCode
        state.liveTranslationEnabled = newSettings.enableLiveOCRTranslation
        state.enableInteractiveWordLookup = newSettings.enableInteractiveWordLookup
        state.enableJapaneseFurigana = newSettings.enableJapaneseFurigana
        state.enableSystemTTS = newSettings.enableSystemTTS
        state.ttsSpeakOriginal = newSettings.ttsSpeakOriginal
        if newSettings.engine != .appleNative {
            state.needsApplePackPrompt = false
        }
        if !state.recognizedText.isEmpty && state.wordLookupMode {
            state.analyzedTokens = NativeTextAnalyzer.tokenize(
                state.recognizedText,
                language: state.preset.translationSourceLanguage,
                includeJapaneseFurigana: state.enableJapaneseFurigana
            )
        }
        Task {
            await translator.updateSettings(newSettings)
        }
    }

    public func setInputMode(_ mode: LiveInputSourceMode) {
        state.inputMode = mode
        translationSettings.defaultInputSourceMode = mode
        onSettingsMutated?(translationSettings)

        if mode == .windowOCR {
            clipboardMonitor?.stop()
            state.hasScreenPermission = capturer.hasPermission()
            if state.autoWatch && isSessionOpen { startAutoWatchLoop() }
            state.statusText = L10n.t("窗口 OCR 模式：选择游戏窗口后刷新或开启自动。", "Window OCR mode: pick a window and refresh or enable Auto.", state.language)
        } else if mode == .clipboard {
            watchTask?.cancel()
            watchTask = nil
            if isSessionOpen {
                clipboardMonitor?.start()
            }
            state.statusText = L10n.t("剪贴板监听已开启：复制任意游戏台词自动翻译（零录屏权限）。", "Clipboard watcher active: copy any dialogue line to translate (no permissions needed).", state.language)
        } else {
            clipboardMonitor?.stop()
            watchTask?.cancel()
            watchTask = nil
            state.statusText = L10n.t("引擎直出模式：实时接收 WKWebView / mkxp-z 游戏台词（零 OCR、零权限）。", "Engine Hook mode: receiving live dialogue directly from WKWebView / mkxp-z.", state.language)
        }
    }

    public func ingestLiveDialogue(_ event: LiveDialogueEvent) {
        state.hookedGameTitle = event.gameTitle
        state.hookedEngineLabel = event.engineLabel
        state.activeGameID = event.gameID
        guard isSessionOpen, state.inputMode == .engineHook else { return }
        ingestExternalText(
            event.text,
            sourceKind: .engineHook,
            speaker: event.speaker,
            engineBadge: event.engineLabel
        )
    }

    private func ingestExternalText(
        _ rawText: String,
        sourceKind: LiveInputSourceMode,
        speaker: String?,
        engineBadge: String
    ) {
        let processed = LiveTextProcessor.process(rawText, options: translationSettings.textProcessing)
        guard !processed.isEmpty else { return }
        let sim = LiveTextProcessor.normalizedLevenshteinSimilarity(processed, lastRecognizedText)
        if !lastRecognizedText.isEmpty && sim >= translationSettings.ocrSimilarityThreshold {
            return
        }
        activeScanGeneration &+= 1
        lastRecognizedText = processed
        state.speakerName = speaker ?? ""
        state.recognizedText = processed
        state.lastOCRBadge = engineBadge
        state.selectedWord = ""
        state.selectedWordDefinition = ""
        if state.wordLookupMode {
            state.analyzedTokens = NativeTextAnalyzer.tokenize(
                processed,
                language: state.preset.translationSourceLanguage,
                includeJapaneseFurigana: state.enableJapaneseFurigana
            )
        }
        if state.enableSystemTTS && state.ttsSpeakOriginal {
            speechService.speak(processed, language: state.preset.translationSourceLanguage, rate: translationSettings.ttsSpeechRate)
        }
        Task {
            await translateCurrentText(processed, ocrElapsedMs: 0, bypassCooldown: false)
        }
    }

    private func refreshCurrentInput() {
        switch state.inputMode {
        case .windowOCR:
            Task { await scanOnce(force: true, bypassCooldown: true) }
        case .clipboard:
            if let text = NSPasteboard.general.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ingestExternalText(text, sourceKind: .clipboard, speaker: nil, engineBadge: L10n.t("剪贴板", "Clipboard", state.language))
            }
        case .engineHook:
            if !state.recognizedText.isEmpty {
                Task { await translateCurrentText(state.recognizedText, ocrElapsedMs: 0, bypassCooldown: true) }
            }
        }
    }

    private func setClickThrough(_ enabled: Bool) {
        state.clickThroughEnabled = enabled
        guard let panel = window else { return }
        panel.ignoresMouseEvents = enabled
        if let existing = clickThroughMonitor {
            NSEvent.removeMonitor(existing)
            clickThroughMonitor = nil
        }
        if let existingLocal = clickThroughLocalMonitor {
            NSEvent.removeMonitor(existingLocal)
            clickThroughLocalMonitor = nil
        }
        if enabled && isSessionOpen {
            let updateHitTesting: @MainActor () -> Void = { [weak self] in
                guard let self, self.state.clickThroughEnabled, let panel = self.window else { return }
                let mouse = NSEvent.mouseLocation
                let f = panel.frame
                // Top 44pt bar stays interactive so user can always toggle click-through back off.
                let headerRect = CGRect(x: f.minX, y: f.maxY - 44, width: f.width, height: 44)
                panel.ignoresMouseEvents = !headerRect.contains(mouse)
            }
            clickThroughMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { _ in
                Task { @MainActor in updateHitTesting() }
            }
            // Local monitor ensures click-through can be turned off even while Playfolio itself is active!
            clickThroughLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { event in
                Task { @MainActor in updateHitTesting() }
                return event
            }
            state.statusText = L10n.t("已开启鼠标穿透（鼠标移至顶部工具栏即可操作）", "Click-through active (hover top bar to interact)", state.language)
        } else {
            state.statusText = L10n.t("已关闭鼠标穿透", "Click-through disabled", state.language)
        }
    }

    private func toggleWordLookupMode() {
        state.wordLookupMode.toggle()
        state.selectedWord = ""
        state.selectedWordDefinition = ""
        if state.wordLookupMode && !state.recognizedText.isEmpty {
            state.analyzedTokens = NativeTextAnalyzer.tokenize(
                state.recognizedText,
                language: state.preset.translationSourceLanguage,
                includeJapaneseFurigana: state.enableJapaneseFurigana
            )
        }
    }

    private func lookupWord(_ token: AnalyzedToken) {
        guard token.isWord else { return }
        state.selectedWord = token.text
        if let def = NativeTextAnalyzer.lookupSystemDictionary(word: token.text) {
            state.selectedWordDefinition = def
        } else {
            state.selectedWordDefinition = L10n.t("系统词典暂未收录「\(token.text)」", "No system dictionary entry for \"\(token.text)\"", state.language)
        }
    }

    private func toggleSpeak(original: Bool) {
        if speechService.isSpeaking {
            speechService.stop()
            state.isSpeaking = false
            return
        }
        let text = original ? state.recognizedText : state.translatedText
        let langCode = original ? state.preset.translationSourceLanguage : state.targetLanguage
        guard !text.isEmpty else { return }
        speechService.speak(text, language: langCode, rate: translationSettings.ttsSpeechRate)
        state.isSpeaking = true
    }

    private func recordHistoryAndContext(
        original: String,
        translated: String,
        secondary: String?,
        badge: String,
        secondaryBadge: String?
    ) {
        guard !original.isEmpty, !translated.isEmpty else { return }
        let sp = state.speakerName.isEmpty ? nil : state.speakerName
        let entry = LiveDialogueHistoryEntry(
            sourceKind: state.inputMode,
            speaker: sp,
            original: original,
            translated: translated,
            secondaryTranslated: secondary,
            engineBadge: badge,
            secondaryEngineBadge: secondaryBadge
        )
        if state.historyEntries.first?.original != original {
            state.historyEntries.insert(entry, at: 0)
            if state.historyEntries.count > 200 {
                state.historyEntries.removeLast(state.historyEntries.count - 200)
            }
        }
        Task {
            await contextBuffer.append(speaker: sp, original: original, translated: translated)
        }
    }

    private func detachParentWindow() {
        let nc = NotificationCenter.default
        for observer in parentWindowObservers {
            nc.removeObserver(observer)
        }
        parentWindowObservers.removeAll()
        attachedParentWindow = nil
    }

    private func attachWindowBinding(for target: CaptureTargetWindow, focusTarget: Bool) {
        boundOwnerPID = target.ownerPID
        detachParentWindow()

        let ownPID = ProcessInfo.processInfo.processIdentifier
        if target.ownerPID == ownPID,
           let parent = NSApp.windows.first(where: { $0.windowNumber == Int(target.id) }),
           let panel = window {
            // Do NOT use `addChildWindow`: ScreenCaptureKit's `desktopIndependentWindow` filter
            // composites AppKit child windows into the captured image, causing self-capture!
            // Instead, track the parent window via lightweight NotificationCenter observers.
            attachedParentWindow = parent
            stopDockFollowLoop()
            if state.dockToGame {
                dockBesideBoundWindow(windowID: target.id, force: true)
            }
            let nc = NotificationCenter.default
            let targetID = target.id
            parentWindowObservers.append(
                nc.addObserver(forName: NSWindow.didMoveNotification, object: parent, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.isSessionOpen, self.state.dockToGame else { return }
                        self.dockBesideBoundWindow(windowID: targetID, force: true)
                    }
                }
            )
            parentWindowObservers.append(
                nc.addObserver(forName: NSWindow.didResizeNotification, object: parent, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.isSessionOpen, self.state.dockToGame else { return }
                        self.dockBesideBoundWindow(windowID: targetID, force: true)
                    }
                }
            )
            parentWindowObservers.append(
                nc.addObserver(forName: NSWindow.didMiniaturizeNotification, object: parent, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.pauseAndHideForInactiveTarget()
                    }
                }
            )
            parentWindowObservers.append(
                nc.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: parent, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.isSessionOpen else { return }
                        self.showBoundPanelTemporarily()
                    }
                }
            )
            parentWindowObservers.append(
                nc.addObserver(forName: NSWindow.willCloseNotification, object: parent, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.boundOwnerPID = nil
                        self.state.selectedWindowID = nil
                        self.hide()
                    }
                }
            )
            parentWindowObservers.append(
                nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.isSessionOpen, self.attachedParentWindow != nil else { return }
                        self.pauseAndHideForInactiveTarget()
                    }
                }
            )
            parentWindowObservers.append(
                nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.isSessionOpen, self.attachedParentWindow != nil else { return }
                        self.showBoundPanelTemporarily()
                    }
                }
            )
            if focusTarget {
                if parent.isMiniaturized { parent.deminiaturize(nil) }
                parent.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
            panel.orderFrontRegardless()
        } else {
            if state.dockToGame {
                dockBesideBoundWindow(windowID: target.id, force: true)
                startDockFollowLoop()
            }
            if focusTarget {
                ScreenRegionCapturer.focusWindow(ownerPID: target.ownerPID, windowID: target.id)
            }
        }
    }

    private func selectTargetWindow(_ windowID: CGWindowID, focusTarget: Bool) {
        state.selectedWindowID = windowID
        state.captureRegion = .fullWindow
        clearResultsForNewTarget()

        if let target = state.availableWindows.first(where: { $0.id == windowID }) {
            attachWindowBinding(for: target, focusTarget: focusTarget)
            state.statusText = L10n.t("已绑定：\(target.displayLabel)", "Bound: \(target.displayLabel)", state.language)
        }
        Task { await scanOnce(force: true, bypassCooldown: true) }
    }

    private func clearResultsForNewTarget() {
        activeScanGeneration &+= 1
        lastRecognizedText = ""
        pendingTypewriterText = ""
        lastFrameFingerprint = 0
        pendingStableFingerprint = 0
        lastDockedGameFrame = .zero
        state.speakerName = ""
        state.recognizedText = ""
        state.translatedText = ""
        state.secondaryTranslatedText = ""
        state.secondaryEngineBadge = ""
        state.translationError = ""
        state.translationHint = ""
        state.lastOCRBadge = ""
        state.lastTranslationBadge = ""
        state.selectedWord = ""
        state.selectedWordDefinition = ""
        state.analyzedTokens = []
        state.isTranslating = false
    }

    private func beginInteractiveRegionSelection() {
        guard let windowID = state.selectedWindowID,
              let targetFrame = ScreenRegionCapturer.currentAppKitWindowFrame(windowID: windowID) else {
            state.statusText = L10n.t("请先选择一个可见的游戏窗口。", "Select a visible game window first.", state.language)
            return
        }
        if let target = state.selectedWindow {
            ScreenRegionCapturer.focusWindow(ownerPID: target.ownerPID, windowID: target.id)
        }
        let wasAutoWatching = state.autoWatch
        watchTask?.cancel()
        watchTask = nil

        regionSelector.selectRegion(overWindowFrame: targetFrame, language: state.language) { [weak self] normalized in
            guard let self else { return }
            if let normalized {
                self.state.captureRegion = .custom(normalized)
                self.regionSelector.flashHighlight(normalizedRect: normalized, overWindowFrame: targetFrame)
                self.lastFrameFingerprint = 0
                self.lastRecognizedText = ""
                self.state.statusText = L10n.t("已设定识别区域（随窗口缩放同步）", "Region set (tracks resize automatically)", self.state.language)
                Task { await self.scanOnce(force: true, bypassCooldown: true) }
            }
            if wasAutoWatching && self.isSessionOpen {
                self.startAutoWatchLoop()
            }
        }
    }

    private func flashCurrentRegionHighlight() {
        guard case .custom(let norm) = state.captureRegion,
              let windowID = state.selectedWindowID,
              let targetFrame = ScreenRegionCapturer.currentAppKitWindowFrame(windowID: windowID) else {
            return
        }
        regionSelector.flashHighlight(normalizedRect: norm, overWindowFrame: targetFrame)
    }

    private func resetToFullWindow() {
        state.captureRegion = .fullWindow
        lastFrameFingerprint = 0
        lastRecognizedText = ""
        state.statusText = L10n.t("已恢复全窗口识别", "Reset to full window", state.language)
        if state.selectedWindowID != nil {
            Task { await scanOnce(force: true, bypassCooldown: true) }
        }
    }

    private func setDockToGame(_ enabled: Bool) {
        state.dockToGame = enabled
        lastDockedGameFrame = .zero
        if enabled {
            if let wid = state.selectedWindowID {
                dockBesideBoundWindow(windowID: wid, force: true)
            }
            if attachedParentWindow == nil && isSessionOpen {
                startDockFollowLoop()
            }
        } else {
            stopDockFollowLoop()
        }
    }

    private func applyPreset(_ newPreset: OCRLanguagePreset) {
        state.preset = newPreset
        translationSettings.sourceLanguage = newPreset.translationSourceLanguage
        lastRecognizedText = ""
        lastFrameFingerprint = 0
        Task { await translator.updateSettings(translationSettings) }
        onSettingsMutated?(translationSettings)
    }

    private func applyEngine(_ newEngine: OnlineTranslationEngine) {
        state.engine = newEngine
        translationSettings.engine = newEngine
        if newEngine != .appleNative {
            state.needsApplePackPrompt = false
        }
        Task {
            await translator.updateSettings(translationSettings)
            if !state.recognizedText.isEmpty {
                await translateCurrentText(state.recognizedText, ocrElapsedMs: 0, bypassCooldown: true)
            }
        }
        onSettingsMutated?(translationSettings)
    }

    private func applyTargetLanguage(_ newTarget: TranslationLanguageCode) {
        state.targetLanguage = newTarget
        translationSettings.targetLanguageCode = newTarget
        translationSettings.targetLanguage = newTarget.englishPromptName
        Task {
            await translator.updateSettings(translationSettings)
            if !state.recognizedText.isEmpty {
                await translateCurrentText(state.recognizedText, ocrElapsedMs: 0, bypassCooldown: true)
            }
        }
        onSettingsMutated?(translationSettings)
    }

    private func applyLiveTranslation(_ enabled: Bool) {
        state.liveTranslationEnabled = enabled
        translationSettings.enableLiveOCRTranslation = enabled
        Task { await translator.updateSettings(translationSettings) }
        onSettingsMutated?(translationSettings)
    }

    private func triggerApplePackInstall() {
        let concreteSrc = resolvedConcreteSource(for: state.recognizedText)
        guard let src = concreteSrc.localeLanguage,
              let dst = state.targetLanguage.localeLanguage else { return }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        state.isPreparingApplePack = true
        state.translationError = ""
        state.statusText = L10n.t("正在调用系统语言包下载...", "Requesting macOS language pack...", state.language)
        var config = TranslationSession.Configuration(source: src, target: dst)
        config.invalidate()
        state.appleTaskMode = .prepareOnly
        state.appleTaskConfiguration = config
    }

    private func resolvedConcreteSource(for text: String) -> TranslationLanguageCode {
        let src = state.preset.translationSourceLanguage
        if src != .auto {
            return src
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? .japanese : AppleNativeTranslator.detectSourceLanguage(for: trimmed)
    }

    public func toggleVisibility(relativeTo anchorWindow: NSWindow? = nil) {
        if isSessionOpen {
            hide()
        } else {
            isSessionOpen = true
            state.hasScreenPermission = capturer.hasPermission()
            if let window {
                positionWindowOnActiveScreen(window, anchorWindow: anchorWindow)
                window.orderFrontRegardless()
            }
            if state.inputMode == .clipboard {
                clipboardMonitor?.start()
            }
            onVisibilityChanged?(true)
            if state.inputMode == .windowOCR {
                Task {
                    await refreshTargetWindows(autoSelectGame: true, focusSelected: false)
                }
            }
        }
    }

    public func hide() {
        isSessionOpen = false
        regionSelector.cancelSelection()
        setAutoWatch(false)
        setClickThrough(false)
        clipboardMonitor?.stop()
        speechService.stop()
        state.isSpeaking = false
        stopDockFollowLoop()
        detachParentWindow()
        window?.orderOut(nil)
        onVisibilityChanged?(false)
    }

    public func windowWillClose(_ notification: Notification) {
        isSessionOpen = false
        regionSelector.cancelSelection()
        setAutoWatch(false)
        setClickThrough(false)
        clipboardMonitor?.stop()
        speechService.stop()
        state.isSpeaking = false
        stopDockFollowLoop()
        detachParentWindow()
        onVisibilityChanged?(false)
    }

    public func refreshTargetWindows(autoSelectGame: Bool, focusSelected: Bool) async {
        guard capturer.hasPermission() else {
            state.hasScreenPermission = false
            state.availableWindows = []
            state.selectedWindowID = nil
            state.statusText = ScreenCaptureError.permissionDenied.localizedDescription(state.language)
            return
        }
        state.hasScreenPermission = true

        let hints = activeGameWindowHintsProvider()
        do {
            let list = try await capturer.listCapturableWindows(
                runningGamePIDs: hints.pids,
                runningWebWindowNumbers: hints.webWindowNumbers,
                excludingWindowNumber: window?.windowNumber
            )
            state.availableWindows = list
            if let existing = state.selectedWindowID,
               let matched = list.first(where: { $0.id == existing }) {
                attachWindowBinding(for: matched, focusTarget: focusSelected)
                return
            }
            if autoSelectGame, let best = list.first(where: \.isGameSession) ?? list.first {
                state.selectedWindowID = best.id
                state.captureRegion = .fullWindow
                attachWindowBinding(for: best, focusTarget: focusSelected || best.isGameSession)
                state.statusText = L10n.t("已绑定：\(best.displayLabel)", "Bound: \(best.displayLabel)", state.language)
            } else if list.isEmpty {
                state.selectedWindowID = nil
                detachParentWindow()
                state.statusText = L10n.t("未检测到可捕获的窗口。", "No capturable windows found.", state.language)
            }
        } catch {
            if let scErr = error as? ScreenCaptureError {
                if case .permissionDenied = scErr {
                    state.hasScreenPermission = false
                }
                state.statusText = scErr.localizedDescription(state.language)
            } else {
                state.statusText = error.localizedDescription
            }
        }
    }

    private func positionWindowOnActiveScreen(_ panel: NSWindow, anchorWindow: NSWindow?) {
        let anchor = anchorWindow ?? NSApp.keyWindow ?? NSApp.mainWindow
        let targetScreen = anchor?.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = targetScreen?.visibleFrame else { return }

        var frame = panel.frame
        if let anchor, anchor.screen == targetScreen {
            let rightX = anchor.frame.maxX + 10
            if rightX + frame.width <= visible.maxX - 8 {
                frame.origin.x = rightX
            } else {
                frame.origin.x = max(visible.minX + 8, anchor.frame.minX - frame.width - 10)
            }
            frame.origin.y = anchor.frame.maxY - frame.height
        } else {
            frame.origin.x = visible.midX - (frame.width / 2)
            frame.origin.y = visible.midY - (frame.height / 2)
        }
        frame.origin.x = max(visible.minX + 8, min(frame.origin.x, visible.maxX - frame.width - 8))
        frame.origin.y = max(visible.minY + 8, min(frame.origin.y, visible.maxY - frame.height - 8))
        panel.setFrame(frame, display: true)
    }

    private func dockBesideBoundWindow(windowID: CGWindowID, force: Bool) {
        guard let panel = window,
              let gameFrame = ScreenRegionCapturer.currentAppKitWindowFrame(windowID: windowID) else {
            return
        }
        if !force && lastDockedGameFrame.equalTo(gameFrame) {
            return
        }
        lastDockedGameFrame = gameFrame

        let center = CGPoint(x: gameFrame.midX, y: gameFrame.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return }

        var frame = panel.frame
        let gap: CGFloat = 10
        let rightX = gameFrame.maxX + gap
        let leftX = gameFrame.minX - frame.width - gap
        if rightX + frame.width <= visible.maxX - 4 {
            frame.origin.x = rightX
        } else if leftX >= visible.minX + 4 {
            frame.origin.x = leftX
        } else {
            frame.origin.x = max(visible.minX + 4, min(rightX, visible.maxX - frame.width - 4))
        }
        frame.origin.y = max(visible.minY + 4, min(gameFrame.maxY - frame.height, visible.maxY - frame.height - 4))
        panel.setFrame(frame, display: true)
    }

    private func startDockFollowLoop() {
        dockFollowTask?.cancel()
        dockFollowTask = Task { [weak self] in
            var stationaryTicks = 0
            while !Task.isCancelled {
                let delayMs = stationaryTicks >= 4 ? 600 : 250
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard !Task.isCancelled else { break }
                guard let self, self.isSessionOpen, self.attachedParentWindow == nil,
                      self.state.dockToGame, let wid = self.state.selectedWindowID else { continue }
                let prevFrame = self.lastDockedGameFrame
                self.dockBesideBoundWindow(windowID: wid, force: false)
                if self.lastDockedGameFrame.equalTo(prevFrame) {
                    stationaryTicks = min(stationaryTicks + 1, 10)
                } else {
                    stationaryTicks = 0
                }
            }
        }
    }

    private func stopDockFollowLoop() {
        dockFollowTask?.cancel()
        dockFollowTask = nil
    }

    private func setAutoWatch(_ enabled: Bool) {
        state.autoWatch = enabled
        watchTask?.cancel()
        watchTask = nil
        if enabled && isSessionOpen {
            startAutoWatchLoop()
        }
    }

    private func startAutoWatchLoop() {
        watchTask?.cancel()
        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.scanOnce(force: false, bypassCooldown: false)
                try? await Task.sleep(for: .milliseconds(1000))
            }
        }
    }

    private func requestPermission() {
        let granted = capturer.requestPermission()
        state.hasScreenPermission = granted
        if !granted {
            capturer.openSystemSettings()
        } else {
            Task { await refreshTargetWindows(autoSelectGame: true, focusSelected: false) }
        }
    }

    private func copyToClipboard(_ text: String, label: String) {
        guard !text.isEmpty else { return }
        clipboardMonitor?.ignoreNextText(text)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        state.statusText = L10n.t("已复制\(label)", "Copied \(label)", state.language)
    }

    public func scanOnce(force: Bool, bypassCooldown: Bool) async {
        guard !state.isScanning else { return }
        guard capturer.hasPermission() else {
            state.hasScreenPermission = false
            state.statusText = ScreenCaptureError.permissionDenied.localizedDescription(state.language)
            return
        }
        state.hasScreenPermission = true

        if state.selectedWindowID == nil {
            await refreshTargetWindows(autoSelectGame: true, focusSelected: false)
        }
        guard let windowID = state.selectedWindowID else { return }

        let generation = activeScanGeneration
        if force {
            state.isScanning = true
        }
        defer {
            if force {
                state.isScanning = false
            }
        }

        let effectiveRegion: WindowCaptureRegion = {
            if case .fullWindow = state.captureRegion,
               let target = state.selectedWindow,
               target.isPlayfolioWebWindow {
                if let win = NSApp.windows.first(where: { $0.windowNumber == Int(windowID) }),
                   win.frame.height > 1 {
                    let titlebarHeight = max(0, win.frame.height - win.contentLayoutRect.height)
                    let hudBarHeight: CGFloat = 42.0
                    return WindowCaptureRegion.excludingTopChrome(
                        topChromePoints: titlebarHeight + hudBarHeight,
                        windowHeightPoints: win.frame.height
                    )
                }
                return WindowCaptureRegion.excludingTopChrome(
                    topChromePoints: 70.0,
                    windowHeightPoints: target.frame.height
                )
            }
            return state.captureRegion
        }()

        do {
            let image = try await capturer.captureWindow(windowID: windowID, region: effectiveRegion)
            guard generation == activeScanGeneration else { return }

            let frameFingerprint = Self.computeImageFingerprint(image)
            if !force {
                if frameFingerprint != 0 && frameFingerprint == lastFrameFingerprint {
                    return
                }
                // 600ms stability debounce: confirm frame stopped changing before running OCR & translation
                if frameFingerprint != pendingStableFingerprint {
                    pendingStableFingerprint = frameFingerprint
                    try? await Task.sleep(for: .milliseconds(600))
                    guard !Task.isCancelled, generation == activeScanGeneration else { return }
                    let confirmImage = try await capturer.captureWindow(windowID: windowID, region: effectiveRegion)
                    let confirmFP = Self.computeImageFingerprint(confirmImage)
                    if confirmFP != frameFingerprint {
                        pendingStableFingerprint = confirmFP
                        return
                    }
                }
            }
            lastFrameFingerprint = frameFingerprint
            pendingStableFingerprint = frameFingerprint

            let result = try await ocrEngine.recognizeText(in: image, preset: state.preset)
            guard generation == activeScanGeneration else { return }
            state.lastOCRBadge = "\(result.elapsedMilliseconds) ms"

            let processed = LiveTextProcessor.process(result.text, options: translationSettings.textProcessing)
            if processed.isEmpty {
                if force {
                    state.recognizedText = ""
                    state.translatedText = ""
                    state.secondaryTranslatedText = ""
                    state.translationError = ""
                    state.translationHint = ""
                    state.lastTranslationBadge = ""
                    state.statusText = L10n.t("未检测到文字（可点击「框选」缩小范围或点刷新重试）", "No text detected (try selecting a region or refreshing).", state.language)
                }
                return
            }

            if !force {
                let sim = LiveTextProcessor.normalizedLevenshteinSimilarity(processed, lastRecognizedText)
                if sim >= translationSettings.ocrSimilarityThreshold {
                    pendingTypewriterText = ""
                    return
                }
                // Defer once if text looks like mid-typewriter progression (wait for line to finish).
                if LiveTextProcessor.isIncrementalTypewriterExtension(previous: lastRecognizedText, current: processed),
                   pendingTypewriterText != processed {
                    pendingTypewriterText = processed
                    return
                }
            }
            pendingTypewriterText = ""
            lastRecognizedText = processed
            state.speakerName = ""
            state.recognizedText = processed
            state.selectedWord = ""
            state.selectedWordDefinition = ""
            if state.wordLookupMode {
                state.analyzedTokens = NativeTextAnalyzer.tokenize(
                    processed,
                    language: state.preset.translationSourceLanguage,
                    includeJapaneseFurigana: state.enableJapaneseFurigana
                )
            }
            if state.enableSystemTTS && state.ttsSpeakOriginal {
                speechService.speak(processed, language: state.preset.translationSourceLanguage, rate: translationSettings.ttsSpeechRate)
            }

            await translateCurrentText(processed, ocrElapsedMs: result.elapsedMilliseconds, bypassCooldown: bypassCooldown)
        } catch {
            if let scError = error as? ScreenCaptureError {
                if case .permissionDenied = scError {
                    state.hasScreenPermission = false
                } else if case .windowNotFound = scError {
                    state.selectedWindowID = nil
                    detachParentWindow()
                }
                state.statusText = scError.localizedDescription(state.language)
            } else {
                state.statusText = error.localizedDescription
            }
        }
    }

    private func translateCurrentText(_ text: String, ocrElapsedMs: Int, bypassCooldown: Bool) async {
        // Immediately clear stale translation & errors so old output never lingers beneath new text.
        state.translatedText = ""
        state.secondaryTranslatedText = ""
        state.secondaryEngineBadge = ""
        state.translationError = ""
        state.translationHint = ""
        state.lastTranslationBadge = ""

        if let dictHit = await mtoolDictionary.lookup(text) {
            state.isTranslating = false
            state.translatedText = dictHit
            state.needsApplePackPrompt = false
            let badge = L10n.t("MTool 词典", "MTool Hit", state.language)
            state.lastTranslationBadge = badge
            state.statusText = L10n.t("已命中本地 MTool 词典", "Matched local MTool dictionary", state.language)
            recordHistoryAndContext(original: text, translated: dictHit, secondary: nil, badge: badge, secondaryBadge: nil)
            return
        }

        let shouldTranslate = translationSettings.enableLiveOCRTranslation ||
            (translationSettings.engine == .customOpenAI && translationSettings.enableLiveFallback)
        guard shouldTranslate else {
            state.isTranslating = false
            state.needsApplePackPrompt = false
            return
        }

        // Skip sending requests when recognized text is already written in the target language.
        if AppleNativeTranslator.isPredominantlyTargetLanguage(text, target: state.targetLanguage) {
            state.isTranslating = false
            state.needsApplePackPrompt = false
            state.translationHint = L10n.t("当前原文已是目标语言，无需翻译。", "Text is already in the target language.", state.language)
            state.statusText = L10n.t("已跳过同语种翻译", "Skipped (same language)", state.language)
            return
        }

        let generation = activeScanGeneration
        state.isTranslating = true
        state.statusText = L10n.t("正在翻译...", "Translating...", state.language)
        let activeGlossary: [GameGlossaryEntry]
        if let glossaryStore {
            activeGlossary = await glossaryStore.mergedActiveEntries(for: state.activeGameID)
        } else {
            activeGlossary = []
        }
        guard generation == activeScanGeneration else { return }
        let concreteSrc = resolvedConcreteSource(for: text)
        let glossaryFP = GlossaryProtection.fingerprint(for: activeGlossary)
        let protected = GlossaryProtection.protect(text: text, entries: activeGlossary)

        do {
            let rollingContext: String? = (translationSettings.llmContextWindowSize > 0)
                ? await contextBuffer.formattedContext(maxTurns: translationSettings.llmContextWindowSize)
                : nil
            let output = try await translator.translate(
                text,
                sourceOverride: state.preset.translationSourceLanguage,
                context: rollingContext,
                glossaryEntries: activeGlossary,
                bypassCooldown: bypassCooldown
            )
            guard generation == activeScanGeneration else { return }
            state.isTranslating = false
            state.translatedText = output.text
            state.needsApplePackPrompt = output.needsApplePack
            let cacheMark = output.fromCache ? " · ⚡" : ""
            let badge = output.engineUsed.localizedShortBadge(state.language)
            state.lastTranslationBadge = "\(badge) · \(output.elapsedMs) ms\(cacheMark)"
            if let sec = output.secondaryText, !sec.isEmpty, let secEng = output.secondaryEngineUsed {
                state.secondaryTranslatedText = sec
                state.secondaryEngineBadge = secEng.localizedShortBadge(state.language)
            }
            if output.usedGoogleFallback {
                state.statusText = L10n.t("Apple 语言包未就绪，已回退至 Google 在线", "Apple pack missing · fell back to Google", state.language)
            } else if output.fromCache {
                state.statusText = L10n.t("已命中本地持久化缓存（0 流量）", "Matched persistent cache", state.language)
            } else {
                state.statusText = L10n.t("识别 \(ocrElapsedMs) ms · 翻译 \(output.elapsedMs) ms", "OCR \(ocrElapsedMs) ms · Tx \(output.elapsedMs) ms", state.language)
            }
            recordHistoryAndContext(
                original: text,
                translated: output.text,
                secondary: output.secondaryText,
                badge: badge,
                secondaryBadge: output.secondaryEngineUsed?.localizedShortBadge(state.language)
            )
            if state.enableSystemTTS && !state.ttsSpeakOriginal {
                speechService.speak(output.text, language: state.targetLanguage, rate: translationSettings.ttsSpeechRate)
            }
        } catch HakuCore.TranslationError.appleLanguagePackNotInstalled {
            guard generation == activeScanGeneration else { return }
            if concreteSrc == state.targetLanguage {
                state.isTranslating = false
                state.translationHint = L10n.t("当前原文已是目标语言，无需翻译。", "Text is already in the target language.", state.language)
                return
            }
            if let srcLocale = concreteSrc.localeLanguage,
               let dstLocale = state.targetLanguage.localeLanguage {
                state.statusText = L10n.t("正在呼出 Apple 原生翻译会话...", "Starting Apple Native translation...", state.language)
                var cfg = TranslationSession.Configuration(source: srcLocale, target: dstLocale)
                cfg.invalidate()
                state.appleTaskMode = .translate(
                    text,
                    startTime: CFAbsoluteTimeGetCurrent(),
                    generation: generation,
                    protectedText: protected.protectedText,
                    replacements: protected.replacements,
                    glossaryFingerprint: glossaryFP,
                    source: concreteSrc,
                    target: state.targetLanguage
                )
                state.appleTaskConfiguration = cfg
            } else {
                state.isTranslating = false
                state.needsApplePackPrompt = true
                let msg = L10n.t("Apple 语言包未启用，请点击上方「启用」或「系统设置 ↗」。", "Apple language pack not installed.", state.language)
                state.translationError = msg
                state.statusText = msg
            }
        } catch {
            guard generation == activeScanGeneration else { return }
            state.isTranslating = false
            let msg: String
            if let txError = error as? HakuCore.TranslationError {
                msg = txError.localizedMessage(state.language)
            } else {
                msg = error.localizedDescription
            }
            state.translationError = msg
            state.statusText = msg
        }
    }

    private static func computeImageFingerprint(_ image: CGImage) -> UInt64 {
        let width = 16
        let height = 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return 0
        }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in pixels {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }
}

private struct SideBySideTranslatorView: View {
    @Bindable var state: OCROverlayState
    let onChangeInputMode: (LiveInputSourceMode) -> Void
    let onRefreshWindows: () -> Void
    let onSelectWindow: (CGWindowID) -> Void
    let onStartRegionSelection: () -> Void
    let onFlashRegionHighlight: () -> Void
    let onResetFullWindow: () -> Void
    let onToggleDock: (Bool) -> Void
    let onRefreshScan: () -> Void
    let onToggleAutoWatch: (Bool) -> Void
    let onToggleClickThrough: (Bool) -> Void
    let onToggleHistory: () -> Void
    let onClearHistory: () -> Void
    let onToggleWordLookupMode: () -> Void
    let onSelectToken: (AnalyzedToken) -> Void
    let onSpeakOriginal: () -> Void
    let onSpeakTranslation: () -> Void
    let onChangePreset: (OCRLanguagePreset) -> Void
    let onChangeEngine: (OnlineTranslationEngine) -> Void
    let onChangeTarget: (TranslationLanguageCode) -> Void
    let onToggleLiveTranslation: (Bool) -> Void
    let onRequestApplePack: () -> Void
    let onApplePackPrepared: () -> Void
    let onAppleTranslationCompleted: (String, Int) -> Void
    let onAppleTranslationFailed: (String) -> Void
    let onCopyText: (String, String) -> Void
    let onRequestPermission: () -> Void
    let onClose: () -> Void

    private var lang: AppLanguage { state.language }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    var body: some View {
        VStack(spacing: 8) {
            // Top bar: Mode / Window / Controls / Click-through / History / Settings / Close
            HStack(spacing: 6) {
                if state.inputMode == .windowOCR {
                    Menu {
                        if state.availableWindows.isEmpty {
                            Text(t("暂无可选窗口", "No windows available"))
                        } else {
                            Picker("", selection: Binding(
                                get: { state.selectedWindowID ?? 0 },
                                set: { newID in
                                    if newID != 0 { onSelectWindow(newID) }
                                }
                            )) {
                                ForEach(state.availableWindows) { win in
                                    Text(win.displayLabel).tag(win.id)
                                }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                        }
                        Divider()
                        Button(t("刷新窗口列表", "Refresh Windows")) {
                            onRefreshWindows()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: state.selectedWindow?.isGameSession == true ? "gamecontroller.fill" : "macwindow")
                                .font(.system(size: 10))
                                .foregroundStyle(state.selectedWindow?.isGameSession == true ? Color.green : Color.secondary)
                            Text(state.selectedWindow?.shortLabel ?? t("选择窗口", "Window"))
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .help(t("选择目标窗口后将立即切焦并共进退", "Select a window to focus and track together"))
                } else if state.inputMode == .engineHook {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(state.hookedGameTitle.isEmpty ? Color.secondary.opacity(0.6) : Color.green)
                            .frame(width: 6, height: 6)
                        Text(state.hookedGameTitle.isEmpty
                             ? t("等待 WKWebView / mkxp-z 游戏台词...", "Waiting for WKWebView / mkxp-z dialogue...")
                             : "\(state.hookedGameTitle) · \(state.hookedEngineLabel)")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.accentColor)
                        Text(t("剪贴板实时监听中（零权限）", "Clipboard watcher active"))
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if state.inputMode == .windowOCR {
                    if state.hasCustomRegion {
                        Menu {
                            Button(t("查看范围高亮", "Flash Highlight")) { onFlashRegionHighlight() }
                            Button(t("重新框选...", "Reselect Region...")) { onStartRegionSelection() }
                            Divider()
                            Button(t("恢复全窗口", "Reset to Full Window")) { onResetFullWindow() }
                        } label: {
                            Image(systemName: "crop")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help(t("已自定义识别区域（随窗口缩放同步），点击查看或重置", "Custom region active (tracks resize)"))
                    } else {
                        Button {
                            onStartRegionSelection()
                        } label: {
                            Image(systemName: "crop")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(state.selectedWindowID == nil)
                        .accessibilityLabel(t("框选识别区域", "Select OCR region"))
                        .help(t("默认识别全窗口；点击可在目标窗口上直接框选区域", "Drag-select a region on the target window"))
                    }

                    Toggle(t("自动", "Auto"), isOn: Binding(
                        get: { state.autoWatch },
                        set: { onToggleAutoWatch($0) }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help(t("画面变化并稳定 600ms 后自动识别", "Auto-scans after the window stabilizes for 600ms"))
                }

                Button {
                    onRefreshScan()
                } label: {
                    if state.isScanning || state.isTranslating {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(state.isScanning)
                .accessibilityLabel(t("刷新并重新翻译", "Refresh and re-translate"))
                .help(t("刷新：立即重新识别/翻译", "Refresh: re-scan & translate now"))

                Button {
                    onToggleClickThrough(!state.clickThroughEnabled)
                } label: {
                    Image(systemName: state.clickThroughEnabled ? "cursorarrow.rays" : "cursorarrow")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(state.clickThroughEnabled ? Color.accentColor : .secondary)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(t("切换鼠标穿透", "Toggle click-through"))
                .accessibilityAddTraits(state.clickThroughEnabled ? .isSelected : [])
                .help(t("鼠标穿透（悬停顶部工具栏自动恢复可点击）", "Click-through overlay (hover top bar to interact)"))

                Button {
                    onToggleHistory()
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(state.showHistory ? Color.accentColor : .secondary)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(t("查看对白历史", "Toggle dialogue history"))
                .accessibilityAddTraits(state.showHistory ? .isSelected : [])
                .help(t("对白历史记录（\(state.historyEntries.count)）", "Dialogue history (\(state.historyEntries.count))"))

                Menu {
                    Menu(t("识别语言", "Source Language")) {
                        Picker("", selection: Binding(
                            get: { state.preset },
                            set: { onChangePreset($0) }
                        )) {
                            ForEach(OCRLanguagePreset.allCases) { preset in
                                Text(preset.localizedDisplayName(lang)).tag(preset)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Menu(t("目标语言", "Target Language")) {
                        Picker("", selection: Binding(
                            get: { state.targetLanguage },
                            set: { onChangeTarget($0) }
                        )) {
                            ForEach(TranslationLanguageCode.targetCases) { target in
                                Text(target.localizedName(lang)).tag(target)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Menu(t("翻译引擎", "Translation Engine")) {
                        Picker("", selection: Binding(
                            get: { state.engine },
                            set: { onChangeEngine($0) }
                        )) {
                            ForEach(OnlineTranslationEngine.allCases) { eng in
                                Text(eng.localizedTitle(lang)).tag(eng)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Divider()
                    Toggle(t("自动翻译", "Auto-Translate"), isOn: Binding(
                        get: { state.liveTranslationEnabled },
                        set: { onToggleLiveTranslation($0) }
                    ))
                    Toggle(t("贴边跟随目标窗口", "Dock Beside Window"), isOn: Binding(
                        get: { state.dockToGame },
                        set: { onToggleDock($0) }
                    ))
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel(t("语言与引擎菜单", "Language and engine menu"))
                .help(t("语言、引擎与贴边设置", "Language, engine & docking options"))

                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)
                .accessibilityLabel(t("关闭实时翻译窗", "Close Live Translator"))
                .help(t("关闭实时翻译窗 (⇧⌘T)", "Close Live Translator (⇧⌘T)"))
            }

            // Native segmented input source switcher (OCR / Engine Hook / Clipboard)
            Picker("", selection: Binding(
                get: { state.inputMode },
                set: { onChangeInputMode($0) }
            )) {
                ForEach(LiveInputSourceMode.allCases) { mode in
                    Text(mode.localizedTitle(lang)).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if state.inputMode == .windowOCR && !state.hasScreenPermission {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .foregroundStyle(.orange)
                    Text(t("需要屏幕录制权限以读取窗口", "Screen Recording needed"))
                        .font(.caption2)
                        .lineLimit(1)
                    Spacer()
                    Button(t("开启", "Grant")) { onRequestPermission() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            if state.showHistory {
                historyDrawerView
            } else {
                liveTranslationBoxes
            }

            if !state.statusText.isEmpty {
                Text(state.statusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .translationTask(state.appleTaskConfiguration) { session in
            let mode = await MainActor.run { state.appleTaskMode }
            guard let mode else {
                await MainActor.run {
                    state.isPreparingApplePack = false
                    state.isTranslating = false
                    state.appleTaskConfiguration = nil
                }
                return
            }
            let canDownload = session.canRequestDownloads
            switch mode {
            case .prepareOnly:
                do {
                    try await session.prepareTranslation()
                    await MainActor.run { onApplePackPrepared() }
                } catch {
                    let detail = error.localizedDescription
                    await MainActor.run {
                        let prefix = canDownload
                            ? L10n.t("未能自动下载语言包", "Could not download pack", state.language)
                            : L10n.t("当前浮窗无法弹出系统下载框", "Panel cannot present download prompt", state.language)
                        onAppleTranslationFailed("\(prefix)（\(detail)），" + L10n.t("请点「系统设置 ↗」手动安装。", "open System Settings ↗.", state.language))
                    }
                }

            case .translate(let text, let start, _, let protectedText, _, _, _, _):
                do {
                    let response = try await session.translate(protectedText.isEmpty ? text : protectedText)
                    let elapsedMs = max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000).rounded()))
                    await MainActor.run { onAppleTranslationCompleted(response.targetText, elapsedMs) }
                } catch {
                    let detail = error.localizedDescription
                    await MainActor.run {
                        let prefix = canDownload
                            ? L10n.t("Apple 语言包未就绪", "Apple language pack not ready", state.language)
                            : L10n.t("Apple 语言包尚未安装", "Apple language pack not installed", state.language)
                        onAppleTranslationFailed("\(prefix)（\(detail)），" + L10n.t("请点「启用语言包」或「系统设置 ↗」。", "click Enable Pack or System Settings ↗.", state.language))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var liveTranslationBoxes: some View {
        // Box 1: Original Text (+ optional speaker, interactive word lookup + furigana, TTS)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(t("原文", "ORIGINAL"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                if !state.speakerName.isEmpty {
                    Text(state.speakerName)
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.10), in: Capsule())
                        .lineLimit(1)
                }
                if !state.lastOCRBadge.isEmpty {
                    Text(state.lastOCRBadge)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                if state.enableInteractiveWordLookup {
                    Button {
                        onToggleWordLookupMode()
                    } label: {
                        Image(systemName: "character.book.closed")
                            .font(.system(size: 10.5))
                            .foregroundStyle(state.wordLookupMode ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(state.recognizedText.isEmpty)
                    .accessibilityLabel(t("点词查词与注音", "Word lookup and furigana"))
                    .accessibilityAddTraits(state.wordLookupMode ? .isSelected : [])
                    .help(t("点词查词 / 日语假名注音（复用系统词典）", "Interactive word lookup & furigana (macOS Dictionary)"))
                }
                Button {
                    onSpeakOriginal()
                } label: {
                    Image(systemName: state.isSpeaking ? "stop.circle" : "speaker.wave.2")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(state.recognizedText.isEmpty)
                .accessibilityLabel(t("朗读原文", "Speak original"))
                .help(t("系统语音朗读原文", "Speak original via macOS TTS"))

                Button {
                    onCopyText(state.recognizedText, t("原文", "original"))
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(state.recognizedText.isEmpty)
                .accessibilityLabel(t("复制原文", "Copy original"))
                .help(t("复制原文", "Copy original"))
            }

            ScrollView {
                if state.recognizedText.isEmpty {
                    Text(placeholderForMode)
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if state.wordLookupMode && !state.analyzedTokens.isEmpty {
                    TokenWrapView(tokens: state.analyzedTokens, selectedWord: state.selectedWord, onSelect: onSelectToken)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(state.recognizedText)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary.opacity(0.90))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxHeight: .infinity)

            if state.wordLookupMode && !state.selectedWord.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.selectedWord)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                        Text(state.selectedWordDefinition)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 4)
                    Button {
                        if let encoded = state.selectedWord.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                           let url = URL(string: "dict://\(encoded)") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Text(t("词典 ↗", "Dict ↗"))
                            .font(.caption2)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(7)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, minHeight: 84, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

        // Box 2: Primary + Optional Secondary Translated Text
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(t("译文", "TRANSLATED"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                if !state.lastTranslationBadge.isEmpty {
                    Text(state.lastTranslationBadge)
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
                Spacer()
                Button {
                    onSpeakTranslation()
                } label: {
                    Image(systemName: state.isSpeaking ? "stop.circle" : "speaker.wave.2")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(state.translatedText.isEmpty)
                .accessibilityLabel(t("朗读译文", "Speak translation"))
                .help(t("系统语音朗读译文", "Speak translation via macOS TTS"))

                Button {
                    onCopyText(state.translatedText, t("译文", "translation"))
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(state.translatedText.isEmpty)
                .accessibilityLabel(t("复制译文", "Copy translation"))
                .help(t("复制译文", "Copy translation"))
            }

            ScrollView {
                if state.isTranslating {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(t("正在翻译...", "Translating..."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if !state.translationError.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(state.translationError)
                            .font(.callout)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                        HStack(spacing: 6) {
                            Button(t("重试", "Retry")) { onRefreshScan() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)

                            if state.needsApplePackPrompt {
                                Button {
                                    onRequestApplePack()
                                } label: {
                                    if state.isPreparingApplePack {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Text(t("启用语言包", "Enable Pack"))
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(state.isPreparingApplePack)

                                Button(t("系统设置 ↗", "Settings ↗")) {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if !state.translationHint.isEmpty {
                    Text(state.translationHint)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if state.translatedText.isEmpty {
                    Text(t("译文将实时显示在此处...", "Translated text appears here..."))
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(state.translatedText)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if !state.secondaryTranslatedText.isEmpty {
                            Divider().opacity(0.35)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(state.secondaryEngineBadge)
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(state.secondaryTranslatedText)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(11)
        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var placeholderForMode: String {
        switch state.inputMode {
        case .windowOCR:
            return t("选择窗口并点击右上角刷新，或开启「自动」...", "Pick a window and press Refresh, or enable Auto...")
        case .engineHook:
            return t("启动 RPG Maker MV/MZ (WKWebView) 或 mkxp-z 游戏后，台词将免 OCR 实时直出到此处...", "Launch an RPG Maker MV/MZ (WKWebView) or mkxp-z game to stream live dialogue here...")
        case .clipboard:
            return t("复制任意游戏台词（⌘C），将自动清洗并翻译显示到此处...", "Copy any dialogue text (⌘C) to clean and translate automatically...")
        }
    }

    @ViewBuilder
    private var historyDrawerView: some View {
        let query = state.historySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = state.historyEntries.filter { entry in
            guard !query.isEmpty else { return true }
            return entry.original.lowercased().contains(query)
                || entry.translated.lowercased().contains(query)
                || (entry.speaker?.lowercased().contains(query) ?? false)
        }
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                TextField(t("搜索历史台词...", "Search history..."), text: $state.historySearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                Button(t("清空", "Clear")) { onClearHistory() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(state.historyEntries.isEmpty)
            }

            if filtered.isEmpty {
                VStack {
                    Spacer()
                    Text(t("暂无对白历史", "No dialogue history yet"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(filtered) { item in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Text(item.sourceKind.localizedTitle(lang))
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    if let sp = item.speaker, !sp.isEmpty {
                                        Text(sp)
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    Spacer()
                                    Button {
                                        onCopyText("\(item.original)\n\(item.translated)", t("条目", "entry"))
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                            .font(.system(size: 9.5))
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                }
                                Text(item.original)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                Text(item.translated)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TokenWrapView: View {
    let tokens: [AnalyzedToken]
    let selectedWord: String
    let onSelect: (AnalyzedToken) -> Void

    var body: some View {
        // Lightweight multi-line token grid with optional Japanese Furigana above Kanji
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 26), alignment: .leading)], alignment: .leading, spacing: 4) {
            ForEach(tokens) { token in
                if token.isWord {
                    Button {
                        onSelect(token)
                    } label: {
                        VStack(spacing: 0) {
                            if let reading = token.reading {
                                Text(reading)
                                    .font(.system(size: 8))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Text(token.text)
                                .font(.system(size: 13, weight: selectedWord == token.text ? .bold : .regular))
                                .foregroundStyle(selectedWord == token.text ? Color.accentColor : .primary)
                        }
                        .padding(.horizontal, 2)
                        .padding(.vertical, 1)
                        .background(
                            selectedWord == token.text ? Color.accentColor.opacity(0.18) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(token.text)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
