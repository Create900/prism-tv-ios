import Foundation
import Observation

@Observable
@MainActor
public final class PlayerViewModel {
    public let engine: any PlayerEngineProtocol
    private let repository: PlaylistRepository
    private let downloadManager: OfflineDownloadManager
    private let networkMonitor: NetworkMonitor?

    public private(set) var isPresented: Bool = false
    public private(set) var currentItem: StreamItem?
    public private(set) var currentSeriesTitle: String?
    public private(set) var currentEPG: ChannelEPGPair?
    public private(set) var quickZapChannels: [StreamItem] = []
    public private(set) var quickZapEPGMap: [String: ChannelEPGPair] = [:]
    public private(set) var qualityVariants: [StreamItem] = []
    public private(set) var episodesQueue: [EpisodeItem] = []
    public private(set) var snapshot: PlayerSnapshot = PlayerSnapshot()

    public var isOverlayVisible: Bool = true
    public var isScreenLocked: Bool = false
    public var isChannelDrawerOpen: Bool = false
    public var isTrackSheetOpen: Bool = false
    public private(set) var isFavorite: Bool = false

    public private(set) var reconnectAttempt: Int = 0
    public let maxReconnectAttempts: Int = 3
    public private(set) var reconnectingStatusText: String?

    public private(set) var activeSleepTimerMinutes: Int?
    public private(set) var sleepTimerRemainingSeconds: Int?
    public private(set) var nextEpisodeCountdown: Int?

    private var autoHideTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var sleepTimerTask: Task<Void, Never>?
    private var nextEpisodeCountdownTask: Task<Void, Never>?
    private var networkObserverID: UUID?
    private var lastLoadedPlaybackURL: URL?
    private var isPlayingOfflineLocalFile: Bool = false
    private var lastProgressSaveAt: Date = .distantPast
    private var sessionActivePlaybackSeconds: Double = 0
    private var lastPlayingTickDate: Date?

    private let supportedRates: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]

    public init(
        engine: (any PlayerEngineProtocol)? = nil,
        repository: PlaylistRepository,
        downloadManager: OfflineDownloadManager,
        networkMonitor: NetworkMonitor? = nil
    ) {
        self.engine = engine ?? PlayerEngineFactory.makeEngine()
        self.repository = repository
        self.downloadManager = downloadManager
        self.networkMonitor = networkMonitor

        self.engine.onSnapshotChange = { [weak self] newSnapshot in
            self?.handleSnapshotUpdate(newSnapshot)
        }

        if let networkMonitor {
            self.networkObserverID = networkMonitor.addConnectivityObserver { [weak self] isConnected in
                self?.handleConnectivityChange(isConnected: isConnected)
            }
        }
    }

    // MARK: - Open & Close

    public func open(
        item: StreamItem,
        quickZapList: [StreamItem] = [],
        qualityVariants: [StreamItem] = [],
        epgPair: ChannelEPGPair? = nil,
        startTimeSeconds: Double = 0
    ) {
        if currentItem != nil {
            persistWatchProgress(force: true)
        }
        let localURL = downloadManager.localPlayableURL(streamID: item.id)
        guard let targetURL = localURL ?? URL(string: item.streamURL) else {
            if isPresented {
                snapshot.state = .failed("Geçersiz veya boş yayın bağlantısı.")
            }
            return
        }

        currentItem = item
        currentSeriesTitle = nil
        episodesQueue = []
        quickZapChannels = item.kind == .live ? quickZapList : []
        self.qualityVariants = item.kind == .live
            ? (qualityVariants.isEmpty ? [item] : qualityVariants)
            : []
        currentEPG = epgPair
        isFavorite = repository.isFavorite(streamID: item.id)
        isScreenLocked = false
        isOverlayVisible = true
        isChannelDrawerOpen = false
        isTrackSheetOpen = false
        isPresented = true
        sessionActivePlaybackSeconds = 0
        lastPlayingTickDate = nil
        resetReconnectState()
        cancelNextEpisodeCountdown()

        isPlayingOfflineLocalFile = (localURL != nil)
        if !isPlayingOfflineLocalFile {
            downloadManager.pauseForPlayback()
        }
        lastLoadedPlaybackURL = targetURL

        engine.load(
            url: targetURL,
            isLive: item.kind == .live,
            startTimeSeconds: startTimeSeconds,
            containerFormat: item.containerFormat
        )
        engine.updateNowPlayingMetadata(
            title: item.cleanTitle,
            subtitle: epgPair?.current?.title ?? item.cleanGroupTitle,
            isLive: item.kind == .live
        )
        resetAutoHideTimer()

        if item.kind == .live {
            let tvgIDs = Array(Set(([item.tvgID] + quickZapList.map(\.tvgID)).compactMap { $0 }.filter { !$0.isEmpty }))
            if !tvgIDs.isEmpty {
                Task { [weak self] in
                    guard let self else { return }
                    if let map = try? await repository.fetchEPG(forTvgIDs: tvgIDs) {
                        self.quickZapEPGMap = map
                        if self.currentEPG == nil, let activeTvg = item.tvgID {
                            self.currentEPG = map[activeTvg]
                        }
                    }
                }
            }
        }
    }

    public func openEpisode(
        _ episode: EpisodeItem,
        inSeries series: SeriesSummary,
        sourceID: String,
        allEpisodes: [EpisodeItem],
        startTimeSeconds: Double = 0
    ) {
        if currentItem != nil {
            persistWatchProgress(force: true)
        }
        let localURL = downloadManager.localPlayableURL(streamID: episode.id)
        guard let targetURL = localURL ?? URL(string: episode.streamURL) else {
            if isPresented {
                snapshot.state = .failed("Geçersiz veya boş bölüm bağlantısı.")
            }
            return
        }

        let syntheticItem = StreamItem(
            id: episode.id,
            sourceID: sourceID,
            kind: .series,
            name: "\(series.title) · \(episode.shortCode) — \(episode.title)",
            cleanTitle: "\(series.title) · \(episode.shortCode)",
            groupTitle: series.groupTitle,
            cleanGroupTitle: series.groupTitle,
            streamURL: episode.streamURL,
            logoURL: episode.thumbnailURL ?? series.posterURL,
            backdropURL: series.backdropURL,
            quality: .unknown,
            containerFormat: episode.containerFormat,
            synopsis: episode.synopsis,
            seriesKey: episode.seriesKey,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber,
            durationSeconds: episode.durationSeconds
        )
        currentSeriesTitle = series.title
        episodesQueue = allEpisodes
        quickZapChannels = []
        currentEPG = nil
        currentItem = syntheticItem
        isFavorite = repository.isFavorite(streamID: series.id)
        isScreenLocked = false
        isOverlayVisible = true
        isChannelDrawerOpen = false
        isTrackSheetOpen = false
        isPresented = true
        sessionActivePlaybackSeconds = 0
        lastPlayingTickDate = nil
        resetReconnectState()
        cancelNextEpisodeCountdown()

        isPlayingOfflineLocalFile = (localURL != nil)
        if !isPlayingOfflineLocalFile {
            downloadManager.pauseForPlayback()
        }
        lastLoadedPlaybackURL = targetURL

        engine.load(
            url: targetURL,
            isLive: false,
            startTimeSeconds: startTimeSeconds,
            containerFormat: episode.containerFormat
        )
        engine.updateNowPlayingMetadata(
            title: "\(series.title) · \(episode.shortCode)",
            subtitle: episode.title,
            isLive: false
        )
        resetAutoHideTimer()
    }

    public func close() {
        persistWatchProgress(force: true)
        autoHideTask?.cancel()
        reconnectTask?.cancel()
        reconnectTask = nil
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        nextEpisodeCountdownTask?.cancel()
        nextEpisodeCountdownTask = nil

        reconnectingStatusText = nil
        reconnectAttempt = 0
        activeSleepTimerMinutes = nil
        sleepTimerRemainingSeconds = nil
        nextEpisodeCountdown = nil
        lastLoadedPlaybackURL = nil
        isPlayingOfflineLocalFile = false
        qualityVariants = []
        quickZapEPGMap = [:]
        sessionActivePlaybackSeconds = 0
        lastPlayingTickDate = nil

        engine.stop()
        downloadManager.resumeAfterPlayback()
        isPresented = false
        isChannelDrawerOpen = false
        isTrackSheetOpen = false
        currentItem = nil
    }

    // MARK: - Controls & Gestures

    public func toggleOverlay() {
        if isScreenLocked {
            isOverlayVisible.toggle()
            return
        }
        isOverlayVisible.toggle()
        if isOverlayVisible {
            resetAutoHideTimer()
        } else {
            autoHideTask?.cancel()
        }
    }

    public func toggleLock() {
        isScreenLocked.toggle()
        isChannelDrawerOpen = false
        isOverlayVisible = true
        if !isScreenLocked {
            resetAutoHideTimer()
        }
    }

    public func toggleChannelDrawer() {
        guard !isScreenLocked else { return }
        isChannelDrawerOpen.toggle()
        if isChannelDrawerOpen {
            autoHideTask?.cancel()
        } else {
            resetAutoHideTimer()
        }
    }

    public func togglePlayPause() {
        engine.togglePlayPause()
        resetAutoHideTimer()
    }

    public func seek(to seconds: Double) {
        engine.seek(to: seconds)
        resetAutoHideTimer()
    }

    public func seekBy(_ delta: Double) {
        engine.seekBy(deltaSeconds: delta)
        resetAutoHideTimer()
    }

    public func cyclePlaybackRate() {
        guard !snapshot.isLive else { return }
        let idx = supportedRates.firstIndex(of: snapshot.playbackRate) ?? 0
        let next = supportedRates[(idx + 1) % supportedRates.count]
        engine.setPlaybackRate(next)
        resetAutoHideTimer()
    }

    public func cycleAspectMode() {
        setAspectMode(snapshot.aspectMode.next)
    }

    public func setAspectMode(_ mode: PlayerAspectMode) {
        if snapshot.aspectMode != mode {
            engine.setAspectMode(mode)
        }
        resetAutoHideTimer()
    }

    public func setSleepTimer(minutes: Int?) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        guard let minutes, minutes > 0 else {
            activeSleepTimerMinutes = nil
            sleepTimerRemainingSeconds = nil
            return
        }
        activeSleepTimerMinutes = minutes
        sleepTimerRemainingSeconds = minutes * 60
        sleepTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self, self.isPresented else { break }
                let remaining = (self.sleepTimerRemainingSeconds ?? 0) - 1
                if remaining <= 0 {
                    self.activeSleepTimerMinutes = nil
                    self.sleepTimerRemainingSeconds = nil
                    self.engine.pause()
                    break
                } else {
                    self.sleepTimerRemainingSeconds = remaining
                }
            }
        }
    }

    public func cancelNextEpisodeCountdown() {
        nextEpisodeCountdownTask?.cancel()
        nextEpisodeCountdownTask = nil
        nextEpisodeCountdown = nil
    }

    public func selectAudioTrack(_ id: String) {
        engine.selectAudioTrack(id: id)
    }

    public func selectSubtitleTrack(_ id: String?) {
        engine.selectSubtitleTrack(id: id)
    }

    public func setVolume(_ volume: Float) {
        engine.setVolume(volume)
    }

    public func togglePiP() {
        engine.togglePictureInPicture()
    }

    public func toggleFavorite() {
        guard let item = currentItem else { return }
        let targetItem: StreamItem
        if item.kind == .series, let seriesKey = item.seriesKey, !seriesKey.isEmpty {
            targetItem = StreamItem(
                id: seriesKey,
                sourceID: item.sourceID,
                kind: .series,
                name: currentSeriesTitle ?? item.cleanTitle,
                cleanTitle: currentSeriesTitle ?? item.cleanTitle,
                groupTitle: item.groupTitle,
                cleanGroupTitle: item.cleanGroupTitle,
                streamURL: "",
                logoURL: item.logoURL,
                seriesKey: seriesKey
            )
        } else {
            targetItem = item
        }
        if let added = try? repository.toggleFavorite(item: targetItem) {
            isFavorite = added
        }
    }

    // MARK: - Live TV Zapping & Next Episode

    public func zapTo(_ channel: StreamItem, variants: [StreamItem] = []) {
        let resolvedVariants: [StreamItem]
        if !variants.isEmpty {
            resolvedVariants = variants
        } else if ChannelGroupingHelper.isGroupingEnabled,
                  channel.kind == .live,
                  !quickZapChannels.isEmpty {
            let targetRaw = ChannelGroupingHelper.normalizedBaseName(from: channel.cleanTitle)
            let targetKey = (targetRaw.isEmpty ? channel.cleanTitle : targetRaw).lowercased()
            var matching = quickZapChannels.filter { candidate in
                let raw = ChannelGroupingHelper.normalizedBaseName(from: candidate.cleanTitle)
                let key = (raw.isEmpty ? candidate.cleanTitle : raw).lowercased()
                return key == targetKey
            }
            if !matching.contains(where: { $0.id == channel.id }) {
                matching.append(channel)
            }
            resolvedVariants = ChannelGroupingHelper.group(matching).first?.variants ?? matching
        } else {
            resolvedVariants = [channel]
        }
        open(item: channel, quickZapList: quickZapChannels, qualityVariants: resolvedVariants)
    }

    public func switchQuality(to variant: StreamItem) {
        guard currentItem?.id != variant.id else { return }
        let keptVariants = qualityVariants.isEmpty ? [variant] : qualityVariants
        open(
            item: variant,
            quickZapList: quickZapChannels,
            qualityVariants: keptVariants,
            epgPair: currentEPG,
            startTimeSeconds: 0
        )
    }

    public func zapNext() {
        guard let currentItem,
              !quickZapChannels.isEmpty,
              let idx = quickZapChannels.firstIndex(where: { $0.id == currentItem.id }) else {
            return
        }
        let next = quickZapChannels[(idx + 1) % quickZapChannels.count]
        zapTo(next)
    }

    public func zapPrevious() {
        guard let currentItem,
              !quickZapChannels.isEmpty,
              let idx = quickZapChannels.firstIndex(where: { $0.id == currentItem.id }) else {
            return
        }
        let prevIndex = (idx - 1 + quickZapChannels.count) % quickZapChannels.count
        zapTo(quickZapChannels[prevIndex])
    }

    public var hasNextEpisode: Bool {
        nextEpisode != nil
    }

    public var nextEpisode: EpisodeItem? {
        guard let currentID = currentItem?.id,
              let idx = episodesQueue.firstIndex(where: { $0.id == currentID }),
              idx + 1 < episodesQueue.count else {
            return nil
        }
        return episodesQueue[idx + 1]
    }

    public func playNextEpisode() {
        cancelNextEpisodeCountdown()
        guard let nextEp = nextEpisode else { return }
        selectEpisodeFromPlayer(nextEp)
    }

    public func selectEpisodeFromPlayer(_ episode: EpisodeItem) {
        cancelNextEpisodeCountdown()
        guard let item = currentItem else { return }
        let title = currentSeriesTitle ?? item.cleanTitle
        let summary = SeriesSummary(
            id: episode.seriesKey,
            title: title,
            groupTitle: item.cleanGroupTitle,
            posterURL: item.logoURL,
            backdropURL: item.backdropURL,
            seasonCount: 1,
            episodeCount: episodesQueue.count
        )
        openEpisode(episode, inSeries: summary, sourceID: item.sourceID, allEpisodes: episodesQueue, startTimeSeconds: 0)
    }

    // MARK: - Formatting

    public static func formatTimecode(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%02d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    // MARK: - Private Helpers

    private func handleSnapshotUpdate(_ newSnapshot: PlayerSnapshot) {
        snapshot = newSnapshot

        let now = Date()
        if newSnapshot.state == .playing {
            if let lastTick = lastPlayingTickDate {
                let delta = now.timeIntervalSince(lastTick)
                if delta > 0 && delta < 5 {
                    sessionActivePlaybackSeconds += delta
                }
            }
            lastPlayingTickDate = now
        } else {
            lastPlayingTickDate = nil
        }

        persistWatchProgress(force: false)

        switch newSnapshot.state {
        case .playing:
            if reconnectAttempt > 0 || reconnectingStatusText != nil {
                resetReconnectState()
            }
        case .failed:
            if !newSnapshot.isLive, hasNextEpisode {
                break
            }
            scheduleLiveReconnectIfNeeded()
        case .ended:
            if !newSnapshot.isLive, hasNextEpisode, nextEpisodeCountdownTask == nil {
                startNextEpisodeCountdown()
            }
        default:
            break
        }
    }

    private func handleConnectivityChange(isConnected: Bool) {
        guard isPresented, let item = currentItem, item.kind == .live else { return }
        if isConnected {
            if snapshot.state.errorMessage != nil || reconnectingStatusText != nil {
                reconnectAttempt = 0
                scheduleLiveReconnectIfNeeded()
            }
        } else {
            reconnectTask?.cancel()
            reconnectTask = nil
            reconnectingStatusText = "Ağ bağlantısı bekleniyor..."
        }
    }

    private func resetReconnectState() {
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAttempt = 0
        reconnectingStatusText = nil
    }

    private func scheduleLiveReconnectIfNeeded() {
        guard isPresented,
              let item = currentItem,
              item.kind == .live,
              !isPlayingOfflineLocalFile,
              reconnectTask == nil else {
            return
        }

        if let monitor = networkMonitor, !monitor.isConnected {
            reconnectingStatusText = "Ağ bağlantısı bekleniyor..."
            return
        }

        guard reconnectAttempt < maxReconnectAttempts else {
            reconnectingStatusText = nil
            return
        }

        reconnectAttempt += 1
        let attempt = reconnectAttempt
        let delaySeconds = pow(2.0, Double(attempt)) // 2s, 4s, 8s exponential anti-ban backoff
        reconnectingStatusText = "Yeniden bağlanılıyor... (\(attempt)/\(maxReconnectAttempts))"

        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
            guard !Task.isCancelled,
                  let self,
                  self.isPresented,
                  let active = self.currentItem,
                  active.kind == .live else {
                self?.reconnectTask = nil
                return
            }

            if let monitor = self.networkMonitor, !monitor.isConnected {
                self.reconnectTask = nil
                self.reconnectingStatusText = "Ağ bağlantısı bekleniyor..."
                return
            }

            guard let targetURL = self.lastLoadedPlaybackURL ?? URL(string: active.streamURL) else {
                self.reconnectTask = nil
                self.reconnectingStatusText = nil
                return
            }

            self.reconnectTask = nil
            self.engine.load(
                url: targetURL,
                isLive: true,
                startTimeSeconds: 0,
                containerFormat: active.containerFormat
            )
            self.engine.updateNowPlayingMetadata(
                title: active.cleanTitle,
                subtitle: self.currentEPG?.current?.title ?? active.cleanGroupTitle,
                isLive: true
            )
        }
    }

    private func startNextEpisodeCountdown() {
        cancelNextEpisodeCountdown()
        nextEpisodeCountdown = 8
        nextEpisodeCountdownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self, self.isPresented else { break }
                let remaining = (self.nextEpisodeCountdown ?? 0) - 1
                if remaining <= 0 {
                    self.nextEpisodeCountdown = nil
                    self.nextEpisodeCountdownTask = nil
                    self.playNextEpisode()
                    break
                } else {
                    self.nextEpisodeCountdown = remaining
                }
            }
        }
    }

    private func persistWatchProgress(force: Bool) {
        guard let item = currentItem,
              !snapshot.isLive,
              snapshot.state.errorMessage == nil,
              snapshot.durationSeconds > 30,
              snapshot.currentTimeSeconds >= 10,
              sessionActivePlaybackSeconds >= 10 else {
            return
        }
        let now = Date()
        if !force && now.timeIntervalSince(lastProgressSaveAt) < 10 {
            return
        }
        lastProgressSaveAt = now
        try? repository.saveWatchProgress(
            item: item,
            positionSeconds: snapshot.currentTimeSeconds,
            durationSeconds: snapshot.durationSeconds
        )
    }

    private func resetAutoHideTimer() {
        autoHideTask?.cancel()
        guard !isScreenLocked, !isChannelDrawerOpen, !isTrackSheetOpen else { return }
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.snapshot.state == .playing && !self.isChannelDrawerOpen && !self.isTrackSheetOpen {
                self.isOverlayVisible = false
            }
        }
    }
}
