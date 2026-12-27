import SwiftUI

public enum PrismTab: String, Hashable, CaseIterable, Sendable {
    case live
    case movies
    case series
    case archive
    case search
}

public struct MainTabView<ArchiveContent: View, SearchContent: View>: View {
    @Binding private var selectedTab: PrismTab
    @Bindable private var catalogVM: ChannelListViewModel
    @Bindable private var epgVM: EPGViewModel

    private let onPlayChannel: (StreamItem, [StreamItem], ChannelEPGPair?) -> Void
    private let onOpenMovieDetail: (StreamItem) -> Void
    private let onPlayMovie: (StreamItem, Double) -> Void
    private let onResumeMovieRecord: (WatchProgressRecord) -> Void
    private let onOpenSeriesDetail: (SeriesSummary) -> Void
    private let onResumeEpisodeRecord: (WatchProgressRecord) -> Void
    private let onOpenSettings: () -> Void
    private let archiveContent: () -> ArchiveContent
    private let searchContent: () -> SearchContent

    public init(
        selectedTab: Binding<PrismTab>,
        catalogVM: ChannelListViewModel,
        epgVM: EPGViewModel,
        onPlayChannel: @escaping (StreamItem, [StreamItem], ChannelEPGPair?) -> Void,
        onOpenMovieDetail: @escaping (StreamItem) -> Void,
        onPlayMovie: @escaping (StreamItem, Double) -> Void,
        onResumeMovieRecord: @escaping (WatchProgressRecord) -> Void,
        onOpenSeriesDetail: @escaping (SeriesSummary) -> Void,
        onResumeEpisodeRecord: @escaping (WatchProgressRecord) -> Void,
        onOpenSettings: @escaping () -> Void,
        @ViewBuilder archiveContent: @escaping () -> ArchiveContent,
        @ViewBuilder searchContent: @escaping () -> SearchContent
    ) {
        self._selectedTab = selectedTab
        self.catalogVM = catalogVM
        self.epgVM = epgVM
        self.onPlayChannel = onPlayChannel
        self.onOpenMovieDetail = onOpenMovieDetail
        self.onPlayMovie = onPlayMovie
        self.onResumeMovieRecord = onResumeMovieRecord
        self.onOpenSeriesDetail = onOpenSeriesDetail
        self.onResumeEpisodeRecord = onResumeEpisodeRecord
        self.onOpenSettings = onOpenSettings
        self.archiveContent = archiveContent
        self.searchContent = searchContent
    }

    public var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            nativeLiquidGlassTabView
        } else {
            floatingGlassDockShell
        }
        #else
        floatingGlassDockShell
        #endif
    }

    // MARK: - iOS 26 Native Liquid Glass TabView

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var nativeLiquidGlassTabView: some View {
        TabView(selection: $selectedTab) {
            Tab("Canlı", systemImage: "tv", value: PrismTab.live) {
                LiveTVView(
                    viewModel: catalogVM,
                    epgViewModel: epgVM,
                    onPlayChannel: onPlayChannel,
                    onOpenSettings: onOpenSettings
                )
            }

            Tab("Filmler", systemImage: "film", value: PrismTab.movies) {
                MoviesView(
                    viewModel: catalogVM,
                    onOpenDetail: onOpenMovieDetail,
                    onPlayMovie: onPlayMovie,
                    onResumeMovieRecord: onResumeMovieRecord,
                    onOpenSettings: onOpenSettings
                )
            }

            Tab("Diziler", systemImage: "square.stack.3d.up", value: PrismTab.series) {
                SeriesView(
                    viewModel: catalogVM,
                    onOpenSeriesDetail: onOpenSeriesDetail,
                    onResumeEpisodeRecord: onResumeEpisodeRecord,
                    onOpenSettings: onOpenSettings
                )
            }

            Tab("Arşiv", systemImage: "arrow.down.circle", value: PrismTab.archive) {
                archiveContent()
            }

            Tab("Ara", systemImage: "magnifyingglass", value: PrismTab.search, role: .search) {
                searchContent()
            }
        }
        .tint(PrismColors.primaryAccent)
        .tabBarMinimizeBehavior(.onScrollDown)
        .preferredColorScheme(.dark)
    }
    #endif

    // MARK: - iOS 17–25 Liquid Glass Floating Pill Dock + Detached Search Lens

    private var floatingGlassDockShell: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case .live:
                    LiveTVView(
                        viewModel: catalogVM,
                        epgViewModel: epgVM,
                        onPlayChannel: onPlayChannel,
                        onOpenSettings: onOpenSettings
                    )
                case .movies:
                    MoviesView(
                        viewModel: catalogVM,
                        onOpenDetail: onOpenMovieDetail,
                        onPlayMovie: onPlayMovie,
                        onResumeMovieRecord: onResumeMovieRecord,
                        onOpenSettings: onOpenSettings
                    )
                case .series:
                    SeriesView(
                        viewModel: catalogVM,
                        onOpenSeriesDetail: onOpenSeriesDetail,
                        onResumeEpisodeRecord: onResumeEpisodeRecord,
                        onOpenSettings: onOpenSettings
                    )
                case .archive:
                    archiveContent()
                case .search:
                    searchContent()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            PrismGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 2) {
                        dockTabItem(.live, title: "Canlı", icon: "tv", activeIcon: "tv.fill")
                        dockTabItem(.movies, title: "Filmler", icon: "film", activeIcon: "film.fill")
                        dockTabItem(.series, title: "Diziler", icon: "square.stack.3d.up", activeIcon: "square.stack.3d.up.fill")
                        dockTabItem(.archive, title: "Arşiv", icon: "arrow.down.circle", activeIcon: "arrow.down.circle.fill")
                    }
                    .padding(5)
                    .prismGlass(in: Capsule(), interactive: true)

                    Button {
                        withAnimation(PrismMotion.surfaceSpring) {
                            selectedTab = .search
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(selectedTab == .search ? PrismColors.primaryAccent : PrismColors.textPrimary)
                            .frame(width: 54, height: 54)
                            .prismGlass(in: Circle(), interactive: true)
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                    .accessibilityLabel("Ara")
                    .accessibilityIdentifier("tab_search")
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
                .padding(.bottom, 10)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func dockTabItem(_ tab: PrismTab, title: String, icon: String, activeIcon: String) -> some View {
        let isActive = selectedTab == tab
        return Button {
            withAnimation(PrismMotion.surfaceSpring) {
                selectedTab = tab
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: isActive ? activeIcon : icon)
                    .font(.system(size: 16, weight: .medium))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(isActive ? PrismColors.textPrimary : PrismColors.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background {
                if isActive {
                    Capsule().fill(Color.white.opacity(0.14))
                }
            }
        }
        .buttonStyle(PrismScaleButtonStyle())
        .accessibilityIdentifier("tab_\(tab.rawValue)")
    }
}
