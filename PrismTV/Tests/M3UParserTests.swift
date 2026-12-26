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
}
