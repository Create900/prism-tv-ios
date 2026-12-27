import Foundation

#if DEBUG
/// Sample fixture library for Xcode Previews only.
/// Strictly complies with BYOC (non-playable placeholder endpoints).
public enum MockData {
    public static let sourceID = "preview-source-1"

    private static func previewArt(_ filename: String) -> String {
        "prismpreview://\(filename)"
    }

    public static let sampleStats = CatalogStats(
        liveCount: 2108,
        movieCount: 46348,
        seriesCount: 6420,
        episodeCount: 177783
    )

    public static let dune2Enrichment = TMDBEnrichment(
        synopsis: "Paul Atreides, Chani ve Fremen halkıyla güçlerini birleştirerek ailesini yok eden komploculara karşı intikam savaşına hazırlanır. Sevdiği kadın ile evrenin kaderi arasında bir seçim yapmak zorundadır.",
        rating: 8.8,
        backdropURL: previewArt("hero_dune2.jpg"),
        posterURL: previewArt("poster_dune2.jpg"),
        runtimeMinutes: 166,
        cast: [
            TMDBCastMember(
                id: 1190668,
                name: "Timothée Chalamet",
                character: "Paul Atreides",
                profileURL: previewArt("actor_chalamet.jpg")
            ),
            TMDBCastMember(
                id: 505710,
                name: "Zendaya",
                character: "Chani",
                profileURL: previewArt("actor_zendaya.jpg")
            ),
            TMDBCastMember(
                id: 933238,
                name: "Rebecca Ferguson",
                character: "Lady Jessica",
                profileURL: previewArt("actor_ferguson.jpg")
            )
        ]
    )

    public static let liveChannels: [StreamItem] = [
        StreamItem(
            id: "mock-live-trt1",
            sourceID: sourceID,
            kind: .live,
            name: "TR: TRT 1 4K [Dune]",
            cleanTitle: "TRT 1 4K",
            groupTitle: "TR ⚡️ Ulusal [ QHD ]",
            cleanGroupTitle: "Ulusal",
            streamURL: "https://example.invalid/live/trt1.ts",
            logoURL: previewArt("logo_trt1.jpg"),
            backdropURL: previewArt("live_trt1_4k.jpg"),
            tvgID: "trt1.tr",
            quality: .uhd4K,
            containerFormat: .mpegTS,
            addedOrder: 0
        ),
        StreamItem(
            id: "mock-live-bein1",
            sourceID: sourceID,
            kind: .live,
            name: "TR: beIN SPORTS 1 4K",
            cleanTitle: "beIN SPORTS 1",
            groupTitle: "TR ⚡️ Spor",
            cleanGroupTitle: "Spor",
            streamURL: "https://example.invalid/live/bein1.ts",
            logoURL: previewArt("logo_beinsports.jpg"),
            backdropURL: previewArt("live_bein_sports.jpg"),
            tvgID: "bein1.tr",
            quality: .uhd4K,
            containerFormat: .mpegTS,
            addedOrder: 1
        ),
        StreamItem(
            id: "mock-live-atv",
            sourceID: sourceID,
            kind: .live,
            name: "TR: ATV HD",
            cleanTitle: "ATV HD",
            groupTitle: "TR ⚡️ Ulusal",
            cleanGroupTitle: "Ulusal",
            streamURL: "https://example.invalid/live/atv.ts",
            logoURL: previewArt("logo_atv.jpg"),
            backdropURL: previewArt("live_ntv.jpg"),
            tvgID: "atv.tr",
            quality: .hd,
            containerFormat: .mpegTS,
            addedOrder: 2
        ),
        StreamItem(
            id: "mock-live-show",
            sourceID: sourceID,
            kind: .live,
            name: "TR: Show TV HD",
            cleanTitle: "Show TV",
            groupTitle: "TR ⚡️ Ulusal",
            cleanGroupTitle: "Ulusal",
            streamURL: "https://example.invalid/live/showtv.ts",
            logoURL: previewArt("logo_showtv.jpg"),
            tvgID: "showtv.tr",
            quality: .hd,
            containerFormat: .mpegTS,
            addedOrder: 3
        ),
        StreamItem(
            id: "mock-live-natgeo",
            sourceID: sourceID,
            kind: .live,
            name: "National Geographic HD",
            cleanTitle: "National Geographic",
            groupTitle: "TR ⚡️ Belgesel",
            cleanGroupTitle: "Belgesel",
            streamURL: "https://example.invalid/live/natgeo.ts",
            logoURL: previewArt("logo_natgeo.jpg"),
            tvgID: "natgeo.tr",
            quality: .hd,
            containerFormat: .mpegTS,
            addedOrder: 4
        ),
        StreamItem(
            id: "mock-live-sinematv",
            sourceID: sourceID,
            kind: .live,
            name: "TR: Sinema TV 4K [Dune]",
            cleanTitle: "Sinema TV 4K",
            groupTitle: "TR ⚡️ Sinema",
            cleanGroupTitle: "Sinema",
            streamURL: "https://example.invalid/live/sinematv.ts",
            logoURL: previewArt("logo_sinematv.jpg"),
            backdropURL: previewArt("hero_dune2.jpg"),
            tvgID: "sinematv.tr",
            quality: .uhd4K,
            containerFormat: .mpegTS,
            addedOrder: 5
        )
    ]

    public static let sampleEPG: [String: ChannelEPGPair] = {
        let now = Date()
        let trtCurrent = EPGProgram(
            id: "epg-1",
            channelTvgID: "trt1.tr",
            title: "Mehmed: Fetihler Sultanı",
            descriptionText: "Tarihi yapım yeni bölümüyle canlı yayında.",
            startDate: now.addingTimeInterval(-3600),
            endDate: now.addingTimeInterval(2400)
        )
        let trtNext = EPGProgram(
            id: "epg-2",
            channelTvgID: "trt1.tr",
            title: "Ana Haber Bülteni",
            descriptionText: "Günün öne çıkan gelişmeleri.",
            startDate: now.addingTimeInterval(2400),
            endDate: now.addingTimeInterval(6000)
        )
        let beinCurrent = EPGProgram(
            id: "epg-3",
            channelTvgID: "bein1.tr",
            title: "Galatasaray – Fenerbahçe",
            descriptionText: "Süper Lig derbisi 4K HDR canlı yayın.",
            startDate: now.addingTimeInterval(-2700),
            endDate: now.addingTimeInterval(2700)
        )
        let beinNext = EPGProgram(
            id: "epg-4",
            channelTvgID: "bein1.tr",
            title: "90+1 Maç Özeti",
            startDate: now.addingTimeInterval(2700),
            endDate: now.addingTimeInterval(7200)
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
            logoURL: previewArt("poster_dune2.jpg"),
            backdropURL: previewArt("hero_dune2.jpg"),
            quality: .uhd4K,
            containerFormat: .mkv,
            year: 2024,
            rating: 8.8,
            synopsis: "Paul Atreides, Chani ve Fremen halkıyla birleşerek ailesini yok edenlere karşı intikam yolculuğuna çıkar. Sevdiği kadın ile evrenin kaderi arasında kritik bir seçim yapmak zorundadır.",
            durationSeconds: 9960,
            addedOrder: 10
        ),
        StreamItem(
            id: "mock-movie-dune1",
            sourceID: sourceID,
            kind: .movie,
            name: "Dune (2021)",
            cleanTitle: "Dune",
            groupTitle: "TR/Film ⚡️ Bilim Kurgu",
            cleanGroupTitle: "Bilim Kurgu",
            streamURL: "https://example.invalid/movie/dune1.mkv",
            logoURL: previewArt("poster_dune1.jpg"),
            backdropURL: previewArt("hero_dune2.jpg"),
            quality: .uhd4K,
            containerFormat: .mkv,
            year: 2021,
            rating: 8.0,
            synopsis: "Evrenin en tehlikeli gezegeni Arrakis'in koruyuculuğunu üstlenen Atreides Hanesi büyük bir ihanete uğrar.",
            durationSeconds: 9300,
            addedOrder: 11
        ),
        StreamItem(
            id: "mock-movie-br2049",
            sourceID: sourceID,
            kind: .movie,
            name: "Blade Runner 2049 (2017) [Dune]",
            cleanTitle: "Blade Runner 2049",
            groupTitle: "TR/Film ⚡️ Bilim Kurgu",
            cleanGroupTitle: "Bilim Kurgu",
            streamURL: "https://example.invalid/movie/br2049.mkv",
            logoURL: previewArt("poster_bladerunner2049.jpg"),
            backdropURL: previewArt("still_thebatman.jpg"),
            quality: .uhd4K,
            containerFormat: .mkv,
            year: 2017,
            rating: 8.5,
            synopsis: "Genç Blade Runner K, toplumu kaosa sürükleyebilecek kadim bir sırrı ortaya çıkarır ve eski avcı Rick Deckard'ı aramaya başlar.",
            durationSeconds: 9840,
            addedOrder: 12
        ),
        StreamItem(
            id: "mock-movie-arrival",
            sourceID: sourceID,
            kind: .movie,
            name: "Arrival (2016) [Dune]",
            cleanTitle: "Arrival",
            groupTitle: "TR/Film ⚡️ Bilim Kurgu",
            cleanGroupTitle: "Bilim Kurgu",
            streamURL: "https://example.invalid/movie/arrival.mkv",
            logoURL: previewArt("poster_arrival.jpg"),
            backdropURL: previewArt("still_arrival.jpg"),
            quality: .uhd4K,
            containerFormat: .mkv,
            year: 2016,
            rating: 8.1,
            synopsis: "Dünyanın farklı noktalarına inen gizemli uzay gemileriyle iletişim kurmak için dilbilimci Louise Banks görevlendirilir.",
            durationSeconds: 6960,
            addedOrder: 13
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
            logoURL: previewArt("poster_interstellar.jpg"),
            backdropURL: previewArt("still_interstellar.jpg"),
            quality: .uhd4K,
            containerFormat: .mkv,
            year: 2014,
            rating: 8.7,
            synopsis: "Bir grup kaşif, insanlığın geleceğini kurtarmak için solucan deliğinden yıldızlararası yolculuğa çıkar.",
            durationSeconds: 10140,
            addedOrder: 14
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
            logoURL: previewArt("still_oppenheimer.jpg"),
            backdropURL: previewArt("still_oppenheimer.jpg"),
            quality: .fhd,
            containerFormat: .mkv,
            year: 2023,
            rating: 8.6,
            synopsis: "Teorik fizikçi J. Robert Oppenheimer'ın Manhattan Projesi kapsamındaki çalışmaları ve dünyayı değiştiren kararları anlatılıyor.",
            durationSeconds: 10800,
            addedOrder: 15
        )
    ]

    public static let seriesList: [SeriesSummary] = [
        SeriesSummary(
            id: "\(sourceID)_ser_severance",
            title: "Severance",
            groupTitle: "Apple TV+",
            posterURL: previewArt("poster_severance.jpg"),
            backdropURL: previewArt("hero_severance.jpg"),
            seasonCount: 2,
            episodeCount: 10,
            year: 2025,
            rating: 8.7,
            synopsis: "Mark Scout, iş ve özel yaşam anıları cerrahi olarak birbirinden ayrılmış çalışanlardan oluşan bir ekibe liderlik eder. İş yerindeki gizem derinleştikçe gerçeklerle yüzleşir.",
            platformTag: "Apple TV+"
        ),
        SeriesSummary(
            id: "\(sourceID)_ser_shogun",
            title: "Shōgun",
            groupTitle: "Netflix",
            posterURL: previewArt("ep_shogun_s1b4.jpg"),
            backdropURL: previewArt("ep_shogun_s1b4.jpg"),
            seasonCount: 1,
            episodeCount: 10,
            year: 2024,
            rating: 8.9,
            synopsis: "17. yüzyıl Japonya'sında güç mücadelesi içindeki Lord Yoshii Toranaga ile karaya vuran İngiliz denizci John Blackthorne'un kesişen kaderi.",
            platformTag: "Netflix"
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

    public static let seriesStreamItems: [StreamItem] = [
        StreamItem(
            id: "mock-series-severance-s1e1",
            sourceID: sourceID,
            kind: .series,
            name: "Severance S01E01 — Good News About Hell",
            cleanTitle: "Severance",
            groupTitle: "Apple TV+",
            cleanGroupTitle: "Apple TV+",
            streamURL: "https://example.invalid/series/severance_s01e01.mkv",
            logoURL: previewArt("poster_severance.jpg"),
            backdropURL: previewArt("hero_severance.jpg"),
            containerFormat: .mkv,
            year: 2022,
            rating: 8.7,
            synopsis: "Mark Scout, iş ve özel yaşam anıları cerrahi olarak birbirinden ayrılmış çalışanlardan oluşan bir ekibe liderlik eder. İş yerindeki gizem derinleştikçe gerçeklerle yüzleşir.",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 1,
            episodeNumber: 1,
            durationSeconds: 3420,
            addedOrder: 20
        ),
        StreamItem(
            id: "mock-series-severance-s1e2",
            sourceID: sourceID,
            kind: .series,
            name: "Severance S01E02 — Half Loop",
            cleanTitle: "Severance",
            groupTitle: "Apple TV+",
            cleanGroupTitle: "Apple TV+",
            streamURL: "https://example.invalid/series/severance_s01e02.mkv",
            logoURL: previewArt("ep_severance_s2b3.jpg"),
            backdropURL: previewArt("hero_severance.jpg"),
            containerFormat: .mkv,
            year: 2022,
            rating: 8.7,
            synopsis: "Helly oryantasyon sürecine direnirken ekip ofis kurallarını sorgulamaya başlar.",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 1,
            episodeNumber: 2,
            durationSeconds: 3180,
            addedOrder: 21
        ),
        StreamItem(
            id: "mock-series-severance-s2e2",
            sourceID: sourceID,
            kind: .series,
            name: "Severance S02E02 — Goodbye, Mrs. Selvig",
            cleanTitle: "Severance",
            groupTitle: "Apple TV+",
            cleanGroupTitle: "Apple TV+",
            streamURL: "https://example.invalid/series/severance_s02e02.mkv",
            logoURL: previewArt("ep_severance_s2b2.jpg"),
            backdropURL: previewArt("hero_severance.jpg"),
            containerFormat: .mkv,
            year: 2025,
            rating: 8.7,
            synopsis: "Dışarıdaki Mark, büyük şokun ardından hayatının anlamını sorgularken Lumon yönetimi hasarı kontrol altına almaya çalışır.",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 2,
            episodeNumber: 2,
            durationSeconds: 2880,
            addedOrder: 22
        ),
        StreamItem(
            id: "mock-series-severance-s2e3",
            sourceID: sourceID,
            kind: .series,
            name: "Severance S02E03 — Who Is Alive?",
            cleanTitle: "Severance",
            groupTitle: "Apple TV+",
            cleanGroupTitle: "Apple TV+",
            streamURL: "https://example.invalid/series/severance_s02e03.mkv",
            logoURL: previewArt("ep_severance_s2b3.jpg"),
            backdropURL: previewArt("hero_severance.jpg"),
            containerFormat: .mkv,
            year: 2025,
            rating: 8.7,
            synopsis: "Mark ve Helly geçmişe dair yeni bir ipucu keşfederken Irving kendi teorilerinin peşine düşer.",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 2,
            episodeNumber: 3,
            durationSeconds: 3000,
            addedOrder: 23
        ),
        StreamItem(
            id: "mock-series-severance-s2e4",
            sourceID: sourceID,
            kind: .series,
            name: "Severance S02E04 — Woe's Hollow",
            cleanTitle: "Severance",
            groupTitle: "Apple TV+",
            cleanGroupTitle: "Apple TV+",
            streamURL: "https://example.invalid/series/severance_s02e04.mkv",
            logoURL: previewArt("ep_severance_s2b4.jpg"),
            backdropURL: previewArt("hero_severance.jpg"),
            containerFormat: .mkv,
            year: 2025,
            rating: 8.7,
            synopsis: "Ekip, karla kaplı ormanda düzenlenen gizemli bir şirket dışı etkinlikte hiç beklemedikleri bir gerçekle karşı karşıya kalır.",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 2,
            episodeNumber: 4,
            durationSeconds: 3120,
            addedOrder: 24
        ),
        StreamItem(
            id: "mock-series-severance-s2e5",
            sourceID: sourceID,
            kind: .series,
            name: "Severance S02E05 — Trojan's Horse",
            cleanTitle: "Severance",
            groupTitle: "Apple TV+",
            cleanGroupTitle: "Apple TV+",
            streamURL: "https://example.invalid/series/severance_s02e05.mkv",
            logoURL: previewArt("ep_severance_s2b5.jpg"),
            backdropURL: previewArt("hero_severance.jpg"),
            containerFormat: .mkv,
            year: 2025,
            rating: 8.7,
            synopsis: "Ekibin arasındaki gerilim artarken Mark, Dış Dünya'daki izlerin peşine düşer. Lumon katında yeni bir protokol devreye alınır.",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 2,
            episodeNumber: 5,
            durationSeconds: 2940,
            addedOrder: 25
        ),
        StreamItem(
            id: "mock-series-shogun-s1e4",
            sourceID: sourceID,
            kind: .series,
            name: "Shōgun S01E04 — Sekiz Katlı Çit",
            cleanTitle: "Shōgun",
            groupTitle: "Netflix",
            cleanGroupTitle: "Netflix",
            streamURL: "https://example.invalid/series/shogun_s01e04.mkv",
            logoURL: previewArt("ep_shogun_s1b4.jpg"),
            backdropURL: previewArt("ep_shogun_s1b4.jpg"),
            containerFormat: .mkv,
            year: 2024,
            rating: 8.9,
            synopsis: "Blackthorne Ajiro köyünde yeni görevine hazırlanırken Toranaga yaklaşan çatışmaya karşı stratejisini kurar.",
            seriesKey: "\(sourceID)_ser_shogun",
            seasonNumber: 1,
            episodeNumber: 4,
            durationSeconds: 3360,
            addedOrder: 26
        ),
        StreamItem(
            id: "mock-series-silo-s2e1",
            sourceID: sourceID,
            kind: .series,
            name: "Silo S02E01 — The Engineer",
            cleanTitle: "Silo",
            groupTitle: "Apple TV+",
            cleanGroupTitle: "Apple TV+",
            streamURL: "https://example.invalid/series/silo_s02e01.mkv",
            logoURL: previewArt("series_silo.jpg"),
            backdropURL: previewArt("series_silo.jpg"),
            containerFormat: .mkv,
            year: 2024,
            rating: 8.1,
            synopsis: "Yıkılmış bir gelecekte hayatta kalan son insanlar dev bir yeraltı silosunda yaşamaktadır.",
            seriesKey: "\(sourceID)_ser_silo",
            seasonNumber: 2,
            episodeNumber: 1,
            durationSeconds: 3120,
            addedOrder: 27
        ),
        StreamItem(
            id: "mock-series-bear-s3e1",
            sourceID: sourceID,
            kind: .series,
            name: "The Bear S03E01 — Tomorrow",
            cleanTitle: "The Bear",
            groupTitle: "Netflix",
            cleanGroupTitle: "Netflix",
            streamURL: "https://example.invalid/series/bear_s03e01.mkv",
            logoURL: previewArt("series_bear.jpg"),
            backdropURL: previewArt("series_bear.jpg"),
            containerFormat: .mkv,
            year: 2024,
            rating: 8.6,
            synopsis: "Carmy ve ekibi Chicago'nun en seçkin restoranını açtıktan sonra mutfaktaki mükemmeliyetçilikle yüzleşir.",
            seriesKey: "\(sourceID)_ser_bear",
            seasonNumber: 3,
            episodeNumber: 1,
            durationSeconds: 2280,
            addedOrder: 28
        ),
        StreamItem(
            id: "mock-series-tedlasso-s3e1",
            sourceID: sourceID,
            kind: .series,
            name: "Ted Lasso S03E01 — Smells Like Mean Spirit",
            cleanTitle: "Ted Lasso",
            groupTitle: "Apple TV+",
            cleanGroupTitle: "Apple TV+",
            streamURL: "https://example.invalid/series/tedlasso_s03e01.mkv",
            logoURL: previewArt("series_tedlasso.jpg"),
            backdropURL: previewArt("series_tedlasso.jpg"),
            containerFormat: .mkv,
            year: 2023,
            rating: 8.8,
            synopsis: "AFC Richmond Premier Lig'e geri dönerken Ted ve ekibi yeni sezona iyimserlikle hazırlanır.",
            seriesKey: "\(sourceID)_ser_tedlasso",
            seasonNumber: 3,
            episodeNumber: 1,
            durationSeconds: 2700,
            addedOrder: 29
        ),
        StreamItem(
            id: "mock-series-sahsiyet-s2e1",
            sourceID: sourceID,
            kind: .series,
            name: "Şahsiyet S02E01 — Başlangıç",
            cleanTitle: "Şahsiyet",
            groupTitle: "Yerli Diziler",
            cleanGroupTitle: "Yerli Diziler",
            streamURL: "https://example.invalid/series/sahsiyet_s02e01.mkv",
            logoURL: previewArt("series_sahsiye.jpg"),
            backdropURL: previewArt("series_sahsiye.jpg"),
            containerFormat: .mkv,
            year: 2023,
            rating: 9.0,
            synopsis: "Agâh Beyoğlu geçmişin karanlık sayfalarıyla yeniden yüzleşmek üzere geri döner.",
            seriesKey: "\(sourceID)_ser_sahsiyet",
            seasonNumber: 2,
            episodeNumber: 1,
            durationSeconds: 3600,
            addedOrder: 30
        )
    ]

    public static let allCatalogItems: [StreamItem] = liveChannels + movies + seriesStreamItems

    public static let epgProgramsByChannel: [String: [EPGProgram]] = {
        let now = Date()
        var result: [String: [EPGProgram]] = [:]
        for (channelID, pair) in sampleEPG {
            let programs = [pair.current, pair.next].compactMap { $0 }
            if !programs.isEmpty {
                result[channelID] = programs
            }
        }
        result["trt1.tr", default: []].append(
            EPGProgram(
                id: "epg-trt-late",
                channelTvgID: "trt1.tr",
                title: "Gece Sineması: Anadolu Hikayeleri",
                descriptionText: "Özel gösterim.",
                startDate: now.addingTimeInterval(6000),
                endDate: now.addingTimeInterval(13200)
            )
        )
        result["bein1.tr", default: []].append(
            EPGProgram(
                id: "epg-bein-post",
                channelTvgID: "bein1.tr",
                title: "Maç Sonu Analizi",
                descriptionText: "Derbi ve haftanın değerlendirmesi.",
                startDate: now.addingTimeInterval(7200),
                endDate: now.addingTimeInterval(12600)
            )
        )
        result["atv.tr"] = [
            EPGProgram(
                id: "epg-atv-1",
                channelTvgID: "atv.tr",
                title: "Kuruluş Osman",
                descriptionText: "Yeni bölüm.",
                startDate: now.addingTimeInterval(-3600),
                endDate: now.addingTimeInterval(3600)
            ),
            EPGProgram(
                id: "epg-atv-2",
                channelTvgID: "atv.tr",
                title: "Gece Ajansı",
                startDate: now.addingTimeInterval(3600),
                endDate: now.addingTimeInterval(7200)
            )
        ]
        result["showtv.tr"] = [
            EPGProgram(
                id: "epg-show-1",
                channelTvgID: "showtv.tr",
                title: "Kızılcık Şerbeti",
                descriptionText: "Yeni bölüm.",
                startDate: now.addingTimeInterval(-2400),
                endDate: now.addingTimeInterval(3000)
            ),
            EPGProgram(
                id: "epg-show-2",
                channelTvgID: "showtv.tr",
                title: "Gece Hattı",
                startDate: now.addingTimeInterval(3000),
                endDate: now.addingTimeInterval(6600)
            )
        ]
        result["natgeo.tr"] = [
            EPGProgram(
                id: "epg-ng-1",
                channelTvgID: "natgeo.tr",
                title: "Cosmos: Olası Dünyalar",
                descriptionText: "Derin uzay keşifleri.",
                startDate: now.addingTimeInterval(-1200),
                endDate: now.addingTimeInterval(3600)
            ),
            EPGProgram(
                id: "epg-ng-2",
                channelTvgID: "natgeo.tr",
                title: "Büyük Yapılar",
                startDate: now.addingTimeInterval(3600),
                endDate: now.addingTimeInterval(9000)
            )
        ]
        result["sinematv.tr"] = [
            EPGProgram(
                id: "epg-sintv-1",
                channelTvgID: "sinematv.tr",
                title: "Dune: İlk Bölüm",
                descriptionText: "4K Sinema Kuşağı.",
                startDate: now.addingTimeInterval(-1800),
                endDate: now.addingTimeInterval(3600)
            ),
            EPGProgram(
                id: "epg-sintv-2",
                channelTvgID: "sinematv.tr",
                title: "Gece Sineması",
                startDate: now.addingTimeInterval(3600),
                endDate: now.addingTimeInterval(9000)
            )
        ]
        return result
    }()
}

@MainActor
public final class MockPlayerEngine: PlayerEngineProtocol {
    public private(set) var snapshot: PlayerSnapshot = PlayerSnapshot()
    public var onSnapshotChange: (@MainActor (PlayerSnapshot) -> Void)?

    public init() {}

    public func load(
        url: URL,
        isLive: Bool,
        startTimeSeconds: Double,
        containerFormat: StreamContainerFormat
    ) {
        _ = url
        _ = containerFormat
        snapshot = PlayerSnapshot(
            state: .paused,
            currentTimeSeconds: isLive ? 0 : (startTimeSeconds > 0 ? startTimeSeconds : 4360),
            durationSeconds: isLive ? 0 : 9960,
            bufferedSeconds: isLive ? 0 : 6200,
            playbackRate: 1.0,
            isPiPActive: false,
            isPiPPossible: true,
            aspectMode: .fit,
            audioTracks: [
                MediaTrackOption(id: "tr", displayName: "Türkçe", languageCode: "tr", isSelected: true),
                MediaTrackOption(id: "en", displayName: "İngilizce Atmos", languageCode: "en", isSelected: false)
            ],
            subtitleTracks: [
                MediaTrackOption(id: "sub-tr", displayName: "Türkçe", languageCode: "tr", isSelected: true)
            ],
            videoWidth: 3840,
            videoHeight: 2160,
            estimatedFPS: isLive ? 50 : 24,
            isLive: isLive
        )
        onSnapshotChange?(snapshot)
    }

    public func play() {
        snapshot.state = .playing
        onSnapshotChange?(snapshot)
    }

    public func pause() {
        snapshot.state = .paused
        onSnapshotChange?(snapshot)
    }

    public func togglePlayPause() {
        snapshot.state = (snapshot.state == .playing) ? .paused : .playing
        onSnapshotChange?(snapshot)
    }

    public func stop() {
        snapshot.state = .idle
        onSnapshotChange?(snapshot)
    }

    public func seek(to seconds: Double) {
        snapshot.currentTimeSeconds = max(0, min(seconds, snapshot.durationSeconds))
        onSnapshotChange?(snapshot)
    }

    public func seekBy(deltaSeconds: Double) {
        seek(to: snapshot.currentTimeSeconds + deltaSeconds)
    }

    public func setPlaybackRate(_ rate: Float) {
        snapshot.playbackRate = rate
        onSnapshotChange?(snapshot)
    }

    public func setVolume(_ volume: Float) {
        _ = volume
    }

    public func setAspectMode(_ mode: PlayerAspectMode) {
        snapshot.aspectMode = mode
        onSnapshotChange?(snapshot)
    }

    public func selectAudioTrack(id: String) {
        snapshot.audioTracks = snapshot.audioTracks.map {
            MediaTrackOption(
                id: $0.id,
                displayName: $0.displayName,
                languageCode: $0.languageCode,
                isSelected: $0.id == id
            )
        }
        onSnapshotChange?(snapshot)
    }

    public func selectSubtitleTrack(id: String?) {
        snapshot.subtitleTracks = snapshot.subtitleTracks.map {
            MediaTrackOption(
                id: $0.id,
                displayName: $0.displayName,
                languageCode: $0.languageCode,
                isSelected: $0.id == id
            )
        }
        onSnapshotChange?(snapshot)
    }

    public func togglePictureInPicture() {
        snapshot.isPiPActive.toggle()
        onSnapshotChange?(snapshot)
    }

    public func updateNowPlayingMetadata(title: String, subtitle: String?, isLive: Bool) {
        _ = title
        _ = subtitle
        _ = isLive
    }
}
#endif
