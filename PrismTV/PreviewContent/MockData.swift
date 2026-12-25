import Foundation

#if DEBUG
/// Sample fixture library for Xcode Previews only.
/// Strictly complies with BYOC (non-playable placeholder endpoints).
public enum MockData {
    public static let sourceID = "preview-source-1"

    public static let sampleStats = CatalogStats(
        liveCount: 2108,
        movieCount: 46348,
        seriesCount: 6420,
        episodeCount: 177783
    )

    public static let liveChannels: [StreamItem] = [
        StreamItem(
            id: "mock-live-trt1",
            sourceID: sourceID,
            kind: .live,
            name: "TR: TRT 1 4K",
            cleanTitle: "TRT 1 4K",
            groupTitle: "TR ⚡️ Ulusal [ QHD ]",
            cleanGroupTitle: "Ulusal",
            streamURL: "https://example.invalid/live/trt1.ts",
            logoURL: nil,
            tvgID: "trt1.tr",
            quality: .uhd4K,
            containerFormat: .mpegTS,
            addedOrder: 0
        ),
        StreamItem(
            id: "mock-live-bein1",
            sourceID: sourceID,
            kind: .live,
            name: "TR: beIN SPORTS 1 HD",
            cleanTitle: "beIN SPORTS 1",
            groupTitle: "TR ⚡️ Spor",
            cleanGroupTitle: "Spor",
            streamURL: "https://example.invalid/live/bein1.ts",
            logoURL: nil,
            tvgID: "bein1.tr",
            quality: .fhd,
            containerFormat: .mpegTS,
            addedOrder: 1
        ),
        StreamItem(
            id: "mock-live-ntv",
            sourceID: sourceID,
            kind: .live,
            name: "TR: NTV HD",
            cleanTitle: "NTV",
            groupTitle: "TR ⚡️ Haber",
            cleanGroupTitle: "Haber",
            streamURL: "https://example.invalid/live/ntv.ts",
            logoURL: nil,
            tvgID: "ntv.tr",
            quality: .hd,
            containerFormat: .mpegTS,
            addedOrder: 2
        ),
        StreamItem(
            id: "mock-live-natgeo",
            sourceID: sourceID,
            kind: .live,
            name: "National Geographic 4K",
            cleanTitle: "National Geographic",
            groupTitle: "TR ⚡️ Belgesel",
            cleanGroupTitle: "Belgesel",
            streamURL: "https://example.invalid/live/natgeo.ts",
            logoURL: nil,
            tvgID: "natgeo.tr",
            quality: .uhd4K,
            containerFormat: .mpegTS,
            addedOrder: 3
        )
    ]

    public static let sampleEPG: [String: ChannelEPGPair] = {
        let now = Date()
        let trtCurrent = EPGProgram(
            id: "epg-1",
            channelTvgID: "trt1.tr",
            title: "Ana Haber Bülteni",
            descriptionText: "Günün öne çıkan gelişmeleri canlı yayında.",
            startDate: now.addingTimeInterval(-1800),
            endDate: now.addingTimeInterval(1800)
        )
        let trtNext = EPGProgram(
            id: "epg-2",
            channelTvgID: "trt1.tr",
            title: "Gönül Dağı",
            descriptionText: "Yeni bölüm.",
            startDate: now.addingTimeInterval(1800),
            endDate: now.addingTimeInterval(7200)
        )
        let beinCurrent = EPGProgram(
            id: "epg-3",
            channelTvgID: "bein1.tr",
            title: "Süper Lig Özel: Maç Önü",
            startDate: now.addingTimeInterval(-900),
            endDate: now.addingTimeInterval(2700)
        )
        let beinNext = EPGProgram(
            id: "epg-4",
            channelTvgID: "bein1.tr",
            title: "Haftanın Karşılaşması",
            startDate: now.addingTimeInterval(2700),
            endDate: now.addingTimeInterval(9000)
        )
        return [
            "trt1.tr": ChannelEPGPair(current: trtCurrent, next: trtNext),
            "bein1.tr": ChannelEPGPair(current: beinCurrent, next: beinNext)
        ]
    }()

    public static let movies: [StreamItem] = [
        StreamItem(
            id: "mock-movie-dune2",
            sourceID: sourceID,
            kind: .movie,
            name: "Dune: Çöl Gezegeni Bölüm İki (2024)",
            cleanTitle: "Dune: Çöl Gezegeni Bölüm İki",
            groupTitle: "TR/Film ⚡️ Bilim Kurgu",
            cleanGroupTitle: "Bilim Kurgu",
            streamURL: "https://example.invalid/movie/dune2.mkv",
            quality: .uhd4K,
            containerFormat: .mkv,
            year: 2024,
            rating: 8.8,
            synopsis: "Paul Atreides, ailesini yok eden komploculara karşı intikam savaşında Chani ve Fremenlerle güçlerini birleştirir.",
            durationSeconds: 9960,
            addedOrder: 10
        ),
        StreamItem(
            id: "mock-movie-interstellar",
            sourceID: sourceID,
            kind: .movie,
            name: "Interstellar (2014)",
            cleanTitle: "Interstellar",
            groupTitle: "TR/Film ⚡️ Bilim Kurgu",
            cleanGroupTitle: "Bilim Kurgu",
            streamURL: "https://example.invalid/movie/interstellar.mkv",
            quality: .uhd4K,
            containerFormat: .mkv,
            year: 2014,
            rating: 8.7,
            synopsis: "Bir grup kaşif, insanlığın geleceğini kurtarmak için solucan deliğinden yıldızlararası yolculuğa çıkar.",
            durationSeconds: 10140,
            addedOrder: 11
        ),
        StreamItem(
            id: "mock-movie-oppenheimer",
            sourceID: sourceID,
            kind: .movie,
            name: "Oppenheimer (2023)",
            cleanTitle: "Oppenheimer",
            groupTitle: "TR/Film ⚡️ Dram Filmleri",
            cleanGroupTitle: "Dram Filmleri",
            streamURL: "https://example.invalid/movie/oppenheimer.mkv",
            quality: .fhd,
            containerFormat: .mkv,
            year: 2023,
            rating: 8.6,
            durationSeconds: 10800,
            addedOrder: 12
        ),
        StreamItem(
            id: "mock-movie-br2049",
            sourceID: sourceID,
            kind: .movie,
            name: "Blade Runner 2049 (2017)",
            cleanTitle: "Blade Runner 2049",
            groupTitle: "TR/Film ⚡️ Bilim Kurgu",
            cleanGroupTitle: "Bilim Kurgu",
            streamURL: "https://example.invalid/movie/br2049.mkv",
            quality: .uhd4K,
            containerFormat: .mkv,
            year: 2017,
            rating: 8.5,
            durationSeconds: 9840,
            addedOrder: 13
        )
    ]

    public static let seriesList: [SeriesSummary] = [
        SeriesSummary(
            id: "\(sourceID)_ser_severance",
            title: "Severance",
            groupTitle: "Apple TV+",
            seasonCount: 2,
            episodeCount: 19,
            year: 2025,
            rating: 8.7,
            synopsis: "Lumon Industries çalışanları iş ve özel yaşam anılarını cerrahi bir işlemle birbirinden ayırır.",
            platformTag: "Apple TV+"
        ),
        SeriesSummary(
            id: "\(sourceID)_ser_barry",
            title: "Barry",
            groupTitle: "HBO-MAX",
            seasonCount: 4,
            episodeCount: 32,
            year: 2023,
            rating: 8.4,
            synopsis: "Orta Batı'dan gelen eski bir tetikçi, Los Angeles'ta tiyatro sahnesiyle tanışınca hayatını değiştirmek ister.",
            platformTag: "HBO-MAX"
        )
    ]

    public static let sampleEpisodes: [EpisodeItem] = [
        EpisodeItem(
            id: "mock-ep-s2e5",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 2,
            episodeNumber: 5,
            title: "5. Bölüm: Trojan's Horse",
            streamURL: "https://example.invalid/series/severance_s02e05.mkv",
            durationSeconds: 2940,
            synopsis: "Ekip MDR katındaki son keşfin sonuçlarıyla yüzleşirken Mark dış dünyada yanıt aramaya devam eder.",
            containerFormat: .mkv
        ),
        EpisodeItem(
            id: "mock-ep-s2e4",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 2,
            episodeNumber: 4,
            title: "4. Bölüm: Woe's Hollow",
            streamURL: "https://example.invalid/series/severance_s02e04.mkv",
            durationSeconds: 3060,
            synopsis: "Kış ortasında düzenlenen zorlu saha etkinliği ekip arasındaki güven sınırlarını zorlar.",
            containerFormat: .mkv
        )
    ]
}
#endif
