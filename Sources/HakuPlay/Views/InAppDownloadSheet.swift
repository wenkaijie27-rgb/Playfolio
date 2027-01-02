import AppKit
import HakuCore
import SwiftUI
import WebKit

// MARK: - Persistent In-App WKDownload Coordinator (Survives Sheet Dismissal)

@MainActor
public final class InAppWebDownloadCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private struct ActiveWebDownloadContext {
        let taskID: UUID
        let webView: WKWebView
        let destinationRoot: URL
        let destinationFileURL: URL
        let title: String
        var progressObservation: NSKeyValueObservation?
        var lastSampleTime: CFAbsoluteTime
        var lastSampleBytes: Int64
    }

    public weak var downloadManager: GameDownloadManager?
    public var onInterceptedDownload: ((_ title: String, _ fileName: String) -> Void)?
    public var onBlockedByStorageError: ((_ message: String) -> Void)?

    // Current sheet navigation metadata
    var currentGameTitle: String = ""
    var currentPageURL: URL?
    var currentCoverURL: URL?
    var currentDestinationRoot: URL?
    var currentSourceGameID: String?
    var currentSourceVersionTag: String?
    var currentSourceUpdatedAt: Date?
    var currentUpdatingGameID: UUID?
    var currentLanguage: AppLanguage = .system
    var onPageStateChanged: ((_ url: URL?, _ title: String?, _ canGoBack: Bool, _ canGoForward: Bool, _ isLoading: Bool) -> Void)?

    private var activeDownloads: [ObjectIdentifier: ActiveWebDownloadContext] = [:]
    private weak var pendingWebView: WKWebView?

    private static let archiveExtensions: Set<String> = [
        "zip", "7z", "rar", "tgz", "gz", "tar", "dmg", "exe", "swf"
    ]
    private static let archiveMIMEs: Set<String> = [
        "application/zip",
        "application/x-zip-compressed",
        "application/x-7z-compressed",
        "application/x-rar-compressed",
        "application/vnd.rar",
        "application/gzip",
        "application/x-gzip",
        "application/x-tar",
        "application/x-apple-diskimage",
        "application/x-msdownload",
        "application/octet-stream",
        "binary/octet-stream"
    ]

    // MARK: - WKNavigationDelegate

    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        pendingWebView = webView
        emitPageState(webView)
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        emitPageState(webView)
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        emitPageState(webView)
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        emitPageState(webView)
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        pendingWebView = webView
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        if let url = navigationAction.request.url {
            let ext = url.pathExtension.lowercased()
            if Self.archiveExtensions.contains(ext) && navigationAction.navigationType == .linkActivated {
                decisionHandler(.download)
                return
            }
        }
        decisionHandler(.allow)
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
    ) {
        pendingWebView = webView
        let response = navigationResponse.response
        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
            return
        }
        if let mime = response.mimeType?.lowercased(), Self.archiveMIMEs.contains(mime) {
            decisionHandler(.download)
            return
        }
        if let http = response as? HTTPURLResponse {
            if let disp = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(),
               disp.contains("attachment") {
                decisionHandler(.download)
                return
            }
        }
        if let url = response.url, Self.archiveExtensions.contains(url.pathExtension.lowercased()) {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    public func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        pendingWebView = webView
        download.delegate = self
    }

    public func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        pendingWebView = webView
        download.delegate = self
    }

    // MARK: - WKUIDelegate (Keep target=_blank inside the same sheet)

    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    // MARK: - WKDownloadDelegate

    public func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping @MainActor @Sendable (URL?) -> Void
    ) {
        guard let destRoot = currentDestinationRoot else {
            completionHandler(nil)
            return
        }
        let expected = response.expectedContentLength > 0 ? response.expectedContentLength : 0
        switch StorageVolumeInspector.checkSpace(at: destRoot, expectedBytes: expected) {
        case .unmounted(let path):
            let msg = L10n.t("找不到目标磁盘路径：\(path)，请先连接外置硬盘或更换安装目录。", "Target volume is not mounted: \(path). Reconnect the drive or pick another folder.", currentLanguage)
            onBlockedByStorageError?(msg)
            completionHandler(nil)
            return
        case .insufficientSpace(let available, let required):
            let availStr = ByteCountFormatter.string(fromByteCount: available, countStyle: .file)
            let reqStr = ByteCountFormatter.string(fromByteCount: required, countStyle: .file)
            let msg = L10n.t("目标磁盘剩余空间不足（可用 \(availStr)，建议至少 \(reqStr)）。", "Not enough free space on target drive (\(availStr) free, \(reqStr) recommended).", currentLanguage)
            onBlockedByStorageError?(msg)
            completionHandler(nil)
            return
        case .ok:
            break
        }

        let stagingDir = destRoot.standardizedFileURL.appendingPathComponent(".playfolio-downloads", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        } catch {
            onBlockedByStorageError?(error.localizedDescription)
            completionHandler(nil)
            return
        }

        let cleanName = GameDownloadManager.sanitizeFileName(suggestedFilename)
        let title = currentGameTitle.isEmpty ? cleanName : currentGameTitle
        let retainedWebView = pendingWebView ?? WKWebView(frame: .zero)
        let key = ObjectIdentifier(download)
        let taskID = downloadManager?.registerWebKitDownload(
            title: title,
            fileName: cleanName,
            pageURL: currentPageURL,
            coverImageURL: currentCoverURL,
            destinationRootPath: destRoot.path,
            expectedBytes: expected > 0 ? expected : nil,
            sourceGameID: currentSourceGameID,
            sourceVersionTag: currentSourceVersionTag,
            sourceUpdatedAt: currentSourceUpdatedAt,
            updatingGameID: currentUpdatingGameID,
            cancelHandler: { [weak self, weak download] in
                download?.cancel(nil)
                if let self, let removed = self.activeDownloads.removeValue(forKey: key) {
                    removed.progressObservation?.invalidate()
                    Self.silenceWebView(removed.webView, unloadPage: true)
                }
            }
        ) ?? UUID()

        let finalDest = stagingDir.appendingPathComponent("\(taskID.uuidString)-\(cleanName)")
        try? FileManager.default.removeItem(at: finalDest)

        let observation = download.progress.observe(\.completedUnitCount, options: [.new]) { [weak self] progress, _ in
            Task { @MainActor [weak self] in
                guard let self, var ctx = self.activeDownloads[key] else { return }
                let now = CFAbsoluteTimeGetCurrent()
                let elapsed = now - ctx.lastSampleTime
                guard elapsed >= 0.25 || progress.completedUnitCount == progress.totalUnitCount else { return }
                let delta = progress.completedUnitCount - ctx.lastSampleBytes
                let speed = elapsed > 0 ? max(0, Double(delta) / elapsed) : 0
                ctx.lastSampleTime = now
                ctx.lastSampleBytes = progress.completedUnitCount
                self.activeDownloads[key] = ctx
                self.downloadManager?.updateWebKitDownloadProgress(
                    id: ctx.taskID,
                    bytesReceived: progress.completedUnitCount,
                    totalBytes: progress.totalUnitCount > 0 ? progress.totalUnitCount : expected,
                    bytesPerSecond: speed
                )
            }
        }

        activeDownloads[key] = ActiveWebDownloadContext(
            taskID: taskID,
            webView: retainedWebView,
            destinationRoot: destRoot,
            destinationFileURL: finalDest,
            title: title,
            progressObservation: observation,
            lastSampleTime: CFAbsoluteTimeGetCurrent(),
            lastSampleBytes: 0
        )

        onInterceptedDownload?(title, cleanName)
        completionHandler(finalDest)
    }

    public func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        guard let ctx = activeDownloads.removeValue(forKey: key) else { return }
        ctx.progressObservation?.invalidate()
        Self.silenceWebView(ctx.webView, unloadPage: true)
        downloadManager?.finishWebKitDownload(id: ctx.taskID, localFileURL: ctx.destinationFileURL)
    }

    public func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let key = ObjectIdentifier(download)
        guard let ctx = activeDownloads.removeValue(forKey: key) else { return }
        ctx.progressObservation?.invalidate()
        Self.silenceWebView(ctx.webView, unloadPage: true)
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            return
        }
        downloadManager?.failWebKitDownload(id: ctx.taskID, error: error.localizedDescription)
    }

    /// Immediately silences all media/WebAudio playback on sheet dismissal.
    /// If no WKDownload is actively using the WebView, also unloads the page and clears delegates to tear down WebContent.
    public func detachSheetWebView(_ webView: WKWebView) {
        let isRetainedForActiveDownload = activeDownloads.values.contains { $0.webView === webView }
        Self.silenceWebView(webView, unloadPage: !isRetainedForActiveDownload)
    }

    public static func silenceWebView(_ webView: WKWebView, unloadPage: Bool) {
        webView.setAllMediaPlaybackSuspended(true)
        Task { @MainActor in
            await webView.closeAllMediaPresentations()
        }
        let muteJS = """
        (function() {
          try {
            var els = document.querySelectorAll('audio, video');
            for (var i = 0; i < els.length; i++) {
              els[i].muted = true;
              els[i].pause();
              els[i].removeAttribute('src');
              if (typeof els[i].load === 'function') els[i].load();
            }
          } catch (_) {}
          try {
            var ctxs = window.__playfolioAudioContexts || [];
            for (var j = 0; j < ctxs.length; j++) {
              var c = ctxs[j];
              if (c && typeof c.suspend === 'function') c.suspend();
              if (c && typeof c.close === 'function') c.close();
            }
          } catch (_) {}
        })();
        """
        webView.evaluateJavaScript(muteJS, completionHandler: nil)
        if unloadPage {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.loadHTMLString("", baseURL: nil)
        }
    }

    private func emitPageState(_ webView: WKWebView) {
        onPageStateChanged?(
            webView.url,
            webView.title,
            webView.canGoBack,
            webView.canGoForward,
            webView.isLoading
        )
    }
}

// MARK: - Sheet ViewModel & View

@MainActor
private final class InAppDownloadSheetViewModel: ObservableObject {
    @Published var currentHost: String = ""
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isLoading: Bool = true
    @Published var selectedDestinationPath: String = ""
    @Published var webViewRef: WKWebView?
}

struct InAppDownloadSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = InAppDownloadSheetViewModel()

    let initialURL: URL
    let gameTitle: String
    let coverImageURL: URL?
    let initialDestinationPath: String
    var sourceGameID: String? = nil
    var sourceVersionTag: String? = nil
    var sourceUpdatedAt: Date? = nil
    var updatingGameID: UUID? = nil

    private var lang: AppLanguage { appState.settings.appLanguage }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    var body: some View {
        VStack(spacing: 0) {
            // Top browser toolbar
            HStack(spacing: 8) {
                Button {
                    vm.webViewRef?.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!vm.canGoBack)
                .accessibilityLabel(t("后退", "Back"))

                Button {
                    vm.webViewRef?.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!vm.canGoForward)
                .accessibilityLabel(t("前进", "Forward"))

                Button {
                    vm.webViewRef?.reload()
                } label: {
                    if vm.isLoading {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(t("重新加载", "Reload"))

                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Text(vm.currentHost.isEmpty ? (initialURL.host ?? "") : vm.currentHost)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())

                Spacer(minLength: 6)

                StorageDestinationMenu(selectedPath: $vm.selectedDestinationPath) {
                    dismiss()
                }
                .controlSize(.small)

                Button(t("关闭", "Close")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            // Guidance banner
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                Text(t(
                    "点击页面中的任意语言或平台下载按钮，Playfolio 会自动接管下载并安装至选定目录。",
                    "Click any language or platform download button on this page — Playfolio intercepts and installs it into your chosen folder."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer()
                Link(destination: initialURL) {
                    Text(t("外部浏览器 ↗", "Browser ↗"))
                        .font(.caption2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.07))

            Divider()

            InAppDownloadWebView(
                initialURL: initialURL,
                coordinator: appState.inAppWebDownloadCoordinator,
                onCreated: { webView in
                    vm.webViewRef = webView
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 920, minHeight: 620)
        .onAppear {
            let dest = initialDestinationPath.isEmpty
                ? appState.effectiveGamesInstallRootURL().path
                : initialDestinationPath
            vm.selectedDestinationPath = dest
            vm.currentHost = initialURL.host ?? ""

            let coord = appState.inAppWebDownloadCoordinator
            coord.currentGameTitle = gameTitle
            coord.currentPageURL = initialURL
            coord.currentCoverURL = coverImageURL
            coord.currentDestinationRoot = URL(fileURLWithPath: dest, isDirectory: true)
            coord.currentSourceGameID = sourceGameID
            coord.currentSourceVersionTag = sourceVersionTag
            coord.currentSourceUpdatedAt = sourceUpdatedAt
            coord.currentUpdatingGameID = updatingGameID
            coord.currentLanguage = lang
            coord.onPageStateChanged = { url, _, canBack, canForward, loading in
                vm.currentHost = url?.host ?? vm.currentHost
                vm.canGoBack = canBack
                vm.canGoForward = canForward
                vm.isLoading = loading
            }
            coord.onInterceptedDownload = { title, fileName in
                appState.showToast(t("已接管下载「\(fileName)」，正在后台下载并准备入库", "Intercepted \"\(fileName)\" — downloading in background"))
                dismiss()
            }
            coord.onBlockedByStorageError = { message in
                appState.bannerError = message
            }
        }
        .onChange(of: vm.selectedDestinationPath) { _, newPath in
            if !newPath.isEmpty {
                appState.inAppWebDownloadCoordinator.currentDestinationRoot = URL(fileURLWithPath: newPath, isDirectory: true)
            }
        }
        .onDisappear {
            appState.inAppWebDownloadCoordinator.onPageStateChanged = nil
            appState.inAppWebDownloadCoordinator.onInterceptedDownload = nil
            if let webView = vm.webViewRef {
                appState.inAppWebDownloadCoordinator.detachSheetWebView(webView)
                vm.webViewRef = nil
            }
        }
    }
}

private struct InAppDownloadWebView: NSViewRepresentable {
    let initialURL: URL
    let coordinator: InAppWebDownloadCoordinator
    let onCreated: (WKWebView) -> Void

    private static let audioGuardScript = """
    (function() {
      var list = [];
      window.__playfolioAudioContexts = list;
      function wrap(name) {
        var Orig = window[name];
        if (!Orig) return;
        var Wrapped = function() {
          var ctx = new (Function.prototype.bind.apply(Orig, [null].concat(Array.prototype.slice.call(arguments))))();
          list.push(ctx);
          return ctx;
        };
        Wrapped.prototype = Orig.prototype;
        window[name] = Wrapped;
      }
      wrap('AudioContext');
      wrap('webkitAudioContext');
    })();
    """

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.userContentController.addUserScript(
            WKUserScript(
                source: Self.audioGuardScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: initialURL))
        DispatchQueue.main.async {
            onCreated(webView)
        }
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
