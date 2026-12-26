import Foundation
#if canImport(SwiftData)
import SwiftData
#endif

public enum RepositoryError: Error, LocalizedError, Sendable {
    case invalidPlaylistURL
    case emptyPlaylist
    case httpError(Int)
    case localFileRefreshRequired

    public var errorDescription: String? {
        switch self {
        case .invalidPlaylistURL:
            return "Geçerli bir M3U veya EPG URL adresi girin."
        case .emptyPlaylist:
            return "Bu listeden oynatılabilir akış bulunamadı."
        case .httpError(let statusCode):
            return "Sunucu HTTP \(statusCode) hatası döndürdü."
        case .localFileRefreshRequired:
            return "Yerel M3U dosyaları sunucudan yenilenemez. Ayarlar'dan 'Dosyayı Yeniden Seç' seçeneğini kullanın."
        }
    }
}

#if canImport(SwiftData)
@MainActor
public final class PlaylistRepository {
    private let modelContext: ModelContext
    private let catalogStore: CatalogStore
    private let downloadManager: OfflineDownloadManager?
    private let m3uParser: M3UParser
    private let xtreamService: XtreamService
    private let epgParser: EPGParser
    private let session: URLSession

    public init(
        modelContext: ModelContext,
        catalogStore: CatalogStore,
        downloadManager: OfflineDownloadManager? = nil,
        m3uParser: M3UParser = M3UParser(),
        xtreamService: XtreamService = XtreamService(),
        epgParser: EPGParser = EPGParser(),
        session: URLSession = .shared
    ) {
        self.modelContext = modelContext
        self.catalogStore = catalogStore
        self.downloadManager = downloadManager
        self.m3uParser = m3uParser
        self.xtreamService = xtreamService
        self.epgParser = epgParser
        self.session = session
    }

    // MARK: - Source Management

    @discardableResult
    public func importM3U(
        name: String,
        urlString: String,
        epgURLString: String? = nil,
        onProgress: @MainActor @Sendable (ImportProgress) -> Void = { _ in }
    ) async throws -> PlaylistSource {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL), url.scheme != nil else {
            throw RepositoryError.invalidPlaylistURL
        }

        onProgress(ImportProgress(phase: "Liste indiriliyor...", parsedItems: 0, fractionCompleted: nil))
        var request = URLRequest(url: url)
        request.timeoutInterval = 90
        request.setValue(NetworkConfig.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        try validateHTTPResponse(response)

        return try await importM3UData(
            name: name,
            data: data,
            sourceURLString: trimmedURL,
            epgURLString: epgURLString,
            onProgress: onProgress
        )
    }

    @discardableResult
    public func importM3UData(
        name: String,
        data: Data,
        sourceURLString: String? = nil,
        epgURLString: String? = nil,
        onProgress: @MainActor @Sendable (ImportProgress) -> Void = { _ in }
    ) async throws -> PlaylistSource {
        let source = PlaylistSource(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "M3U Listem" : name,
            sourceType: .m3uURL,
            m3uURLString: sourceURLString,
            epgURLString: epgURLString?.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        try await catalogStore.beginStaging(sourceID: source.id)

        let counter = ProgressCounter()
        let store = catalogStore
        let stats: CatalogStats
        do {
            stats = try await m3uParser.parse(data: data, sourceID: source.id, batchSize: 2_500) { batch in
                try await store.insertStagingBatch(batch)
                let snap = await counter.add(batch)
                await MainActor.run {
                    onProgress(
                        ImportProgress(
                            phase: "Kanallar ve katalog işleniyor...",
                            parsedItems: snap.total,
                            fractionCompleted: nil,
                            liveCount: snap.live,
                            movieCount: snap.movie,
                            seriesCount: snap.series
                        )
                    )
                }
            }
        } catch {
            await catalogStore.discardStaging(sourceID: source.id)
            throw error
        }

        guard (stats.liveCount + stats.movieCount + stats.episodeCount) > 0 else {
            await catalogStore.discardStaging(sourceID: source.id)
            throw RepositoryError.emptyPlaylist
        }

        _ = try await catalogStore.commitStaging(sourceID: source.id)

        deactivateAllSources()
        source.isActive = true
        source.liveCount = stats.liveCount
        source.movieCount = stats.movieCount
        source.seriesCount = stats.seriesCount
        source.lastSyncedAt = Date()
        modelContext.insert(source)
        do {
            try modelContext.save()
        } catch {
            modelContext.delete(source)
            try? await catalogStore.deleteCatalog(sourceID: source.id)
            throw error
        }

        if let epgURLString, !epgURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            onProgress(
                ImportProgress(
                    phase: "EPG rehberi yükleniyor...",
                    parsedItems: stats.liveCount + stats.movieCount + stats.episodeCount,
                    fractionCompleted: nil,
                    liveCount: stats.liveCount,
                    movieCount: stats.movieCount,
                    seriesCount: stats.seriesCount
                )
            )
            try? await syncEPG(fromURLString: epgURLString, sourceID: source.id)
        }

        return source
    }

    @discardableResult
    public func importXtream(
        name: String,
        host: String,
        username: String,
        password: String,
        epgURLString: String? = nil,
        liveFormat: XtreamLiveFormat = XtreamLiveFormat.preferredDefault,
        onProgress: @MainActor @Sendable (ImportProgress) -> Void = { _ in }
    ) async throws -> PlaylistSource {
        onProgress(ImportProgress(phase: "Xtream hesabı doğrulanıyor...", parsedItems: 0, fractionCompleted: 0.05))
        let auth = try await xtreamService.authenticate(host: host, username: username, password: password)

        let source = PlaylistSource(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Ev IPTV" : name,
            sourceType: .xtreamCodes,
            xtreamHost: host.trimmingCharacters(in: .whitespacesAndNewlines),
            xtreamUsername: username.trimmingCharacters(in: .whitespacesAndNewlines),
            xtreamPassword: nil,
            epgURLString: epgURLString?.trimmingCharacters(in: .whitespacesAndNewlines),
            xtreamLiveFormatRaw: liveFormat.rawValue
        )
        applyXtreamAccountInfo(auth.userInfo, to: source)
        KeychainHelper.saveSecret(password, account: "xtream_pw_\(source.id)")

        do {
            try await ingestXtreamCatalog(into: source, skipAuthRefresh: true, onProgress: onProgress)
        } catch {
            KeychainHelper.deleteSecret(account: "xtream_pw_\(source.id)")
            try? await catalogStore.deleteCatalog(sourceID: source.id)
            throw error
        }

        deactivateAllSources()
        source.isActive = true
        modelContext.insert(source)
        do {
            try modelContext.save()
        } catch {
            modelContext.delete(source)
            KeychainHelper.deleteSecret(account: "xtream_pw_\(source.id)")
            try? await catalogStore.deleteCatalog(sourceID: source.id)
            throw error
        }
        return source
    }

    public func updateSource(
        _ source: PlaylistSource,
        name: String,
        m3uURLString: String? = nil,
        xtreamHost: String? = nil,
        xtreamUsername: String? = nil,
        xtreamPassword: String? = nil,
        epgURLString: String? = nil,
        liveFormat: XtreamLiveFormat? = nil
    ) throws {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            source.name = trimmedName
        }
        if let m3uURLString {
            let trimmed = m3uURLString.trimmingCharacters(in: .whitespacesAndNewlines)
            source.m3uURLString = trimmed.isEmpty ? nil : trimmed
        }
        if let xtreamHost {
            let trimmed = xtreamHost.trimmingCharacters(in: .whitespacesAndNewlines)
            source.xtreamHost = trimmed.isEmpty ? nil : trimmed
        }
        if let xtreamUsername {
            let trimmed = xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines)
            source.xtreamUsername = trimmed.isEmpty ? nil : trimmed
        }
        if let xtreamPassword, !xtreamPassword.isEmpty {
            KeychainHelper.saveSecret(xtreamPassword, account: "xtream_pw_\(source.id)")
            source.xtreamPassword = nil
        }
        if let epgURLString {
            let trimmed = epgURLString.trimmingCharacters(in: .whitespacesAndNewlines)
            source.epgURLString = trimmed.isEmpty ? nil : trimmed
        }
        if let liveFormat {
            source.xtreamLiveFormat = liveFormat
        }
        try modelContext.save()
    }

    public func refreshSource(
        _ source: PlaylistSource,
        onProgress: @MainActor @Sendable (ImportProgress) -> Void = { _ in }
    ) async throws {
        switch source.sourceType {
        case .m3uURL:
            guard let rawURL = source.m3uURLString?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawURL.isEmpty else {
                throw RepositoryError.localFileRefreshRequired
            }
            guard let url = URL(string: rawURL), url.scheme != nil else {
                throw RepositoryError.invalidPlaylistURL
            }
            onProgress(ImportProgress(phase: "Liste yenileniyor...", parsedItems: 0, fractionCompleted: nil))
            var request = URLRequest(url: url)
            request.timeoutInterval = 90
            request.setValue(NetworkConfig.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: request)
            try validateHTTPResponse(response)

            try await catalogStore.beginStaging(sourceID: source.id)

            let counter = ProgressCounter()
            let store = catalogStore
            let stats: CatalogStats
            do {
                stats = try await m3uParser.parse(data: data, sourceID: source.id, batchSize: 2_500) { batch in
                    try await store.insertStagingBatch(batch)
                    let snap = await counter.add(batch)
                    await MainActor.run {
                        onProgress(
                            ImportProgress(
                                phase: "Katalog güncelleniyor...",
                                parsedItems: snap.total,
                                fractionCompleted: nil,
                                liveCount: snap.live,
                                movieCount: snap.movie,
                                seriesCount: snap.series
                            )
                        )
                    }
                }
            } catch {
                await catalogStore.discardStaging(sourceID: source.id)
                throw error
            }

            guard (stats.liveCount + stats.movieCount + stats.episodeCount) > 0 else {
                await catalogStore.discardStaging(sourceID: source.id)
                throw RepositoryError.emptyPlaylist
            }

            _ = try await catalogStore.commitStaging(sourceID: source.id)
            source.liveCount = stats.liveCount
            source.movieCount = stats.movieCount
            source.seriesCount = stats.seriesCount
            source.lastSyncedAt = Date()
            try modelContext.save()

            if let epg = source.epgURLString, !epg.isEmpty {
                try? await syncEPG(fromURLString: epg, sourceID: source.id)
            }
        case .xtreamCodes:
            try await ingestXtreamCatalog(into: source, onProgress: onProgress)
        }
    }

    public func replaceLocalM3UFile(
        for source: PlaylistSource,
        data: Data,
        onProgress: @MainActor @Sendable (ImportProgress) -> Void = { _ in }
    ) async throws {
        try await catalogStore.beginStaging(sourceID: source.id)
        let counter = ProgressCounter()
        let store = catalogStore
        let stats: CatalogStats
        do {
            stats = try await m3uParser.parse(data: data, sourceID: source.id, batchSize: 2_500) { batch in
                try await store.insertStagingBatch(batch)
                let snap = await counter.add(batch)
                await MainActor.run {
                    onProgress(
                        ImportProgress(
                            phase: "Yerel liste güncelleniyor...",
                            parsedItems: snap.total,
                            fractionCompleted: nil,
                            liveCount: snap.live,
                            movieCount: snap.movie,
                            seriesCount: snap.series
                        )
                    )
                }
            }
        } catch {
            await catalogStore.discardStaging(sourceID: source.id)
            throw error
        }

        guard (stats.liveCount + stats.movieCount + stats.episodeCount) > 0 else {
            await catalogStore.discardStaging(sourceID: source.id)
            throw RepositoryError.emptyPlaylist
        }

        _ = try await catalogStore.commitStaging(sourceID: source.id)
        source.liveCount = stats.liveCount
        source.movieCount = stats.movieCount
        source.seriesCount = stats.seriesCount
        source.lastSyncedAt = Date()
        try modelContext.save()
    }

    public func setActiveSource(_ source: PlaylistSource) throws {
        deactivateAllSources()
        source.isActive = true
        try modelContext.save()
    }

    public func deleteSource(_ source: PlaylistSource) async throws {
        let deletedID = source.id
        KeychainHelper.deleteSecret(account: "xtream_pw_\(deletedID)")
        downloadManager?.deleteDownloads(forSourceID: deletedID)

        let favDescriptor = FetchDescriptor<FavoriteRecord>(
            predicate: #Predicate { $0.sourceID == deletedID }
        )
        for fav in (try? modelContext.fetch(favDescriptor)) ?? [] {
            modelContext.delete(fav)
        }

        let progressDescriptor = FetchDescriptor<WatchProgressRecord>(
            predicate: #Predicate { $0.sourceID == deletedID }
        )
        for progress in (try? modelContext.fetch(progressDescriptor)) ?? [] {
            modelContext.delete(progress)
        }

        UserDefaults.standard.removeObject(forKey: "prism_recent_live_ids_\(deletedID)")
        modelContext.delete(source)
        try await catalogStore.deleteCatalog(sourceID: deletedID)

        let remaining = fetchSources()
        if let first = remaining.first, !remaining.contains(where: \.isActive) {
            first.isActive = true
        }
        try modelContext.save()
    }

    public func fetchSources() -> [PlaylistSource] {
        let descriptor = FetchDescriptor<PlaylistSource>(sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    public func activeSource() -> PlaylistSource? {
        let sources = fetchSources()
        return sources.first(where: \.isActive) ?? sources.first
    }

    // MARK: - Catalog Queries

    public func fetchStats(sourceID: String) async throws -> CatalogStats {
        try await catalogStore.fetchStats(sourceID: sourceID)
    }

    public func fetchCategories(
        sourceID: String,
        kind: StreamKind,
        excludedCategories: [String] = []
    ) async throws -> [CategorySummary] {
        try await catalogStore.fetchCategories(sourceID: sourceID, kind: kind, excludedCategories: excludedCategories)
    }

    public func fetchStreams(
        sourceID: String,
        kind: StreamKind,
        category: String? = nil,
        limit: Int = 100,
        offset: Int = 0,
        sortOrder: CatalogSortOrder = .defaultOrder,
        excludedCategories: [String] = []
    ) async throws -> [StreamItem] {
        try await catalogStore.fetchStreams(
            sourceID: sourceID,
            kind: kind,
            category: category,
            limit: limit,
            offset: offset,
            sortOrder: sortOrder,
            excludedCategories: excludedCategories
        )
    }

    public func fetchStreams(ids: [String], kind: StreamKind? = nil) async throws -> [StreamItem] {
        try await catalogStore.fetchStreams(ids: ids, kind: kind)
    }

    public func fetchEPGChannels(
        sourceID: String,
        limit: Int = 250,
        excludedCategories: [String] = []
    ) async throws -> [StreamItem] {
        try await catalogStore.fetchEPGChannels(
            sourceID: sourceID,
            limit: limit,
            excludedCategories: excludedCategories
        )
    }

    public func fetchSeriesSummaries(
        sourceID: String,
        category: String? = nil,
        limit: Int = 60,
        offset: Int = 0,
        sortOrder: CatalogSortOrder = .defaultOrder,
        excludedCategories: [String] = []
    ) async throws -> [SeriesSummary] {
        try await catalogStore.fetchSeriesSummaries(
            sourceID: sourceID,
            category: category,
            limit: limit,
            offset: offset,
            sortOrder: sortOrder,
            excludedCategories: excludedCategories
        )
    }

    public func fetchSeriesSummaries(sourceID: String, seriesKeys: [String]) async throws -> [SeriesSummary] {
        try await catalogStore.fetchSeriesSummaries(sourceID: sourceID, seriesKeys: seriesKeys)
    }

    public func fetchEpisodes(sourceID: String, seriesKey: String, season: Int? = nil) async throws -> [EpisodeItem] {
        try await catalogStore.fetchEpisodes(sourceID: sourceID, seriesKey: seriesKey, season: season)
    }

    public func loadXtreamSeriesEpisodes(
        sourceID: String,
        seriesKey: String,
        seriesTitle: String,
        groupTitle: String
    ) async throws -> [EpisodeItem] {
        let marker = "_xtream_ser_"
        guard let markerRange = seriesKey.range(of: marker) else {
            return try await catalogStore.fetchEpisodes(sourceID: sourceID, seriesKey: seriesKey, season: nil)
        }
        let xtreamSeriesID = String(seriesKey[markerRange.upperBound...])
        guard let source = fetchSources().first(where: { $0.id == sourceID }),
              let host = source.xtreamHost,
              let username = source.xtreamUsername,
              let password = resolvedXtreamPassword(for: source) else {
            return []
        }

        let placeholderMeta = try? await catalogStore.fetchSeriesPlaceholderMetadata(sourceID: sourceID, seriesKey: seriesKey)

        let info = try await xtreamService.fetchSeriesInfo(
            host: host,
            username: username,
            password: password,
            seriesID: xtreamSeriesID
        )

        var mappedStreams: [StreamItem] = []
        var order = 0
        for (seasonKey, rawEpisodes) in (info.episodes ?? [:]) {
            let fallbackSeason = Int(seasonKey) ?? 1
            for dto in rawEpisodes {
                try Task.checkCancellation()
                let sNum = dto.season?.intValue ?? fallbackSeason
                let eNum = dto.episodeNum?.intValue ?? (order + 1)
                let epURL = try await xtreamService.buildEpisodeStreamURL(
                    host: host,
                    username: username,
                    password: password,
                    episodeID: dto.id.value,
                    ext: dto.containerExtension
                )
                let epTitle = dto.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "\(eNum). Bölüm"
                mappedStreams.append(
                    StreamItem(
                        id: "\(sourceID)_xtream_ep_\(dto.id.value)",
                        sourceID: sourceID,
                        kind: .series,
                        name: epTitle,
                        cleanTitle: seriesTitle,
                        groupTitle: groupTitle,
                        cleanGroupTitle: groupTitle,
                        streamURL: epURL,
                        logoURL: dto.info?.movieImage ?? info.info?.cover ?? placeholderMeta?.logoURL,
                        backdropURL: info.info?.backdropPath?.first ?? placeholderMeta?.backdropURL,
                        quality: .fhd,
                        containerFormat: StreamContainerFormat.detect(from: epURL),
                        year: info.info?.releaseDate.flatMap(M3UParser.extractYear)
                            ?? placeholderMeta?.year
                            ?? M3UParser.extractYear(from: seriesTitle),
                        rating: info.info?.rating?.doubleValue ?? placeholderMeta?.rating,
                        synopsis: dto.info?.plot ?? info.info?.plot ?? placeholderMeta?.synopsis,
                        seriesKey: seriesKey,
                        seasonNumber: sNum,
                        episodeNumber: eNum,
                        durationSeconds: dto.info?.durationSecs?.intValue,
                        addedOrder: placeholderMeta?.addedOrder ?? order
                    )
                )
                order += 1
            }
        }

        if !mappedStreams.isEmpty {
            try await catalogStore.deleteSeriesPlaceholder(sourceID: sourceID, seriesKey: seriesKey)
            try await insertInChunks(mappedStreams, chunkSize: 500)
        }

        return try await catalogStore.fetchEpisodes(sourceID: sourceID, seriesKey: seriesKey, season: nil)
    }

    public func search(
        sourceID: String,
        query: String,
        kind: StreamKind? = nil,
        limit: Int = 60,
        offset: Int = 0,
        excludedCategories: [String] = []
    ) async throws -> [StreamItem] {
        try await catalogStore.search(
            sourceID: sourceID,
            query: query,
            kind: kind,
            limit: limit,
            offset: offset,
            excludedCategories: excludedCategories
        )
    }

    public func fetchEPG(forTvgIDs tvgIDs: [String], sourceID: String? = nil, at date: Date = Date()) async throws -> [String: ChannelEPGPair] {
        try await catalogStore.fetchEPG(forTvgIDs: tvgIDs, sourceID: sourceID ?? activeSource()?.id, at: date)
    }

    public func matchCatalogItems(sourceID: String, titles: [String]) async throws -> CatalogTitleMatches {
        try await catalogStore.matchCatalogItems(sourceID: sourceID, titles: titles)
    }

    public func fetchEPGSchedule(
        forTvgIDs tvgIDs: [String],
        sourceID: String? = nil,
        from startDate: Date,
        to endDate: Date
    ) async throws -> [String: [EPGProgram]] {
        try await catalogStore.fetchEPGSchedule(forTvgIDs: tvgIDs, sourceID: sourceID ?? activeSource()?.id, from: startDate, to: endDate)
    }

    public func refreshEPG(for source: PlaylistSource) async throws {
        if let epgURL = source.epgURLString?.trimmingCharacters(in: .whitespacesAndNewlines), !epgURL.isEmpty {
            try await syncEPG(fromURLString: epgURL, sourceID: source.id)
            return
        }
        if source.sourceType == .xtreamCodes,
           let host = source.xtreamHost,
           let username = source.xtreamUsername,
           let password = resolvedXtreamPassword(for: source) {
            let url = try await xtreamService.buildXMLTVURL(host: host, username: username, password: password)
            try await syncEPG(fromURLString: url.absoluteString, sourceID: source.id)
        }
    }

    // MARK: - Favorites & Watch Progress

    public func isFavorite(streamID: String) -> Bool {
        let descriptor = FetchDescriptor<FavoriteRecord>(
            predicate: #Predicate { $0.streamID == streamID }
        )
        return ((try? modelContext.fetchCount(descriptor)) ?? 0) > 0
    }

    public func favoriteIDs(sourceID: String) -> Set<String> {
        let descriptor = FetchDescriptor<FavoriteRecord>(
            predicate: #Predicate { $0.sourceID == sourceID }
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        return Set(rows.map(\.streamID))
    }

    public func favoriteCount(sourceID: String, kind: StreamKind) -> Int {
        let kindRaw = kind.rawValue
        let descriptor = FetchDescriptor<FavoriteRecord>(
            predicate: #Predicate { $0.sourceID == sourceID && $0.kindRaw == kindRaw }
        )
        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    public func favoriteIDs(sourceID: String, kind: StreamKind) -> [String] {
        let kindRaw = kind.rawValue
        let descriptor = FetchDescriptor<FavoriteRecord>(
            predicate: #Predicate { $0.sourceID == sourceID && $0.kindRaw == kindRaw }
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        return rows.map(\.streamID)
    }

    @discardableResult
    public func toggleFavorite(item: StreamItem) throws -> Bool {
        let targetID = item.id
        let descriptor = FetchDescriptor<FavoriteRecord>(
            predicate: #Predicate { $0.streamID == targetID }
        )
        if let existing = try modelContext.fetch(descriptor).first {
            modelContext.delete(existing)
            try modelContext.save()
            return false
        }

        let record = FavoriteRecord(
            streamID: item.id,
            sourceID: item.sourceID,
            kind: item.kind,
            title: item.cleanTitle,
            posterURLString: item.logoURL
        )
        modelContext.insert(record)
        try modelContext.save()
        return true
    }

    public func saveWatchProgress(
        item: StreamItem,
        positionSeconds: Double,
        durationSeconds: Double
    ) throws {
        guard durationSeconds > 30, positionSeconds >= 10 else { return }
        let targetID = item.id
        let descriptor = FetchDescriptor<WatchProgressRecord>(
            predicate: #Predicate { $0.streamID == targetID }
        )

        if let existing = try modelContext.fetch(descriptor).first {
            existing.positionSeconds = positionSeconds
            existing.durationSeconds = durationSeconds
            existing.updatedAt = Date()
        } else {
            let record = WatchProgressRecord(
                streamID: item.id,
                sourceID: item.sourceID,
                kind: item.kind,
                seriesKey: item.seriesKey,
                seasonNumber: item.seasonNumber,
                episodeNumber: item.episodeNumber,
                title: item.cleanTitle,
                posterURLString: item.backdropURL ?? item.logoURL,
                positionSeconds: positionSeconds,
                durationSeconds: durationSeconds
            )
            modelContext.insert(record)
        }
        try modelContext.save()
    }

    public func fetchContinueWatching(sourceID: String, kind: StreamKind? = nil, limit: Int = 20) -> [WatchProgressRecord] {
        let kindRaw = kind?.rawValue
        let descriptor: FetchDescriptor<WatchProgressRecord>
        if let kindRaw {
            descriptor = FetchDescriptor<WatchProgressRecord>(
                predicate: #Predicate { $0.sourceID == sourceID && $0.kindRaw == kindRaw },
                sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
            )
        } else {
            descriptor = FetchDescriptor<WatchProgressRecord>(
                predicate: #Predicate { $0.sourceID == sourceID },
                sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
            )
        }
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        return Array(rows.filter { $0.progressFraction > 0.02 && $0.progressFraction < 0.94 }.prefix(limit))
    }

    public func removeWatchProgress(streamID: String) throws {
        let targetID = streamID
        let descriptor = FetchDescriptor<WatchProgressRecord>(
            predicate: #Predicate { $0.streamID == targetID }
        )
        for existing in try modelContext.fetch(descriptor) {
            modelContext.delete(existing)
        }
        try modelContext.save()
    }

    public func watchProgressPosition(streamID: String) -> Double {
        let targetID = streamID
        let descriptor = FetchDescriptor<WatchProgressRecord>(
            predicate: #Predicate { $0.streamID == targetID }
        )
        guard let record = (try? modelContext.fetch(descriptor))?.first,
              record.progressFraction > 0.02,
              record.progressFraction < 0.94 else {
            return 0
        }
        return record.positionSeconds
    }

    public func fetchWatchProgressForSeries(sourceID: String, seriesKey: String) -> [String: WatchProgressRecord] {
        let descriptor = FetchDescriptor<WatchProgressRecord>(
            predicate: #Predicate { $0.sourceID == sourceID && $0.seriesKey == seriesKey }
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        var map: [String: WatchProgressRecord] = [:]
        for row in rows {
            map[row.streamID] = row
        }
        return map
    }

    // MARK: - Hidden Categories & Recent Live Channels

    private static let hiddenCategoriesDefaultsKey = "prism_hidden_categories"

    public func hiddenCategories() -> Set<String> {
        let array = UserDefaults.standard.stringArray(forKey: Self.hiddenCategoriesDefaultsKey) ?? []
        return Set(array)
    }

    public func setCategory(_ category: String, hidden: Bool) {
        var current = hiddenCategories()
        if hidden {
            current.insert(category)
        } else {
            current.remove(category)
        }
        UserDefaults.standard.set(Array(current).sorted(), forKey: Self.hiddenCategoriesDefaultsKey)
    }

    public func recordWatchedLiveChannel(sourceID: String, streamID: String) {
        let key = "prism_recent_live_ids_\(sourceID)"
        var list = UserDefaults.standard.stringArray(forKey: key) ?? []
        list.removeAll { $0 == streamID }
        list.insert(streamID, at: 0)
        if list.count > 12 {
            list = Array(list.prefix(12))
        }
        UserDefaults.standard.set(list, forKey: key)
    }

    public func recentLiveChannelIDs(sourceID: String) -> [String] {
        UserDefaults.standard.stringArray(forKey: "prism_recent_live_ids_\(sourceID)") ?? []
    }

    public func xtreamPassword(for source: PlaylistSource) -> String {
        resolvedXtreamPassword(for: source) ?? ""
    }

    // MARK: - Private Xtream / EPG Helpers

    private func deactivateAllSources() {
        for existing in fetchSources() {
            existing.isActive = false
        }
    }

    private func resolvedXtreamPassword(for source: PlaylistSource) -> String? {
        if let keychainSecret = KeychainHelper.loadSecret(account: "xtream_pw_\(source.id)"), !keychainSecret.isEmpty {
            return keychainSecret
        }
        if let legacy = source.xtreamPassword, !legacy.isEmpty {
            KeychainHelper.saveSecret(legacy, account: "xtream_pw_\(source.id)")
            source.xtreamPassword = nil
            try? modelContext.save()
            return legacy
        }
        return nil
    }

    private func ingestXtreamCatalog(
        into source: PlaylistSource,
        skipAuthRefresh: Bool = false,
        onProgress: @MainActor @Sendable (ImportProgress) -> Void
    ) async throws {
        guard let host = source.xtreamHost,
              let username = source.xtreamUsername,
              let password = resolvedXtreamPassword(for: source) else {
            throw RepositoryError.invalidPlaylistURL
        }

        if !skipAuthRefresh,
           let auth = try? await xtreamService.authenticate(host: host, username: username, password: password) {
            applyXtreamAccountInfo(auth.userInfo, to: source)
        }

        let liveFormat = source.xtreamLiveFormat
        let liveContainer: StreamContainerFormat = (liveFormat == .m3u8) ? .hls : .mpegTS

        onProgress(ImportProgress(phase: "Kategoriler alınıyor...", parsedItems: 0, fractionCompleted: 0.15))
        async let liveCatsTask = xtreamService.fetchLiveCategories(host: host, username: username, password: password)
        async let vodCatsTask = xtreamService.fetchVODCategories(host: host, username: username, password: password)
        async let seriesCatsTask = xtreamService.fetchSeriesCategories(host: host, username: username, password: password)

        let liveCats = Dictionary((try await liveCatsTask).map { ($0.categoryID.value, $0.categoryName) }, uniquingKeysWith: { first, _ in first })
        let vodCats = Dictionary((try await vodCatsTask).map { ($0.categoryID.value, $0.categoryName) }, uniquingKeysWith: { first, _ in first })
        let seriesCats = Dictionary((try await seriesCatsTask).map { ($0.categoryID.value, $0.categoryName) }, uniquingKeysWith: { first, _ in first })

        var orderCounter = 0
        var liveTotal = 0
        var vodTotal = 0
        var seriesTotal = 0
        let batchSize = 2_500

        try await catalogStore.beginStaging(sourceID: source.id)
        do {
            onProgress(ImportProgress(phase: "Canlı kanallar alınıyor...", parsedItems: orderCounter, fractionCompleted: 0.35))
            let liveDTOs = try await xtreamService.fetchLiveStreams(host: host, username: username, password: password)
            var liveChunk: [StreamItem] = []
            liveChunk.reserveCapacity(batchSize)

            for dto in liveDTOs {
                try Task.checkCancellation()
                let name = dto.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Kanal \(dto.streamID.value)"
                let rawGroup = dto.categoryID.flatMap { liveCats[$0.value] } ?? "Canlı TV"
                let url = try await xtreamService.buildLiveStreamURL(
                    host: host,
                    username: username,
                    password: password,
                    streamID: dto.streamID.value,
                    ext: liveFormat.rawValue
                )
                liveChunk.append(
                    StreamItem(
                        id: "\(source.id)_live_\(dto.streamID.value)",
                        sourceID: source.id,
                        kind: .live,
                        name: name,
                        cleanTitle: M3UParser.cleanDisplayTitle(name, stripEpisodeSuffix: false),
                        groupTitle: rawGroup,
                        cleanGroupTitle: M3UParser.cleanGroupTitle(rawGroup),
                        streamURL: url,
                        logoURL: dto.streamIcon,
                        tvgID: dto.epgChannelID,
                        quality: StreamQuality.detect(from: name, groupTitle: rawGroup),
                        containerFormat: liveContainer,
                        addedOrder: orderCounter
                    )
                )
                orderCounter += 1
                liveTotal += 1
                if liveChunk.count >= batchSize {
                    try await catalogStore.insertStagingBatch(liveChunk)
                    liveChunk.removeAll(keepingCapacity: true)
                    onProgress(ImportProgress(phase: "Canlı kanallar işleniyor...", parsedItems: orderCounter, fractionCompleted: 0.45, liveCount: liveTotal, movieCount: vodTotal, seriesCount: seriesTotal))
                }
            }
            if !liveChunk.isEmpty {
                try await catalogStore.insertStagingBatch(liveChunk)
                liveChunk.removeAll(keepingCapacity: false)
            }

            onProgress(ImportProgress(phase: "Film arşivi alınıyor...", parsedItems: orderCounter, fractionCompleted: 0.6, liveCount: liveTotal, movieCount: vodTotal, seriesCount: seriesTotal))
            let vodDTOs = try await xtreamService.fetchVODStreams(host: host, username: username, password: password)
            var vodChunk: [StreamItem] = []
            vodChunk.reserveCapacity(batchSize)

            for dto in vodDTOs {
                try Task.checkCancellation()
                let name = dto.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Film \(dto.streamID.value)"
                let rawGroup = dto.categoryID.flatMap { vodCats[$0.value] } ?? "Filmler"
                let url = try await xtreamService.buildMovieStreamURL(
                    host: host,
                    username: username,
                    password: password,
                    streamID: dto.streamID.value,
                    ext: dto.containerExtension
                )
                vodChunk.append(
                    StreamItem(
                        id: "\(source.id)_movie_\(dto.streamID.value)",
                        sourceID: source.id,
                        kind: .movie,
                        name: name,
                        cleanTitle: M3UParser.cleanDisplayTitle(name, stripEpisodeSuffix: false),
                        groupTitle: rawGroup,
                        cleanGroupTitle: M3UParser.cleanGroupTitle(rawGroup),
                        streamURL: url,
                        logoURL: dto.streamIcon,
                        quality: StreamQuality.detect(from: name, groupTitle: rawGroup),
                        containerFormat: StreamContainerFormat.detect(from: url),
                        year: M3UParser.extractYear(from: name),
                        rating: dto.rating?.doubleValue,
                        addedOrder: orderCounter
                    )
                )
                orderCounter += 1
                vodTotal += 1
                if vodChunk.count >= batchSize {
                    try await catalogStore.insertStagingBatch(vodChunk)
                    vodChunk.removeAll(keepingCapacity: true)
                    onProgress(ImportProgress(phase: "Filmler işleniyor...", parsedItems: orderCounter, fractionCompleted: 0.72, liveCount: liveTotal, movieCount: vodTotal, seriesCount: seriesTotal))
                }
            }
            if !vodChunk.isEmpty {
                try await catalogStore.insertStagingBatch(vodChunk)
                vodChunk.removeAll(keepingCapacity: false)
            }

            onProgress(ImportProgress(phase: "Dizi kataloğu alınıyor...", parsedItems: orderCounter, fractionCompleted: 0.85, liveCount: liveTotal, movieCount: vodTotal, seriesCount: seriesTotal))
            let seriesDTOs = try await xtreamService.fetchSeries(host: host, username: username, password: password)
            var seriesChunk: [StreamItem] = []
            seriesChunk.reserveCapacity(batchSize)

            for dto in seriesDTOs {
                try Task.checkCancellation()
                let title = dto.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Dizi \(dto.seriesID.value)"
                let rawGroup = dto.categoryID.flatMap { seriesCats[$0.value] } ?? "Diziler"
                seriesChunk.append(
                    StreamItem(
                        id: "\(source.id)_series_meta_\(dto.seriesID.value)",
                        sourceID: source.id,
                        kind: .series,
                        name: title,
                        cleanTitle: M3UParser.cleanDisplayTitle(title, stripEpisodeSuffix: false),
                        groupTitle: rawGroup,
                        cleanGroupTitle: M3UParser.cleanGroupTitle(rawGroup),
                        streamURL: "",
                        logoURL: dto.cover,
                        backdropURL: dto.backdropPath?.first,
                        quality: StreamQuality.detect(from: title, groupTitle: rawGroup),
                        containerFormat: .mkv,
                        year: dto.releaseDate.flatMap(M3UParser.extractYear) ?? M3UParser.extractYear(from: title),
                        rating: dto.rating?.doubleValue,
                        synopsis: dto.plot,
                        seriesKey: "\(source.id)_xtream_ser_\(dto.seriesID.value)",
                        seasonNumber: 1,
                        episodeNumber: 1,
                        addedOrder: orderCounter
                    )
                )
                orderCounter += 1
                seriesTotal += 1
                if seriesChunk.count >= batchSize {
                    try await catalogStore.insertStagingBatch(seriesChunk)
                    seriesChunk.removeAll(keepingCapacity: true)
                    onProgress(ImportProgress(phase: "Diziler işleniyor...", parsedItems: orderCounter, fractionCompleted: 0.93, liveCount: liveTotal, movieCount: vodTotal, seriesCount: seriesTotal))
                }
            }
            if !seriesChunk.isEmpty {
                try await catalogStore.insertStagingBatch(seriesChunk)
                seriesChunk.removeAll(keepingCapacity: false)
            }

            guard orderCounter > 0 else {
                await catalogStore.discardStaging(sourceID: source.id)
                throw RepositoryError.emptyPlaylist
            }

            _ = try await catalogStore.commitStaging(sourceID: source.id)
        } catch {
            await catalogStore.discardStaging(sourceID: source.id)
            throw error
        }

        let stats = try await catalogStore.fetchStats(sourceID: source.id)
        source.liveCount = stats.liveCount
        source.movieCount = stats.movieCount
        source.seriesCount = stats.seriesCount
        source.lastSyncedAt = Date()
        if source.modelContext != nil {
            try modelContext.save()
        }

        let resolvedEPG = try? await xtreamService.buildXMLTVURL(host: host, username: username, password: password).absoluteString
        if let epg = source.epgURLString ?? resolvedEPG, !epg.isEmpty {
            try? await syncEPG(fromURLString: epg, sourceID: source.id)
        }

        onProgress(
            ImportProgress(
                phase: "Hazır",
                parsedItems: orderCounter,
                fractionCompleted: 1.0,
                liveCount: stats.liveCount,
                movieCount: stats.movieCount,
                seriesCount: stats.seriesCount
            )
        )
    }

    private func applyXtreamAccountInfo(_ userInfo: XtreamUserInfo?, to source: PlaylistSource) {
        guard let userInfo else { return }
        if let expUnix = userInfo.expDate?.doubleValue, expUnix > 0 {
            source.xtreamExpDate = Date(timeIntervalSince1970: expUnix)
        }
        if let maxConn = userInfo.maxConnections?.intValue {
            source.xtreamMaxConnections = maxConn
        }
        if let activeConn = userInfo.activeCons?.intValue {
            source.xtreamActiveConnections = activeConn
        }
    }

    private func insertInChunks(_ items: [StreamItem], chunkSize: Int) async throws {
        guard !items.isEmpty else { return }
        var idx = 0
        while idx < items.count {
            let end = min(idx + chunkSize, items.count)
            try await catalogStore.insertBatch(Array(items[idx..<end]))
            idx = end
        }
    }

    private func validateHTTPResponse(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw RepositoryError.httpError(http.statusCode)
        }
    }

    private func syncEPG(fromURLString rawURL: String, sourceID: String) async throws {
        guard let url = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 90
        request.setValue(NetworkConfig.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        try validateHTTPResponse(response)
        let parsed = await epgParser.parse(data: data)
        if !parsed.isEmpty {
            try await catalogStore.replaceEPG(parsed, sourceID: sourceID)
        }
    }
}

private actor ProgressCounter {
    private var total = 0
    private var live = 0
    private var movie = 0
    private var seriesKeys = Set<String>()

    func add(_ batch: [StreamItem]) -> (total: Int, live: Int, movie: Int, series: Int) {
        total += batch.count
        for item in batch {
            switch item.kind {
            case .live:
                live += 1
            case .movie:
                movie += 1
            case .series:
                seriesKeys.insert(item.seriesKey ?? item.id)
            }
        }
        return (total, live, movie, seriesKeys.count)
    }
}
#endif
