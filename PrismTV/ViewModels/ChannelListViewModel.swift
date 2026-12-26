import Foundation
import Observation

public enum SearchScope: String, CaseIterable, Sendable {
    case all = "Tümü"
    case live = "Canlı"
    case movies = "Filmler"
    case series = "Diziler"

    public var streamKind: StreamKind? {
        switch self {
        case .all: return nil
        case .live: return .live
        case .movies: return .movie
        case .series: return .series
        }
    }
}

@Observable
@MainActor
public final class ChannelListViewModel {
    private let repository: PlaylistRepository
    private let pageSize = 60
    private let searchPageSize = 60
    private static let recentSearchesDefaultsKey = "prism_recent_searches"

    public private(set) var activeSourceID: String?

    // Live TV State
    public private(set) var liveCategories: [CategorySummary] = []
    public var selectedLiveCategory: String = "all"
    public private(set) var liveChannels: [StreamItem] = []
    public var isChannelQualityGroupingEnabled: Bool = ChannelGroupingHelper.isGroupingEnabled
    public private(set) var recentLiveChannels: [StreamItem] = []
    public private(set) var epgMap: [String: ChannelEPGPair] = [:]
    public private(set) var hasMoreLive: Bool = false
    public private(set) var isLoadingMoreLive: Bool = false

    // Movies State
    public private(set) var movieCategories: [CategorySummary] = []
    public var selectedMovieCategory: String = "all"
    public private(set) var movieSortOrder: CatalogSortOrder = .defaultOrder
    public private(set) var movies: [StreamItem] = []
    public private(set) var hasMoreMovies: Bool = false
    public private(set) var isLoadingMoreMovies: Bool = false

    // Series State
    public private(set) var seriesCategories: [CategorySummary] = []
    public var selectedSeriesCategory: String = "all"
    public private(set) var seriesSortOrder: CatalogSortOrder = .defaultOrder
    public private(set) var seriesList: [SeriesSummary] = []
    public private(set) var hasMoreSeries: Bool = false
    public private(set) var isLoadingMoreSeries: Bool = false

    // Personal Shelves & Favorites
    public private(set) var continueWatchingMovies: [WatchProgressRecord] = []
    public private(set) var continueWatchingEpisodes: [WatchProgressRecord] = []
    public private(set) var favoriteIDs: Set<String> = []

    // Search State
    public var searchQuery: String = "" {
        didSet { scheduleSearch() }
    }
    public var searchScope: SearchScope = .all {
        didSet { scheduleSearch() }
    }
    public private(set) var searchResults: [StreamItem] = []
    public private(set) var hasMoreSearchResults: Bool = false
    public private(set) var isSearching: Bool = false
    public private(set) var isLoadingMoreSearch: Bool = false
    public private(set) var recentSearches: [String] = []

    public private(set) var isLoadingInitial: Bool = false
    public var errorMessage: String?

    private var liveOffset = 0
    private var movieOffset = 0
    private var seriesOffset = 0
    private var searchOffset = 0
    private var searchTask: Task<Void, Never>?

    public init(repository: PlaylistRepository) {
        self.repository = repository
        self.recentSearches = UserDefaults.standard.stringArray(forKey: Self.recentSearchesDefaultsKey) ?? []
    }

    public func loadForActiveSource() async {
        guard let source = repository.activeSource() else {
            resetAll()
            return
        }
        let sourceID = source.id
        activeSourceID = sourceID
        isLoadingInitial = true
        defer { isLoadingInitial = false }

        do {
            let excluded = Array(repository.hiddenCategories())
            async let lCats = repository.fetchCategories(sourceID: sourceID, kind: .live, excludedCategories: excluded)
            async let mCats = repository.fetchCategories(sourceID: sourceID, kind: .movie, excludedCategories: excluded)
            async let sCats = repository.fetchCategories(sourceID: sourceID, kind: .series, excludedCategories: excluded)

            liveCategories = try await lCats
            movieCategories = try await mCats
            seriesCategories = try await sCats

            favoriteIDs = repository.favoriteIDs(sourceID: sourceID)
            refreshPersonalShelves()

            await loadRecentLiveChannels(sourceID: sourceID)
            await reloadLiveChannels()
            await reloadMovies()
            await reloadSeries()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func refreshPersonalShelves() {
        guard let sourceID = activeSourceID else { return }
        continueWatchingMovies = repository.fetchContinueWatching(sourceID: sourceID, kind: .movie, limit: 15)
        continueWatchingEpisodes = repository.fetchContinueWatching(sourceID: sourceID, kind: .series, limit: 15)
        favoriteIDs = repository.favoriteIDs(sourceID: sourceID)
    }

    public func removeFromContinueWatching(_ record: WatchProgressRecord) {
        do {
            try repository.removeWatchProgress(streamID: record.streamID)
            refreshPersonalShelves()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func recordWatchedLiveChannel(_ channel: StreamItem) {
        repository.recordWatchedLiveChannel(sourceID: channel.sourceID, streamID: channel.id)
        recentLiveChannels.removeAll { $0.id == channel.id }
        recentLiveChannels.insert(channel, at: 0)
        if recentLiveChannels.count > 12 {
            recentLiveChannels = Array(recentLiveChannels.prefix(12))
        }
    }

    public var groupedLiveChannels: [GroupedChannel] {
        guard isChannelQualityGroupingEnabled else {
            return liveChannels.map {
                GroupedChannel(baseName: $0.cleanTitle, primary: $0, variants: [$0])
            }
        }
        return ChannelGroupingHelper.group(liveChannels)
    }

    public func setChannelQualityGrouping(_ enabled: Bool) {
        isChannelQualityGroupingEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: ChannelGroupingHelper.enabledDefaultsKey)
    }

    public func qualityVariants(for channel: StreamItem) -> [StreamItem] {
        guard isChannelQualityGroupingEnabled, channel.kind == .live else {
            return [channel]
        }
        let targetKey = ChannelGroupingHelper.normalizedBaseName(from: channel.cleanTitle).lowercased()
        let matches = groupedLiveChannels.first { group in
            group.variants.contains(where: { $0.id == channel.id })
                || group.baseName.lowercased() == targetKey
        }
        if let variants = matches?.variants, !variants.isEmpty {
            return variants
        }
        return [channel]
    }

    public func matchCatalogItems(titles: [String]) async -> CatalogTitleMatches {
        guard let sourceID = activeSourceID else { return CatalogTitleMatches() }
        return (try? await repository.matchCatalogItems(sourceID: sourceID, titles: titles)) ?? CatalogTitleMatches()
    }

    private func loadRecentLiveChannels(sourceID: String) async {
        let ids = repository.recentLiveChannelIDs(sourceID: sourceID)
        guard !ids.isEmpty else {
            recentLiveChannels = []
            return
        }
        if let rows = try? await repository.fetchStreams(ids: ids, kind: .live) {
            let lookup = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
            recentLiveChannels = ids.compactMap { lookup[$0] }
            await refreshEPG(for: recentLiveChannels)
        }
    }

    // MARK: - Live TV Pagination & Filter

    public func selectLiveCategory(_ category: String) async {
        selectedLiveCategory = category
        await reloadLiveChannels()
    }

    public func favoriteCount(for kind: StreamKind) -> Int {
        guard let sourceID = activeSourceID else { return 0 }
        return repository.favoriteCount(sourceID: sourceID, kind: kind)
    }

    public var totalLiveChannelCount: Int {
        if selectedLiveCategory == Self.favoritesFilterID {
            return liveChannels.count
        }
        if selectedLiveCategory == "all" {
            let sum = liveCategories.reduce(0) { $0 + $1.itemCount }
            return max(sum, liveChannels.count)
        }
        return liveCategories.first(where: { $0.name == selectedLiveCategory })?.itemCount ?? liveChannels.count
    }

    public static let favoritesFilterID = "__favorites__"

    public func reloadLiveChannels() async {
        guard let sourceID = activeSourceID else { return }
        liveOffset = 0
        do {
            if selectedLiveCategory == Self.favoritesFilterID {
                let ids = repository.favoriteIDs(sourceID: sourceID, kind: .live)
                let favRows = try await repository.fetchStreams(ids: ids, kind: .live)
                liveChannels = favRows
                liveOffset = favRows.count
                hasMoreLive = false
                await refreshEPG(for: favRows)
                return
            }
            let page = try await repository.fetchStreams(
                sourceID: sourceID,
                kind: .live,
                category: selectedLiveCategory == "all" ? nil : selectedLiveCategory,
                limit: pageSize,
                offset: 0,
                excludedCategories: Array(repository.hiddenCategories())
            )
            liveChannels = page
            liveOffset = page.count
            hasMoreLive = page.count == pageSize
            await refreshEPG(for: page)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func loadMoreLiveChannelsIfNeeded(currentItem: StreamItem) async {
        guard liveChannels.last?.id == currentItem.id else { return }
        await loadMoreLiveChannels()
    }

    public func loadMoreLiveChannels() async {
        guard hasMoreLive,
              !isLoadingMoreLive,
              let sourceID = activeSourceID else { return }
        isLoadingMoreLive = true
        defer { isLoadingMoreLive = false }
        do {
            let page = try await repository.fetchStreams(
                sourceID: sourceID,
                kind: .live,
                category: selectedLiveCategory == "all" ? nil : selectedLiveCategory,
                limit: pageSize,
                offset: liveOffset,
                excludedCategories: Array(repository.hiddenCategories())
            )
            var existingIDs = Set(liveChannels.map(\.id))
            let uniquePage = page.filter { existingIDs.insert($0.id).inserted }
            liveChannels.append(contentsOf: uniquePage)
            liveOffset += page.count
            hasMoreLive = page.count == pageSize
            await refreshEPG(for: uniquePage)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Movies Pagination, Filter & Sort

    public func selectMovieCategory(_ category: String) async {
        selectedMovieCategory = category
        await reloadMovies()
    }

    public func selectMovieSortOrder(_ order: CatalogSortOrder) async {
        movieSortOrder = order
        await reloadMovies()
    }

    public func reloadMovies() async {
        guard let sourceID = activeSourceID else { return }
        movieOffset = 0
        do {
            if selectedMovieCategory == Self.favoritesFilterID {
                let ids = repository.favoriteIDs(sourceID: sourceID, kind: .movie)
                let favRows = try await repository.fetchStreams(ids: ids, kind: .movie)
                movies = favRows
                movieOffset = favRows.count
                hasMoreMovies = false
                return
            }
            let page = try await repository.fetchStreams(
                sourceID: sourceID,
                kind: .movie,
                category: selectedMovieCategory == "all" ? nil : selectedMovieCategory,
                limit: pageSize,
                offset: 0,
                sortOrder: movieSortOrder,
                excludedCategories: Array(repository.hiddenCategories())
            )
            movies = page
            movieOffset = page.count
            hasMoreMovies = page.count == pageSize
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func loadMoreMoviesIfNeeded(currentItem: StreamItem) async {
        guard hasMoreMovies,
              !isLoadingMoreMovies,
              let sourceID = activeSourceID,
              movies.last?.id == currentItem.id else { return }
        isLoadingMoreMovies = true
        defer { isLoadingMoreMovies = false }
        do {
            let page = try await repository.fetchStreams(
                sourceID: sourceID,
                kind: .movie,
                category: selectedMovieCategory == "all" ? nil : selectedMovieCategory,
                limit: pageSize,
                offset: movieOffset,
                sortOrder: movieSortOrder,
                excludedCategories: Array(repository.hiddenCategories())
            )
            var existingIDs = Set(movies.map(\.id))
            let uniquePage = page.filter { existingIDs.insert($0.id).inserted }
            movies.append(contentsOf: uniquePage)
            movieOffset += page.count
            hasMoreMovies = page.count == pageSize
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Series Pagination, Filter & Sort

    public func selectSeriesCategory(_ category: String) async {
        selectedSeriesCategory = category
        await reloadSeries()
    }

    public func selectSeriesSortOrder(_ order: CatalogSortOrder) async {
        seriesSortOrder = order
        await reloadSeries()
    }

    public func reloadSeries() async {
        guard let sourceID = activeSourceID else { return }
        seriesOffset = 0
        do {
            if selectedSeriesCategory == Self.favoritesFilterID {
                let favSeriesKeys = repository.favoriteIDs(sourceID: sourceID, kind: .series)
                let favSeries = try await repository.fetchSeriesSummaries(sourceID: sourceID, seriesKeys: favSeriesKeys)
                seriesList = favSeries
                seriesOffset = favSeries.count
                hasMoreSeries = false
                return
            }
            let page = try await repository.fetchSeriesSummaries(
                sourceID: sourceID,
                category: selectedSeriesCategory == "all" ? nil : selectedSeriesCategory,
                limit: pageSize,
                offset: 0,
                sortOrder: seriesSortOrder,
                excludedCategories: Array(repository.hiddenCategories())
            )
            seriesList = page
            seriesOffset = page.count
            hasMoreSeries = page.count == pageSize
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func loadMoreSeriesIfNeeded(currentSeries: SeriesSummary) async {
        guard hasMoreSeries,
              !isLoadingMoreSeries,
              let sourceID = activeSourceID,
              seriesList.last?.id == currentSeries.id else { return }
        isLoadingMoreSeries = true
        defer { isLoadingMoreSeries = false }
        do {
            let page = try await repository.fetchSeriesSummaries(
                sourceID: sourceID,
                category: selectedSeriesCategory == "all" ? nil : selectedSeriesCategory,
                limit: pageSize,
                offset: seriesOffset,
                sortOrder: seriesSortOrder,
                excludedCategories: Array(repository.hiddenCategories())
            )
            var existingIDs = Set(seriesList.map(\.id))
            let uniquePage = page.filter { existingIDs.insert($0.id).inserted }
            seriesList.append(contentsOf: uniquePage)
            seriesOffset += page.count
            hasMoreSeries = page.count == pageSize
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Category Visibility

    public func isCategoryHidden(_ categoryName: String) -> Bool {
        repository.hiddenCategories().contains(categoryName)
    }

    public func toggleCategoryVisibility(_ categoryName: String) async {
        let currentlyHidden = isCategoryHidden(categoryName)
        repository.setCategory(categoryName, hidden: !currentlyHidden)
        await loadForActiveSource()
    }

    public func allUnfilteredCategories() async -> [CategorySummary] {
        guard let sourceID = activeSourceID else { return [] }
        async let l = repository.fetchCategories(sourceID: sourceID, kind: .live, excludedCategories: [])
        async let m = repository.fetchCategories(sourceID: sourceID, kind: .movie, excludedCategories: [])
        async let s = repository.fetchCategories(sourceID: sourceID, kind: .series, excludedCategories: [])
        let combined = ((try? await l) ?? []) + ((try? await m) ?? []) + ((try? await s) ?? [])
        var seen = Set<String>()
        return combined.filter { seen.insert($0.name).inserted }
    }

    // MARK: - Favorites & Search

    public func isFavorite(_ streamID: String) -> Bool {
        favoriteIDs.contains(streamID)
    }

    public func toggleFavorite(_ item: StreamItem) {
        do {
            let added = try repository.toggleFavorite(item: item)
            if added {
                favoriteIDs.insert(item.id)
            } else {
                favoriteIDs.remove(item.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        searchOffset = 0
        hasMoreSearchResults = false
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let sourceID = activeSourceID else {
            searchResults = []
            isSearching = false
            return
        }

        let scopeKind = searchScope.streamKind
        let excluded = Array(repository.hiddenCategories())
        isSearching = true

        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled, let self else { return }
            do {
                let hits = try await repository.search(
                    sourceID: sourceID,
                    query: query,
                    kind: scopeKind,
                    limit: self.searchPageSize,
                    offset: 0,
                    excludedCategories: excluded
                )
                guard !Task.isCancelled else { return }
                self.searchResults = hits
                self.searchOffset = hits.count
                self.hasMoreSearchResults = hits.count == self.searchPageSize
                self.isSearching = false
            } catch {
                self.isSearching = false
            }
        }
    }

    public func loadMoreSearchResults() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty,
              let sourceID = activeSourceID,
              hasMoreSearchResults,
              !isLoadingMoreSearch else {
            return
        }

        isLoadingMoreSearch = true
        defer { isLoadingMoreSearch = false }

        do {
            let nextHits = try await repository.search(
                sourceID: sourceID,
                query: query,
                kind: searchScope.streamKind,
                limit: searchPageSize,
                offset: searchOffset,
                excludedCategories: Array(repository.hiddenCategories())
            )
            let existingIDs = Set(searchResults.map(\.id))
            let appended = nextHits.filter { !existingIDs.contains($0.id) }
            searchResults.append(contentsOf: appended)
            searchOffset += nextHits.count
            hasMoreSearchResults = nextHits.count == searchPageSize
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func recordSearchHistory(_ query: String) {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2 else { return }
        recentSearches.removeAll { $0.caseInsensitiveCompare(clean) == .orderedSame }
        recentSearches.insert(clean, at: 0)
        if recentSearches.count > 10 {
            recentSearches = Array(recentSearches.prefix(10))
        }
        UserDefaults.standard.set(recentSearches, forKey: Self.recentSearchesDefaultsKey)
    }

    public func removeSearchHistoryItem(_ query: String) {
        recentSearches.removeAll { $0 == query }
        UserDefaults.standard.set(recentSearches, forKey: Self.recentSearchesDefaultsKey)
    }

    public func clearSearchHistory() {
        recentSearches = []
        UserDefaults.standard.removeObject(forKey: Self.recentSearchesDefaultsKey)
    }

    public func refreshLiveEPG() async {
        await refreshEPG(for: liveChannels + recentLiveChannels)
    }

    private func refreshEPG(for channels: [StreamItem]) async {
        let tvgIDs = channels.compactMap(\.tvgID)
        guard !tvgIDs.isEmpty else { return }
        if let fetched = try? await repository.fetchEPG(forTvgIDs: tvgIDs) {
            for (key, value) in fetched {
                epgMap[key] = value
            }
        }
    }

    private func resetAll() {
        activeSourceID = nil
        liveCategories = []
        movieCategories = []
        seriesCategories = []
        liveChannels = []
        recentLiveChannels = []
        movies = []
        seriesList = []
        epgMap = [:]
        continueWatchingMovies = []
        continueWatchingEpisodes = []
        favoriteIDs = []
        searchResults = []
        hasMoreSearchResults = false
    }
}
