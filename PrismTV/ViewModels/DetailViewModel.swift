import Foundation
import Observation

public extension Notification.Name {
    static let prismPlaybackDidFinish = Notification.Name("com.prismtv.ios.playbackDidFinish")
}

@Observable
@MainActor
public final class DetailViewModel {
    private let repository: PlaylistRepository
    private let downloadManager: OfflineDownloadManager
    private let tmdbService = TMDBService.shared
    nonisolated(unsafe) private var observerID: UUID?

    // Movie State
    public private(set) var movie: StreamItem?
    public private(set) var similarMovies: [StreamItem] = []

    // Series State
    public private(set) var series: SeriesSummary?
    public private(set) var allEpisodes: [EpisodeItem] = []
    public private(set) var availableSeasons: [Int] = []
    public var selectedSeason: Int = 1
    public private(set) var resumeEpisode: EpisodeItem?

    // Shared State
    public private(set) var tmdbEnrichment: TMDBEnrichment?
    public private(set) var resumeSeconds: Double = 0
    public private(set) var isFavorite: Bool = false
    public private(set) var downloadRecord: OfflineDownloadRecord?
    public private(set) var episodeDownloadStates: [String: OfflineDownloadRecord] = [:]
    public private(set) var episodeProgressMap: [String: WatchProgressRecord] = [:]
    public private(set) var isLoading: Bool = false
    public var errorMessage: String?

    private var activeSourceID: String = ""

    public init(repository: PlaylistRepository, downloadManager: OfflineDownloadManager) {
        self.repository = repository
        self.downloadManager = downloadManager
        self.observerID = downloadManager.addObserver { [weak self] in
            self?.refreshDownloadStates()
        }
    }

    deinit {
        if let id = observerID {
            let manager = downloadManager
            Task { @MainActor in
                manager.removeObserver(id)
            }
        }
    }

    public var episodesForSelectedSeason: [EpisodeItem] {
        allEpisodes.filter { $0.seasonNumber == selectedSeason }
    }

    public var primarySeriesCTA: String {
        if let resumeEpisode {
            return "\(resumeEpisode.shortCode)'e Devam Et"
        }
        return "1. Sezona Başla"
    }

    public func loadMovie(_ item: StreamItem) async {
        self.movie = item
        self.series = nil
        self.allEpisodes = []
        self.episodeProgressMap = [:]
        self.tmdbEnrichment = nil
        self.activeSourceID = item.sourceID
        self.isFavorite = repository.isFavorite(streamID: item.id)
        self.downloadRecord = downloadManager.fetchRecord(streamID: item.id)

        let recent = repository.fetchContinueWatching(sourceID: item.sourceID, kind: .movie, limit: 30)
        if let match = recent.first(where: { $0.streamID == item.id }) {
            self.resumeSeconds = match.positionSeconds
        } else {
            self.resumeSeconds = 0
        }

        isLoading = true
        defer { isLoading = false }
        async let similarTask = repository.fetchStreams(
            sourceID: item.sourceID,
            kind: .movie,
            category: item.cleanGroupTitle,
            limit: 16,
            offset: 0
        )
        async let tmdbTask = tmdbService.enrich(title: item.cleanTitle, year: item.year, isSeries: false)

        if let candidates = try? await similarTask {
            similarMovies = candidates.filter { $0.id != item.id }
        }
        tmdbEnrichment = await tmdbTask
        #if DEBUG
        if tmdbEnrichment == nil && ProcessInfo.processInfo.arguments.contains("-UITesting") && item.id == "mock-movie-dune2" {
            tmdbEnrichment = MockData.dune2Enrichment
        }
        #endif
    }

    public func loadSeries(_ summary: SeriesSummary, sourceID: String) async {
        self.series = summary
        self.movie = nil
        self.similarMovies = []
        self.tmdbEnrichment = nil
        self.activeSourceID = sourceID
        self.isFavorite = repository.isFavorite(streamID: summary.id)

        isLoading = true
        defer { isLoading = false }

        do {
            async let tmdbTask = tmdbService.enrich(title: summary.title, year: summary.year, isSeries: true)
            var episodes = try await repository.fetchEpisodes(sourceID: sourceID, seriesKey: summary.id, season: nil)
            if episodes.isEmpty || episodes.allSatisfy({ $0.streamURL.isEmpty }) {
                episodes = try await repository.loadXtreamSeriesEpisodes(
                    sourceID: sourceID,
                    seriesKey: summary.id,
                    seriesTitle: summary.title,
                    groupTitle: summary.groupTitle
                )
            }
            self.allEpisodes = episodes
            let seasons = Array(Set(episodes.map(\.seasonNumber))).sorted()
            self.availableSeasons = seasons.isEmpty ? [1] : seasons

            let progressRows = repository.fetchContinueWatching(sourceID: sourceID, kind: .series, limit: 30)
            let progressByEpisode = repository.fetchWatchProgressForSeries(sourceID: sourceID, seriesKey: summary.id)
            self.episodeProgressMap = progressByEpisode
            if let lastWatched = progressRows.first(where: { $0.seriesKey == summary.id }),
               let epMatch = episodes.first(where: { $0.id == lastWatched.streamID }) {
                self.resumeEpisode = epMatch
                self.resumeSeconds = lastWatched.positionSeconds
                self.selectedSeason = epMatch.seasonNumber
            } else {
                self.resumeEpisode = episodes.first
                self.resumeSeconds = 0
                self.selectedSeason = self.availableSeasons.first ?? 1
            }

            refreshDownloadStates()
            tmdbEnrichment = await tmdbTask
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func toggleFavorite() {
        do {
            if let movie {
                isFavorite = try repository.toggleFavorite(item: movie)
            } else if let series {
                let synthetic = StreamItem(
                    id: series.id,
                    sourceID: activeSourceID,
                    kind: .series,
                    name: series.title,
                    cleanTitle: series.title,
                    groupTitle: series.groupTitle,
                    cleanGroupTitle: series.groupTitle,
                    streamURL: "",
                    logoURL: series.posterURL,
                    seriesKey: series.id
                )
                isFavorite = try repository.toggleFavorite(item: synthetic)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func toggleOrCancelMovieDownload() {
        guard let movie else { return }
        switch downloadRecord?.state {
        case .downloading, .queued:
            downloadManager.pause(streamID: movie.id)
        case .paused:
            downloadManager.resume(streamID: movie.id)
        case .failed:
            downloadManager.retry(streamID: movie.id)
        case .completed:
            break
        case .none:
            downloadManager.enqueue(item: movie)
        }
        refreshDownloadStates()
    }

    public func toggleEpisodeDownload(_ episode: EpisodeItem) {
        guard let series else { return }
        switch episodeDownloadStates[episode.id]?.state {
        case .downloading, .queued:
            downloadManager.pause(streamID: episode.id)
        case .paused:
            downloadManager.resume(streamID: episode.id)
        case .failed:
            downloadManager.retry(streamID: episode.id)
        case .completed:
            break
        case .none:
            downloadManager.enqueueEpisode(
                episode,
                sourceID: activeSourceID,
                seriesTitle: series.title,
                posterURL: series.posterURL
            )
        }
        refreshDownloadStates()
    }

    public func downloadSelectedSeason() {
        guard let series else { return }
        for episode in episodesForSelectedSeason {
            downloadManager.enqueueEpisode(
                episode,
                sourceID: activeSourceID,
                seriesTitle: series.title,
                posterURL: series.posterURL
            )
        }
        refreshDownloadStates()
    }

    public func refreshDownloadStates() {
        let allRecords = downloadManager.fetchAllRecords()
        let recordsByID = Dictionary(allRecords.map { ($0.streamID, $0) }, uniquingKeysWith: { first, _ in first })
        if let movie {
            downloadRecord = recordsByID[movie.id]
        }
        var map: [String: OfflineDownloadRecord] = [:]
        map.reserveCapacity(allEpisodes.count)
        for ep in allEpisodes {
            if let rec = recordsByID[ep.id] {
                map[ep.id] = rec
            }
        }
        episodeDownloadStates = map
    }

    public func refreshEpisodeProgress() {
        if let series, !activeSourceID.isEmpty {
            episodeProgressMap = repository.fetchWatchProgressForSeries(sourceID: activeSourceID, seriesKey: series.id)
        } else if let movie {
            let recent = repository.fetchContinueWatching(sourceID: movie.sourceID, kind: .movie, limit: 30)
            resumeSeconds = recent.first(where: { $0.streamID == movie.id })?.positionSeconds ?? 0
        }
    }
}
