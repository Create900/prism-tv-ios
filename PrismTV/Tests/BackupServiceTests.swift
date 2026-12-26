import XCTest
#if canImport(SwiftData)
import SwiftData
#endif
#if canImport(PrismTVCore)
@testable import PrismTVCore
#else
@testable import PrismTV
#endif

#if canImport(SwiftData)
final class BackupServiceTests: XCTestCase {

    @MainActor
    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            PlaylistSource.self,
            FavoriteRecord.self,
            WatchProgressRecord.self,
            OfflineDownloadRecord.self
        ])
        let config = ModelConfiguration(
            "test-\(UUID().uuidString)",
            schema: schema,
            isStoredInMemoryOnly: true
        )
        return try ModelContainer(for: schema, configurations: [config])
    }

    @MainActor
    func testExportAndImportRoundTrip() throws {
        let sourceContainer = try makeInMemoryContainer()
        let sourceContext = sourceContainer.mainContext
        defer { _ = sourceContainer }

        let source = PlaylistSource(
            id: "src-backup-1",
            name: "Ev IPTV",
            sourceType: .m3uURL,
            m3uURLString: "https://example.invalid/playlist.m3u",
            epgURLString: "https://example.invalid/epg.xml",
            isActive: true,
            liveCount: 2108,
            movieCount: 46348,
            seriesCount: 6420
        )
        let fav = FavoriteRecord(
            streamID: "movie-dune-2",
            sourceID: "src-backup-1",
            kind: .movie,
            title: "Dune: Çöl Gezegeni Bölüm İki"
        )
        let progress = WatchProgressRecord(
            streamID: "ep-sev-s2e5",
            sourceID: "src-backup-1",
            kind: .series,
            seriesKey: "src-backup-1_ser_severance",
            seasonNumber: 2,
            episodeNumber: 5,
            title: "Severance · S2 · B5",
            positionSeconds: 1240,
            durationSeconds: 2940
        )

        sourceContext.insert(source)
        sourceContext.insert(fav)
        sourceContext.insert(progress)
        try sourceContext.save()

        let exporter = BackupService(modelContext: sourceContext)
        let jsonData = try exporter.exportBackup(includeSecrets: false)

        let restoreContainer = try makeInMemoryContainer()
        let restoreContext = restoreContainer.mainContext
        defer { _ = restoreContainer }
        let importer = BackupService(modelContext: restoreContext)
        let summary = try importer.importBackup(from: jsonData)

        XCTAssertEqual(summary.sourcesRestored, 1)
        XCTAssertEqual(summary.favoritesRestored, 1)
        XCTAssertEqual(summary.watchProgressRestored, 1)

        let restoredSources = try restoreContext.fetch(FetchDescriptor<PlaylistSource>())
        XCTAssertEqual(restoredSources.count, 1)
        XCTAssertEqual(restoredSources.first?.name, "Ev IPTV")

        let restoredFavs = try restoreContext.fetch(FetchDescriptor<FavoriteRecord>())
        XCTAssertEqual(restoredFavs.first?.streamID, "movie-dune-2")

        let restoredProgress = try restoreContext.fetch(FetchDescriptor<WatchProgressRecord>())
        XCTAssertEqual(restoredProgress.first?.positionSeconds, 1240)
    }

    @MainActor
    func testIdempotentReimportAvoidsDuplicates() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        defer { _ = container }
        let payload = PrismBackupPayload(
            sources: [
                BackupPlaylistSourceDTO(
                    id: "src-1",
                    name: "Liste",
                    sourceTypeRaw: PlaylistSourceType.m3uURL.rawValue,
                    m3uURLString: "https://example.invalid/p.m3u",
                    isActive: true
                )
            ],
            favorites: [
                BackupFavoriteDTO(
                    streamID: "fav-1",
                    sourceID: "src-1",
                    kindRaw: StreamKind.live.rawValue,
                    title: "TRT 1 4K",
                    posterURLString: nil,
                    createdAt: Date()
                )
            ],
            watchProgress: []
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)

        let service = BackupService(modelContext: context)
        _ = try service.importBackup(from: data)
        let second = try service.importBackup(from: data)

        XCTAssertEqual(second.favoritesRestored, 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PlaylistSource>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FavoriteRecord>()), 1)
    }

    @MainActor
    func testCorruptedJSONThrowsError() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        defer { _ = container }
        let service = BackupService(modelContext: context)
        let invalidData = Data("{not valid json".utf8)

        XCTAssertThrowsError(try service.importBackup(from: invalidData)) { err in
            guard case BackupError.corruptedData = err else {
                XCTFail("Expected corruptedData, got \(err)")
                return
            }
        }
    }

    @MainActor
    func testUnsupportedSchemaVersionThrowsError() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        defer { _ = container }
        let service = BackupService(modelContext: context)
        let payload = PrismBackupPayload(
            schemaVersion: 99,
            sources: [],
            favorites: [],
            watchProgress: []
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)

        XCTAssertThrowsError(try service.importBackup(from: data)) { err in
            XCTAssertEqual(err as? BackupError, .unsupportedSchemaVersion(99))
        }
    }

    @MainActor
    func testExportBackupRedactsURLCredentialsWhenSecretsExcluded() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        defer { _ = container }

        let src = PlaylistSource(
            name: "Gizli Liste",
            sourceType: .m3uURL,
            m3uURLString: "https://ali:sifre123@example.invalid/get.php?username=ali&password=secret99&type=m3u_plus",
            epgURLString: "https://example.invalid/xmltv.php?user=ali&pass=topsecret"
        )
        context.insert(src)
        try context.save()

        let service = BackupService(modelContext: context)
        let redactedData = try service.exportBackup(includeSecrets: false)
        let redactedJSON = String(decoding: redactedData, as: UTF8.self)
        XCTAssertFalse(redactedJSON.contains("sifre123"))
        XCTAssertFalse(redactedJSON.contains("secret99"))
        XCTAssertFalse(redactedJSON.contains("topsecret"))
        XCTAssertTrue(redactedJSON.contains("REDACTED"))

        _ = try service.importBackup(from: redactedData)
        XCTAssertEqual(src.m3uURLString, "https://ali:sifre123@example.invalid/get.php?username=ali&password=secret99&type=m3u_plus")
        XCTAssertEqual(src.epgURLString, "https://example.invalid/xmltv.php?user=ali&pass=topsecret")
    }

    @MainActor
    func testImportRedactedBackupOnCleanInstallCountsRedactedAndPreservesActiveAndSettings() throws {
        let hiddenKey = "prism_hidden_categories"
        let prevHidden = UserDefaults.standard.object(forKey: hiddenKey)
        defer {
            if let prevHidden {
                UserDefaults.standard.set(prevHidden, forKey: hiddenKey)
            } else {
                UserDefaults.standard.removeObject(forKey: hiddenKey)
            }
        }

        let payload = PrismBackupPayload(
            schemaVersion: PrismBackupPayload.currentSchemaVersion,
            sources: [
                BackupPlaylistSourceDTO(
                    id: "clean_src_1",
                    name: "Gizli Kaynak",
                    sourceTypeRaw: PlaylistSourceType.m3uURL.rawValue,
                    m3uURLString: "https://example.invalid/get.php?username=REDACTED&password=REDACTED",
                    xtreamHost: nil,
                    xtreamUsername: nil,
                    xtreamPasswordSecret: nil,
                    epgURLString: nil,
                    isActive: true,
                    liveCount: 10,
                    movieCount: 5,
                    seriesCount: 2,
                    xtreamLiveFormatRaw: XtreamLiveFormat.ts.rawValue,
                    createdAt: Date()
                )
            ],
            favorites: [],
            watchProgress: [],
            hiddenCategories: ["TestHidden"],
            userAgentPresetRaw: nil,
            customUserAgent: nil
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)

        let container = try makeInMemoryContainer()
        let context = container.mainContext
        defer { _ = container }
        let service = BackupService(modelContext: context)

        let summary = try service.importBackup(from: data)
        XCTAssertEqual(summary.sourcesRestored, 1)
        XCTAssertEqual(summary.redactedSourcesCount, 1)

        let restoredSources = try context.fetch(FetchDescriptor<PlaylistSource>())
        XCTAssertEqual(restoredSources.count, 1)
        XCTAssertTrue(restoredSources[0].isActive)
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: hiddenKey), ["TestHidden"])
    }
}
#endif
