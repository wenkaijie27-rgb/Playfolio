import AppKit
import HakuCore
import NaturalLanguage
import SwiftUI
@preconcurrency import Translation

@MainActor
final class DiscoverGameDetailViewModel: ObservableObject {
    @Published var detail: DiscoveredGameDetail?
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var isTranslating = false
    @Published var translatedDescription: String?
    @Published var translationMeta: String?
    @Published var translationError: String?
    @Published var showingTranslation = false
    @Published var lightboxIndex: Int?
    @Published var showLightboxSheet = false
    @Published var showInAppDownloadSheet = false
    @Published var selectedDestinationPath: String = ""
    @Published var officialUploads: [DiscoveredGameUploadPreview] = []
    @Published var uploadsSourceNote: String?
    @Published var isStartingUploadDownload = false
    @Published var appleTaskConfig: TranslationSession.Configuration?
    @Published var applePendingText: String?

    private var activeTask: Task<Void, Never>?
    private var loadedItemID: String?
    private var generation: Int = 0

    func load(item: DiscoveredGameItem, lang: AppLanguage, force: Bool = false) {
        if !force && loadedItemID == item.id && (detail != nil || isLoading) {
            return
        }
        activeTask?.cancel()
        generation += 1
        let currentGen = generation
        loadedItemID = item.id
        isLoading = true
        loadError = nil
        if force || detail?.itemID != item.id {
            detail = nil
            translatedDescription = nil
            translationMeta = nil
            translationError = nil
            showingTranslation = false
            appleTaskConfig = nil
            applePendingText = nil
        }

        activeTask = Task { [weak self] in
            do {
                let fetched = try await GameSourceParser.fetchGameDetail(for: item)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.generation == currentGen else { return }
                    self.detail = fetched
                    self.isLoading = false
                    self.loadError = nil
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.generation == currentGen else { return }
                    self.isLoading = false
                    if let sourceErr = error as? GameSourceError {
                        self.loadError = sourceErr.localizedDescription(lang)
                    } else {
                        self.loadError = error.localizedDescription
                    }
                }
            }
        }
    }

    func resetTranslation() {
        translatedDescription = nil
        translationMeta = nil
        translationError = nil
        showingTranslation = false
        appleTaskConfig = nil
        applePendingText = nil
        isTranslating = false
    }

    deinit {
        activeTask?.cancel()
    }
}

struct DiscoverGameDetailView: View {
    @Environment(AppState.self) private var appState
    @StateObject private var vm = DiscoverGameDetailViewModel()

    let item: DiscoveredGameItem

    private var lang: AppLanguage { appState.settings.appLanguage }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    private var effectiveTitle: String { vm.detail?.title ?? item.title }
    private var effectiveCover: URL? { vm.detail?.coverImageURL ?? item.coverImageURL }
    private var effectiveDescription: String {
        let d = vm.detail?.fullDescription ?? ""
        return d.isEmpty ? item.summary : d
    }
    private var effectivePlatforms: [String] {
        let p = vm.detail?.platforms ?? []
        return p.isEmpty ? item.platforms : p
    }
    private var effectiveTags: [String] {
        let tags = vm.detail?.tags ?? []
        return tags.isEmpty ? item.tags : tags
    }
    private var effectiveUploads: [DiscoveredGameUploadPreview] {
        if !vm.officialUploads.isEmpty {
            return vm.officialUploads
        }
        return vm.detail?.uploads ?? item.variants
    }
    private var effectiveScreenshots: [URL] {
        vm.detail?.screenshots ?? item.screenshots
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heroCard

                if let err = vm.loadError {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.primary)
                        Spacer()
                        Button(t("重试", "Retry")) {
                            vm.load(item: item, lang: lang, force: true)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
                    )
                }

                compatibilityCard

                if !effectiveScreenshots.isEmpty {
                    screenshotsCard
                }

                versionsCard

                descriptionCard
            }
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .macOSScrollGutter(leading: 20, trailing: 22, top: 16, bottom: 32)
        .navigationTitle(effectiveTitle)
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    vm.load(item: item, lang: lang, force: true)
                } label: {
                    if vm.isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(t("刷新详情", "Refresh"), systemImage: "arrow.clockwise")
                    }
                }
                .disabled(vm.isLoading)
                .help(t("重新拉取最新截图、简介与版本信息", "Reload screenshots, description, and uploads"))

                Link(destination: item.pageURL) {
                    Label(t("打开原页", "Open Page"), systemImage: "arrow.up.right.square")
                }
                .help(t("在默认浏览器中打开官方游戏页面", "Open official game page in browser"))
            }
        }
        .onAppear {
            if vm.selectedDestinationPath.isEmpty {
                vm.selectedDestinationPath = appState.effectiveGamesInstallRootURL().path
            }
            vm.load(item: item, lang: lang)
        }
        .onChange(of: vm.detail?.itchGameID) { _, newGameID in
            guard let gameID = newGameID, item.isItchIOGame else { return }
            fetchOfficialUploadsIfPossible(gameID: gameID)
        }
        .onChange(of: item.id) { _, _ in
            vm.resetTranslation()
            vm.officialUploads = []
            vm.uploadsSourceNote = nil
            vm.load(item: item, lang: lang, force: true)
        }
        .sheet(isPresented: $vm.showLightboxSheet) {
            screenshotLightboxSheet
        }
        .sheet(isPresented: $vm.showInAppDownloadSheet) {
            let installed = DiscoverLibraryMatcher.matchInstalledGame(for: item, in: appState.games)
            let isUpdate = installed.map { DiscoverLibraryMatcher.hasAvailableUpdate(item: item, installed: $0) } ?? false
            InAppDownloadSheet(
                initialURL: item.pageURL,
                gameTitle: effectiveTitle,
                coverImageURL: effectiveCover,
                initialDestinationPath: vm.selectedDestinationPath,
                sourceGameID: item.canonicalSourceGameID,
                sourceVersionTag: item.versionTag,
                sourceUpdatedAt: item.updatedAtDate ?? item.publishedAtDate,
                updatingGameID: isUpdate ? installed?.id : nil
            )
        }
        .translationTask(vm.appleTaskConfig) { session in
            let textToTranslate = await MainActor.run { vm.applePendingText }
            guard let textToTranslate, !textToTranslate.isEmpty else {
                await MainActor.run {
                    vm.isTranslating = false
                    vm.appleTaskConfig = nil
                }
                return
            }
            let start = CFAbsoluteTimeGetCurrent()
            do {
                let response = try await session.translate(textToTranslate)
                let elapsedMs = max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000).rounded()))
                await MainActor.run {
                    vm.translatedDescription = response.targetText
                    vm.translationMeta = "\(OnlineTranslationEngine.appleNative.localizedShortBadge(lang)) · \(elapsedMs) ms"
                    vm.translationError = nil
                    vm.showingTranslation = true
                    vm.isTranslating = false
                    vm.appleTaskConfig = nil
                    vm.applePendingText = nil
                }
            } catch {
                let detail = error.localizedDescription
                await MainActor.run {
                    vm.appleTaskConfig = nil
                    vm.applePendingText = nil
                    if appState.translationSettings.autoFallbackToGoogleIfAppleUnavailable {
                        Task { await runOnlineDescriptionTranslation(textToTranslate, fallbackReason: detail) }
                    } else {
                        vm.isTranslating = false
                        vm.translationError = t(
                            "Apple 原生翻译失败（\(detail)）。请在「设置 → 在线翻译」确认系统语言包已就绪。",
                            "Apple Native translation failed (\(detail)). Check system language packs in Settings → Translation."
                        )
                    }
                }
            }
        }
    }

    // MARK: - Hero Card

    private var heroCard: some View {
        HStack(alignment: .top, spacing: 18) {
            CachedRemoteImage(url: effectiveCover, contentMode: .fill) {
                ZStack {
                    Color.primary.opacity(0.08)
                    Image(systemName: "photo")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 220, height: 175)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(effectiveTitle)
                        .font(.title2.weight(.bold))
                        .textSelection(.enabled)

                    if let authorLine = authorDisplayString {
                        Text(authorLine)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                // Metadata chips
                HStack(spacing: 8) {
                    if let price = vm.detail?.priceText ?? item.priceText, !price.isEmpty {
                        metadataChip(
                            price == "$0.00" ? t("免费", "Free") : price,
                            symbol: "tag.fill",
                            tint: price == "$0.00" || price.lowercased().contains("free") ? .green : .secondary
                        )
                    }
                    if let genre = vm.detail?.genre ?? item.genre, !genre.isEmpty {
                        metadataChip(genre, symbol: "gamecontroller.fill", tint: .accentColor)
                    }
                    if let status = vm.detail?.statusText, !status.isEmpty {
                        metadataChip(status, symbol: "checkmark.seal", tint: .secondary)
                    }
                    if let date = item.displayDate {
                        metadataChip(shortDate(date), symbol: "clock", tint: .secondary)
                    }
                }

                if let rating = vm.detail?.ratingSummary, !rating.isEmpty {
                    Label(rating, systemImage: "star.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !effectivePlatforms.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(effectivePlatforms, id: \.self) { plat in
                            Label(
                                DiscoveredGameUploadPreview.localizedPlatformLabel(plat, lang: lang),
                                systemImage: platformSymbol(plat)
                            )
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.065), in: Capsule())
                        }
                    }
                }

                if !effectiveTags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(effectiveTags.prefix(12), id: \.self) { tag in
                                Text(tag)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.045), in: Capsule())
                            }
                        }
                    }
                }

                Spacer(minLength: 4)

                primaryActionRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var primaryActionRow: some View {
        let locations = appState.storageLocations()
        let installedGame = DiscoverLibraryMatcher.matchInstalledGame(for: item, in: appState.games)
        let updateAvailable = installedGame.map { DiscoverLibraryMatcher.hasAvailableUpdate(item: item, installed: $0) } ?? false
        let preferredDirectURL = item.directDownloadURL
            ?? effectiveUploads.first(where: { $0.isRecommendedForPlayfolio && $0.directDownloadURL != nil })?.directDownloadURL
            ?? effectiveUploads.first(where: { $0.directDownloadURL != nil })?.directDownloadURL
        let preferredItchUpload = effectiveUploads.first(where: { $0.isRecommendedForPlayfolio && $0.itchUploadID != nil })
            ?? effectiveUploads.first(where: { $0.itchUploadID != nil })
        let resolvedItchGameID = vm.detail?.itchGameID ?? item.itchGameID

        VStack(alignment: .leading, spacing: 8) {
            // Install destination selector (external SSD first-class citizen)
            HStack(spacing: 6) {
                Image(systemName: "externaldrive.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(t("安装至：", "Install to:"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Picker("", selection: $vm.selectedDestinationPath) {
                    ForEach(locations) { loc in
                        let free = loc.formattedFreeSpace.map { " · \($0)" } ?? (loc.isMounted ? "" : " · \(t("离线", "Offline"))")
                        let name = loc.isBuiltInDefault ? t("内置默认", "Built-in Default") : loc.displayName
                        Text("\(name)\(free)").tag(loc.path)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
            }

            if let installed = installedGame, updateAvailable {
                HStack(spacing: 10) {
                    Button {
                        let dest = vm.selectedDestinationPath.isEmpty ? nil : vm.selectedDestinationPath
                        if let directURL = preferredDirectURL {
                            appState.enqueueDirectDownload(
                                url: directURL,
                                title: effectiveTitle,
                                fileName: nil,
                                pageURL: item.pageURL,
                                coverImageURL: effectiveCover,
                                destinationRootPath: dest,
                                expectedBytes: nil,
                                authHeader: nil,
                                sourceGameID: item.canonicalSourceGameID,
                                sourceVersionTag: item.versionTag,
                                sourceUpdatedAt: item.updatedAtDate ?? item.publishedAtDate,
                                updatingGameID: installed.id
                            )
                        } else if let itchUpload = preferredItchUpload, let gid = resolvedItchGameID, appState.hasStoredItchAPIKey {
                            vm.isStartingUploadDownload = true
                            Task {
                                _ = await appState.startItchUploadDownload(
                                    game: item,
                                    gameID: gid,
                                    upload: itchUpload,
                                    destinationRootPath: dest,
                                    updatingGameID: installed.id
                                )
                                vm.isStartingUploadDownload = false
                            }
                        } else {
                            vm.showInAppDownloadSheet = true
                        }
                    } label: {
                        Label(t("更新至新版（保留存档）", "Update (Keep Saves)"), systemImage: "arrow.up.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)

                    Button {
                        Task { await appState.launch(installed) }
                    } label: {
                        Label(t("启动当前版", "Play Current"), systemImage: "play.fill")
                    }
                    .buttonStyle(.bordered)
                }
            } else if let installed = installedGame {
                HStack(spacing: 10) {
                    Button {
                        Task { await appState.launch(installed) }
                    } label: {
                        Label(t("启动游玩", "Play"), systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)

                    Button {
                        appState.inspectingGame = installed
                    } label: {
                        Label(t("游戏配置", "Configure"), systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        vm.showInAppDownloadSheet = true
                    } label: {
                        Label(t("切换版本...", "Other Builds..."), systemImage: "arrow.down.app")
                    }
                    .buttonStyle(.bordered)
                }
            } else if let directURL = preferredDirectURL {
                HStack(spacing: 10) {
                    Button {
                        let dest = vm.selectedDestinationPath.isEmpty ? nil : vm.selectedDestinationPath
                        appState.enqueueDirectDownload(
                            url: directURL,
                            title: effectiveTitle,
                            fileName: nil,
                            pageURL: item.pageURL,
                            coverImageURL: effectiveCover,
                            destinationRootPath: dest,
                            expectedBytes: nil,
                            authHeader: nil,
                            sourceGameID: item.canonicalSourceGameID,
                            sourceVersionTag: item.versionTag,
                            sourceUpdatedAt: item.updatedAtDate ?? item.publishedAtDate,
                            updatingGameID: nil
                        )
                    } label: {
                        Label(t("一键下载并导入", "Download & Import"), systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)

                    Link(destination: item.pageURL) {
                        Label(t("官网页面 ↗", "Official Page ↗"), systemImage: "arrow.up.right")
                    }
                    .buttonStyle(.bordered)
                }
            } else if let itchUpload = preferredItchUpload, let gid = resolvedItchGameID, appState.hasStoredItchAPIKey {
                HStack(spacing: 10) {
                    Button {
                        vm.isStartingUploadDownload = true
                        let dest = vm.selectedDestinationPath.isEmpty ? nil : vm.selectedDestinationPath
                        Task {
                            _ = await appState.startItchUploadDownload(
                                game: item,
                                gameID: gid,
                                upload: itchUpload,
                                destinationRootPath: dest,
                                updatingGameID: nil
                            )
                            vm.isStartingUploadDownload = false
                        }
                    } label: {
                        if vm.isStartingUploadDownload {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(t("一键原生下载推荐版", "Download Recommended"), systemImage: "arrow.down.circle.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.isStartingUploadDownload)

                    Button {
                        vm.showInAppDownloadSheet = true
                    } label: {
                        Label(t("应用内浏览页...", "In-App Page..."), systemImage: "macwindow")
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                HStack(spacing: 10) {
                    Button {
                        vm.showInAppDownloadSheet = true
                    } label: {
                        Label(t("应用内下载 / 选择版本", "In-App Download / Choose Build"), systemImage: "arrow.down.app.fill")
                    }
                    .buttonStyle(.borderedProminent)

                    if let devlog = vm.detail?.devlogURL {
                        Link(destination: devlog) {
                            Label(t("更新日志", "Devlog"), systemImage: "newspaper")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    // MARK: - Compatibility Card

    private var compatibilityCard: some View {
        let compat = GameSourceParser.inferCompatibilitySummary(
            engineHint: item.engineHint ?? vm.detail?.genre,
            tags: effectiveTags,
            platforms: effectivePlatforms,
            lang: lang
        )
        let backendReady: Bool? = {
            guard let backend = compat.backend else { return nil }
            if backend == .wkWebView { return true }
            return appState.resolvedRuntime(for: backend)?.isAvailable
        }()

        return HStack(spacing: 12) {
            Image(systemName: backendReady == false ? "exclamationmark.triangle.fill" : "checkmark.shield.fill")
                .font(.title3)
                .foregroundStyle(backendReady == false ? .orange : .green)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(compat.badge)
                        .font(.callout.weight(.semibold))
                    if let ready = backendReady {
                        Text(ready ? t("环境已就绪", "Runtime Ready") : t("环境未安装", "Runtime Missing"))
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background((ready ? Color.green : Color.orange).opacity(0.18), in: Capsule())
                            .foregroundStyle(ready ? .green : .orange)
                    }
                }
                Text(compat.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if backendReady == false {
                Button(t("前往运行时管理", "Open Runtime Manager")) {
                    appState.selectedSidebar = .runtimes
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Screenshots Gallery

    private var screenshotsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(t("游戏截图 (\(effectiveScreenshots.count))", "Screenshots (\(effectiveScreenshots.count))"), systemImage: "photo.on.rectangle.angled")
                    .font(.headline)
                Spacer()
                Text(t("点击截图放大预览", "Click to inspect"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 12) {
                    ForEach(Array(effectiveScreenshots.enumerated()), id: \.offset) { idx, url in
                        Button {
                            vm.lightboxIndex = idx
                            vm.showLightboxSheet = true
                        } label: {
                            CachedRemoteImage(url: url, contentMode: .fill) {
                                ZStack {
                                    Color.primary.opacity(0.07)
                                    Image(systemName: "photo")
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .frame(width: 260, height: 158)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(t("查看第 \(idx + 1) 张截图", "View screenshot \(idx + 1)"))
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(16)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Versions & Languages Card

    private var versionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(t("版本与语言包", "Builds & Languages"), systemImage: "shippingbox.fill")
                    .font(.headline)
                Spacer()
                if vm.isLoading {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini)
                        Text(t("读取中...", "Loading..."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let langs = vm.detail?.languages, !langs.isEmpty {
                HStack(spacing: 6) {
                    Text(t("检测到语言：", "Languages:"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    ForEach(langs, id: \.self) { code in
                        Text(DiscoveredGameUploadPreview.localizedLanguageLabel(code, lang: lang))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.14), in: Capsule())
                            .foregroundStyle(.blue)
                    }
                }
            }

            if let note = vm.uploadsSourceNote, !note.isEmpty {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if !effectiveUploads.isEmpty {
                VStack(spacing: 8) {
                    ForEach(effectiveUploads) { upload in
                        uploadRow(upload)
                    }
                }
            } else if vm.isLoading {
                Text(t("正在解析可用构建版本与语言信息...", "Inspecting available builds and languages..."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                Text(t(
                    "暂未在公开页面解析到可列出的构建包（可能为在线网页游玩，或需登录后查看）。可点击上方「前往官方页面下载 ↗」。",
                    "No downloadable file entries were exposed publicly (browser-only or login required). Use Official Page above."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func uploadRow(_ upload: DiscoveredGameUploadPreview) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(upload.name)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    if upload.isRecommendedForPlayfolio {
                        Text(t("推荐", "Recommended"))
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.green.opacity(0.18), in: Capsule())
                            .foregroundStyle(.green)
                    }
                }

                HStack(spacing: 6) {
                    ForEach(upload.detectedLanguages, id: \.self) { code in
                        Text(DiscoveredGameUploadPreview.localizedLanguageLabel(code, lang: lang))
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.blue.opacity(0.12), in: Capsule())
                            .foregroundStyle(.blue)
                    }
                    ForEach(upload.platforms, id: \.self) { plat in
                        Label(
                            DiscoveredGameUploadPreview.localizedPlatformLabel(plat, lang: lang),
                            systemImage: platformSymbol(plat)
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    if let size = upload.sizeText, !size.isEmpty {
                        Text(size)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }

                if let note = lang == .en ? upload.recommendationNoteEn : upload.recommendationNoteZh,
                   upload.isRecommendedForPlayfolio {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            if let dl = upload.directDownloadURL {
                Button {
                    let dest = vm.selectedDestinationPath.isEmpty ? nil : vm.selectedDestinationPath
                    let installed = DiscoverLibraryMatcher.matchInstalledGame(for: item, in: appState.games)
                    let isUpdate = installed.map { DiscoverLibraryMatcher.hasAvailableUpdate(item: item, installed: $0) } ?? false
                    appState.enqueueDirectDownload(
                        url: dl,
                        title: "\(effectiveTitle) · \(upload.name)",
                        fileName: upload.name,
                        pageURL: item.pageURL,
                        coverImageURL: effectiveCover,
                        destinationRootPath: dest,
                        expectedBytes: upload.sizeBytes,
                        authHeader: nil,
                        sourceGameID: item.canonicalSourceGameID,
                        sourceVersionTag: item.versionTag,
                        sourceUpdatedAt: item.updatedAtDate ?? item.publishedAtDate,
                        updatingGameID: isUpdate ? installed?.id : nil
                    )
                } label: {
                    Label(t("下载", "Download"), systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } else if upload.itchUploadID != nil, let gid = vm.detail?.itchGameID ?? item.itchGameID, appState.hasStoredItchAPIKey {
                Button {
                    let dest = vm.selectedDestinationPath.isEmpty ? nil : vm.selectedDestinationPath
                    let installed = DiscoverLibraryMatcher.matchInstalledGame(for: item, in: appState.games)
                    let isUpdate = installed.map { DiscoverLibraryMatcher.hasAvailableUpdate(item: item, installed: $0) } ?? false
                    vm.isStartingUploadDownload = true
                    Task {
                        _ = await appState.startItchUploadDownload(
                            game: item,
                            gameID: gid,
                            upload: upload,
                            destinationRootPath: dest,
                            updatingGameID: isUpdate ? installed?.id : nil
                        )
                        vm.isStartingUploadDownload = false
                    }
                } label: {
                    Label(t("直接下载", "Download"), systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(vm.isStartingUploadDownload)
            } else {
                Button {
                    vm.showInAppDownloadSheet = true
                } label: {
                    Label(t("应用内获取", "In-App"), systemImage: "arrow.down.app")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(11)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    upload.isRecommendedForPlayfolio ? Color.green.opacity(0.32) : Color.primary.opacity(0.06),
                    lineWidth: 1
                )
        )
    }

    // MARK: - Description Card + Translate

    private var descriptionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(t("游戏简介", "Description"), systemImage: "doc.text.fill")
                    .font(.headline)
                if let meta = vm.translationMeta, vm.showingTranslation {
                    Text(meta)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
                Spacer()

                if !effectiveDescription.isEmpty {
                    if vm.isTranslating {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text(t("翻译中...", "Translating..."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if vm.translatedDescription != nil {
                        Button(vm.showingTranslation ? t("查看原文", "Show Original") : t("查看译文", "Show Translation")) {
                            vm.showingTranslation.toggle()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(t("重新翻译", "Retranslate")) {
                            triggerDescriptionTranslation()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else {
                        Button {
                            triggerDescriptionTranslation()
                        } label: {
                            Label(t("翻译简介", "Translate"), systemImage: "translate")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            if let err = vm.translationError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.caption)
                    Spacer()
                    Button(t("重试", "Retry")) {
                        triggerDescriptionTranslation()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(9)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            let shownText = (vm.showingTranslation ? vm.translatedDescription : nil) ?? effectiveDescription
            if shownText.isEmpty {
                Text(t("暂无详细简介。", "No description available."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text(shownText)
                    .font(.body)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Screenshot Lightbox Sheet

    private var screenshotLightboxSheet: some View {
        let count = effectiveScreenshots.count
        let idx = min(max(0, vm.lightboxIndex ?? 0), max(0, count - 1))
        return VStack(spacing: 12) {
            HStack {
                Text("\(effectiveTitle) · \(idx + 1) / \(count)")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Button(t("关闭", "Close")) {
                    vm.showLightboxSheet = false
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.bordered)
            }

            if count > 0 {
                CachedRemoteImage(url: effectiveScreenshots[idx], contentMode: .fit) {
                    ProgressView()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if count > 1 {
                HStack(spacing: 16) {
                    Button {
                        vm.lightboxIndex = (idx - 1 + count) % count
                    } label: {
                        Label(t("上一张", "Previous"), systemImage: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.leftArrow, modifiers: [])

                    Text("\(idx + 1) / \(count)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)

                    Button {
                        vm.lightboxIndex = (idx + 1) % count
                    } label: {
                        Label(t("下一张", "Next"), systemImage: "chevron.right")
                    }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.rightArrow, modifiers: [])
                }
            }
        }
        .padding(18)
        .frame(minWidth: 720, minHeight: 500)
    }

    // MARK: - Translation & Official API Helpers

    private func fetchOfficialUploadsIfPossible(gameID: Int) {
        guard let apiKey = appState.currentItchAPIKey() else { return }
        let tags = effectiveTags
        let hint = item.engineHint ?? vm.detail?.genre
        Task {
            do {
                let records = try await ItchAPIClient.fetchGameUploads(gameID: gameID, apiKey: apiKey)
                let previews = ItchAPIClient.convertToUploadPreviews(records, tags: tags, engineHint: hint)
                await MainActor.run {
                    if !previews.isEmpty {
                        vm.officialUploads = previews
                        vm.uploadsSourceNote = t(
                            "已通过 itch.io 官方 API 实时读取 \(previews.count) 个构建版本，可直接一键原生下载。",
                            "Loaded \(previews.count) build(s) via official itch.io API — ready for native 1-click download."
                        )
                    }
                }
            } catch {
                let msg = (error as? ItchAPIError)?.localizedDescription(lang) ?? error.localizedDescription
                await MainActor.run {
                    vm.uploadsSourceNote = t(
                        "官方 API 读取失败（\(msg)），已回退至公开页面解析，仍可使用应用内下载。",
                        "API lookup failed (\(msg)). Showing public page entries — use In-App Download to proceed."
                    )
                }
            }
        }
    }

    private func triggerDescriptionTranslation() {
        let text = effectiveDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        vm.translationError = nil
        vm.isTranslating = true

        if appState.translationSettings.engine == .appleNative {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            let srcLocale: Locale.Language? = recognizer.dominantLanguage.map { Locale.Language(identifier: $0.rawValue) }
            let dstLocale = appState.translationSettings.targetLanguageCode.localeLanguage ?? Locale.Language(identifier: "zh-Hans")
            var cfg = TranslationSession.Configuration(source: srcLocale, target: dstLocale)
            cfg.invalidate()
            vm.applePendingText = text
            vm.appleTaskConfig = cfg
        } else {
            Task { await runOnlineDescriptionTranslation(text, fallbackReason: nil) }
        }
    }

    private func runOnlineDescriptionTranslation(_ text: String, fallbackReason: String?) async {
        do {
            let res = try await appState.translateDiscoverDescription(text)
            await MainActor.run {
                vm.translatedDescription = res.text
                let fallbackTag = fallbackReason != nil ? t("（已回退）", " (Fallback)") : ""
                vm.translationMeta = "\(res.engineUsed.localizedShortBadge(lang)) · \(res.elapsedMs) ms\(fallbackTag)"
                vm.translationError = nil
                vm.showingTranslation = true
                vm.isTranslating = false
            }
        } catch {
            await MainActor.run {
                vm.isTranslating = false
                vm.translationError = error.localizedDescription
            }
        }
    }

    // MARK: - Small UI Helpers

    private var authorDisplayString: String? {
        if let authors = vm.detail?.authors, !authors.isEmpty {
            return authors.map(\.name).joined(separator: " · ")
        }
        return item.author
    }

    private func metadataChip(_ label: String, symbol: String, tint: Color) -> some View {
        Label(label, systemImage: symbol)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
            .foregroundStyle(tint == .secondary ? Color.primary : tint)
    }

    private func platformSymbol(_ plat: String) -> String {
        switch plat.lowercased() {
        case "windows": return "desktopcomputer"
        case "macos": return "apple.logo"
        case "linux": return "terminal"
        case "web": return "globe"
        case "android": return "smartphone"
        default: return "square.grid.2x2"
        }
    }

    private func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        f.locale = Locale(identifier: lang == .en ? "en_US" : "zh_CN")
        return f.string(from: date)
    }
}
