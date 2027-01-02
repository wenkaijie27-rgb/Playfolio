import AppKit
import HakuCore
import SwiftUI

private enum DiscoverPlatformFilter: String, CaseIterable, Identifiable {
    case all
    case windows
    case macos
    case web

    var id: String { rawValue }

    func label(_ lang: AppLanguage) -> String {
        switch self {
        case .all: return L10n.t("全部平台", "All Platforms", lang)
        case .windows: return "Windows"
        case .macos: return "macOS"
        case .web: return L10n.t("网页", "Web", lang)
        }
    }
}

private enum DiscoverSortOrder: String, CaseIterable, Identifiable {
    case feedDefault
    case recentlyUpdated
    case newestPublished

    var id: String { rawValue }

    func label(_ lang: AppLanguage) -> String {
        switch self {
        case .feedDefault: return L10n.t("默认顺序", "Default Order", lang)
        case .recentlyUpdated: return L10n.t("最近更新", "Recently Updated", lang)
        case .newestPublished: return L10n.t("最新发布", "Newest Release", lang)
        }
    }
}

@MainActor
private final class DiscoverViewModel: ObservableObject {
    @Published var navigationPath: [DiscoveredGameItem] = []
    @Published var searchQuery: String = ""
    @Published var selectedSourceFilter: String = "all"
    @Published var platformFilter: DiscoverPlatformFilter = .all
    @Published var sortOrder: DiscoverSortOrder = .feedDefault
    @Published var showInstalledOnly: Bool = false
    @Published var activePortalSheet: GameCatalogSource?

    // Online itch.io search state
    @Published var isSearchingOnline = false
    @Published var onlineSearchActiveQuery: String?
    @Published var onlineSearchItems: [DiscoveredGameItem] = []
    @Published var onlineSearchPage: Int = 1
    @Published var onlineSearchHasMore = false
    @Published var onlineSearchError: String?

    // Popovers
    @Published var showDirectURLPopover = false
    @Published var showDownloadsPopover = false
    @Published var showSourcesPopover = false
    @Published var showAddSourceSection = false
    @Published var directURLInput: String = ""
    @Published var directURLDestinationPath: String = ""
    @Published var newSourceName: String = ""
    @Published var newSourceKind: GameSourceKind = .rssFeed
    @Published var newSourceURL: String = ""
    @Published var newSourceTag: String = "Indie"

    private var onlineSearchTask: Task<Void, Never>?

    func performOnlineSearch(query: String, append: Bool, lang: AppLanguage) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        onlineSearchTask?.cancel()
        let nextPage = append ? (onlineSearchPage + 1) : 1
        isSearchingOnline = true
        onlineSearchError = nil
        if !append {
            onlineSearchActiveQuery = trimmed
            onlineSearchItems = []
            onlineSearchHasMore = false
        }

        onlineSearchTask = Task { [weak self] in
            do {
                let page = try await GameSourceParser.searchItchIO(query: trimmed, page: nextPage)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.isSearchingOnline = false
                    self.onlineSearchPage = page.page
                    if append {
                        var seen = Set(self.onlineSearchItems.map { $0.pageURL.absoluteString })
                        let fresh = page.items.filter { seen.insert($0.pageURL.absoluteString).inserted }
                        self.onlineSearchItems.append(contentsOf: fresh)
                        self.onlineSearchHasMore = page.hasMore && !fresh.isEmpty
                    } else {
                        self.onlineSearchItems = page.items
                        self.onlineSearchHasMore = page.hasMore
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.isSearchingOnline = false
                    if let sourceErr = error as? GameSourceError {
                        self.onlineSearchError = sourceErr.localizedDescription(lang)
                    } else {
                        self.onlineSearchError = error.localizedDescription
                    }
                }
            }
        }
    }

    func exitOnlineSearch() {
        onlineSearchTask?.cancel()
        isSearchingOnline = false
        onlineSearchActiveQuery = nil
        onlineSearchItems = []
        onlineSearchPage = 1
        onlineSearchHasMore = false
        onlineSearchError = nil
    }

    deinit {
        onlineSearchTask?.cancel()
    }
}

struct DiscoverGamesView: View {
    @Environment(AppState.self) private var appState
    @StateObject private var vm = DiscoverViewModel()
    @FocusState private var searchFocused: Bool

    private var lang: AppLanguage { appState.settings.appLanguage }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 14)
    ]

    var body: some View {
        NavigationStack(path: $vm.navigationPath) {
            storefrontRootView
                .navigationDestination(for: DiscoveredGameItem.self) { item in
                    DiscoverGameDetailView(item: item)
                }
        }
        .onChange(of: appState.discoverSearchFocusTick) { _, _ in
            searchFocused = true
        }
        .sheet(item: $vm.activePortalSheet) { portal in
            if let portalURL = portal.url {
                InAppDownloadSheet(
                    initialURL: portalURL,
                    gameTitle: portal.name,
                    coverImageURL: nil,
                    initialDestinationPath: appState.effectiveGamesInstallRootURL().path
                )
            }
        }
    }

    private var storefrontRootView: some View {
        let enabledPortals = appState.settings.catalogSources.filter { $0.isEnabled && $0.kind == .webPortal }
        let enabledFeedSources = appState.settings.catalogSources.filter { $0.isEnabled && $0.kind != .webPortal }
        let isOnlineMode = vm.onlineSearchActiveQuery != nil
        let visibleItems = filteredAndSortedItems(isOnlineMode: isOnlineMode)

        return VStack(spacing: 0) {
            topControlBar
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Online search mode banner
                    if let onlineQuery = vm.onlineSearchActiveQuery {
                        onlineSearchHeader(query: onlineQuery, count: visibleItems.count)
                    }

                    // Errors (feed or online search)
                    if isOnlineMode, let err = vm.onlineSearchError {
                        errorBanner(err) {
                            vm.performOnlineSearch(query: onlineQueryFallback, append: false, lang: lang)
                        }
                    } else if !isOnlineMode, let err = appState.sourceFetchError {
                        errorBanner(err) {
                            Task { await appState.refreshEnabledSources() }
                        }
                    }

                    // Filter & sort bar (when we have feed sources or online results)
                    if isOnlineMode || !appState.discoveredItems.isEmpty || !enabledFeedSources.isEmpty {
                        filterAndSortBar(enabledFeedSources: enabledFeedSources, visibleCount: visibleItems.count, isOnlineMode: isOnlineMode)
                    }

                    // Main storefront content
                    if isOnlineMode {
                        onlineSearchBody(visibleItems: visibleItems)
                    } else if appState.isFetchingSources && appState.discoveredItems.isEmpty {
                        loadingStateView(t("正在拉取封面与游戏列表...", "Loading artwork & game catalog..."))
                    } else if !visibleItems.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            LazyVGrid(columns: gridColumns, spacing: 14) {
                                ForEach(visibleItems) { item in
                                    storeGameCard(item)
                                }
                            }

                            if appState.canLoadMoreDiscoverItems && vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                loadMoreFooter(isLoading: appState.isLoadingMoreSources) {
                                    Task { await appState.loadMoreDiscoverItems() }
                                }
                            }
                        }
                    } else if !appState.discoveredItems.isEmpty {
                        noFilterMatchView
                    } else if !enabledFeedSources.isEmpty {
                        enabledSourcesEmptyView(count: enabledFeedSources.count)
                    } else if enabledPortals.isEmpty {
                        zeroSourceOnboardingView
                    }

                    // Enabled web portals strip (cleanly below main grid)
                    if !enabledPortals.isEmpty {
                        webPortalsSection(enabledPortals)
                    }
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .macOSScrollGutter(leading: 20, trailing: 22, top: 14, bottom: 28)
        }
    }

    private var queryOriginFallback: String { vm.onlineSearchActiveQuery ?? vm.searchQuery }
    private var onlineQueryFallback: String { queryOriginFallback }

    // MARK: - Compact Top Control Bar

    private var topControlBar: some View {
        let enabledCount = appState.settings.catalogSources.filter(\.isEnabled).count
        let trimmedQuery = vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        return HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField(
                    t("搜索游戏、作者或标签...", "Search games, authors, tags..."),
                    text: $vm.searchQuery
                )
                .textFieldStyle(.plain)
                .font(.callout)
                .focused($searchFocused)
                .onSubmit {
                    if !trimmedQuery.isEmpty {
                        vm.performOnlineSearch(query: trimmedQuery, append: false, lang: lang)
                    }
                }

                if !vm.searchQuery.isEmpty {
                    Button {
                        vm.searchQuery = ""
                        if vm.onlineSearchActiveQuery != nil {
                            vm.exitOnlineSearch()
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t("清空搜索", "Clear search"))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
            )
            .frame(minWidth: 160, maxWidth: .infinity)

            if !trimmedQuery.isEmpty {
                Button {
                    vm.performOnlineSearch(query: trimmedQuery, append: false, lang: lang)
                } label: {
                    Label(t("全站搜索", "Search itch.io"), systemImage: "globe")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(vm.isSearchingOnline)
            }

            // Download Center Popover
            let activeDLCount = appState.downloadManager.activeTaskCount
            let overallDL = appState.downloadManager.overallActiveProgress
            Button {
                vm.showDirectURLPopover = false
                vm.showSourcesPopover = false
                vm.showDownloadsPopover.toggle()
            } label: {
                HStack(spacing: 4) {
                    if let progress = overallDL {
                        ProgressView(value: progress)
                            .progressViewStyle(.circular)
                            .controlSize(.mini)
                            .frame(width: 13, height: 13)
                    } else {
                        Image(systemName: activeDLCount > 0 ? "arrow.down.circle.fill" : "arrow.down.circle")
                    }
                    Text(t("下载", "Downloads"))
                    if activeDLCount > 0 {
                        Text("\(activeDLCount)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 0.5)
                            .background(Color.accentColor.opacity(0.22), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $vm.showDownloadsPopover, arrowEdge: .bottom) {
                downloadCenterPopover
            }

            // Direct URL Download Popover
            Button {
                vm.showSourcesPopover = false
                vm.showDownloadsPopover = false
                if vm.directURLDestinationPath.isEmpty {
                    vm.directURLDestinationPath = appState.effectiveGamesInstallRootURL().path
                }
                vm.showDirectURLPopover.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "link.badge.plus")
                    Text(t("直链导入", "Direct URL"))
                }
                .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $vm.showDirectURLPopover, arrowEdge: .bottom) {
                directURLPopover
            }

            // Sources Manager Popover (single popover — inline add section, no nested popover)
            Button {
                vm.showDirectURLPopover = false
                vm.showDownloadsPopover = false
                vm.showSourcesPopover.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                    Text(t("游戏源", "Sources"))
                    if enabledCount > 0 {
                        Text("\(enabledCount)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 0.5)
                            .background(Color.accentColor.opacity(0.22), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $vm.showSourcesPopover, arrowEdge: .bottom) {
                sourcesPopover
            }

            // Refresh
            Button {
                if let q = vm.onlineSearchActiveQuery {
                    vm.performOnlineSearch(query: q, append: false, lang: lang)
                } else {
                    Task { await appState.refreshEnabledSources() }
                }
            } label: {
                if appState.isFetchingSources || vm.isSearchingOnline {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(appState.isFetchingSources || vm.isSearchingOnline || (vm.onlineSearchActiveQuery == nil && !appState.settings.catalogSources.contains(where: { $0.isEnabled && $0.kind != .webPortal })))
            .help(t("刷新当前列表", "Refresh current list"))
            .accessibilityLabel(t("刷新列表", "Refresh list"))
        }
    }

    // MARK: - Filter & Sort Bar

    private func filterAndSortBar(enabledFeedSources: [GameCatalogSource], visibleCount: Int, isOnlineMode: Bool) -> some View {
        HStack(spacing: 10) {
            if !isOnlineMode && enabledFeedSources.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        sourceFilterPill(id: "all", title: t("全部", "All"))
                        ForEach(enabledFeedSources) { src in
                            sourceFilterPill(id: src.id, title: src.tag.isEmpty ? src.name : src.tag)
                        }
                    }
                }
            } else {
                Text(t("共 \(visibleCount) 款作品", "\(visibleCount) title(s)"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if !isOnlineMode, let refreshed = appState.lastDiscoverRefreshAt {
                    Text("· \(t("更新于", "Updated")) \(timeText(refreshed))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 8)
            }

            if !isOnlineMode && enabledFeedSources.count > 1 {
                Spacer(minLength: 4)
            }

            Picker(t("平台", "Platform"), selection: $vm.platformFilter) {
                ForEach(DiscoverPlatformFilter.allCases) { p in
                    Text(p.label(lang)).tag(p)
                }
            }
            .pickerStyle(.menu)
            .controlSize(.small)
            .fixedSize()

            if !isOnlineMode {
                let anyInstalled = appState.discoveredItems.contains {
                    DiscoverLibraryMatcher.matchInstalledGame(for: $0, in: appState.games) != nil
                }
                if anyInstalled {
                    Button {
                        vm.showInstalledOnly.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: vm.showInstalledOnly ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 10))
                            Text(t("仅已安装", "Installed"))
                                .font(.caption.weight(vm.showInstalledOnly ? .semibold : .regular))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(vm.showInstalledOnly ? Color.green.opacity(0.20) : Color.primary.opacity(0.055), in: Capsule())
                        .foregroundStyle(vm.showInstalledOnly ? Color.green : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(vm.showInstalledOnly ? .isSelected : [])
                }

                Picker(t("排序", "Sort"), selection: $vm.sortOrder) {
                    ForEach(DiscoverSortOrder.allCases) { s in
                        Text(s.label(lang)).tag(s)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .fixedSize()
            }
        }
    }

    private func sourceFilterPill(id: String, title: String) -> some View {
        let selected = vm.selectedSourceFilter == id
        return Button {
            vm.selectedSourceFilter = id
        } label: {
            HStack(spacing: 4) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 10))
                Text(title)
                    .font(.caption.weight(selected ? .semibold : .regular))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(selected ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.055), in: Capsule())
            .foregroundStyle(selected ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Storefront Artwork Card

    private func storeGameCard(_ item: DiscoveredGameItem) -> some View {
        let installedMatch = DiscoverLibraryMatcher.matchInstalledGame(for: item, in: appState.games)
        let hasUpdate = installedMatch.map { DiscoverLibraryMatcher.hasAvailableUpdate(item: item, installed: $0) } ?? false

        return Button {
            vm.navigationPath.append(item)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                // Cover artwork header
                ZStack(alignment: .top) {
                    CachedRemoteImage(url: item.coverImageURL, contentMode: .fill) {
                        ZStack {
                            LinearGradient(
                                colors: [Color.primary.opacity(0.07), Color.primary.opacity(0.03)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            Image(systemName: "gamecontroller")
                                .font(.system(size: 26))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .frame(height: 146)
                    .frame(maxWidth: .infinity)
                    .clipped()

                    HStack(spacing: 6) {
                        if let price = item.priceText, !price.isEmpty {
                            Text(price == "$0.00" ? t("免费", "Free") : price)
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(.ultraThinMaterial, in: Capsule())
                                .foregroundStyle(price == "$0.00" || price.lowercased().contains("free") ? Color.green : Color.primary)
                        }
                        Spacer()
                        if let hint = item.engineHint, !hint.isEmpty {
                            Text(hint)
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(.ultraThinMaterial, in: Capsule())
                                .foregroundStyle(Color.primary)
                        }
                    }
                    .padding(8)
                }

                // Metadata body
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let author = item.author, !author.isEmpty {
                        Text(author)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if !item.summary.isEmpty {
                        Text(item.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 6) {
                        ForEach(item.platforms.prefix(4), id: \.self) { plat in
                            Image(systemName: platformSymbol(plat))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(DiscoveredGameUploadPreview.localizedPlatformLabel(plat, lang: lang))
                        }
                        if let d = item.displayDate {
                            Text(compactDate(d))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if hasUpdate {
                            Label(t("有更新", "Update"), systemImage: "arrow.up.circle.fill")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.18), in: Capsule())
                                .foregroundStyle(.orange)
                        } else if installedMatch != nil {
                            Label(t("已安装", "Installed"), systemImage: "checkmark.circle.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.green)
                        } else if item.directDownloadURL != nil {
                            Label(t("可直下", "Direct"), systemImage: "arrow.down.circle.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        } else {
                            HStack(spacing: 2) {
                                Text(t("详情", "Details"))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .padding(11)
                .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            }
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - States & Sections

    private var zeroSourceOnboardingView: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.accentColor)
                Text(t("发现免费独立游戏", "Discover Free Indie Games"))
                    .font(.title3.weight(.bold))
                Text(t(
                    "遵循 BYOS 原则，默认不预设连接任何外部源。开启下方任意来源即可自动拉取封面、截图、更新日期与版本信息。",
                    "Zero external sources are enabled by default (BYOS). Toggle any source below to fetch artwork, screenshots, and release details immediately."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 540)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270, maximum: 420), spacing: 10)], spacing: 10) {
                ForEach(appState.settings.catalogSources) { source in
                    HStack(spacing: 10) {
                        HakuToggleSwitch(
                            isOn: Binding(
                                get: { source.isEnabled },
                                set: { _ in appState.toggleCatalogSource(id: source.id) }
                            ),
                            isMini: true
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(source.name)
                                    .font(.callout.weight(.semibold))
                                    .lineLimit(1)
                                Text(source.tag)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Color.accentColor.opacity(0.16), in: Capsule())
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text(source.summary)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 4)
                    }
                    .padding(12)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                    )
                }
            }

            HStack(spacing: 10) {
                Button {
                    vm.showDirectURLPopover = true
                } label: {
                    Label(t("直链 URL 导入...", "Direct URL Import..."), systemImage: "arrow.down.circle")
                }
                .buttonStyle(.bordered)

                Button {
                    vm.showAddSourceSection = true
                    vm.showSourcesPopover = true
                } label: {
                    Label(t("添加自定义 RSS / JSON 源...", "Add Custom RSS / JSON Source..."), systemImage: "plus")
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
        }
        .padding(22)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    private func onlineSearchHeader(query: String, count: Int) -> some View {
        HStack(spacing: 10) {
            Label(
                t("itch.io 全站搜索「\(query)」· \(count) 项", "itch.io Search \"\(query)\" · \(count) result(s)"),
                systemImage: "globe"
            )
            .font(.subheadline.weight(.semibold))
            Spacer()
            Button(t("返回订阅列表", "Back to Feeds")) {
                vm.exitOnlineSearch()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func onlineSearchBody(visibleItems: [DiscoveredGameItem]) -> some View {
        if vm.isSearchingOnline && vm.onlineSearchItems.isEmpty {
            loadingStateView(t("正在检索 itch.io 游戏库...", "Searching itch.io..."))
        } else if !visibleItems.isEmpty {
            VStack(spacing: 14) {
                LazyVGrid(columns: gridColumns, spacing: 14) {
                    ForEach(visibleItems) { item in
                        storeGameCard(item)
                    }
                }
                if vm.onlineSearchHasMore {
                    loadMoreFooter(isLoading: vm.isSearchingOnline) {
                        if let q = vm.onlineSearchActiveQuery {
                            vm.performOnlineSearch(query: q, append: true, lang: lang)
                        }
                    }
                }
            }
        } else if vm.onlineSearchError == nil {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
                Text(t("未找到匹配的游戏", "No matching games found"))
                    .font(.callout.weight(.semibold))
                Button(t("返回订阅列表", "Back to Feeds")) {
                    vm.exitOnlineSearch()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }

    private func webPortalsSection(_ enabledPortals: [GameCatalogSource]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(t("已启用的日文/网页直达站", "Enabled Web Portals"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(t("可在应用内打开并自动接管压缩包下载", "Opens in-app with automatic archive download interception"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(enabledPortals) { portal in
                    if let url = portal.url {
                        HStack(spacing: 8) {
                            Button {
                                vm.activePortalSheet = portal
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "macwindow")
                                        .foregroundStyle(Color.accentColor)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(portal.name)
                                            .font(.callout.weight(.semibold))
                                            .lineLimit(1)
                                        Text("\(portal.tag) · \(t("应用内打开", "In-App"))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 4)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Link(destination: url) {
                                Image(systemName: "arrow.up.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .padding(4)
                            }
                            .help(t("在外部浏览器中打开", "Open in external browser"))
                            .accessibilityLabel(t("在外部浏览器中打开 \(portal.name)", "Open \(portal.name) in browser"))
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
                    }
                }
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    private func loadMoreFooter(isLoading: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Spacer()
            Button(action: action) {
                HStack(spacing: 6) {
                    if isLoading {
                        ProgressView().controlSize(.mini)
                    }
                    Text(isLoading ? t("正在加载更多...", "Loading more...") : t("加载更多", "Load More"))
                }
                .padding(.horizontal, 12)
            }
            .buttonStyle(.bordered)
            .disabled(isLoading)
            Spacer()
        }
        .padding(.vertical, 6)
    }

    private func loadingStateView(_ message: String) -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func errorBanner(_ message: String, retry: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
            Spacer()
            Button(t("重试", "Retry"), action: retry)
                .buttonStyle(.bordered)
                .controlSize(.mini)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private var noFilterMatchView: some View {
        VStack(spacing: 8) {
            Text(t("当前筛选条件下没有结果", "No items match your current filter"))
                .font(.callout.weight(.semibold))
            HStack(spacing: 8) {
                Button(t("重置筛选", "Reset Filters")) {
                    vm.searchQuery = ""
                    vm.selectedSourceFilter = "all"
                    vm.platformFilter = .all
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                let trimmed = vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    Button(t("在 itch.io 全站搜索「\(trimmed)」", "Search itch.io for \"\(trimmed)\"")) {
                        vm.performOnlineSearch(query: trimmed, append: false, lang: lang)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }

    private func enabledSourcesEmptyView(count: Int) -> some View {
        HStack {
            Text(t("已启用 \(count) 个订阅源，暂未加载到作品。", "\(count) source(s) enabled — no items loaded yet."))
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button(t("拉取列表", "Fetch Feeds")) {
                Task { await appState.refreshEnabledSources() }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(16)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Popovers (Flat, Zero Nested Popovers)

    private var downloadCenterPopover: some View {
        let locations = appState.storageLocations()
        let currentDefault = appState.effectiveGamesInstallRootURL().path
        let tasks = appState.downloadManager.tasks

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(t("下载中心", "Download Center"), systemImage: "arrow.down.circle.fill")
                    .font(.headline)
                Spacer()
                if tasks.contains(where: { $0.stage.isTerminal }) {
                    Button(t("清空已完成", "Clear Done")) {
                        appState.downloadManager.clearFinishedTasks()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            // Default install destination bar
            HStack(spacing: 8) {
                Image(systemName: "externaldrive.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                Picker(t("默认安装至", "Default"), selection: Binding(
                    get: { currentDefault },
                    set: { newPath in
                        let builtIn = appState.builtInGamesRootURL().standardizedFileURL.path
                        appState.setDefaultGamesInstallPath(newPath == builtIn ? "" : newPath)
                    }
                )) {
                    ForEach(locations) { loc in
                        let free = loc.formattedFreeSpace.map { " · \($0)" } ?? (loc.isMounted ? "" : " · \(t("离线", "Offline"))")
                        let name = loc.isBuiltInDefault ? t("内置默认", "Built-in") : loc.displayName
                        Text("\(name)\(free)").tag(loc.path)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .labelsHidden()

                Spacer(minLength: 4)

                Button(t("管理...", "Manage...")) {
                    vm.showDownloadsPopover = false
                    appState.openSettings(.general)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .padding(8)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            Divider()

            if tasks.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text(t("当前没有下载任务", "No downloads yet"))
                        .font(.callout.weight(.medium))
                    Text(t("在详情页点击下载或粘贴直链后，会直接写入所选磁盘并显示实时进度。", "Start a download from any game page or paste a direct URL."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(tasks) { task in
                            downloadTaskRow(task)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
        }
        .padding(14)
        .frame(width: 440)
    }

    private func downloadTaskRow(_ task: GameDownloadTaskItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(task.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text(stageLabel(task.stage))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(stageColor(task.stage))
            }

            if case .downloading = task.stage {
                ProgressView(value: task.totalBytes > 0 ? task.progress : nil)
                    .tint(Color.accentColor)
            } else if case .extracting = task.stage {
                ProgressView()
                    .controlSize(.small)
            } else if case .paused = task.stage, task.totalBytes > 0 {
                ProgressView(value: task.progress)
                    .tint(.orange)
            }

            HStack(spacing: 6) {
                if task.bytesReceived > 0 || task.totalBytes > 0 {
                    let recv = ByteCountFormatter.string(fromByteCount: task.bytesReceived, countStyle: .file)
                    let tot = task.totalBytes > 0 ? " / \(ByteCountFormatter.string(fromByteCount: task.totalBytes, countStyle: .file))" : ""
                    Text("\(recv)\(tot)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                if task.bytesPerSecond > 0 {
                    Text("· \(ByteCountFormatter.string(fromByteCount: Int64(task.bytesPerSecond), countStyle: .file))/s")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()

                switch task.stage {
                case .downloading:
                    if task.canResume {
                        Button(t("暂停", "Pause")) { appState.downloadManager.pause(id: task.id) }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                    Button(t("取消", "Cancel")) { appState.downloadManager.cancel(id: task.id) }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(.red)
                case .queued:
                    Button(t("取消", "Cancel")) { appState.downloadManager.cancel(id: task.id) }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(.red)
                case .paused:
                    Button(t("继续", "Resume")) { appState.downloadManager.resume(id: task.id) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    Button(t("取消", "Cancel")) { appState.downloadManager.cancel(id: task.id) }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                case .failed:
                    if task.sourceURL != nil {
                        Button(t("重试", "Retry")) { appState.downloadManager.retry(id: task.id) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                    }
                case .completed(let gameID):
                    if let gameID, let entry = appState.games.first(where: { $0.id == gameID }) {
                        Button(t("启动", "Play")) {
                            vm.showDownloadsPopover = false
                            Task { await appState.launch(entry) }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    }
                case .extracting, .importing, .cancelled:
                    EmptyView()
                }
            }

            if case .paused(let reason) = task.stage, let reason, !reason.isEmpty {
                Text(reason)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            } else if case .failed(let msg) = task.stage {
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
        .padding(9)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func stageLabel(_ stage: GameDownloadStage) -> String {
        switch stage {
        case .queued: return t("排队中", "Queued")
        case .downloading: return t("下载中", "Downloading")
        case .paused: return t("已暂停", "Paused")
        case .extracting: return t("解压中", "Extracting")
        case .importing: return t("识别入库中", "Importing")
        case .completed: return t("已完成 ✓", "Done ✓")
        case .failed: return t("失败", "Failed")
        case .cancelled: return t("已取消", "Cancelled")
        }
    }

    private func stageColor(_ stage: GameDownloadStage) -> Color {
        switch stage {
        case .completed: return .green
        case .failed: return .red
        case .paused: return .orange
        case .downloading, .extracting, .importing: return Color.accentColor
        case .queued, .cancelled: return .secondary
        }
    }

    private var directURLPopover: some View {
        let locations = appState.storageLocations()
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(t("直链 URL 下载并导入", "Direct URL Download & Import"), systemImage: "arrow.down.circle.fill")
                    .font(.headline)
                Spacer()
                Text(".zip / .7z / .rar / .swf / .exe")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }

            Text(t(
                "粘贴公开压缩包或可执行文件直链，任务会直接写入所选磁盘、支持断点续传并自动识别引擎入库。",
                "Paste a direct archive or game file URL. Writes directly to your selected drive with resumable downloads and auto engine detection."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text(t("安装至：", "Install to:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("", selection: $vm.directURLDestinationPath) {
                    ForEach(locations) { loc in
                        let free = loc.formattedFreeSpace.map { " · \($0)" } ?? ""
                        let name = loc.isBuiltInDefault ? t("内置默认", "Built-in Default") : loc.displayName
                        Text("\(name)\(free)").tag(loc.path)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                TextField("https://example.com/my-indie-game.zip", text: $vm.directURLInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))

                Button {
                    let target = vm.directURLDestinationPath.isEmpty ? nil : vm.directURLDestinationPath
                    appState.downloadAndImportDirectURL(vm.directURLInput, destinationRootPath: target)
                    vm.directURLInput = ""
                    vm.showDirectURLPopover = false
                    vm.showDownloadsPopover = true
                } label: {
                    Text(t("加入队列", "Queue"))
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.directURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .frame(width: 440)
    }

    private var sourcesPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(t("游戏源 (BYOS)", "Game Sources (BYOS)"), systemImage: "dot.radiowaves.left.and.right")
                    .font(.headline)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        vm.showAddSourceSection.toggle()
                    }
                } label: {
                    Label(vm.showAddSourceSection ? t("收起添加", "Hide Form") : t("添加自定义源", "Add Source"), systemImage: vm.showAddSourceSection ? "chevron.up" : "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(appState.settings.catalogSources) { source in
                        HStack(spacing: 8) {
                            HakuToggleSwitch(
                                isOn: Binding(
                                    get: { source.isEnabled },
                                    set: { _ in appState.toggleCatalogSource(id: source.id) }
                                ),
                                isMini: true
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 5) {
                                    Text(source.name)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Text(source.tag)
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                                }
                                Text(source.kind.displayName(lang))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            if !source.isBuiltInPreset {
                                Button {
                                    appState.removeCatalogSource(id: source.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(t("删除源", "Remove source"))
                            }
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
                    }
                }
            }
            .frame(maxHeight: 270)

            Divider()

            HStack(spacing: 8) {
                Image(systemName: appState.hasStoredItchAPIKey ? "checkmark.circle.fill" : "key")
                    .font(.caption)
                    .foregroundStyle(appState.hasStoredItchAPIKey ? .green : .secondary)
                Text(appState.itchConnectedProfile.map { t("itch.io：\($0.label)", "itch.io: \($0.label)") }
                    ?? (appState.hasStoredItchAPIKey ? t("itch.io API Key 已配置", "itch.io API Key Saved") : t("itch.io 免登录模式（应用内接管下载）", "itch.io Guest Mode (in-app download)")))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button(t("账号设置...", "Account...")) {
                    vm.showSourcesPopover = false
                    appState.openSettings(.general)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if vm.showAddSourceSection {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(t("添加自定义 RSS / JSON 源", "Add Custom RSS / JSON Source"))
                        .font(.subheadline.weight(.semibold))
                    TextField(t("源名称（可选）", "Source Name"), text: $vm.newSourceName)
                        .textFieldStyle(.roundedBorder)
                    Picker(t("源类型", "Type"), selection: $vm.newSourceKind) {
                        ForEach(GameSourceKind.allCases) { kind in
                            Text(kind.displayName(lang)).tag(kind)
                        }
                    }
                    TextField(
                        vm.newSourceKind == .githubReleases
                            ? "owner/repo \(t("或", "or")) https://github.com/owner/repo"
                            : "https://itch.io/games/free/tag-rpgmaker.xml",
                        text: $vm.newSourceURL
                    )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                    TextField(t("标签（如：RPG Maker / VN）", "Tag"), text: $vm.newSourceTag)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Spacer()
                        Button(t("添加并启用", "Add & Enable")) {
                            appState.addCustomCatalogSource(
                                name: vm.newSourceName,
                                kind: vm.newSourceKind,
                                urlString: vm.newSourceURL,
                                tag: vm.newSourceTag
                            )
                            vm.newSourceName = ""
                            vm.newSourceURL = ""
                            vm.showAddSourceSection = false
                            Task { await appState.refreshEnabledSources() }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(vm.newSourceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 390)
    }

    // MARK: - Filtering & Sorting

    private func filteredAndSortedItems(isOnlineMode: Bool) -> [DiscoveredGameItem] {
        var list = isOnlineMode ? vm.onlineSearchItems : appState.discoveredItems

        if !isOnlineMode && vm.selectedSourceFilter != "all" {
            list = list.filter { $0.sourceID == vm.selectedSourceFilter }
        }

        switch vm.platformFilter {
        case .all:
            break
        case .windows:
            list = list.filter { $0.platforms.contains("windows") }
        case .macos:
            list = list.filter { $0.platforms.contains("macos") }
        case .web:
            list = list.filter { $0.platforms.contains("web") }
        }

        if !isOnlineMode && vm.showInstalledOnly {
            list = list.filter { DiscoverLibraryMatcher.matchInstalledGame(for: $0, in: appState.games) != nil }
        }

        if !isOnlineMode {
            let q = vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !q.isEmpty {
                list = list.filter { item in
                    item.title.lowercased().contains(q)
                        || item.summary.lowercased().contains(q)
                        || (item.author?.lowercased().contains(q) ?? false)
                        || (item.genre?.lowercased().contains(q) ?? false)
                        || item.tags.contains(where: { $0.lowercased().contains(q) })
                }
            }

            switch vm.sortOrder {
            case .feedDefault:
                break
            case .recentlyUpdated:
                list.sort { ($0.updatedAtDate ?? $0.publishedAtDate ?? .distantPast) > ($1.updatedAtDate ?? $1.publishedAtDate ?? .distantPast) }
            case .newestPublished:
                list.sort { ($0.publishedAtDate ?? .distantPast) > ($1.publishedAtDate ?? .distantPast) }
            }
        }

        return list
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

    private func compactDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}
