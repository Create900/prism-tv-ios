import Foundation
import SQLite3

public enum CatalogStoreError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case statementFailed(String)
    case executionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let message): return "Veritabanı açılamadı: \(message)"
        case .statementFailed(let message): return "SQL sorgusu hazırlanamadı: \(message)"
        case .executionFailed(let message): return "Veritabanı işlemi başarısız: \(message)"
        }
    }
}

public struct CatalogTitleMatches: Sendable {
    public let movies: [StreamItem]
    public let series: [SeriesSummary]

    public init(movies: [StreamItem] = [], series: [SeriesSummary] = []) {
        self.movies = movies
        self.series = series
    }

    public var isEmpty: Bool {
        movies.isEmpty && series.isEmpty
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public actor CatalogStore {
    nonisolated(unsafe) private var db: OpaquePointer?
    public let databaseURL: URL

    public init(databaseURL: URL? = nil) throws {
        let resolvedURL: URL
        if let databaseURL {
            resolvedURL = databaseURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let folder = appSupport.appendingPathComponent("PrismTV", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            resolvedURL = folder.appendingPathComponent("prism_catalog.sqlite3")
        }

        self.databaseURL = resolvedURL

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(resolvedURL.path, &handle, flags, nil) != SQLITE_OK {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown error"
            if let handle { sqlite3_close(handle) }
            throw CatalogStoreError.openFailed(msg)
        }

        self.db = handle
        try Self.configureAndMigrate(handle)
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    // MARK: - Ingestion & Maintenance

    public func deleteCatalog(sourceID: String) throws {
        try withTransaction { handle in
            let deleteStreams = "DELETE FROM streams WHERE source_id = ?;"
            try Self.executeStatement(handle, sql: deleteStreams) { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }

            let deleteFTS = "DELETE FROM streams_fts WHERE source_id = ?;"
            try Self.executeStatement(handle, sql: deleteFTS) { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }

            let deleteEPG = "DELETE FROM epg_programs WHERE source_id = ?;"
            try Self.executeStatement(handle, sql: deleteEPG) { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }
        }
    }

    public func beginStaging(sourceID: String) throws {
        try withTransaction { handle in
            try Self.executeStatement(handle, sql: "DELETE FROM streams_staging WHERE source_id = ?;") { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }
        }
    }

    public func discardStaging(sourceID: String) {
        try? withTransaction { handle in
            try Self.executeStatement(handle, sql: "DELETE FROM streams_staging WHERE source_id = ?;") { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }
        }
    }

    public func insertStagingBatch(_ items: [StreamItem]) throws {
        guard !items.isEmpty else { return }

        try withTransaction { handle in
            let sql = """
            INSERT OR REPLACE INTO streams_staging (
                id, source_id, kind, name, clean_title, normalized_title, group_title, clean_group_title,
                stream_url, logo_url, backdrop_url, tvg_id, quality, container_format,
                year, rating, synopsis, series_key, season_number, episode_number,
                duration_seconds, added_order
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            let stmt = try Self.prepare(handle, sql: sql)
            defer { sqlite3_finalize(stmt) }
            try Self.insertStreamRows(items, into: stmt, handle: handle)
        }
    }

    @discardableResult
    public func commitStaging(sourceID: String) throws -> Int {
        var insertedCount = 0
        try withTransaction { handle in
            let countSQL = "SELECT COUNT(*) FROM streams_staging WHERE source_id = ?;"
            let countStmt = try Self.prepare(handle, sql: countSQL)
            defer { sqlite3_finalize(countStmt) }
            Self.bindText(countStmt, index: 1, value: sourceID)
            if sqlite3_step(countStmt) == SQLITE_ROW {
                insertedCount = Int(sqlite3_column_int(countStmt, 0))
            }
            guard insertedCount > 0 else {
                try Self.executeStatement(handle, sql: "DELETE FROM streams_staging WHERE source_id = ?;") { stmt in
                    Self.bindText(stmt, index: 1, value: sourceID)
                }
                return
            }

            try Self.executeStatement(handle, sql: "DELETE FROM streams WHERE source_id = ?;") { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }
            try Self.executeStatement(handle, sql: "DELETE FROM streams_fts WHERE source_id = ?;") { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }
            try Self.executeStatement(handle, sql: """
                INSERT INTO streams (
                    id, source_id, kind, name, clean_title, normalized_title, group_title, clean_group_title,
                    stream_url, logo_url, backdrop_url, tvg_id, quality, container_format,
                    year, rating, synopsis, series_key, season_number, episode_number,
                    duration_seconds, added_order
                )
                SELECT
                    id, source_id, kind, name, clean_title, normalized_title, group_title, clean_group_title,
                    stream_url, logo_url, backdrop_url, tvg_id, quality, container_format,
                    year, rating, synopsis, series_key, season_number, episode_number,
                    duration_seconds, added_order
                FROM streams_staging WHERE source_id = ?;
                """) { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }
            try Self.executeStatement(handle, sql: """
                INSERT INTO streams_fts (
                    stream_id, source_id, kind, clean_title, clean_group_title, name
                )
                SELECT id, source_id, kind, clean_title, clean_group_title, name
                FROM streams_staging WHERE source_id = ?;
                """) { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }
            try Self.executeStatement(handle, sql: "DELETE FROM streams_staging WHERE source_id = ?;") { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }
        }
        return insertedCount
    }

    public func replaceCatalog(sourceID: String, items: [StreamItem]) throws {
        guard !items.isEmpty else { return }

        try withTransaction { handle in
            try Self.executeStatement(handle, sql: "DELETE FROM streams WHERE source_id = ?;") { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }
            try Self.executeStatement(handle, sql: "DELETE FROM streams_fts WHERE source_id = ?;") { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }

            let streamSQL = """
            INSERT OR REPLACE INTO streams (
                id, source_id, kind, name, clean_title, normalized_title, group_title, clean_group_title,
                stream_url, logo_url, backdrop_url, tvg_id, quality, container_format,
                year, rating, synopsis, series_key, season_number, episode_number,
                duration_seconds, added_order
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            let ftsSQL = """
            INSERT INTO streams_fts (
                stream_id, source_id, kind, clean_title, clean_group_title, name
            ) VALUES (?, ?, ?, ?, ?, ?);
            """

            let streamStmt = try Self.prepare(handle, sql: streamSQL)
            defer { sqlite3_finalize(streamStmt) }
            let ftsStmt = try Self.prepare(handle, sql: ftsSQL)
            defer { sqlite3_finalize(ftsStmt) }

            try Self.insertStreamRows(items, into: streamStmt, handle: handle)
            for item in items {
                sqlite3_reset(ftsStmt)
                sqlite3_clear_bindings(ftsStmt)
                Self.bindText(ftsStmt, index: 1, value: item.id)
                Self.bindText(ftsStmt, index: 2, value: item.sourceID)
                Self.bindText(ftsStmt, index: 3, value: item.kind.rawValue)
                Self.bindText(ftsStmt, index: 4, value: item.cleanTitle)
                Self.bindText(ftsStmt, index: 5, value: item.cleanGroupTitle)
                Self.bindText(ftsStmt, index: 6, value: item.name)
                guard sqlite3_step(ftsStmt) == SQLITE_DONE else {
                    throw CatalogStoreError.executionFailed(Self.lastError(handle))
                }
            }
        }
    }

    public func insertBatch(_ items: [StreamItem]) throws {
        guard !items.isEmpty else { return }

        try withTransaction { handle in
            let deleteFtsSQL = "DELETE FROM streams_fts WHERE stream_id = ?;"
            let streamSQL = """
            INSERT OR REPLACE INTO streams (
                id, source_id, kind, name, clean_title, normalized_title, group_title, clean_group_title,
                stream_url, logo_url, backdrop_url, tvg_id, quality, container_format,
                year, rating, synopsis, series_key, season_number, episode_number,
                duration_seconds, added_order
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """

            let ftsSQL = """
            INSERT INTO streams_fts (
                stream_id, source_id, kind, clean_title, clean_group_title, name
            ) VALUES (?, ?, ?, ?, ?, ?);
            """

            let deleteFtsStmt = try Self.prepare(handle, sql: deleteFtsSQL)
            defer { sqlite3_finalize(deleteFtsStmt) }

            let streamStmt = try Self.prepare(handle, sql: streamSQL)
            defer { sqlite3_finalize(streamStmt) }

            let ftsStmt = try Self.prepare(handle, sql: ftsSQL)
            defer { sqlite3_finalize(ftsStmt) }

            for item in items {
                sqlite3_reset(deleteFtsStmt)
                sqlite3_clear_bindings(deleteFtsStmt)
                Self.bindText(deleteFtsStmt, index: 1, value: item.id)
                guard sqlite3_step(deleteFtsStmt) == SQLITE_DONE else {
                    throw CatalogStoreError.executionFailed(Self.lastError(handle))
                }

                sqlite3_reset(streamStmt)
                sqlite3_clear_bindings(streamStmt)

                Self.bindText(streamStmt, index: 1, value: item.id)
                Self.bindText(streamStmt, index: 2, value: item.sourceID)
                Self.bindText(streamStmt, index: 3, value: item.kind.rawValue)
                Self.bindText(streamStmt, index: 4, value: item.name)
                Self.bindText(streamStmt, index: 5, value: item.cleanTitle)
                Self.bindText(streamStmt, index: 6, value: Self.normalizeSearchTitle(item.cleanTitle))
                Self.bindText(streamStmt, index: 7, value: item.groupTitle)
                Self.bindText(streamStmt, index: 8, value: item.cleanGroupTitle)
                Self.bindText(streamStmt, index: 9, value: item.streamURL)
                Self.bindOptionalText(streamStmt, index: 10, value: item.logoURL)
                Self.bindOptionalText(streamStmt, index: 11, value: item.backdropURL)
                Self.bindOptionalText(streamStmt, index: 12, value: item.tvgID)
                Self.bindText(streamStmt, index: 13, value: item.quality.rawValue)
                Self.bindText(streamStmt, index: 14, value: item.containerFormat.rawValue)
                Self.bindOptionalInt(streamStmt, index: 15, value: item.year)
                Self.bindOptionalDouble(streamStmt, index: 16, value: item.rating)
                Self.bindOptionalText(streamStmt, index: 17, value: item.synopsis)
                Self.bindOptionalText(streamStmt, index: 18, value: item.seriesKey)
                Self.bindOptionalInt(streamStmt, index: 19, value: item.seasonNumber)
                Self.bindOptionalInt(streamStmt, index: 20, value: item.episodeNumber)
                Self.bindOptionalInt(streamStmt, index: 21, value: item.durationSeconds)
                sqlite3_bind_int(streamStmt, 22, Int32(item.addedOrder))

                guard sqlite3_step(streamStmt) == SQLITE_DONE else {
                    throw CatalogStoreError.executionFailed(Self.lastError(handle))
                }

                sqlite3_reset(ftsStmt)
                sqlite3_clear_bindings(ftsStmt)
                Self.bindText(ftsStmt, index: 1, value: item.id)
                Self.bindText(ftsStmt, index: 2, value: item.sourceID)
                Self.bindText(ftsStmt, index: 3, value: item.kind.rawValue)
                Self.bindText(ftsStmt, index: 4, value: item.cleanTitle)
                Self.bindText(ftsStmt, index: 5, value: item.cleanGroupTitle)
                Self.bindText(ftsStmt, index: 6, value: item.name)

                guard sqlite3_step(ftsStmt) == SQLITE_DONE else {
                    throw CatalogStoreError.executionFailed(Self.lastError(handle))
                }
            }
        }
    }

    // MARK: - Queries

    public func fetchStats(sourceID: String) throws -> CatalogStats {
        let handle = try requireHandle()
        let sql = """
        SELECT
            SUM(CASE WHEN kind = 'live' THEN 1 ELSE 0 END),
            SUM(CASE WHEN kind = 'movie' THEN 1 ELSE 0 END),
            COUNT(DISTINCT CASE WHEN kind = 'series' THEN series_key ELSE NULL END),
            SUM(CASE WHEN kind = 'series' THEN 1 ELSE 0 END)
        FROM streams
        WHERE source_id = ?;
        """
        let stmt = try Self.prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: sourceID)

        guard sqlite3_step(stmt) == SQLITE_ROW else {
            return CatalogStats()
        }

        return CatalogStats(
            liveCount: Int(sqlite3_column_int64(stmt, 0)),
            movieCount: Int(sqlite3_column_int64(stmt, 1)),
            seriesCount: Int(sqlite3_column_int64(stmt, 2)),
            episodeCount: Int(sqlite3_column_int64(stmt, 3))
        )
    }

    public func fetchCategories(
        sourceID: String,
        kind: StreamKind,
        excludedCategories: [String] = []
    ) throws -> [CategorySummary] {
        let handle = try requireHandle()
        let countExpr = (kind == .series) ? "COUNT(DISTINCT series_key)" : "COUNT(*)"
        let cleanExcluded = excludedCategories.filter { !$0.isEmpty }
        let exclusionClause = cleanExcluded.isEmpty
            ? ""
            : " AND clean_group_title NOT IN (\(Array(repeating: "?", count: cleanExcluded.count).joined(separator: ", ")))"

        let sql = """
        SELECT clean_group_title, MIN(group_title), \(countExpr) as cnt
        FROM streams
        WHERE source_id = ? AND kind = ?\(exclusionClause)
        GROUP BY clean_group_title
        ORDER BY cnt DESC, clean_group_title ASC;
        """
        let stmt = try Self.prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: sourceID)
        Self.bindText(stmt, index: 2, value: kind.rawValue)
        for (idx, excluded) in cleanExcluded.enumerated() {
            Self.bindText(stmt, index: Int32(idx + 3), value: excluded)
        }

        var results: [CategorySummary] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let cleanName = Self.columnText(stmt, index: 0) ?? "Genel"
            let rawName = Self.columnText(stmt, index: 1) ?? cleanName
            let count = Int(sqlite3_column_int64(stmt, 2))
            results.append(
                CategorySummary(
                    id: "\(sourceID)_\(kind.rawValue)_\(cleanName)",
                    name: cleanName,
                    rawName: rawName,
                    kind: kind,
                    itemCount: count
                )
            )
        }
        return results
    }

    public func fetchStreams(
        sourceID: String,
        kind: StreamKind,
        category: String? = nil,
        limit: Int = 100,
        offset: Int = 0,
        sortOrder: CatalogSortOrder = .defaultOrder,
        excludedCategories: [String] = []
    ) throws -> [StreamItem] {
        let handle = try requireHandle()
        let hasCategory = (category != nil && category != "all" && !(category?.isEmpty ?? true))
        let cleanExcluded = hasCategory ? [] : excludedCategories.filter { !$0.isEmpty }
        let orderClause: String
        switch sortOrder {
        case .defaultOrder:
            orderClause = "added_order ASC"
        case .yearDesc:
            orderClause = "COALESCE(year, 0) DESC, added_order ASC"
        case .ratingDesc:
            orderClause = "COALESCE(rating, 0.0) DESC, added_order ASC"
        case .titleAsc:
            orderClause = "clean_title COLLATE NOCASE ASC, added_order ASC"
        }

        let exclusionClause = cleanExcluded.isEmpty
            ? ""
            : " AND clean_group_title NOT IN (\(Array(repeating: "?", count: cleanExcluded.count).joined(separator: ", ")))"

        let sql: String
        if hasCategory {
            sql = """
            SELECT \(Self.streamSelectColumns)
            FROM streams
            WHERE source_id = ? AND kind = ? AND clean_group_title = ?
            ORDER BY \(orderClause)
            LIMIT ? OFFSET ?;
            """
        } else {
            sql = """
            SELECT \(Self.streamSelectColumns)
            FROM streams
            WHERE source_id = ? AND kind = ?\(exclusionClause)
            ORDER BY \(orderClause)
            LIMIT ? OFFSET ?;
            """
        }

        let stmt = try Self.prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }

        var bindIdx: Int32 = 1
        Self.bindText(stmt, index: bindIdx, value: sourceID)
        bindIdx += 1
        Self.bindText(stmt, index: bindIdx, value: kind.rawValue)
        bindIdx += 1

        if let category, hasCategory {
            Self.bindText(stmt, index: bindIdx, value: category)
            bindIdx += 1
        } else {
            for excluded in cleanExcluded {
                Self.bindText(stmt, index: bindIdx, value: excluded)
                bindIdx += 1
            }
        }
        sqlite3_bind_int(stmt, bindIdx, Int32(limit))
        bindIdx += 1
        sqlite3_bind_int(stmt, bindIdx, Int32(offset))

        return readStreamRows(stmt)
    }

    public func fetchEPGChannels(
        sourceID: String,
        limit: Int = 250,
        excludedCategories: [String] = []
    ) throws -> [StreamItem] {
        let handle = try requireHandle()
        let cleanExcluded = excludedCategories.filter { !$0.isEmpty }
        let exclusionClause = cleanExcluded.isEmpty
            ? ""
            : " AND clean_group_title NOT IN (\(Array(repeating: "?", count: cleanExcluded.count).joined(separator: ", ")))"

        let sql = """
        SELECT \(Self.streamSelectColumns)
        FROM streams
        WHERE source_id = ? AND kind = 'live' AND tvg_id IS NOT NULL AND TRIM(tvg_id) != ''\(exclusionClause)
        ORDER BY added_order ASC
        LIMIT ?;
        """
        let stmt = try Self.prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }

        var bindIdx: Int32 = 1
        Self.bindText(stmt, index: bindIdx, value: sourceID)
        bindIdx += 1
        for excluded in cleanExcluded {
            Self.bindText(stmt, index: bindIdx, value: excluded)
            bindIdx += 1
        }
        sqlite3_bind_int(stmt, bindIdx, Int32(limit))

        return readStreamRows(stmt)
    }

    public func fetchStream(id: String) throws -> StreamItem? {
        let handle = try requireHandle()
        let sql = """
        SELECT \(Self.streamSelectColumns)
        FROM streams
        WHERE id = ?
        LIMIT 1;
        """
        let stmt = try Self.prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: id)
        return readStreamRows(stmt).first
    }

    public func fetchStreams(ids: [String], kind: StreamKind? = nil) throws -> [StreamItem] {
        guard !ids.isEmpty else { return [] }
        let handle = try requireHandle()
        var results: [StreamItem] = []

        var idx = 0
        let chunkSize = 250
        while idx < ids.count {
            let chunk = Array(ids[idx..<min(idx + chunkSize, ids.count)])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
            let sql: String
            if kind != nil {
                sql = """
                SELECT \(Self.streamSelectColumns)
                FROM streams
                WHERE kind = ? AND id IN (\(placeholders))
                ORDER BY added_order ASC;
                """
            } else {
                sql = """
                SELECT \(Self.streamSelectColumns)
                FROM streams
                WHERE id IN (\(placeholders))
                ORDER BY added_order ASC;
                """
            }

            let stmt = try Self.prepare(handle, sql: sql)
            defer { sqlite3_finalize(stmt) }
            var bindIndex: Int32 = 1
            if let kind {
                Self.bindText(stmt, index: bindIndex, value: kind.rawValue)
                bindIndex += 1
            }
            for itemID in chunk {
                Self.bindText(stmt, index: bindIndex, value: itemID)
                bindIndex += 1
            }
            results.append(contentsOf: readStreamRows(stmt))
            idx += chunkSize
        }
        return results
    }

    public struct SeriesPlaceholderMetadata: Sendable {
        public let year: Int?
        public let rating: Double?
        public let logoURL: String?
        public let backdropURL: String?
        public let synopsis: String?
        public let addedOrder: Int
    }

    public func fetchSeriesPlaceholderMetadata(
        sourceID: String,
        seriesKey: String
    ) throws -> SeriesPlaceholderMetadata? {
        let handle = try requireHandle()
        let sql = """
        SELECT year, rating, logo_url, backdrop_url, synopsis, added_order
        FROM streams
        WHERE source_id = ? AND series_key = ? AND stream_url = ''
        LIMIT 1;
        """
        let stmt = try Self.prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: sourceID)
        Self.bindText(stmt, index: 2, value: seriesKey)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return SeriesPlaceholderMetadata(
            year: Self.columnOptionalInt(stmt, index: 0),
            rating: Self.columnOptionalDouble(stmt, index: 1),
            logoURL: Self.columnText(stmt, index: 2),
            backdropURL: Self.columnText(stmt, index: 3),
            synopsis: Self.columnText(stmt, index: 4),
            addedOrder: Int(sqlite3_column_int(stmt, 5))
        )
    }

    public func deleteSeriesPlaceholder(sourceID: String, seriesKey: String) throws {
        try withTransaction { handle in
            let deleteFTS = """
            DELETE FROM streams_fts
            WHERE stream_id IN (
                SELECT id FROM streams WHERE source_id = ? AND series_key = ? AND stream_url = ''
            );
            """
            try Self.executeStatement(handle, sql: deleteFTS) { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
                Self.bindText(stmt, index: 2, value: seriesKey)
            }

            let deleteStreams = "DELETE FROM streams WHERE source_id = ? AND series_key = ? AND stream_url = '';"
            try Self.executeStatement(handle, sql: deleteStreams) { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
                Self.bindText(stmt, index: 2, value: seriesKey)
            }
        }
    }

    public func fetchSeriesSummaries(sourceID: String, seriesKeys: [String]) throws -> [SeriesSummary] {
        guard !seriesKeys.isEmpty else { return [] }
        let handle = try requireHandle()
        var results: [SeriesSummary] = []

        var idx = 0
        let chunkSize = 250
        while idx < seriesKeys.count {
            let chunk = Array(seriesKeys[idx..<min(idx + chunkSize, seriesKeys.count)])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
            let sql = """
            SELECT
                series_key,
                MIN(clean_title) AS title,
                MIN(clean_group_title) AS grp,
                MAX(logo_url) AS poster,
                MAX(backdrop_url) AS backdrop,
                COUNT(DISTINCT COALESCE(season_number, 1)) AS season_cnt,
                COUNT(*) AS ep_cnt,
                MAX(year) AS yr,
                MAX(rating) AS rt,
                MAX(synopsis) AS syn
            FROM streams
            WHERE source_id = ? AND kind = 'series' AND series_key IN (\(placeholders))
            GROUP BY series_key
            ORDER BY MIN(added_order) ASC;
            """

            let stmt = try Self.prepare(handle, sql: sql)
            defer { sqlite3_finalize(stmt) }
            Self.bindText(stmt, index: 1, value: sourceID)
            for (offsetIdx, key) in chunk.enumerated() {
                Self.bindText(stmt, index: Int32(offsetIdx + 2), value: key)
            }

            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let key = Self.columnText(stmt, index: 0) else { continue }
                let title = Self.columnText(stmt, index: 1) ?? "Dizi"
                let grp = Self.columnText(stmt, index: 2) ?? "Diziler"
                let poster = Self.columnText(stmt, index: 3)
                let backdrop = Self.columnText(stmt, index: 4)
                let seasons = max(1, Int(sqlite3_column_int(stmt, 5)))
                let episodes = Int(sqlite3_column_int(stmt, 6))
                let year = Self.columnOptionalInt(stmt, index: 7)
                let rating = Self.columnOptionalDouble(stmt, index: 8)
                let synopsis = Self.columnText(stmt, index: 9)

                results.append(
                    SeriesSummary(
                        id: key,
                        title: title,
                        groupTitle: grp,
                        posterURL: poster,
                        backdropURL: backdrop,
                        seasonCount: seasons,
                        episodeCount: episodes,
                        year: year,
                        rating: rating,
                        synopsis: synopsis,
                        platformTag: grp
                    )
                )
            }
            idx += chunkSize
        }
        return results
    }

    public func fetchSeriesSummaries(
        sourceID: String,
        category: String? = nil,
        limit: Int = 60,
        offset: Int = 0,
        sortOrder: CatalogSortOrder = .defaultOrder,
        excludedCategories: [String] = []
    ) throws -> [SeriesSummary] {
        let handle = try requireHandle()
        let hasCategory = (category != nil && category != "all" && !(category?.isEmpty ?? true))
        let cleanExcluded = hasCategory ? [] : excludedCategories.filter { !$0.isEmpty }
        let exclusionClause = cleanExcluded.isEmpty
            ? ""
            : " AND clean_group_title NOT IN (\(Array(repeating: "?", count: cleanExcluded.count).joined(separator: ", ")))"

        let orderClause: String
        switch sortOrder {
        case .defaultOrder:
            orderClause = "MIN(added_order) ASC"
        case .yearDesc:
            orderClause = "COALESCE(MAX(year), 0) DESC, MIN(added_order) ASC"
        case .ratingDesc:
            orderClause = "COALESCE(MAX(rating), 0.0) DESC, MIN(added_order) ASC"
        case .titleAsc:
            orderClause = "MIN(clean_title) COLLATE NOCASE ASC, MIN(added_order) ASC"
        }

        let sql: String
        if hasCategory {
            sql = """
            SELECT
                series_key,
                MIN(clean_title) AS title,
                MIN(clean_group_title) AS grp,
                MAX(logo_url) AS poster,
                MAX(backdrop_url) AS backdrop,
                COUNT(DISTINCT COALESCE(season_number, 1)) AS season_cnt,
                COUNT(*) AS ep_cnt,
                MAX(year) AS yr,
                MAX(rating) AS rt,
                MAX(synopsis) AS syn
            FROM streams
            WHERE source_id = ? AND kind = 'series' AND series_key IS NOT NULL AND clean_group_title = ?
            GROUP BY series_key
            ORDER BY \(orderClause)
            LIMIT ? OFFSET ?;
            """
        } else {
            sql = """
            SELECT
                series_key,
                MIN(clean_title) AS title,
                MIN(clean_group_title) AS grp,
                MAX(logo_url) AS poster,
                MAX(backdrop_url) AS backdrop,
                COUNT(DISTINCT COALESCE(season_number, 1)) AS season_cnt,
                COUNT(*) AS ep_cnt,
                MAX(year) AS yr,
                MAX(rating) AS rt,
                MAX(synopsis) AS syn
            FROM streams
            WHERE source_id = ? AND kind = 'series' AND series_key IS NOT NULL\(exclusionClause)
            GROUP BY series_key
            ORDER BY \(orderClause)
            LIMIT ? OFFSET ?;
            """
        }

        let stmt = try Self.prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        var bindIdx: Int32 = 1
        Self.bindText(stmt, index: bindIdx, value: sourceID)
        bindIdx += 1
        if let category, hasCategory {
            Self.bindText(stmt, index: bindIdx, value: category)
            bindIdx += 1
        } else {
            for excluded in cleanExcluded {
                Self.bindText(stmt, index: bindIdx, value: excluded)
                bindIdx += 1
            }
        }
        sqlite3_bind_int(stmt, bindIdx, Int32(limit))
        bindIdx += 1
        sqlite3_bind_int(stmt, bindIdx, Int32(offset))

        var items: [SeriesSummary] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let key = Self.columnText(stmt, index: 0) else { continue }
            let title = Self.columnText(stmt, index: 1) ?? "Dizi"
            let grp = Self.columnText(stmt, index: 2) ?? "Diziler"
            let poster = Self.columnText(stmt, index: 3)
            let backdrop = Self.columnText(stmt, index: 4)
            let seasons = max(1, Int(sqlite3_column_int(stmt, 5)))
            let episodes = Int(sqlite3_column_int(stmt, 6))
            let year = Self.columnOptionalInt(stmt, index: 7)
            let rating = Self.columnOptionalDouble(stmt, index: 8)
            let synopsis = Self.columnText(stmt, index: 9)

            items.append(
                SeriesSummary(
                    id: key,
                    title: title,
                    groupTitle: grp,
                    posterURL: poster,
                    backdropURL: backdrop,
                    seasonCount: seasons,
                    episodeCount: episodes,
                    year: year,
                    rating: rating,
                    synopsis: synopsis,
                    platformTag: grp
                )
            )
        }
        return items
    }

    public func fetchEpisodes(
        sourceID: String,
        seriesKey: String,
        season: Int? = nil
    ) throws -> [EpisodeItem] {
        let handle = try requireHandle()
        let sql: String
        if season != nil {
            sql = """
            SELECT id, series_key, COALESCE(season_number, 1), COALESCE(episode_number, 1),
                   name, stream_url, logo_url, duration_seconds, synopsis, container_format
            FROM streams
            WHERE source_id = ? AND series_key = ? AND COALESCE(season_number, 1) = ?
            ORDER BY COALESCE(episode_number, 1) ASC, added_order ASC;
            """
        } else {
            sql = """
            SELECT id, series_key, COALESCE(season_number, 1), COALESCE(episode_number, 1),
                   name, stream_url, logo_url, duration_seconds, synopsis, container_format
            FROM streams
            WHERE source_id = ? AND series_key = ?
            ORDER BY COALESCE(season_number, 1) ASC, COALESCE(episode_number, 1) ASC, added_order ASC;
            """
        }

        let stmt = try Self.prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: sourceID)
        Self.bindText(stmt, index: 2, value: seriesKey)
        if let season {
            sqlite3_bind_int(stmt, 3, Int32(season))
        }

        var episodes: [EpisodeItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = Self.columnText(stmt, index: 0) ?? ""
            let sKey = Self.columnText(stmt, index: 1) ?? seriesKey
            let sNum = Int(sqlite3_column_int(stmt, 2))
            let eNum = Int(sqlite3_column_int(stmt, 3))
            let rawTitle = Self.columnText(stmt, index: 4) ?? "Bölüm \(eNum)"
            let url = Self.columnText(stmt, index: 5) ?? ""
            let thumb = Self.columnText(stmt, index: 6)
            let duration = Self.columnOptionalInt(stmt, index: 7)
            let synopsis = Self.columnText(stmt, index: 8)
            let containerRaw = Self.columnText(stmt, index: 9) ?? "mkv"

            episodes.append(
                EpisodeItem(
                    id: id,
                    seriesKey: sKey,
                    seasonNumber: sNum,
                    episodeNumber: eNum,
                    title: rawTitle,
                    streamURL: url,
                    thumbnailURL: thumb,
                    durationSeconds: duration,
                    synopsis: synopsis,
                    containerFormat: StreamContainerFormat(rawValue: containerRaw) ?? .mkv
                )
            )
        }
        return episodes
    }

    public func search(
        sourceID: String,
        query: String,
        kind: StreamKind? = nil,
        limit: Int = 60,
        offset: Int = 0,
        excludedCategories: [String] = []
    ) throws -> [StreamItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let handle = try requireHandle()
        let cleanExcluded = excludedCategories.filter { !$0.isEmpty }
        let excludedWithPrefix = cleanExcluded.isEmpty
            ? ""
            : " AND s.clean_group_title NOT IN (\(Array(repeating: "?", count: cleanExcluded.count).joined(separator: ", ")))"
        let excludedPlain = cleanExcluded.isEmpty
            ? ""
            : " AND clean_group_title NOT IN (\(Array(repeating: "?", count: cleanExcluded.count).joined(separator: ", ")))"

        if let ftsQuery = Self.buildFTSMatchExpression(trimmed) {
            let ftsSubfilter = (kind != nil) ? " AND kind = ?" : ""
            let sql = """
            WITH ranked AS (
                SELECT \(Self.streamSelectColumnsWithPrefix("s")),
                       ROW_NUMBER() OVER (
                           PARTITION BY CASE WHEN s.kind = 'series' AND s.series_key IS NOT NULL THEN s.series_key ELSE s.id END
                           ORDER BY s.added_order ASC
                       ) AS grp_rank
                FROM streams s
                INNER JOIN (
                    SELECT DISTINCT stream_id
                    FROM streams_fts
                    WHERE streams_fts MATCH ? AND source_id = ?\(ftsSubfilter)
                ) m ON s.id = m.stream_id
                WHERE 1=1\(excludedWithPrefix)
            )
            SELECT \(Self.streamSelectColumns)
            FROM ranked
            WHERE grp_rank = 1
            ORDER BY added_order ASC
            LIMIT ? OFFSET ?;
            """

            if let stmt = try? Self.prepare(handle, sql: sql) {
                defer { sqlite3_finalize(stmt) }
                var bindIdx: Int32 = 1
                Self.bindText(stmt, index: bindIdx, value: ftsQuery)
                bindIdx += 1
                Self.bindText(stmt, index: bindIdx, value: sourceID)
                bindIdx += 1
                if let kind {
                    Self.bindText(stmt, index: bindIdx, value: kind.rawValue)
                    bindIdx += 1
                }
                for excluded in cleanExcluded {
                    Self.bindText(stmt, index: bindIdx, value: excluded)
                    bindIdx += 1
                }
                sqlite3_bind_int(stmt, bindIdx, Int32(limit))
                bindIdx += 1
                sqlite3_bind_int(stmt, bindIdx, Int32(offset))
                let ftsResults = readStreamRows(stmt)
                if !ftsResults.isEmpty || offset > 0 {
                    return ftsResults
                }
            }
        }

        // LIKE fallback for punctuation or short Turkish fragments
        let likePattern = "%\(trimmed)%"
        let kindClause = (kind != nil) ? " AND kind = ?" : ""
        let fallbackSQL = """
        WITH ranked AS (
            SELECT \(Self.streamSelectColumns),
                   ROW_NUMBER() OVER (
                       PARTITION BY CASE WHEN kind = 'series' AND series_key IS NOT NULL THEN series_key ELSE id END
                       ORDER BY added_order ASC
                   ) AS grp_rank
            FROM streams
            WHERE source_id = ?\(kindClause) AND (clean_title LIKE ? OR name LIKE ? OR clean_group_title LIKE ?)\(excludedPlain)
        )
        SELECT \(Self.streamSelectColumns)
        FROM ranked
        WHERE grp_rank = 1
        ORDER BY added_order ASC
        LIMIT ? OFFSET ?;
        """

        let stmt = try Self.prepare(handle, sql: fallbackSQL)
        defer { sqlite3_finalize(stmt) }
        var bindIdx: Int32 = 1
        Self.bindText(stmt, index: bindIdx, value: sourceID)
        bindIdx += 1
        if let kind {
            Self.bindText(stmt, index: bindIdx, value: kind.rawValue)
            bindIdx += 1
        }
        Self.bindText(stmt, index: bindIdx, value: likePattern)
        bindIdx += 1
        Self.bindText(stmt, index: bindIdx, value: likePattern)
        bindIdx += 1
        Self.bindText(stmt, index: bindIdx, value: likePattern)
        bindIdx += 1
        for excluded in cleanExcluded {
            Self.bindText(stmt, index: bindIdx, value: excluded)
            bindIdx += 1
        }
        sqlite3_bind_int(stmt, bindIdx, Int32(limit))
        bindIdx += 1
        sqlite3_bind_int(stmt, bindIdx, Int32(offset))
        return readStreamRows(stmt)
    }

    public func matchCatalogItems(sourceID: String, titles: [String]) throws -> CatalogTitleMatches {
        let normalized = Array(
            Set(
                titles
                    .map { Self.normalizeSearchTitle($0) }
                    .filter { !$0.isEmpty }
            )
        )
        guard !normalized.isEmpty else { return CatalogTitleMatches() }

        let handle = try requireHandle()
        var matchedMovies: [StreamItem] = []
        var seenMovieIDs = Set<String>()
        var matchedSeries: [SeriesSummary] = []
        var seenSeriesKeys = Set<String>()

        let chunkSize = 150
        var idx = 0
        while idx < normalized.count {
            let chunk = Array(normalized[idx..<min(idx + chunkSize, normalized.count)])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")

            let movieSQL = """
            SELECT \(Self.streamSelectColumns)
            FROM streams
            WHERE source_id = ? AND kind = 'movie' AND normalized_title IN (\(placeholders))
            ORDER BY added_order ASC;
            """
            let movieStmt = try Self.prepare(handle, sql: movieSQL)
            defer { sqlite3_finalize(movieStmt) }
            Self.bindText(movieStmt, index: 1, value: sourceID)
            for (offsetIdx, title) in chunk.enumerated() {
                Self.bindText(movieStmt, index: Int32(offsetIdx + 2), value: title)
            }
            for row in readStreamRows(movieStmt) where seenMovieIDs.insert(row.id).inserted {
                matchedMovies.append(row)
            }

            let seriesSQL = """
            SELECT
                series_key,
                MIN(clean_title) AS title,
                MIN(clean_group_title) AS grp,
                MAX(logo_url) AS poster,
                MAX(backdrop_url) AS backdrop,
                COUNT(DISTINCT COALESCE(season_number, 1)) AS season_cnt,
                COUNT(*) AS ep_cnt,
                MAX(year) AS yr,
                MAX(rating) AS rt,
                MAX(synopsis) AS syn
            FROM streams
            WHERE source_id = ? AND kind = 'series' AND series_key IS NOT NULL AND normalized_title IN (\(placeholders))
            GROUP BY series_key
            ORDER BY MIN(added_order) ASC;
            """
            let seriesStmt = try Self.prepare(handle, sql: seriesSQL)
            defer { sqlite3_finalize(seriesStmt) }
            Self.bindText(seriesStmt, index: 1, value: sourceID)
            for (offsetIdx, title) in chunk.enumerated() {
                Self.bindText(seriesStmt, index: Int32(offsetIdx + 2), value: title)
            }
            while sqlite3_step(seriesStmt) == SQLITE_ROW {
                guard let key = Self.columnText(seriesStmt, index: 0),
                      seenSeriesKeys.insert(key).inserted else { continue }
                let title = Self.columnText(seriesStmt, index: 1) ?? "Dizi"
                let grp = Self.columnText(seriesStmt, index: 2) ?? "Diziler"
                matchedSeries.append(
                    SeriesSummary(
                        id: key,
                        title: title,
                        groupTitle: grp,
                        posterURL: Self.columnText(seriesStmt, index: 3),
                        backdropURL: Self.columnText(seriesStmt, index: 4),
                        seasonCount: max(1, Int(sqlite3_column_int(seriesStmt, 5))),
                        episodeCount: Int(sqlite3_column_int(seriesStmt, 6)),
                        year: Self.columnOptionalInt(seriesStmt, index: 7),
                        rating: Self.columnOptionalDouble(seriesStmt, index: 8),
                        synopsis: Self.columnText(seriesStmt, index: 9),
                        platformTag: grp
                    )
                )
            }

            idx += chunkSize
        }

        return CatalogTitleMatches(movies: matchedMovies, series: matchedSeries)
    }

    // MARK: - EPG Storage

    public func replaceEPG(_ programsByChannel: [String: [EPGProgram]], sourceID: String = "") throws {
        try withTransaction { handle in
            try Self.executeStatement(handle, sql: "DELETE FROM epg_programs WHERE source_id = ?;") { stmt in
                Self.bindText(stmt, index: 1, value: sourceID)
            }
            let sql = """
            INSERT OR REPLACE INTO epg_programs (
                id, source_id, channel_tvg_id, title, description_text, start_ts, end_ts
            ) VALUES (?, ?, ?, ?, ?, ?, ?);
            """
            let stmt = try Self.prepare(handle, sql: sql)
            defer { sqlite3_finalize(stmt) }

            for (channelID, programs) in programsByChannel {
                for p in programs {
                    let rowID = sourceID.isEmpty ? p.id : "\(sourceID)|\(p.id)"
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    Self.bindText(stmt, index: 1, value: rowID)
                    Self.bindText(stmt, index: 2, value: sourceID)
                    Self.bindText(stmt, index: 3, value: channelID)
                    Self.bindText(stmt, index: 4, value: p.title)
                    Self.bindOptionalText(stmt, index: 5, value: p.descriptionText)
                    sqlite3_bind_double(stmt, 6, p.startDate.timeIntervalSince1970)
                    sqlite3_bind_double(stmt, 7, p.endDate.timeIntervalSince1970)
                    guard sqlite3_step(stmt) == SQLITE_DONE else {
                        throw CatalogStoreError.executionFailed(Self.lastError(handle))
                    }
                }
            }
        }
    }

    public func fetchEPG(
        forTvgIDs tvgIDs: [String],
        sourceID: String? = nil,
        at date: Date = Date()
    ) throws -> [String: ChannelEPGPair] {
        let unique = Array(Set(tvgIDs.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        let handle = try requireHandle()
        let nowTS = date.timeIntervalSince1970

        var map: [String: ChannelEPGPair] = [:]
        let sql: String
        if let sourceID, !sourceID.isEmpty {
            sql = """
            SELECT id, channel_tvg_id, title, description_text, start_ts, end_ts
            FROM epg_programs
            WHERE (source_id = ? OR source_id = '') AND channel_tvg_id = ? AND end_ts > ?
            ORDER BY start_ts ASC
            LIMIT 2;
            """
        } else {
            sql = """
            SELECT id, channel_tvg_id, title, description_text, start_ts, end_ts
            FROM epg_programs
            WHERE channel_tvg_id = ? AND end_ts > ?
            ORDER BY start_ts ASC
            LIMIT 2;
            """
        }
        let stmt = try Self.prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }

        for tvgID in unique {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            if let sourceID, !sourceID.isEmpty {
                Self.bindText(stmt, index: 1, value: sourceID)
                Self.bindText(stmt, index: 2, value: tvgID)
                sqlite3_bind_double(stmt, 3, nowTS)
            } else {
                Self.bindText(stmt, index: 1, value: tvgID)
                sqlite3_bind_double(stmt, 2, nowTS)
            }

            var candidates: [EPGProgram] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let p = EPGProgram(
                    id: Self.columnText(stmt, index: 0) ?? UUID().uuidString,
                    channelTvgID: Self.columnText(stmt, index: 1) ?? tvgID,
                    title: Self.columnText(stmt, index: 2) ?? "",
                    descriptionText: Self.columnText(stmt, index: 3),
                    startDate: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4)),
                    endDate: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5))
                )
                candidates.append(p)
            }
            if !candidates.isEmpty {
                map[tvgID] = EPGParser.currentAndNext(in: candidates, at: date)
            }
        }
        return map
    }

    public func fetchEPGSchedule(
        forTvgIDs tvgIDs: [String],
        sourceID: String? = nil,
        from startDate: Date,
        to endDate: Date
    ) throws -> [String: [EPGProgram]] {
        let unique = Array(Set(tvgIDs.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        let handle = try requireHandle()
        let startTS = startDate.timeIntervalSince1970
        let endTS = endDate.timeIntervalSince1970

        var map: [String: [EPGProgram]] = [:]
        let sql: String
        if let sourceID, !sourceID.isEmpty {
            sql = """
            SELECT id, channel_tvg_id, title, description_text, start_ts, end_ts
            FROM epg_programs
            WHERE (source_id = ? OR source_id = '') AND channel_tvg_id = ? AND end_ts > ? AND start_ts < ?
            ORDER BY start_ts ASC;
            """
        } else {
            sql = """
            SELECT id, channel_tvg_id, title, description_text, start_ts, end_ts
            FROM epg_programs
            WHERE channel_tvg_id = ? AND end_ts > ? AND start_ts < ?
            ORDER BY start_ts ASC;
            """
        }
        let stmt = try Self.prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }

        for tvgID in unique {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            if let sourceID, !sourceID.isEmpty {
                Self.bindText(stmt, index: 1, value: sourceID)
                Self.bindText(stmt, index: 2, value: tvgID)
                sqlite3_bind_double(stmt, 3, startTS)
                sqlite3_bind_double(stmt, 4, endTS)
            } else {
                Self.bindText(stmt, index: 1, value: tvgID)
                sqlite3_bind_double(stmt, 2, startTS)
                sqlite3_bind_double(stmt, 3, endTS)
            }

            var programs: [EPGProgram] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let p = EPGProgram(
                    id: Self.columnText(stmt, index: 0) ?? UUID().uuidString,
                    channelTvgID: Self.columnText(stmt, index: 1) ?? tvgID,
                    title: Self.columnText(stmt, index: 2) ?? "",
                    descriptionText: Self.columnText(stmt, index: 3),
                    startDate: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4)),
                    endDate: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5))
                )
                programs.append(p)
            }
            if !programs.isEmpty {
                map[tvgID] = programs
            }
        }
        return map
    }

    // MARK: - SQLite Internals

    private static let streamSelectColumns = """
    id, source_id, kind, name, clean_title, group_title, clean_group_title,
    stream_url, logo_url, backdrop_url, tvg_id, quality, container_format,
    year, rating, synopsis, series_key, season_number, episode_number,
    duration_seconds, added_order
    """

    private static func streamSelectColumnsWithPrefix(_ p: String) -> String {
        """
        \(p).id, \(p).source_id, \(p).kind, \(p).name, \(p).clean_title, \(p).group_title, \(p).clean_group_title,
        \(p).stream_url, \(p).logo_url, \(p).backdrop_url, \(p).tvg_id, \(p).quality, \(p).container_format,
        \(p).year, \(p).rating, \(p).synopsis, \(p).series_key, \(p).season_number, \(p).episode_number,
        \(p).duration_seconds, \(p).added_order
        """
    }

    private func readStreamRows(_ stmt: OpaquePointer?) -> [StreamItem] {
        var rows: [StreamItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = Self.columnText(stmt, index: 0) ?? ""
            let sourceID = Self.columnText(stmt, index: 1) ?? ""
            let kindRaw = Self.columnText(stmt, index: 2) ?? "live"
            let name = Self.columnText(stmt, index: 3) ?? ""
            let cleanTitle = Self.columnText(stmt, index: 4) ?? name
            let groupTitle = Self.columnText(stmt, index: 5) ?? "Genel"
            let cleanGroupTitle = Self.columnText(stmt, index: 6) ?? groupTitle
            let streamURL = Self.columnText(stmt, index: 7) ?? ""
            let logoURL = Self.columnText(stmt, index: 8)
            let backdropURL = Self.columnText(stmt, index: 9)
            let tvgID = Self.columnText(stmt, index: 10)
            let qualityRaw = Self.columnText(stmt, index: 11) ?? "unknown"
            let containerRaw = Self.columnText(stmt, index: 12) ?? "other"
            let year = Self.columnOptionalInt(stmt, index: 13)
            let rating = Self.columnOptionalDouble(stmt, index: 14)
            let synopsis = Self.columnText(stmt, index: 15)
            let seriesKey = Self.columnText(stmt, index: 16)
            let seasonNumber = Self.columnOptionalInt(stmt, index: 17)
            let episodeNumber = Self.columnOptionalInt(stmt, index: 18)
            let durationSeconds = Self.columnOptionalInt(stmt, index: 19)
            let addedOrder = Int(sqlite3_column_int(stmt, 20))

            rows.append(
                StreamItem(
                    id: id,
                    sourceID: sourceID,
                    kind: StreamKind(rawValue: kindRaw) ?? .live,
                    name: name,
                    cleanTitle: cleanTitle,
                    groupTitle: groupTitle,
                    cleanGroupTitle: cleanGroupTitle,
                    streamURL: streamURL,
                    logoURL: logoURL,
                    backdropURL: backdropURL,
                    tvgID: tvgID,
                    quality: StreamQuality(rawValue: qualityRaw) ?? .unknown,
                    containerFormat: StreamContainerFormat(rawValue: containerRaw) ?? .other,
                    year: year,
                    rating: rating,
                    synopsis: synopsis,
                    seriesKey: seriesKey,
                    seasonNumber: seasonNumber,
                    episodeNumber: episodeNumber,
                    durationSeconds: durationSeconds,
                    addedOrder: addedOrder
                )
            )
        }
        return rows
    }

    private func requireHandle() throws -> OpaquePointer {
        guard let db else {
            throw CatalogStoreError.openFailed("SQLite bağlantısı kapalı.")
        }
        return db
    }

    private func withTransaction(_ body: (OpaquePointer) throws -> Void) throws {
        let handle = try requireHandle()
        try Self.executeRaw(handle, sql: "BEGIN IMMEDIATE TRANSACTION;")
        do {
            try body(handle)
            try Self.executeRaw(handle, sql: "COMMIT;")
        } catch {
            try? Self.executeRaw(handle, sql: "ROLLBACK;")
            throw error
        }
    }

    private static func configureAndMigrate(_ handle: OpaquePointer?) throws {
        guard let handle else { throw CatalogStoreError.openFailed("Nil handle") }
        sqlite3_busy_timeout(handle, 15_000)

        let setupSQL = """
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        PRAGMA temp_store = MEMORY;
        CREATE TABLE IF NOT EXISTS streams (
            id TEXT PRIMARY KEY,
            source_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            name TEXT NOT NULL,
            clean_title TEXT NOT NULL,
            normalized_title TEXT NOT NULL DEFAULT '',
            group_title TEXT NOT NULL,
            clean_group_title TEXT NOT NULL,
            stream_url TEXT NOT NULL,
            logo_url TEXT,
            backdrop_url TEXT,
            tvg_id TEXT,
            quality TEXT NOT NULL,
            container_format TEXT NOT NULL,
            year INTEGER,
            rating REAL,
            synopsis TEXT,
            series_key TEXT,
            season_number INTEGER,
            episode_number INTEGER,
            duration_seconds INTEGER,
            added_order INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_streams_kind_group
            ON streams(source_id, kind, clean_group_title, added_order);
        CREATE INDEX IF NOT EXISTS idx_streams_series
            ON streams(source_id, series_key, season_number, episode_number);
        CREATE INDEX IF NOT EXISTS idx_streams_order
            ON streams(source_id, kind, added_order);
        CREATE VIRTUAL TABLE IF NOT EXISTS streams_fts USING fts5(
            stream_id UNINDEXED,
            source_id UNINDEXED,
            kind UNINDEXED,
            clean_title,
            clean_group_title,
            name,
            tokenize = 'unicode61 remove_diacritics 2'
        );
        CREATE TABLE IF NOT EXISTS streams_staging (
            id TEXT PRIMARY KEY,
            source_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            name TEXT NOT NULL,
            clean_title TEXT NOT NULL,
            normalized_title TEXT NOT NULL DEFAULT '',
            group_title TEXT NOT NULL,
            clean_group_title TEXT NOT NULL,
            stream_url TEXT NOT NULL,
            logo_url TEXT,
            backdrop_url TEXT,
            tvg_id TEXT,
            quality TEXT NOT NULL,
            container_format TEXT NOT NULL,
            year INTEGER,
            rating REAL,
            synopsis TEXT,
            series_key TEXT,
            season_number INTEGER,
            episode_number INTEGER,
            duration_seconds INTEGER,
            added_order INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS epg_programs (
            id TEXT PRIMARY KEY,
            source_id TEXT NOT NULL DEFAULT '',
            channel_tvg_id TEXT NOT NULL,
            title TEXT NOT NULL,
            description_text TEXT,
            start_ts REAL NOT NULL,
            end_ts REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_epg_channel_window
            ON epg_programs(channel_tvg_id, end_ts, start_ts);
        """
        try executeRaw(handle, sql: setupSQL)

        let streamColumns = tableColumns(handle, tableName: "streams")
        if !streamColumns.contains("normalized_title") {
            try executeRaw(handle, sql: "ALTER TABLE streams ADD COLUMN normalized_title TEXT NOT NULL DEFAULT '';")
        }
        let stagingColumns = tableColumns(handle, tableName: "streams_staging")
        if !stagingColumns.contains("normalized_title") {
            try executeRaw(handle, sql: "ALTER TABLE streams_staging ADD COLUMN normalized_title TEXT NOT NULL DEFAULT '';")
        }
        let epgColumns = tableColumns(handle, tableName: "epg_programs")
        if !epgColumns.contains("source_id") {
            try executeRaw(handle, sql: "ALTER TABLE epg_programs ADD COLUMN source_id TEXT NOT NULL DEFAULT '';")
        }

        try executeRaw(handle, sql: """
            CREATE INDEX IF NOT EXISTS idx_streams_norm_title
                ON streams(source_id, kind, normalized_title);
            CREATE INDEX IF NOT EXISTS idx_epg_source_channel
                ON epg_programs(source_id, channel_tvg_id, end_ts, start_ts);
            """)

        try backfillNormalizedTitlesIfNeeded(handle)
    }

    private static func tableColumns(_ handle: OpaquePointer, tableName: String) -> Set<String> {
        var cols = Set<String>()
        guard let stmt = try? prepare(handle, sql: "PRAGMA table_info(\(tableName));") else { return cols }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let name = columnText(stmt, index: 1) {
                cols.insert(name)
            }
        }
        return cols
    }

    private static func backfillNormalizedTitlesIfNeeded(_ handle: OpaquePointer) throws {
        let probeStmt = try prepare(handle, sql: "SELECT id, clean_title FROM streams WHERE normalized_title = '';")
        defer { sqlite3_finalize(probeStmt) }
        var updates: [(id: String, normalized: String)] = []
        while sqlite3_step(probeStmt) == SQLITE_ROW {
            guard let id = columnText(probeStmt, index: 0),
                  let title = columnText(probeStmt, index: 1) else { continue }
            updates.append((id, normalizeSearchTitle(title)))
        }
        guard !updates.isEmpty else { return }

        try executeRaw(handle, sql: "BEGIN IMMEDIATE TRANSACTION;")
        do {
            let updateStmt = try prepare(handle, sql: "UPDATE streams SET normalized_title = ? WHERE id = ?;")
            defer { sqlite3_finalize(updateStmt) }
            for row in updates {
                sqlite3_reset(updateStmt)
                sqlite3_clear_bindings(updateStmt)
                bindText(updateStmt, index: 1, value: row.normalized)
                bindText(updateStmt, index: 2, value: row.id)
                guard sqlite3_step(updateStmt) == SQLITE_DONE else {
                    throw CatalogStoreError.executionFailed(lastError(handle))
                }
            }
            try executeRaw(handle, sql: "COMMIT;")
        } catch {
            try? executeRaw(handle, sql: "ROLLBACK;")
            throw error
        }
    }

    public nonisolated static func normalizeSearchTitle(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "tr_TR"))
            .replacingOccurrences(of: "ı", with: "i")
    }

    private static func executeRaw(_ handle: OpaquePointer, sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &errMsg) != SQLITE_OK {
            let text = errMsg.map { String(cString: $0) } ?? lastError(handle)
            sqlite3_free(errMsg)
            throw CatalogStoreError.executionFailed(text)
        }
    }

    private static func prepare(_ handle: OpaquePointer, sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw CatalogStoreError.statementFailed(lastError(handle))
        }
        return stmt
    }

    private static func executeStatement(_ handle: OpaquePointer, sql: String, bind: (OpaquePointer?) -> Void) throws {
        let stmt = try prepare(handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        bind(stmt)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw CatalogStoreError.executionFailed(lastError(handle))
        }
    }

    private static func bindText(_ stmt: OpaquePointer?, index: Int32, value: String) {
        sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
    }

    private static func bindOptionalText(_ stmt: OpaquePointer?, index: Int32, value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private static func bindOptionalInt(_ stmt: OpaquePointer?, index: Int32, value: Int?) {
        if let value {
            sqlite3_bind_int(stmt, index, Int32(value))
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private static func bindOptionalDouble(_ stmt: OpaquePointer?, index: Int32, value: Double?) {
        if let value {
            sqlite3_bind_double(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private static func columnText(_ stmt: OpaquePointer?, index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        return String(cString: ptr)
    }

    private static func columnOptionalInt(_ stmt: OpaquePointer?, index: Int32) -> Int? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int(stmt, index))
    }

    private static func columnOptionalDouble(_ stmt: OpaquePointer?, index: Int32) -> Double? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, index)
    }

    private static func insertStreamRows(
        _ items: [StreamItem],
        into streamStmt: OpaquePointer?,
        handle: OpaquePointer
    ) throws {
        for item in items {
            sqlite3_reset(streamStmt)
            sqlite3_clear_bindings(streamStmt)

            bindText(streamStmt, index: 1, value: item.id)
            bindText(streamStmt, index: 2, value: item.sourceID)
            bindText(streamStmt, index: 3, value: item.kind.rawValue)
            bindText(streamStmt, index: 4, value: item.name)
            bindText(streamStmt, index: 5, value: item.cleanTitle)
            bindText(streamStmt, index: 6, value: normalizeSearchTitle(item.cleanTitle))
            bindText(streamStmt, index: 7, value: item.groupTitle)
            bindText(streamStmt, index: 8, value: item.cleanGroupTitle)
            bindText(streamStmt, index: 9, value: item.streamURL)
            bindOptionalText(streamStmt, index: 10, value: item.logoURL)
            bindOptionalText(streamStmt, index: 11, value: item.backdropURL)
            bindOptionalText(streamStmt, index: 12, value: item.tvgID)
            bindText(streamStmt, index: 13, value: item.quality.rawValue)
            bindText(streamStmt, index: 14, value: item.containerFormat.rawValue)
            bindOptionalInt(streamStmt, index: 15, value: item.year)
            bindOptionalDouble(streamStmt, index: 16, value: item.rating)
            bindOptionalText(streamStmt, index: 17, value: item.synopsis)
            bindOptionalText(streamStmt, index: 18, value: item.seriesKey)
            bindOptionalInt(streamStmt, index: 19, value: item.seasonNumber)
            bindOptionalInt(streamStmt, index: 20, value: item.episodeNumber)
            bindOptionalInt(streamStmt, index: 21, value: item.durationSeconds)
            sqlite3_bind_int(streamStmt, 22, Int32(item.addedOrder))

            guard sqlite3_step(streamStmt) == SQLITE_DONE else {
                throw CatalogStoreError.executionFailed(lastError(handle))
            }
        }
    }

    private static func lastError(_ handle: OpaquePointer) -> String {
        String(cString: sqlite3_errmsg(handle))
    }

    private static func buildFTSMatchExpression(_ raw: String) -> String? {
        let tokens = raw
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        return tokens.map { token in
            let escaped = token.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\"*"
        }.joined(separator: " AND ")
    }
}
