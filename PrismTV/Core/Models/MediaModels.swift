import Foundation
#if canImport(SwiftData)
import SwiftData
#endif

public enum StreamKind: String, Codable, Sendable, CaseIterable {
    case live
    case movie
    case series
}

public enum PlaylistSourceType: String, Codable, Sendable, CaseIterable {
    case m3uURL
    case xtreamCodes
}

public enum CatalogSortOrder: String, Codable, Sendable, CaseIterable, Identifiable {
    case defaultOrder = "Varsayılan"
    case yearDesc = "Yıla Göre"
    case ratingDesc = "Puana Göre"
    case titleAsc = "A-Z"

    public var id: String { rawValue }
}

public enum XtreamLiveFormat: String, Codable, Sendable, CaseIterable, Identifiable {
    case ts
    case m3u8

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ts: return "MPEG-TS (.ts)"
        case .m3u8: return "HLS (.m3u8 · PiP)"
        }
    }

    public static let defaultsKey = "prism_xtream_live_format"

    public static var preferredDefault: XtreamLiveFormat {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
              let fmt = XtreamLiveFormat(rawValue: raw) else {
            return .ts
        }
        return fmt
    }
}

public enum StreamQuality: String, Codable, Sendable, CaseIterable {
    case uhd4K
    case qhd
    case fhd
    case hd
    case sd
    case unknown

    public var badgeText: String? {
        switch self {
        case .uhd4K: return "4K"
        case .qhd: return "QHD"
        case .fhd: return "FHD"
        case .hd: return "HD"
        case .sd: return "SD"
        case .unknown: return nil
        }
    }

    public static func detect(from rawName: String, groupTitle: String = "") -> StreamQuality {
        let combined = "\(rawName) \(groupTitle)".uppercased()
        if combined.contains("4K") || combined.contains("UHD") || combined.contains("2160P") {
            return .uhd4K
        }
        if combined.contains("QHD") || combined.contains("1440P") {
            return .qhd
        }
        if combined.contains("FHD") || combined.contains("1080P") {
            return .fhd
        }
        if combined.contains("HD") || combined.contains("720P") {
            return .hd
        }
        if combined.contains("SD") {
            return .sd
        }
        return .unknown
    }
}

public enum StreamContainerFormat: String, Codable, Sendable, CaseIterable {
    case hls
    case mp4
    case mkv
    case mpegTS
    case avi
    case other

    /// MKV, MPEG-TS, and AVI containers require an external decoder (KSPlayer / VLCKit);
    /// HLS and MP4 play natively via AVPlayer with PiP and AirPlay support.
    public var requiresExternalDecoder: Bool {
        switch self {
        case .mkv, .mpegTS, .avi:
            return true
        case .hls, .mp4, .other:
            return false
        }
    }

    public var displayBadge: String {
        switch self {
        case .hls: return "HLS"
        case .mp4: return "MP4"
        case .mkv: return "MKV"
        case .mpegTS: return "TS"
        case .avi: return "AVI"
        case .other: return "STREAM"
        }
    }

    public static func detect(from urlString: String) -> StreamContainerFormat {
        let pathOnly = urlString.split(separator: "?").first.map(String.init) ?? urlString
        let ext = (pathOnly as NSString).pathExtension.lowercased()
        switch ext {
        case "m3u8", "m3u":
            return .hls
        case "mp4", "m4v", "mov":
            return .mp4
        case "mkv":
            return .mkv
        case "ts", "m2ts":
            return .mpegTS
        case "avi":
            return .avi
        default:
            return .other
        }
    }
}

public enum OfflineDownloadState: String, Codable, Sendable {
    case queued
    case downloading
    case paused
    case completed
    case failed
}

public struct StreamItem: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let sourceID: String
    public let kind: StreamKind
    public let name: String
    public let cleanTitle: String
    public let groupTitle: String
    public let cleanGroupTitle: String
    public let streamURL: String
    public let logoURL: String?
    public let backdropURL: String?
    public let tvgID: String?
    public let quality: StreamQuality
    public let containerFormat: StreamContainerFormat
    public let year: Int?
    public let rating: Double?
    public let synopsis: String?
    public let seriesKey: String?
    public let seasonNumber: Int?
    public let episodeNumber: Int?
    public let durationSeconds: Int?
    public let addedOrder: Int

    public init(
        id: String,
        sourceID: String,
        kind: StreamKind,
        name: String,
        cleanTitle: String,
        groupTitle: String,
        cleanGroupTitle: String,
        streamURL: String,
        logoURL: String? = nil,
        backdropURL: String? = nil,
        tvgID: String? = nil,
        quality: StreamQuality = .unknown,
        containerFormat: StreamContainerFormat = .other,
        year: Int? = nil,
        rating: Double? = nil,
        synopsis: String? = nil,
        seriesKey: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        durationSeconds: Int? = nil,
        addedOrder: Int = 0
    ) {
        self.id = id
        self.sourceID = sourceID
        self.kind = kind
        self.name = name
        self.cleanTitle = cleanTitle
        self.groupTitle = groupTitle
        self.cleanGroupTitle = cleanGroupTitle
        self.streamURL = streamURL
        self.logoURL = logoURL
        self.backdropURL = backdropURL
        self.tvgID = tvgID
        self.quality = quality
        self.containerFormat = containerFormat
        self.year = year
        self.rating = rating
        self.synopsis = synopsis
        self.seriesKey = seriesKey
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.durationSeconds = durationSeconds
        self.addedOrder = addedOrder
    }
}

public struct SeriesSummary: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let groupTitle: String
    public let posterURL: String?
    public let backdropURL: String?
    public let seasonCount: Int
    public let episodeCount: Int
    public let year: Int?
    public let rating: Double?
    public let synopsis: String?
    public let platformTag: String?

    public init(
        id: String,
        title: String,
        groupTitle: String,
        posterURL: String? = nil,
        backdropURL: String? = nil,
        seasonCount: Int,
        episodeCount: Int,
        year: Int? = nil,
        rating: Double? = nil,
        synopsis: String? = nil,
        platformTag: String? = nil
    ) {
        self.id = id
        self.title = title
        self.groupTitle = groupTitle
        self.posterURL = posterURL
        self.backdropURL = backdropURL
        self.seasonCount = seasonCount
        self.episodeCount = episodeCount
        self.year = year
        self.rating = rating
        self.synopsis = synopsis
        self.platformTag = platformTag
    }
}

public struct EpisodeItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let seriesKey: String
    public let seasonNumber: Int
    public let episodeNumber: Int
    public let title: String
    public let streamURL: String
    public let thumbnailURL: String?
    public let durationSeconds: Int?
    public let synopsis: String?
    public let containerFormat: StreamContainerFormat

    public init(
        id: String,
        seriesKey: String,
        seasonNumber: Int,
        episodeNumber: Int,
        title: String,
        streamURL: String,
        thumbnailURL: String? = nil,
        durationSeconds: Int? = nil,
        synopsis: String? = nil,
        containerFormat: StreamContainerFormat = .mkv
    ) {
        self.id = id
        self.seriesKey = seriesKey
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.title = title
        self.streamURL = streamURL
        self.thumbnailURL = thumbnailURL
        self.durationSeconds = durationSeconds
        self.synopsis = synopsis
        self.containerFormat = containerFormat
    }

    public var shortCode: String {
        "S\(seasonNumber) · B\(episodeNumber)"
    }
}

public struct CategorySummary: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let rawName: String
    public let kind: StreamKind
    public let itemCount: Int

    public init(id: String, name: String, rawName: String, kind: StreamKind, itemCount: Int) {
        self.id = id
        self.name = name
        self.rawName = rawName
        self.kind = kind
        self.itemCount = itemCount
    }
}

public struct EPGProgram: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let channelTvgID: String
    public let title: String
    public let descriptionText: String?
    public let startDate: Date
    public let endDate: Date

    public init(
        id: String,
        channelTvgID: String,
        title: String,
        descriptionText: String? = nil,
        startDate: Date,
        endDate: Date
    ) {
        self.id = id
        self.channelTvgID = channelTvgID
        self.title = title
        self.descriptionText = descriptionText
        self.startDate = startDate
        self.endDate = endDate
    }

    public func isLive(at date: Date = Date()) -> Bool {
        date >= startDate && date < endDate
    }

    public func progress(at date: Date = Date()) -> Double {
        let total = endDate.timeIntervalSince(startDate)
        guard total > 0 else { return 0 }
        let elapsed = date.timeIntervalSince(startDate)
        return min(max(elapsed / total, 0), 1)
    }

    public var timeRangeText: String {
        let formatter = Self.hourMinuteFormatter
        return "\(formatter.string(from: startDate)) – \(formatter.string(from: endDate))"
    }

    private static let hourMinuteFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "HH:mm"
        return f
    }()
}

public struct ChannelEPGPair: Hashable, Sendable {
    public let current: EPGProgram?
    public let next: EPGProgram?

    public init(current: EPGProgram? = nil, next: EPGProgram? = nil) {
        self.current = current
        self.next = next
    }
}

public struct CatalogStats: Equatable, Sendable {
    public let liveCount: Int
    public let movieCount: Int
    public let seriesCount: Int
    public let episodeCount: Int

    public init(liveCount: Int = 0, movieCount: Int = 0, seriesCount: Int = 0, episodeCount: Int = 0) {
        self.liveCount = liveCount
        self.movieCount = movieCount
        self.seriesCount = seriesCount
        self.episodeCount = episodeCount
    }
}

public struct ImportProgress: Equatable, Sendable {
    public let phase: String
    public let parsedItems: Int
    public let fractionCompleted: Double?
    public let liveCount: Int
    public let movieCount: Int
    public let seriesCount: Int

    public init(
        phase: String,
        parsedItems: Int,
        fractionCompleted: Double? = nil,
        liveCount: Int = 0,
        movieCount: Int = 0,
        seriesCount: Int = 0
    ) {
        self.phase = phase
        self.parsedItems = parsedItems
        self.fractionCompleted = fractionCompleted
        self.liveCount = liveCount
        self.movieCount = movieCount
        self.seriesCount = seriesCount
    }
}

#if canImport(SwiftData)
@Model
public final class PlaylistSource {
    @Attribute(.unique) public var id: String
    public var name: String
    public var sourceTypeRaw: String
    public var m3uURLString: String?
    public var xtreamHost: String?
    public var xtreamUsername: String?
    public var xtreamPassword: String?
    public var epgURLString: String?
    public var isActive: Bool
    public var lastSyncedAt: Date?
    public var liveCount: Int
    public var movieCount: Int
    public var seriesCount: Int
    public var xtreamExpDate: Date?
    public var xtreamMaxConnections: Int?
    public var xtreamActiveConnections: Int?
    public var xtreamLiveFormatRaw: String?
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        name: String,
        sourceType: PlaylistSourceType,
        m3uURLString: String? = nil,
        xtreamHost: String? = nil,
        xtreamUsername: String? = nil,
        xtreamPassword: String? = nil,
        epgURLString: String? = nil,
        isActive: Bool = true,
        lastSyncedAt: Date? = nil,
        liveCount: Int = 0,
        movieCount: Int = 0,
        seriesCount: Int = 0,
        xtreamExpDate: Date? = nil,
        xtreamMaxConnections: Int? = nil,
        xtreamActiveConnections: Int? = nil,
        xtreamLiveFormatRaw: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.sourceTypeRaw = sourceType.rawValue
        self.m3uURLString = m3uURLString
        self.xtreamHost = xtreamHost
        self.xtreamUsername = xtreamUsername
        self.xtreamPassword = xtreamPassword
        self.epgURLString = epgURLString
        self.isActive = isActive
        self.lastSyncedAt = lastSyncedAt
        self.liveCount = liveCount
        self.movieCount = movieCount
        self.seriesCount = seriesCount
        self.xtreamExpDate = xtreamExpDate
        self.xtreamMaxConnections = xtreamMaxConnections
        self.xtreamActiveConnections = xtreamActiveConnections
        self.xtreamLiveFormatRaw = xtreamLiveFormatRaw
        self.createdAt = createdAt
    }

    public var sourceType: PlaylistSourceType {
        PlaylistSourceType(rawValue: sourceTypeRaw) ?? .m3uURL
    }

    public var xtreamLiveFormat: XtreamLiveFormat {
        get {
            if let raw = xtreamLiveFormatRaw, let fmt = XtreamLiveFormat(rawValue: raw) {
                return fmt
            }
            return XtreamLiveFormat.preferredDefault
        }
        set {
            xtreamLiveFormatRaw = newValue.rawValue
        }
    }
}

@Model
public final class FavoriteRecord {
    @Attribute(.unique) public var streamID: String
    public var sourceID: String
    public var kindRaw: String
    public var title: String
    public var posterURLString: String?
    public var createdAt: Date

    public init(
        streamID: String,
        sourceID: String,
        kind: StreamKind,
        title: String,
        posterURLString: String? = nil,
        createdAt: Date = Date()
    ) {
        self.streamID = streamID
        self.sourceID = sourceID
        self.kindRaw = kind.rawValue
        self.title = title
        self.posterURLString = posterURLString
        self.createdAt = createdAt
    }

    public var kind: StreamKind {
        StreamKind(rawValue: kindRaw) ?? .movie
    }
}

@Model
public final class WatchProgressRecord {
    @Attribute(.unique) public var streamID: String
    public var sourceID: String
    public var kindRaw: String
    public var seriesKey: String?
    public var seasonNumber: Int?
    public var episodeNumber: Int?
    public var title: String
    public var posterURLString: String?
    public var positionSeconds: Double
    public var durationSeconds: Double
    public var updatedAt: Date

    public init(
        streamID: String,
        sourceID: String,
        kind: StreamKind,
        seriesKey: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        title: String,
        posterURLString: String? = nil,
        positionSeconds: Double,
        durationSeconds: Double,
        updatedAt: Date = Date()
    ) {
        self.streamID = streamID
        self.sourceID = sourceID
        self.kindRaw = kind.rawValue
        self.seriesKey = seriesKey
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.title = title
        self.posterURLString = posterURLString
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.updatedAt = updatedAt
    }

    public var progressFraction: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }

    public var remainingMinutes: Int {
        let remaining = max(0, durationSeconds - positionSeconds)
        return max(1, Int((remaining / 60.0).rounded()))
    }
}

@Model
public final class OfflineDownloadRecord {
    @Attribute(.unique) public var streamID: String
    public var sourceID: String
    public var kindRaw: String
    public var seriesKey: String?
    public var seasonNumber: Int?
    public var episodeNumber: Int?
    public var title: String
    public var posterURLString: String?
    public var sourceURLString: String?
    public var localRelativePath: String?
    public var bookmarkData: Data? = nil
    public var fileSizeBytes: Int64
    public var progress: Double
    public var stateRaw: String
    public var errorMessage: String?
    public var updatedAt: Date

    public init(
        streamID: String,
        sourceID: String,
        kind: StreamKind,
        seriesKey: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        title: String,
        posterURLString: String? = nil,
        sourceURLString: String? = nil,
        localRelativePath: String? = nil,
        fileSizeBytes: Int64 = 0,
        progress: Double = 0,
        state: OfflineDownloadState = .queued,
        errorMessage: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.streamID = streamID
        self.sourceID = sourceID
        self.kindRaw = kind.rawValue
        self.seriesKey = seriesKey
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.title = title
        self.posterURLString = posterURLString
        self.sourceURLString = sourceURLString
        self.localRelativePath = localRelativePath
        self.fileSizeBytes = fileSizeBytes
        self.progress = progress
        self.stateRaw = state.rawValue
        self.errorMessage = errorMessage
        self.updatedAt = updatedAt
    }

    public var state: OfflineDownloadState {
        get { OfflineDownloadState(rawValue: stateRaw) ?? .queued }
        set { stateRaw = newValue.rawValue }
    }

    public var kind: StreamKind {
        StreamKind(rawValue: kindRaw) ?? .movie
    }
}
#endif
