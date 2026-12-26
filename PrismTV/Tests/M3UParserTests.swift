import XCTest
#if canImport(PrismTVCore)
@testable import PrismTVCore
#else
@testable import PrismTV
#endif

private actor TestBatchCollector {
    private(set) var batches: [[StreamItem]] = []

    func append(_ batch: [StreamItem]) {
        batches.append(batch)
    }
}

final class M3UParserTests: XCTestCase {

    func testWindows1254TurkishByteDecoding() {
        // "TR: Şömine ĞğİıŞşÖöÜüÇç" encoded in Windows-1254
        let bytes: [UInt8] = [
            0x54, 0x52, 0x3A, 0x20, // "TR: "
            0xDE, 0xF6, 0x6D, 0x69, 0x6E, 0x65, 0x20, // "Şömine "
            0xD0, 0xF0, // "Ğğ"
            0xDD, 0xFD, // "İı"
            0xDE, 0xFE, // "Şş"
            0xD6, 0xF6, // "Öö"
            0xDC, 0xFC, // "Üü"
            0xC7, 0xE7  // "Çç"
        ]
        let decoded = TextEncodingHelper.decodeUTF8OrWindows1254(Data(bytes))
        XCTAssertEqual(decoded, "TR: Şömine ĞğİıŞşÖöÜüÇç")
    }

    func testRealWorldClassificationAndDeduplication() async throws {
        let playlist = """
        #EXTM3U
        #EXTINF:-1 tvg-id="" tvg-name="Müşteri Paneli - Customer Portal" tvg-logo="https://example.invalid/cp.png" group-title="Müşteri Paneli",Müşteri Paneli - Customer Portal
        http://example.invalid/live/user/pass/2079058.ts
        #EXTINF:-1 tvg-id="" tvg-name="Müşteri Paneli - Customer Portal" tvg-logo="https://example.invalid/cp.png" group-title="Müşteri Paneli",Müşteri Paneli - Customer Portal
        http://example.invalid/live/user/pass/2079058.ts
        #EXTINF:-1 tvg-id="trt1.tr" tvg-name="TR: TRT 4K - QHD" tvg-logo="https://example.invalid/trt.png" group-title="TR ⚡️ Ulusal [ QHD ]",TR: TRT 4K - QHD
        http://example.invalid/live/user/pass/1986006.ts
        #EXTINF:-1 tvg-id="" tvg-name="Dune: Çöl Gezegeni Bölüm İki (2024)" tvg-logo="https://example.invalid/dune.jpg" group-title="TR/Film ⚡️ Bilim Kurgu",Dune: Çöl Gezegeni Bölüm İki (2024)
        http://example.invalid/movie/user/pass/55120.mkv
        #EXTINF:-1 tvg-id="" tvg-name="Severance S02E05" tvg-logo="https://example.invalid/sev.jpg" group-title="TR/Dizi ⚡️ Apple TV+",Severance S02E05
        http://example.invalid/series/user/pass/99100.mkv
        #EXTINF:-1 tvg-id="" tvg-name="Severance S02E06" tvg-logo="https://example.invalid/sev.jpg" group-title="TR/Dizi ⚡️ Apple TV+",Severance S02E06
        http://example.invalid/series/user/pass/99101.mkv
        """

        let parser = M3UParser()
        let collector = TestBatchCollector()
        let stats = try await parser.parse(text: playlist, sourceID: "src-1", batchSize: 2) { batch in
            await collector.append(batch)
        }
        let batches = await collector.batches

        // Duplicate identical line should be deduplicated
        XCTAssertEqual(stats.liveCount, 2)
        XCTAssertEqual(stats.movieCount, 1)
        XCTAssertEqual(stats.seriesCount, 1)
        XCTAssertEqual(stats.episodeCount, 2)
        XCTAssertGreaterThanOrEqual(batches.count, 2)

        let allItems = batches.flatMap { $0 }
        let trt = try XCTUnwrap(allItems.first(where: { $0.tvgID == "trt1.tr" }))
        XCTAssertEqual(trt.kind, .live)
        XCTAssertEqual(trt.quality, .uhd4K)
        XCTAssertEqual(trt.containerFormat, .mpegTS)
        XCTAssertEqual(trt.cleanGroupTitle, "Ulusal")

        let dune = try XCTUnwrap(allItems.first(where: { $0.kind == .movie }))
        XCTAssertEqual(dune.year, 2024)
        XCTAssertEqual(dune.containerFormat, .mkv)
        XCTAssertTrue(dune.containerFormat.requiresExternalDecoder)

        let episodes = allItems.filter { $0.kind == .series }
        XCTAssertEqual(episodes.count, 2)
        XCTAssertEqual(episodes.map(\.seriesKey).compactMap { $0 }.count, 2)
        XCTAssertEqual(Set(episodes.compactMap(\.seriesKey)).count, 1)
        XCTAssertEqual(episodes.first?.seasonNumber, 2)
        XCTAssertEqual(episodes.first?.episodeNumber, 5)
    }

    func testCatalogStoreSQLiteAndFTS5RoundTrip() async throws {
        let tempDB = FileManager.default.temporaryDirectory
            .appendingPathComponent("prismtv_test_\(UUID().uuidString).sqlite3")
        defer { try? FileManager.default.removeItem(at: tempDB) }

        let store = try CatalogStore(databaseURL: tempDB)
        let parser = M3UParser()

        let sampleM3U = """
        #EXTM3U
        #EXTINF:-1 tvg-id="trt1.tr" group-title="TR ⚡️ Ulusal",TRT 1 4K
        http://example.invalid/live/101.ts
        #EXTINF:-1 group-title="TR/Film ⚡️ Bilim Kurgu",Dune: Çöl Gezegeni Bölüm İki (2024)
        http://example.invalid/movie/201.mkv
        #EXTINF:-1 group-title="TR/Dizi ⚡️ Apple TV+",Severance S01E01
        http://example.invalid/series/301.mkv
        #EXTINF:-1 group-title="TR/Dizi ⚡️ Apple TV+",Severance S02E05
        http://example.invalid/series/302.mkv
        """

        let items = await parser.parse(text: sampleM3U, sourceID: "s1")
        try await store.insertBatch(items)

        let stats = try await store.fetchStats(sourceID: "s1")
        XCTAssertEqual(stats.liveCount, 1)
        XCTAssertEqual(stats.movieCount, 1)
        XCTAssertEqual(stats.seriesCount, 1)
        XCTAssertEqual(stats.episodeCount, 2)

        let seriesCats = try await store.fetchCategories(sourceID: "s1", kind: .series)
        XCTAssertEqual(seriesCats.first?.name, "Apple TV+")
        XCTAssertEqual(seriesCats.first?.itemCount, 1)

        let summaries = try await store.fetchSeriesSummaries(sourceID: "s1")
        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(summaries.first?.seasonCount, 2)
        XCTAssertEqual(summaries.first?.episodeCount, 2)

        let s2Episodes = try await store.fetchEpisodes(
            sourceID: "s1",
            seriesKey: summaries[0].id,
            season: 2
        )
        XCTAssertEqual(s2Episodes.count, 1)
        XCTAssertEqual(s2Episodes.first?.episodeNumber, 5)

        let ftsMovieResults = try await store.search(sourceID: "s1", query: "Gezegen", kind: .movie)
        XCTAssertEqual(ftsMovieResults.count, 1)
        XCTAssertEqual(ftsMovieResults.first?.kind, .movie)
    }

    func testEPGParserCurrentAndNextWindow() async throws {
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMddHHmmss"

        let start1 = formatter.string(from: now.addingTimeInterval(-600)) + " +0000"
        let stop1 = formatter.string(from: now.addingTimeInterval(1200)) + " +0000"
        let start2 = formatter.string(from: now.addingTimeInterval(1200)) + " +0000"
        let stop2 = formatter.string(from: now.addingTimeInterval(4800)) + " +0000"

        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
          <programme start="\(start1)" stop="\(stop1)" channel="trt1.tr">
            <title>Ana Haber</title>
            <desc>Canlı haber bülteni.</desc>
          </programme>
          <programme start="\(start2)" stop="\(stop2)" channel="trt1.tr">
            <title>Belgesel Kuşağı</title>
          </programme>
        </tv>
        """

        let epgParser = EPGParser()
        let parsed = await epgParser.parse(data: Data(xml.utf8))
        let pair = EPGParser.currentAndNext(in: parsed["trt1.tr"] ?? [], at: now)

        XCTAssertEqual(pair.current?.title, "Ana Haber")
        XCTAssertEqual(pair.next?.title, "Belgesel Kuşağı")
    }

    func testTurkishOrdinalEpisodeExtractionAndTitleClean() {
        let ep1 = M3UParser.extractSeasonEpisode(from: "Kurtlar Vadisi Sezon 3 Bölüm 5")
        XCTAssertEqual(ep1?.season, 3)
        XCTAssertEqual(ep1?.episode, 5)

        let ep2 = M3UParser.extractSeasonEpisode(from: "Kurtlar Vadisi 3. Sezon 5. Bölüm")
        XCTAssertEqual(ep2?.season, 3)
        XCTAssertEqual(ep2?.episode, 5)

        let clean = M3UParser.cleanDisplayTitle("Kurtlar Vadisi 3. Sezon 5. Bölüm", stripEpisodeSuffix: true)
        XCTAssertEqual(clean, "Kurtlar Vadisi")
    }

    func testCatalogStoreTurkishMatchAndPerSourceEPG() async throws {
        let dbURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("prism_tr_test_\(UUID().uuidString).sqlite3")
        defer { try? FileManager.default.removeItem(at: dbURL) }

        let store = try CatalogStore(databaseURL: dbURL)
        try await store.beginStaging(sourceID: "s1")
        try await store.insertStagingBatch([
            StreamItem(
                id: "m_tr",
                sourceID: "s1",
                kind: .movie,
                name: "ŞAMPİYON İstanbul Güneşi (2024)",
                cleanTitle: "ŞAMPİYON İstanbul Güneşi",
                groupTitle: "TR Film",
                cleanGroupTitle: "TR Film",
                streamURL: "http://example.invalid/movie/1.mkv",
                addedOrder: 0
            )
        ])
        let committed = try await store.commitStaging(sourceID: "s1")
        XCTAssertEqual(committed, 1)

        let matches = try await store.matchCatalogItems(sourceID: "s1", titles: ["sampiyon istanbul gunesi"])
        XCTAssertEqual(matches.movies.count, 1)
        XCTAssertEqual(matches.movies.first?.id, "m_tr")
        XCTAssertEqual(CatalogStore.normalizeSearchTitle("INSIDE"), "inside")
        XCTAssertEqual(CatalogStore.normalizeSearchTitle("INSIDE"), CatalogStore.normalizeSearchTitle("Inside"))

        let now = Date()
        let p1 = EPGProgram(id: "e1", channelTvgID: "ch1", title: "Kaynak 1", startDate: now.addingTimeInterval(-60), endDate: now.addingTimeInterval(600))
        let p2 = EPGProgram(id: "e1", channelTvgID: "ch2", title: "Kaynak 2", startDate: now.addingTimeInterval(-60), endDate: now.addingTimeInterval(600))
        try await store.replaceEPG(["ch1": [p1]], sourceID: "s1")
        try await store.replaceEPG(["ch2": [p2]], sourceID: "s2")

        let epg1 = try await store.fetchEPG(forTvgIDs: ["ch1", "ch2"], sourceID: "s1", at: now)
        XCTAssertEqual(epg1["ch1"]?.current?.title, "Kaynak 1")
        XCTAssertNil(epg1["ch2"])
    }

    func testXtreamBackdropPathSingleArrayAndNullDecoding() throws {
        let json = """
        [
          { "series_id": 1, "name": "Dizi A", "backdrop_path": ["https://example.invalid/a.jpg"] },
          { "series_id": 2, "name": "Dizi B", "backdrop_path": "https://example.invalid/b.jpg" },
          { "series_id": 3, "name": "Dizi C", "backdrop_path": null }
        ]
        """
        let decoded = try JSONDecoder().decode([XtreamSeriesDTO].self, from: Data(json.utf8))
        XCTAssertEqual(decoded.count, 3)
        XCTAssertEqual(decoded[0].backdropPath, ["https://example.invalid/a.jpg"])
        XCTAssertEqual(decoded[1].backdropPath, ["https://example.invalid/b.jpg"])
        XCTAssertNil(decoded[2].backdropPath)
    }

    func testCatalogStoreFTS5OperatorSafety() async throws {
        let dbURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("prism_fts_test_\(UUID().uuidString).sqlite3")
        defer { try? FileManager.default.removeItem(at: dbURL) }

        let store = try CatalogStore(databaseURL: dbURL)
        try await store.beginStaging(sourceID: "s_fts")
        try await store.insertStagingBatch([
            StreamItem(
                id: "m_starwars",
                sourceID: "s_fts",
                kind: .movie,
                name: "Star-Wars: Episode IV",
                cleanTitle: "Star-Wars: Episode IV",
                groupTitle: "Bilim Kurgu",
                cleanGroupTitle: "Bilim Kurgu",
                streamURL: "https://example.invalid/movie/101.mp4",
                addedOrder: 0
            ),
            StreamItem(
                id: "m_cpp",
                sourceID: "s_fts",
                kind: .movie,
                name: "C++ Dersleri OR NOT",
                cleanTitle: "C++ Dersleri OR NOT",
                groupTitle: "Eğitim",
                cleanGroupTitle: "Eğitim",
                streamURL: "https://example.invalid/movie/102.mp4",
                addedOrder: 1
            )
        ])
        _ = try await store.commitStaging(sourceID: "s_fts")

        let hyphenResults = try await store.search(sourceID: "s_fts", query: "Star-Wars")
        XCTAssertEqual(hyphenResults.map(\.id), ["m_starwars"])

        let operatorResults = try await store.search(sourceID: "s_fts", query: "OR NOT")
        XCTAssertEqual(operatorResults.map(\.id), ["m_cpp"])

        _ = try await store.search(sourceID: "s_fts", query: "\"unclosed OR AND:()*")
    }

    func testM3UURLPrecedenceAndLowercaseTurkishStrip() async {
        let m3u = """
        #EXTM3U
        #EXTINF:-1 tvg-id="trt1.tr" group-title="Film Grubu",tr: TRT 1 FHD
        https://example.invalid/live/user/pass/1001.ts
        #EXTINF:-1 group-title="Genel",Dizi Film S01E02
        https://example.invalid/series/user/pass/2001.mkv
        #EXTINF:-1 group-title="Canlı TV",Film Adı (2025)
        https://example.invalid/movie/user/pass/3001.mp4
        """
        let items = await M3UParser().parse(text: m3u, sourceID: "s_m3u")
        XCTAssertEqual(items.count, 3)

        XCTAssertEqual(items[0].kind, .live)
        XCTAssertEqual(items[0].cleanTitle, "TRT 1 FHD")

        XCTAssertEqual(items[1].kind, .series)
        XCTAssertEqual(items[2].kind, .movie)
    }

    func testChannelGroupingHelperQualityGrouping() {
        let ch1 = StreamItem(
            id: "1",
            sourceID: "s1",
            kind: .live,
            name: "TR: TRT 1 HD",
            cleanTitle: "TR: TRT 1 HD",
            groupTitle: "Ulusal",
            cleanGroupTitle: "Ulusal",
            streamURL: "https://example.invalid/live/1.ts",
            quality: .hd,
            addedOrder: 0
        )
        let ch2 = StreamItem(
            id: "2",
            sourceID: "s1",
            kind: .live,
            name: "TR | TRT 1 4K",
            cleanTitle: "TR | TRT 1 4K",
            groupTitle: "Ulusal",
            cleanGroupTitle: "Ulusal",
            streamURL: "https://example.invalid/live/2.ts",
            quality: .uhd4K,
            addedOrder: 1
        )
        let ch3 = StreamItem(
            id: "3",
            sourceID: "s1",
            kind: .live,
            name: "Show TV FHD",
            cleanTitle: "Show TV FHD",
            groupTitle: "Ulusal",
            cleanGroupTitle: "Ulusal",
            streamURL: "https://example.invalid/live/3.ts",
            quality: .fhd,
            addedOrder: 2
        )

        let groups = ChannelGroupingHelper.group([ch1, ch2, ch3])
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].primary.id, "2")
        XCTAssertEqual(groups[0].variants.count, 2)
        XCTAssertEqual(groups[1].primary.id, "3")
    }

    func testXtreamServiceCredentialPercentEncoding() async throws {
        let service = XtreamService()
        let liveURL = try await service.buildLiveStreamURL(
            host: "https://example.invalid",
            username: "user/name+1",
            password: "p@ss?w#d/9%",
            streamID: "55",
            ext: "m3u8"
        )
        XCTAssertTrue(liveURL.contains("/live/user%2Fname%2B1/"))
        XCTAssertTrue(liveURL.contains("55.m3u8"))
        XCTAssertFalse(liveURL.contains("?w"))
        XCTAssertFalse(liveURL.contains("#d"))

        let movieURL = try await service.buildMovieStreamURL(
            host: "https://example.invalid",
            username: "a/b",
            password: "c?d",
            streamID: "77",
            ext: "mkv"
        )
        XCTAssertTrue(movieURL.contains("/movie/a%2Fb/c%3Fd/77.mkv"))
    }

    @MainActor
    func testHybridPlayerFailoverMemoryClearAndDynamicLabel() {
        let memKey = "prism_engine_failover_memory"
        let tsKey = "prism_engine_failover_memory_ts"
        UserDefaults.standard.set(["k": "VLCKit"], forKey: memKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: tsKey)

        HybridPlayerEngine.clearFailoverMemory()
        XCTAssertNil(UserDefaults.standard.dictionary(forKey: memKey))
        XCTAssertNil(UserDefaults.standard.object(forKey: tsKey))

        let autoLabel = PlayerEnginePreference.automatic.displayName
        XCTAssertTrue(autoLabel.contains("AVPlayer"))
        if !HybridPlayerEngine.isKSPlayerLinked {
            XCTAssertFalse(autoLabel.contains("KSPlayer"))
        }
    }
}
