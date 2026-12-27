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
            containerFormat: .mkv,
            year: 2022,
            rating: 8.7,
            synopsis: "Mark Scout, Lumon Industries'in ayrılmış katında yeni bir ekip üyesini karşılar.",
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
            id: "mock-series-severance-s2e1",
            sourceID: sourceID,
            kind: .series,
            name: "Severance S02E01 — Hello, Ms. Cobel",
            cleanTitle: "Severance",
            groupTitle: "Apple TV+",
            cleanGroupTitle: "Apple TV+",
            streamURL: "https://example.invalid/series/severance_s02e01.mkv",
            containerFormat: .mkv,
            year: 2025,
            rating: 8.7,
            synopsis: "Mark, MDR katına geri döndüğünde beklenmedik değişimlerle karşılaşır.",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 2,
            episodeNumber: 1,
            durationSeconds: 3300,
            addedOrder: 22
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
            containerFormat: .mkv,
            year: 2025,
            rating: 8.7,
            synopsis: "Kış ortasında düzenlenen zorlu saha etkinliği ekip arasındaki güven sınırlarını zorlar.",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 2,
            episodeNumber: 4,
            durationSeconds: 3060,
            addedOrder: 23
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
            containerFormat: .mkv,
            year: 2025,
            rating: 8.7,
            synopsis: "Lumon Industries çalışanları iş ve özel yaşam anılarını cerrahi bir işlemle birbirinden ayırır.",
            seriesKey: "\(sourceID)_ser_severance",
            seasonNumber: 2,
            episodeNumber: 5,
            durationSeconds: 2940,
            addedOrder: 24
        ),
        StreamItem(
            id: "mock-series-barry-s4e8",
            sourceID: sourceID,
            kind: .series,
            name: "Barry S04E08 — wow",
            cleanTitle: "Barry",
            groupTitle: "HBO-MAX",
            cleanGroupTitle: "HBO-MAX",
            streamURL: "https://example.invalid/series/barry_s04e08.mkv",
            containerFormat: .mkv,
            year: 2023,
            rating: 8.4,
            synopsis: "Orta Batı'dan gelen eski bir tetikçi, Los Angeles'ta tiyatro sahnesiyle tanışınca hayatını değiştirmek ister.",
            seriesKey: "\(sourceID)_ser_barry",
            seasonNumber: 4,
            episodeNumber: 8,
            durationSeconds: 2100,
            addedOrder: 25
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
            containerFormat: .mkv,
            year: 2024,
            rating: 8.1,
            synopsis: "Yıkılmış bir gelecekte hayatta kalan son insanlar dev bir yeraltı silosunda yaşamaktadır.",
            seriesKey: "\(sourceID)_ser_silo",
            seasonNumber: 2,
            episodeNumber: 1,
            durationSeconds: 3120,
            addedOrder: 26
        ),
        StreamItem(
            id: "mock-series-tlou-s1e1",
            sourceID: sourceID,
            kind: .series,
            name: "The Last of Us S01E01 — When You're Lost in the Darkness",
            cleanTitle: "The Last of Us",
            groupTitle: "HBO-MAX",
            cleanGroupTitle: "HBO-MAX",
            streamURL: "https://example.invalid/series/tlou_s01e01.mkv",
            containerFormat: .mkv,
            year: 2023,
            rating: 8.8,
            synopsis: "Modern uygarlığın çöküşünden yirmi yıl sonra Joel, genç Ellie'yi karantina bölgesinden çıkarmakla görevlendirilir.",
            seriesKey: "\(sourceID)_ser_tlou",
            seasonNumber: 1,
            episodeNumber: 1,
            durationSeconds: 4860,
            addedOrder: 27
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
                startDate: now.addingTimeInterval(7200),
                endDate: now.addingTimeInterval(14400)
            )
        )
        result["bein1.tr", default: []].append(
            EPGProgram(
                id: "epg-bein-post",
                channelTvgID: "bein1.tr",
                title: "Maç Sonu Analizi",
                descriptionText: "Derbi ve haftanın değerlendirmesi.",
                startDate: now.addingTimeInterval(9000),
                endDate: now.addingTimeInterval(14400)
            )
        )
        result["ntv.tr"] = [
            EPGProgram(
                id: "epg-ntv-1",
                channelTvgID: "ntv.tr",
                title: "Günün Ekonomi Raporu",
                descriptionText: "Piyasalarda son durum.",
                startDate: now.addingTimeInterval(-1200),
                endDate: now.addingTimeInterval(2400)
            ),
            EPGProgram(
                id: "epg-ntv-2",
                channelTvgID: "ntv.tr",
                title: "Dünya Gündemi",
                descriptionText: "Uluslararası gelişmeler.",
                startDate: now.addingTimeInterval(2400),
                endDate: now.addingTimeInterval(7200)
            ),
            EPGProgram(
                id: "epg-ntv-3",
                channelTvgID: "ntv.tr",
                title: "Belgesel Kuşağı: Uzay",
                startDate: now.addingTimeInterval(7200),
                endDate: now.addingTimeInterval(12600)
            )
        ]
        result["natgeo.tr"] = [
            EPGProgram(
                id: "epg-ng-1",
                channelTvgID: "natgeo.tr",
                title: "Cosmos: Bilinmeyen Evren",
                descriptionText: "Derin uzay keşifleri.",
                startDate: now.addingTimeInterval(-900),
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
            currentTimeSeconds: isLive ? 0 : (startTimeSeconds > 0 ? startTimeSeconds : 2840),
            durationSeconds: isLive ? 0 : 9960,
            bufferedSeconds: isLive ? 0 : 4200,
            playbackRate: 1.0,
            isPiPActive: false,
            isPiPPossible: true,
            aspectMode: .fit,
            audioTracks: [
                MediaTrackOption(id: "tr", displayName: "Türkçe 5.1", languageCode: "tr", isSelected: true),
                MediaTrackOption(id: "en", displayName: "İngilizce Atmos", languageCode: "en", isSelected: false)
            ],
            subtitleTracks: [
                MediaTrackOption(id: "sub-tr", displayName: "Türkçe", languageCode: "tr", isSelected: true)
            ],
            videoWidth: 3840,
            videoHeight: 2160,
            estimatedFPS: 60,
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
