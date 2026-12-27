import SwiftData
import SwiftUI
#if os(iOS)
import UIKit

@MainActor
final class PrismAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        BackgroundSessionRegistry.shared.storeCompletionHandler(completionHandler, for: identifier)
    }
}
#endif

public enum PrismRoute: Hashable {
    case movieDetail(StreamItem)
    case seriesDetail(SeriesSummary)
    case actorFilmography(TMDBCastMember)
    case settings
}

@MainActor
@Observable
final class AppContainer {
    let modelContainer: ModelContainer
    let catalogStore: CatalogStore
    let repository: PlaylistRepository
    let downloadManager: OfflineDownloadManager
    let networkMonitor: NetworkMonitor

    let playlistVM: PlaylistViewModel
    let channelListVM: ChannelListViewModel
    let epgVM: EPGViewModel
    let archiveVM: ArchiveViewModel
    let playerVM: PlayerViewModel
    let backupService: BackupService
    let notificationService: LocalNotificationService
    let recoveryWarning: String?
    let isUITesting: Bool

    static var isUITestingLaunch: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-UITesting")
        #else
        return false
        #endif
    }

    init() {
        let uiTesting = Self.isUITestingLaunch
        self.isUITesting = uiTesting

        let schema = Schema([
            PlaylistSource.self,
            FavoriteRecord.self,
            WatchProgressRecord.self,
            OfflineDownloadRecord.self
        ])

        var warnings: [String] = []
        let resolvedModelContainer: ModelContainer
        if uiTesting {
            let memoryConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            resolvedModelContainer = (try? ModelContainer(for: schema, configurations: [memoryConfig]))
                ?? {
                    let emergencyURL = FileManager.default.temporaryDirectory
                        .appendingPathComponent("prism_uitest_\(UUID().uuidString).store")
                    let emergencyConfig = ModelConfiguration(schema: schema, url: emergencyURL)
                    return try! ModelContainer(for: schema, configurations: [emergencyConfig])
                }()
        } else {
            let persistentConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            if let diskContainer = try? ModelContainer(for: schema, configurations: [persistentConfig]) {
                resolvedModelContainer = diskContainer
            } else {
                warnings.append("Kalıcı ayar veritabanı kurtarılamadı; geçici bellek modu aktif.")
                let memoryConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                resolvedModelContainer = (try? ModelContainer(for: schema, configurations: [memoryConfig]))
                    ?? {
                        let emergencyURL = FileManager.default.temporaryDirectory
                            .appendingPathComponent("prism_emergency_\(UUID().uuidString).store")
                        let emergencyConfig = ModelConfiguration(schema: schema, url: emergencyURL)
                        return try! ModelContainer(for: schema, configurations: [emergencyConfig])
                    }()
            }
        }

        let resolvedCatalogStore: CatalogStore
        if uiTesting {
            let tempDB = FileManager.default.temporaryDirectory
                .appendingPathComponent("prism_uitest_\(UUID().uuidString).sqlite3")
            resolvedCatalogStore = (try? CatalogStore(databaseURL: tempDB))
                ?? Self.openOrRecoverCatalogStore(warnings: &warnings)
        } else {
            resolvedCatalogStore = Self.openOrRecoverCatalogStore(warnings: &warnings)
        }

        self.modelContainer = resolvedModelContainer
        self.catalogStore = resolvedCatalogStore
        self.recoveryWarning = warnings.isEmpty ? nil : warnings.joined(separator: "\n")

        let context = resolvedModelContainer.mainContext
        #if DEBUG
        if uiTesting {
            let demoSource = PlaylistSource(
                id: MockData.sourceID,
                name: "Ev IPTV",
                sourceType: .xtreamCodes,
                xtreamHost: "tv.example.invalid",
                xtreamUsername: "demo",
                isActive: true,
                lastSyncedAt: Date().addingTimeInterval(-720),
                liveCount: MockData.liveChannels.count,
                movieCount: MockData.movies.count,
                seriesCount: MockData.seriesList.count
            )
            context.insert(demoSource)
            let demoProgressRecords: [WatchProgressRecord] = [
                WatchProgressRecord(
                    streamID: "mock-movie-interstellar",
                    sourceID: MockData.sourceID,
                    kind: .movie,
                    title: "Interstellar",
                    posterURLString: "prismpreview://still_interstellar.jpg",
                    positionSeconds: 7260,
                    durationSeconds: 10140
                ),
                WatchProgressRecord(
                    streamID: "mock-movie-oppenheimer",
                    sourceID: MockData.sourceID,
                    kind: .movie,
                    title: "Oppenheimer",
                    posterURLString: "prismpreview://still_oppenheimer.jpg",
                    positionSeconds: 6900,
                    durationSeconds: 10800
                ),
                WatchProgressRecord(
                    streamID: "mock-series-severance-s2e5",
                    sourceID: MockData.sourceID,
                    kind: .series,
                    seriesKey: "\(MockData.sourceID)_ser_severance",
                    seasonNumber: 2,
                    episodeNumber: 5,
                    title: "Trojan's Horse · Severance",
                    posterURLString: "prismpreview://ep_severance_s2b5.jpg",
                    positionSeconds: 1500,
                    durationSeconds: 2940
                ),
                WatchProgressRecord(
                    streamID: "mock-series-shogun-s1e4",
                    sourceID: MockData.sourceID,
                    kind: .series,
                    seriesKey: "\(MockData.sourceID)_ser_shogun",
                    seasonNumber: 1,
                    episodeNumber: 4,
                    title: "Sekiz Katlı Çit · Shōgun",
                    posterURLString: "prismpreview://ep_shogun_s1b4.jpg",
                    positionSeconds: 1200,
                    durationSeconds: 3060
                )
            ]
            for progress in demoProgressRecords {
                context.insert(progress)
            }
            let demoDownloads: [OfflineDownloadRecord] = [
                OfflineDownloadRecord(
                    streamID: "mock-movie-oppenheimer",
                    sourceID: MockData.sourceID,
                    kind: .movie,
                    title: "Oppenheimer",
                    sourceURLString: "https://example.invalid/movie/oppenheimer.mkv",
                    posterURLString: "prismpreview://still_oppenheimer.jpg",
                    fileSizeBytes: 2_800_000_000,
                    progress: 0.64,
                    state: .downloading
                ),
                OfflineDownloadRecord(
                    streamID: "mock-movie-dune2",
                    sourceID: MockData.sourceID,
                    kind: .movie,
                    title: "Dune: Çöl Gezegeni Bölüm İki",
                    sourceURLString: "https://example.invalid/movie/dune2.mkv",
                    posterURLString: "prismpreview://poster_dune2.jpg",
                    localRelativePath: "mock_dune2.mkv",
                    fileSizeBytes: 4_820_000_000,
                    progress: 1.0,
                    state: .completed
                ),
                OfflineDownloadRecord(
                    streamID: "mock-movie-interstellar",
                    sourceID: MockData.sourceID,
                    kind: .movie,
                    title: "Interstellar",
                    sourceURLString: "https://example.invalid/movie/interstellar.mkv",
                    posterURLString: "prismpreview://poster_interstellar.jpg",
                    localRelativePath: "mock_interstellar.mkv",
                    fileSizeBytes: 3_650_000_000,
                    progress: 1.0,
                    state: .completed
                ),
                OfflineDownloadRecord(
                    streamID: "mock-movie-br2049",
                    sourceID: MockData.sourceID,
                    kind: .movie,
                    title: "Blade Runner 2049",
                    sourceURLString: "https://example.invalid/movie/br2049.mkv",
                    posterURLString: "prismpreview://poster_bladerunner2049.jpg",
                    localRelativePath: "mock_br2049.mkv",
                    fileSizeBytes: 4_120_000_000,
                    progress: 1.0,
                    state: .completed
                ),
                OfflineDownloadRecord(
                    streamID: "mock-series-severance-s2e4",
                    sourceID: MockData.sourceID,
                    kind: .series,
                    seriesKey: "\(MockData.sourceID)_ser_severance",
                    seasonNumber: 2,
                    episodeNumber: 4,
                    title: "Severance — 4. Bölüm: Woe's Hollow",
                    sourceURLString: "https://example.invalid/series/severance_s02e04.mkv",
                    posterURLString: "prismpreview://poster_severance.jpg",
                    localRelativePath: "mock_sev_s2e4.mkv",
                    fileSizeBytes: 2_050_000_000,
                    progress: 1.0,
                    state: .completed
                ),
                OfflineDownloadRecord(
                    streamID: "mock-series-severance-s2e5",
                    sourceID: MockData.sourceID,
                    kind: .series,
                    seriesKey: "\(MockData.sourceID)_ser_severance",
                    seasonNumber: 2,
                    episodeNumber: 5,
                    title: "Severance — 5. Bölüm: Trojan's Horse",
                    sourceURLString: "https://example.invalid/series/severance_s02e05.mkv",
                    posterURLString: "prismpreview://poster_severance.jpg",
                    localRelativePath: "mock_sev_s2e5.mkv",
                    fileSizeBytes: 2_050_000_000,
                    progress: 1.0,
                    state: .completed
                ),
                OfflineDownloadRecord(
                    streamID: "mock-series-silo-s2e1",
                    sourceID: MockData.sourceID,
                    kind: .series,
                    seriesKey: "\(MockData.sourceID)_ser_silo",
                    seasonNumber: 2,
                    episodeNumber: 1,
                    title: "Silo — 1. Bölüm: The Engineer",
                    sourceURLString: "https://example.invalid/series/silo_s02e01.mkv",
                    posterURLString: "prismpreview://series_silo.jpg",
                    localRelativePath: "mock_silo_s2e1.mkv",
                    fileSizeBytes: 1_200_000_000,
                    progress: 1.0,
                    state: .completed
                )
            ]
            for download in demoDownloads {
                context.insert(download)
            }
            try? context.save()
        }
        #endif

        let notifService = LocalNotificationService()
        let monitor = NetworkMonitor()
        let dlManager = OfflineDownloadManager(modelContext: context, notificationService: notifService)
        let repo = PlaylistRepository(modelContext: context, catalogStore: resolvedCatalogStore, downloadManager: dlManager)
        let backupSvc = BackupService(modelContext: context)

        self.networkMonitor = monitor
        self.notificationService = notifService
        self.repository = repo
        self.downloadManager = dlManager
        self.backupService = backupSvc
        self.playlistVM = PlaylistViewModel(repository: repo, backupService: backupSvc)
        self.channelListVM = ChannelListViewModel(repository: repo)
        self.epgVM = EPGViewModel(repository: repo)
        self.archiveVM = ArchiveViewModel(downloadManager: dlManager)
        #if DEBUG
        let playerEngine: (any PlayerEngineProtocol)? = uiTesting ? MockPlayerEngine() : nil
        #else
        let playerEngine: (any PlayerEngineProtocol)? = nil
        #endif
        self.playerVM = PlayerViewModel(
            engine: playerEngine,
            repository: repo,
            downloadManager: dlManager,
            networkMonitor: monitor
        )
    }

    func seedMockCatalogIfNeeded() async {
        #if DEBUG
        guard isUITesting else { return }
        try? await catalogStore.replaceCatalog(sourceID: MockData.sourceID, items: MockData.allCatalogItems)
        try? await catalogStore.replaceEPG(MockData.epgProgramsByChannel, sourceID: MockData.sourceID)
        #endif
    }

    private static func openOrRecoverCatalogStore(warnings: inout [String]) -> CatalogStore {
        if let store = try? CatalogStore() {
            return store
        }

        // Move corrupted SQLite files aside (.bak) so the app recovers gracefully on launch.
        if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let folder = appSupport.appendingPathComponent("PrismTV", isDirectory: true)
            let dbBase = folder.appendingPathComponent("prism_catalog.sqlite3")
            let suffix = Int(Date().timeIntervalSince1970)
            for ext in ["", "-wal", "-shm"] {
                let target = URL(fileURLWithPath: dbBase.path + ext)
                if FileManager.default.fileExists(atPath: target.path) {
                    let backup = URL(fileURLWithPath: "\(dbBase.path).bak.\(suffix)\(ext)")
                    try? FileManager.default.moveItem(at: target, to: backup)
                }
            }
        }

        if let recoveredStore = try? CatalogStore() {
            warnings.append("Katalog veritabanı sıfırlandı (eski dosya .bak olarak saklandı).")
            return recoveredStore
        }

        let tempDB = FileManager.default.temporaryDirectory
            .appendingPathComponent("prism_catalog_recovery_\(UUID().uuidString).sqlite3")
        return try! CatalogStore(databaseURL: tempDB)
    }

    func resumeMovieFromProgress(_ record: WatchProgressRecord) async {
        if let loadedMatch = channelListVM.movies.first(where: { $0.id == record.streamID }) {
            playerVM.open(item: loadedMatch, startTimeSeconds: record.positionSeconds)
            return
        }
        if let stream = try? await catalogStore.fetchStream(id: record.streamID) {
            playerVM.open(item: stream, startTimeSeconds: record.positionSeconds)
        }
    }

    func resolveSeriesSummary(from item: StreamItem) async -> SeriesSummary {
        if let sk = item.seriesKey {
            if let match = channelListVM.seriesList.first(where: { $0.id == sk }) {
                return match
            }
            if let fetched = try? await repository.fetchSeriesSummaries(sourceID: item.sourceID, seriesKeys: [sk]).first {
                return fetched
            }
        }
        return SeriesSummary(
            id: item.seriesKey ?? item.id,
            title: item.cleanTitle,
            groupTitle: item.cleanGroupTitle,
            posterURL: item.logoURL,
            backdropURL: item.backdropURL,
            seasonCount: max(1, item.seasonNumber ?? 1),
            episodeCount: 1,
            year: item.year,
            rating: item.rating,
            synopsis: item.synopsis,
            platformTag: item.cleanGroupTitle
        )
    }

    func resumeEpisodeFromProgress(_ record: WatchProgressRecord) async {
        guard let sourceID = channelListVM.activeSourceID else { return }
        if let sKey = record.seriesKey {
            var summary = channelListVM.seriesList.first(where: { $0.id == sKey })
            if summary == nil {
                summary = try? await repository.fetchSeriesSummaries(sourceID: sourceID, seriesKeys: [sKey]).first
            }
            if let summary,
               let episodes = try? await repository.fetchEpisodes(sourceID: sourceID, seriesKey: sKey),
               let ep = episodes.first(where: { $0.id == record.streamID }) ?? episodes.first {
                playerVM.openEpisode(
                    ep,
                    inSeries: summary,
                    sourceID: sourceID,
                    allEpisodes: episodes,
                    startTimeSeconds: record.positionSeconds
                )
                return
            }
        }
        if let stream = try? await catalogStore.fetchStream(id: record.streamID) {
            playerVM.open(item: stream, startTimeSeconds: record.positionSeconds)
        }
    }

    func playOfflineStream(streamID: String) async {
        let resumeSec = repository.watchProgressPosition(streamID: streamID)
        let record = downloadManager.fetchRecord(streamID: streamID)

        if let sKey = record?.seriesKey, let sourceID = record?.sourceID {
            var summary = channelListVM.seriesList.first(where: { $0.id == sKey })
            if summary == nil {
                summary = try? await repository.fetchSeriesSummaries(sourceID: sourceID, seriesKeys: [sKey]).first
            }
            if let summary,
               let episodes = try? await repository.fetchEpisodes(sourceID: sourceID, seriesKey: sKey),
               let ep = episodes.first(where: { $0.id == streamID }) {
                playerVM.openEpisode(
                    ep,
                    inSeries: summary,
                    sourceID: sourceID,
                    allEpisodes: episodes,
                    startTimeSeconds: resumeSec
                )
                return
            }
        }

        if let stream = try? await catalogStore.fetchStream(id: streamID) {
            playerVM.open(item: stream, startTimeSeconds: resumeSec)
            return
        }
        guard let record,
              let localURL = downloadManager.localPlayableURL(streamID: streamID) else { return }
        let offlineItem = StreamItem(
            id: record.streamID,
            sourceID: record.sourceID,
            kind: record.kind,
            name: record.title,
            cleanTitle: record.title,
            groupTitle: "İndirilenler",
            cleanGroupTitle: "İndirilenler",
            streamURL: localURL.absoluteString,
            logoURL: record.posterURLString,
            containerFormat: StreamContainerFormat.detect(from: localURL.absoluteString),
            seriesKey: record.seriesKey,
            seasonNumber: record.seasonNumber,
            episodeNumber: record.episodeNumber
        )
        playerVM.open(item: offlineItem, startTimeSeconds: resumeSec)
    }
}

@main
public struct PrismTVApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(PrismAppDelegate.self) private var appDelegate
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("prism_child_lock") private var childLockEnabled: Bool = false

    @State private var container = AppContainer()
    @State private var showSplash = true
    @State private var isBiometricUnlocked = false
    @State private var authService = BiometricAuthService()
    @State private var selectedTab: PrismTab = .live
    @State private var navPath = NavigationPath()
    @State private var showOfflineBanner = false
    @State private var didApplyOfflineRoute = false
    @State private var didResolveInitialOfflineRoute = false
    @State private var userDidChangeTabManually = false
    @State private var activeRecoveryWarning: String? = nil

    public init() {
        if AppContainer.isUITestingLaunch {
            _showSplash = State(initialValue: false)
            _isBiometricUnlocked = State(initialValue: true)
        }
    }

    public var body: some Scene {
        WindowGroup {
            ZStack {
                PrismColors.oledBlack
                    .ignoresSafeArea()

                if showSplash {
                    LaunchSplashView {
                        withAnimation(PrismMotion.surfaceSpring) {
                            showSplash = false
                        }
                    }
                    .transition(.opacity)
                } else if childLockEnabled && !isBiometricUnlocked {
                    biometricLockScreen
                        .transition(.opacity)
                } else if !container.playlistVM.hasConfiguredSource {
                    OnboardingView(viewModel: container.playlistVM) {
                        Task {
                            await container.channelListVM.loadForActiveSource()
                        }
                    }
                    .transition(.opacity)
                } else {
                    mainNavigationShell
                        .transition(.opacity)
                }
            }
            .preferredColorScheme(.dark)
            .modelContainer(container.modelContainer)
            .onChange(of: container.playlistVM.hasConfiguredSource) { _, hasSource in
                if !hasSource {
                    navPath = NavigationPath()
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background && childLockEnabled {
                    isBiometricUnlocked = false
                }
            }
            .onChange(of: selectedTab) { _, _ in
                if !didApplyOfflineRoute || selectedTab != .archive {
                    userDidChangeTabManually = true
                }
            }
            .onChange(of: container.networkMonitor.hasReceivedInitialPath) { _, received in
                guard received, !didResolveInitialOfflineRoute else { return }
                didResolveInitialOfflineRoute = true
                if !container.networkMonitor.isConnected && !userDidChangeTabManually {
                    let completedDownloads = container.downloadManager.storageBreakdown().completedCount
                    if completedDownloads > 0 {
                        selectedTab = .archive
                        showOfflineBanner = true
                        didApplyOfflineRoute = true
                    }
                }
            }
            .onChange(of: container.networkMonitor.isConnected) { _, isConnected in
                if !isConnected {
                    if container.downloadManager.storageBreakdown().completedCount > 0 {
                        showOfflineBanner = true
                    }
                } else {
                    showOfflineBanner = false
                    if didApplyOfflineRoute && container.playlistVM.hasConfiguredSource && container.channelListVM.liveChannels.isEmpty {
                        didApplyOfflineRoute = false
                        Task {
                            await container.channelListVM.loadForActiveSource()
                        }
                    }
                }
            }
            .task {
                if container.isUITesting {
                    await container.seedMockCatalogIfNeeded()
                    await container.channelListVM.loadForActiveSource()
                    return
                }
                if let warning = container.recoveryWarning, !warning.isEmpty {
                    activeRecoveryWarning = warning
                }
                container.backupService.performAutoBackupIfNeeded(force: false)
                let completedDownloads = container.downloadManager.storageBreakdown().completedCount
                if container.networkMonitor.hasReceivedInitialPath && !container.networkMonitor.isConnected && completedDownloads > 0 {
                    didResolveInitialOfflineRoute = true
                    if !userDidChangeTabManually {
                        selectedTab = .archive
                        showOfflineBanner = true
                        didApplyOfflineRoute = true
                    }
                } else if container.playlistVM.hasConfiguredSource {
                    await container.channelListVM.loadForActiveSource()
                }
            }
            .alert("Veritabanı Kurtarma", isPresented: Binding(
                get: { activeRecoveryWarning != nil },
                set: { if !$0 { activeRecoveryWarning = nil } }
            )) {
                Button("Tamam", role: .cancel) {}
            } message: {
                Text(activeRecoveryWarning ?? "")
            }
            .overlay(alignment: .top) {
                if showOfflineBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi.slash")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(PrismColors.editorialAmber)
                        Text("Çevrimdışı Mod — İndirilenleriniz hazır")
                            .font(PrismTypography.labelSmall)
                            .foregroundStyle(PrismColors.textPrimary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .prismGlass(in: Capsule(), interactive: false)
                    .padding(.top, 52)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
            }
            .fullScreenCover(
                isPresented: Binding(
                    get: { container.playerVM.isPresented },
                    set: { presented in
                        if !presented && container.playerVM.isPresented {
                            container.playerVM.close()
                            container.channelListVM.refreshPersonalShelves()
                            NotificationCenter.default.post(name: .prismPlaybackDidFinish, object: nil)
                        }
                    }
                )
            ) {
                PlayerOverlayView(viewModel: container.playerVM)
            }
        }
    }

    private var biometricLockScreen: some View {
        VStack(spacing: 20) {
            Image("PrismBrandMark")
                .resizable()
                .scaledToFit()
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Text("PrismTV Kilitli")
                .font(PrismTypography.headlineMedium)
                .foregroundStyle(PrismColors.textPrimary)

            Text("Devam etmek için \(authService.biometryDisplayName) ile doğrulayın.")
                .font(PrismTypography.bodyMedium)
                .foregroundStyle(PrismColors.textSecondary)
                .multilineTextAlignment(.center)

            Button {
                Task {
                    isBiometricUnlocked = await authService.authenticate()
                }
            } label: {
                Label("Kilidi Aç", systemImage: "faceid")
                    .font(PrismTypography.titleMedium)
                    .fontWeight(.semibold)
                    .foregroundStyle(PrismColors.oledBlack)
                    .padding(.horizontal, 28)
                    .frame(height: 46)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(PrismScaleButtonStyle())
        }
        .padding(32)
        .task {
            isBiometricUnlocked = await authService.authenticate()
        }
    }

    private var mainNavigationShell: some View {
        NavigationStack(path: $navPath) {
            MainTabView(
                selectedTab: $selectedTab,
                catalogVM: container.channelListVM,
                epgVM: container.epgVM,
                onPlayChannel: { channel, list, epg in
                    container.channelListVM.recordWatchedLiveChannel(channel)
                    container.playerVM.open(
                        item: channel,
                        quickZapList: list,
                        qualityVariants: container.channelListVM.qualityVariants(for: channel),
                        epgPair: epg
                    )
                },
                onOpenMovieDetail: { movie in
                    navPath.append(PrismRoute.movieDetail(movie))
                },
                onPlayMovie: { movie, resumeSec in
                    container.playerVM.open(item: movie, startTimeSeconds: resumeSec)
                },
                onResumeMovieRecord: { record in
                    Task {
                        await container.resumeMovieFromProgress(record)
                    }
                },
                onOpenSeriesDetail: { series in
                    navPath.append(PrismRoute.seriesDetail(series))
                },
                onResumeEpisodeRecord: { record in
                    Task {
                        await container.resumeEpisodeFromProgress(record)
                    }
                },
                onOpenSettings: {
                    navPath.append(PrismRoute.settings)
                },
                archiveContent: {
                    ArchiveView(
                        viewModel: container.archiveVM,
                        onPlayOfflineStream: { streamID in
                            Task {
                                await container.playOfflineStream(streamID: streamID)
                            }
                        },
                        onOpenSettings: {
                            navPath.append(PrismRoute.settings)
                        }
                    )
                },
                searchContent: {
                    SearchView(
                        viewModel: container.channelListVM,
                        onPlayLive: { channel, list, epg in
                            container.channelListVM.recordWatchedLiveChannel(channel)
                            container.playerVM.open(
                                item: channel,
                                quickZapList: list,
                                qualityVariants: container.channelListVM.qualityVariants(for: channel),
                                epgPair: epg
                            )
                        },
                        onOpenMovieDetail: { movie in
                            navPath.append(PrismRoute.movieDetail(movie))
                        },
                        onOpenSeriesQuery: { item in
                            Task {
                                let summary = await container.resolveSeriesSummary(from: item)
                                navPath.append(PrismRoute.seriesDetail(summary))
                            }
                        },
                        onBrowseCategory: { kind, categoryName in
                            Task {
                                switch kind {
                                case .live:
                                    await container.channelListVM.selectLiveCategory(categoryName)
                                    selectedTab = .live
                                case .movie:
                                    await container.channelListVM.selectMovieCategory(categoryName)
                                    selectedTab = .movies
                                case .series:
                                    await container.channelListVM.selectSeriesCategory(categoryName)
                                    selectedTab = .series
                                }
                            }
                        }
                    )
                }
            )
            .navigationDestination(for: PrismRoute.self) { route in
                switch route {
                case .movieDetail(let movie):
                    MovieDetailView(
                        movie: movie,
                        repository: container.repository,
                        downloadManager: container.downloadManager,
                        onPlayMovie: { chosen, resumeSec in
                            container.playerVM.open(item: chosen, startTimeSeconds: resumeSec)
                        },
                        onSelectSimilar: { similar in
                            navPath.append(PrismRoute.movieDetail(similar))
                        },
                        onSelectActor: { actor in
                            navPath.append(PrismRoute.actorFilmography(actor))
                        },
                        onBack: {
                            if !navPath.isEmpty {
                                navPath.removeLast()
                            }
                        }
                    )
                case .seriesDetail(let series):
                    SeriesDetailView(
                        series: series,
                        sourceID: container.channelListVM.activeSourceID ?? "",
                        repository: container.repository,
                        downloadManager: container.downloadManager,
                        onPlayEpisode: { episode, seriesSummary, allEpisodes, resumeSec in
                            container.playerVM.openEpisode(
                                episode,
                                inSeries: seriesSummary,
                                sourceID: container.channelListVM.activeSourceID ?? "",
                                allEpisodes: allEpisodes,
                                startTimeSeconds: resumeSec
                            )
                        },
                        onSelectActor: { actor in
                            navPath.append(PrismRoute.actorFilmography(actor))
                        },
                        onBack: {
                            if !navPath.isEmpty {
                                navPath.removeLast()
                            }
                        }
                    )
                case .actorFilmography(let actor):
                    ActorFilmographyView(
                        actor: actor,
                        channelListVM: container.channelListVM,
                        onSelectMovie: { movie in
                            navPath.append(PrismRoute.movieDetail(movie))
                        },
                        onSelectSeries: { series in
                            navPath.append(PrismRoute.seriesDetail(series))
                        }
                    )
                case .settings:
                    SettingsView(
                        playlistVM: container.playlistVM,
                        archiveVM: container.archiveVM,
                        channelListVM: container.channelListVM,
                        backupService: container.backupService,
                        notificationService: container.notificationService,
                        onChildLockAuthenticated: {
                            isBiometricUnlocked = true
                        },
                        onBack: {
                            if !navPath.isEmpty {
                                navPath.removeLast()
                            }
                        }
                    ) {
                        Task {
                            await container.channelListVM.loadForActiveSource()
                        }
                    }
                }
            }
        }
    }
}
