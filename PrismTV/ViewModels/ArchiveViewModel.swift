import Foundation
import Observation

public enum ArchiveFilter: String, CaseIterable, Sendable {
    case all = "İndirilenler"
    case series = "Diziler"
    case movies = "Filmler"
}

public struct DownloadedEpisodeItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let streamID: String
    public let title: String
    public let seasonNumber: Int
    public let episodeNumber: Int
    public let fileSizeBytes: Int64
    public let posterURLString: String?
}

public struct DownloadedSeriesGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let seriesKey: String
    public let seriesTitle: String
    public let seasonNumber: Int
    public let posterURL: String?
    public let episodeCount: Int
    public let totalBytes: Int64
    public let episodeStreamIDs: [String]
    public let episodes: [DownloadedEpisodeItem]
}

@Observable
@MainActor
public final class ArchiveViewModel {
    private let downloadManager: OfflineDownloadManager
    private var observerID: UUID?

    public var selectedFilter: ArchiveFilter = .all
    public private(set) var activeDownloads: [OfflineDownloadRecord] = []
    public private(set) var failedDownloads: [OfflineDownloadRecord] = []
    public private(set) var downloadedMovies: [OfflineDownloadRecord] = []
    public private(set) var downloadedSeriesGroups: [DownloadedSeriesGroup] = []
    public private(set) var storageBreakdown: StorageBreakdown = StorageBreakdown()

    private static let sizeFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useGB, .useMB]
        f.countStyle = .file
        f.includesUnit = true
        return f
    }()

    public init(downloadManager: OfflineDownloadManager) {
        self.downloadManager = downloadManager
        self.observerID = downloadManager.addObserver { [weak self] in
            self?.reload()
        }
        reload()
    }

    public func reload() {
        let all = downloadManager.fetchAllRecords()
        activeDownloads = all.filter { $0.state == .downloading || $0.state == .queued || $0.state == .paused }
        failedDownloads = all.filter { $0.state == .failed }
        let completed = all.filter { $0.state == .completed }

        downloadedMovies = completed.filter { $0.kind == .movie }

        let seriesCompleted = completed.filter { $0.kind == .series }
        let grouped = Dictionary(grouping: seriesCompleted) { rec -> String in
            let sKey = rec.seriesKey ?? rec.streamID
            let season = rec.seasonNumber ?? 1
            return "\(sKey)__S\(season)"
        }

        downloadedSeriesGroups = grouped.map { key, rows in
            let first = rows.first
            let rawTitle = first?.title ?? "Dizi"
            let baseSeriesTitle = rawTitle.components(separatedBy: " — ").first ?? rawTitle
            let seasonNum = first?.seasonNumber ?? 1
            let totalBytes = rows.reduce(Int64(0)) { $0 + $1.fileSizeBytes }

            let episodeItems = rows.map { rec in
                let epTitle = rec.title.components(separatedBy: " — ").dropFirst().joined(separator: " — ")
                return DownloadedEpisodeItem(
                    id: rec.streamID,
                    streamID: rec.streamID,
                    title: epTitle.isEmpty ? rec.title : epTitle,
                    seasonNumber: rec.seasonNumber ?? seasonNum,
                    episodeNumber: rec.episodeNumber ?? 1,
                    fileSizeBytes: rec.fileSizeBytes,
                    posterURLString: rec.posterURLString
                )
            }
            .sorted { $0.episodeNumber < $1.episodeNumber }

            return DownloadedSeriesGroup(
                id: key,
                seriesKey: first?.seriesKey ?? key,
                seriesTitle: baseSeriesTitle,
                seasonNumber: seasonNum,
                posterURL: first?.posterURLString,
                episodeCount: rows.count,
                totalBytes: totalBytes,
                episodeStreamIDs: rows.map(\.streamID),
                episodes: episodeItems
            )
        }
        .sorted { $0.seriesTitle < $1.seriesTitle }

        storageBreakdown = downloadManager.storageBreakdown()
    }

    public func pause(streamID: String) {
        downloadManager.pause(streamID: streamID)
    }

    public func resume(streamID: String) {
        downloadManager.resume(streamID: streamID)
    }

    public func retry(streamID: String) {
        downloadManager.retry(streamID: streamID)
    }

    public func cancel(streamID: String) {
        downloadManager.cancel(streamID: streamID)
    }

    public func deleteDownload(streamID: String) {
        downloadManager.deleteDownload(streamID: streamID)
    }

    public func deleteSeriesGroup(_ group: DownloadedSeriesGroup) {
        for streamID in group.episodeStreamIDs {
            downloadManager.deleteDownload(streamID: streamID)
        }
    }

    public func deleteAllDownloads() {
        downloadManager.deleteAllDownloads()
    }

    public func setAllowsCellular(_ allowed: Bool) {
        downloadManager.setAllowsCellular(allowed)
    }

    public func speedText(for streamID: String) -> String? {
        guard let bps = downloadManager.speedBytesPerSecond(for: streamID), bps > 1_024 else {
            return nil
        }
        let formatted = Self.sizeFormatter.string(fromByteCount: Int64(bps))
        return "\(formatted)/sn"
    }

    public func formattedBytes(_ bytes: Int64) -> String {
        Self.sizeFormatter.string(fromByteCount: max(0, bytes))
    }

    public func progressDetailText(for record: OfflineDownloadRecord) -> String {
        if record.state == .queued {
            return "Sırada bekliyor..."
        }
        let totalBytes = max(0, record.fileSizeBytes)
        let downloadedBytes = Int64(Double(totalBytes) * min(max(record.progress, 0), 1))
        var parts: [String] = []
        if totalBytes > 0 {
            parts.append("\(formattedBytes(downloadedBytes)) / \(formattedBytes(totalBytes))")
        } else {
            parts.append("%\(Int((record.progress * 100).rounded()))")
        }
        if record.state == .paused {
            parts.append("Duraklatıldı")
        } else if let bps = downloadManager.speedBytesPerSecond(for: record.streamID), bps > 1_024, totalBytes > downloadedBytes {
            let remainingSeconds = Double(totalBytes - downloadedBytes) / bps
            let mins = max(1, Int((remainingSeconds / 60.0).rounded()))
            parts.append("Kalan \(mins) dk")
        } else if let speed = speedText(for: record.streamID) {
            parts.append(speed)
        }
        return parts.joined(separator: " · ")
    }
}
