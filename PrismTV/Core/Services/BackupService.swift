import Foundation
#if canImport(SwiftData)
import SwiftData
#endif

public enum BackupError: Error, LocalizedError, Equatable, Sendable {
    case corruptedData(String)
    case unsupportedSchemaVersion(Int)

    public var errorDescription: String? {
        switch self {
        case .corruptedData(let detail):
            return "Yedek dosyası okunamadı veya bozuk: \(detail)"
        case .unsupportedSchemaVersion(let version):
            return "Desteklenmeyen yedek sürümü (v\(version))."
        }
    }
}

public struct BackupPlaylistSourceDTO: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let sourceTypeRaw: String
    public let m3uURLString: String?
    public let xtreamHost: String?
    public let xtreamUsername: String?
    public let xtreamPasswordSecret: String?
    public let epgURLString: String?
    public let isActive: Bool
    public let liveCount: Int
    public let movieCount: Int
    public let seriesCount: Int
    public let xtreamLiveFormatRaw: String?
    public let createdAt: Date

    public init(
        id: String,
        name: String,
        sourceTypeRaw: String,
        m3uURLString: String? = nil,
        xtreamHost: String? = nil,
        xtreamUsername: String? = nil,
        xtreamPasswordSecret: String? = nil,
        epgURLString: String? = nil,
        isActive: Bool = false,
        liveCount: Int = 0,
        movieCount: Int = 0,
        seriesCount: Int = 0,
        xtreamLiveFormatRaw: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.sourceTypeRaw = sourceTypeRaw
        self.m3uURLString = m3uURLString
        self.xtreamHost = xtreamHost
        self.xtreamUsername = xtreamUsername
        self.xtreamPasswordSecret = xtreamPasswordSecret
        self.epgURLString = epgURLString
        self.isActive = isActive
        self.liveCount = liveCount
        self.movieCount = movieCount
        self.seriesCount = seriesCount
        self.xtreamLiveFormatRaw = xtreamLiveFormatRaw
        self.createdAt = createdAt
    }
}

public struct BackupFavoriteDTO: Codable, Sendable, Equatable {
    public let streamID: String
    public let sourceID: String
    public let kindRaw: String
    public let title: String
    public let posterURLString: String?
    public let createdAt: Date
}

public struct BackupWatchProgressDTO: Codable, Sendable, Equatable {
    public let streamID: String
    public let sourceID: String
    public let kindRaw: String
    public let seriesKey: String?
    public let seasonNumber: Int?
    public let episodeNumber: Int?
    public let title: String
    public let posterURLString: String?
    public let positionSeconds: Double
    public let durationSeconds: Double
    public let updatedAt: Date
}

public struct PrismBackupPayload: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let exportedAt: Date
    public let sources: [BackupPlaylistSourceDTO]
    public let favorites: [BackupFavoriteDTO]
    public let watchProgress: [BackupWatchProgressDTO]
    public let hiddenCategories: [String]?
    public let userAgentPresetRaw: String?
    public let customUserAgent: String?

    public init(
        schemaVersion: Int = currentSchemaVersion,
        exportedAt: Date = Date(),
        sources: [BackupPlaylistSourceDTO],
        favorites: [BackupFavoriteDTO],
        watchProgress: [BackupWatchProgressDTO],
        hiddenCategories: [String]? = nil,
        userAgentPresetRaw: String? = nil,
        customUserAgent: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.sources = sources
        self.favorites = favorites
        self.watchProgress = watchProgress
        self.hiddenCategories = hiddenCategories
        self.userAgentPresetRaw = userAgentPresetRaw
        self.customUserAgent = customUserAgent
    }
}

public struct BackupImportSummary: Equatable, Sendable {
    public let sourcesRestored: Int
    public let favoritesRestored: Int
    public let watchProgressRestored: Int
    public let redactedSourcesCount: Int

    public init(
        sourcesRestored: Int,
        favoritesRestored: Int,
        watchProgressRestored: Int,
        redactedSourcesCount: Int = 0
    ) {
        self.sourcesRestored = sourcesRestored
        self.favoritesRestored = favoritesRestored
        self.watchProgressRestored = watchProgressRestored
        self.redactedSourcesCount = redactedSourcesCount
    }
}

#if canImport(SwiftData)
@MainActor
public final class BackupService {
    public static let lastAutoBackupDefaultsKey = "prism_last_auto_backup_timestamp"

    private let modelContext: ModelContext

    public init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    public static var autoBackupDirectoryURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("PrismTV_Backups", isDirectory: true)
    }

    public static var autoBackupFileURL: URL {
        autoBackupDirectoryURL.appendingPathComponent("auto_backup_latest.json")
    }

    public static var lastAutoBackupDate: Date? {
        let ts = UserDefaults.standard.double(forKey: lastAutoBackupDefaultsKey)
        guard ts > 0 else { return nil }
        return Date(timeIntervalSince1970: ts)
    }

    @discardableResult
    public func performAutoBackupIfNeeded(force: Bool = false) -> Bool {
        let sources = (try? modelContext.fetch(FetchDescriptor<PlaylistSource>())) ?? []
        guard !sources.isEmpty else { return false }

        if !force, let lastDate = Self.lastAutoBackupDate {
            if Date().timeIntervalSince(lastDate) < 86_400 {
                return false
            }
        }

        do {
            let dir = Self.autoBackupDirectoryURL
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try exportBackup(includeSecrets: false)
            try data.write(to: Self.autoBackupFileURL, options: .atomic)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastAutoBackupDefaultsKey)
            return true
        } catch {
            return false
        }
    }

    public static func redactSensitiveURLString(_ raw: String?) -> String? {
        guard let raw else { return nil }
        guard var components = URLComponents(string: raw) else { return raw }
        components.user = nil
        components.password = nil
        if let items = components.queryItems {
            components.queryItems = items.map { item in
                let lower = item.name.lowercased()
                if lower == "username" || lower == "password" || lower == "user" || lower == "pass" {
                    return URLQueryItem(name: item.name, value: "REDACTED")
                }
                return item
            }
        }
        return components.string
    }

    public func exportBackup(includeSecrets: Bool = false) throws -> Data {
        let sources = (try? modelContext.fetch(FetchDescriptor<PlaylistSource>())) ?? []
        let favorites = (try? modelContext.fetch(FetchDescriptor<FavoriteRecord>())) ?? []
        let progress = (try? modelContext.fetch(FetchDescriptor<WatchProgressRecord>())) ?? []

        let sourceDTOs: [BackupPlaylistSourceDTO] = sources.map { src in
            let secret: String? = includeSecrets
                ? (KeychainHelper.loadSecret(account: "xtream_pw_\(src.id)") ?? src.xtreamPassword)
                : nil
            let exportedM3U = includeSecrets ? src.m3uURLString : Self.redactSensitiveURLString(src.m3uURLString)
            let exportedEPG = includeSecrets ? src.epgURLString : Self.redactSensitiveURLString(src.epgURLString)

            return BackupPlaylistSourceDTO(
                id: src.id,
                name: src.name,
                sourceTypeRaw: src.sourceTypeRaw,
                m3uURLString: exportedM3U,
                xtreamHost: src.xtreamHost,
                xtreamUsername: src.xtreamUsername,
                xtreamPasswordSecret: secret,
                epgURLString: exportedEPG,
                isActive: src.isActive,
                liveCount: src.liveCount,
                movieCount: src.movieCount,
                seriesCount: src.seriesCount,
                xtreamLiveFormatRaw: src.xtreamLiveFormatRaw,
                createdAt: src.createdAt
            )
        }

        let favoriteDTOs: [BackupFavoriteDTO] = favorites.map { fav in
            BackupFavoriteDTO(
                streamID: fav.streamID,
                sourceID: fav.sourceID,
                kindRaw: fav.kindRaw,
                title: fav.title,
                posterURLString: fav.posterURLString,
                createdAt: fav.createdAt
            )
        }

        let progressDTOs: [BackupWatchProgressDTO] = progress.map { row in
            BackupWatchProgressDTO(
                streamID: row.streamID,
                sourceID: row.sourceID,
                kindRaw: row.kindRaw,
                seriesKey: row.seriesKey,
                seasonNumber: row.seasonNumber,
                episodeNumber: row.episodeNumber,
                title: row.title,
                posterURLString: row.posterURLString,
                positionSeconds: row.positionSeconds,
                durationSeconds: row.durationSeconds,
                updatedAt: row.updatedAt
            )
        }

        let storedHiddenCategories = UserDefaults.standard.stringArray(forKey: "prism_hidden_categories")
        let payload = PrismBackupPayload(
            schemaVersion: PrismBackupPayload.currentSchemaVersion,
            exportedAt: Date(),
            sources: sourceDTOs,
            favorites: favoriteDTOs,
            watchProgress: progressDTOs,
            hiddenCategories: storedHiddenCategories,
            userAgentPresetRaw: UserDefaults.standard.string(forKey: NetworkConfig.presetDefaultsKey),
            customUserAgent: UserDefaults.standard.string(forKey: NetworkConfig.userAgentDefaultsKey)
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    @discardableResult
    public func importBackup(from data: Data) throws -> BackupImportSummary {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let payload: PrismBackupPayload
        do {
            payload = try decoder.decode(PrismBackupPayload.self, from: data)
        } catch {
            throw BackupError.corruptedData(error.localizedDescription)
        }

        guard payload.schemaVersion == PrismBackupPayload.currentSchemaVersion else {
            throw BackupError.unsupportedSchemaVersion(payload.schemaVersion)
        }

        let existingSources = (try? modelContext.fetch(FetchDescriptor<PlaylistSource>())) ?? []
        if payload.sources.contains(where: \.isActive) {
            for existing in existingSources {
                existing.isActive = false
            }
        }
        var sourcesByID = Dictionary(existingSources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var sourcesRestored = 0
        var redactedSourcesCount = 0
        for dto in payload.sources {
            if let existing = sourcesByID[dto.id] {
                existing.name = dto.name
                existing.sourceTypeRaw = dto.sourceTypeRaw
                if dto.m3uURLString?.contains("REDACTED") != true,
                   Self.redactSensitiveURLString(existing.m3uURLString) != dto.m3uURLString {
                    existing.m3uURLString = dto.m3uURLString
                }
                existing.xtreamHost = dto.xtreamHost
                existing.xtreamUsername = dto.xtreamUsername
                if dto.epgURLString?.contains("REDACTED") != true,
                   Self.redactSensitiveURLString(existing.epgURLString) != dto.epgURLString {
                    existing.epgURLString = dto.epgURLString
                }
                if let fmt = dto.xtreamLiveFormatRaw {
                    existing.xtreamLiveFormatRaw = fmt
                }
                existing.isActive = dto.isActive
            } else {
                if dto.m3uURLString?.contains("REDACTED") == true || dto.epgURLString?.contains("REDACTED") == true {
                    redactedSourcesCount += 1
                }
                let record = PlaylistSource(
                    id: dto.id,
                    name: dto.name,
                    sourceType: PlaylistSourceType(rawValue: dto.sourceTypeRaw) ?? .m3uURL,
                    m3uURLString: dto.m3uURLString,
                    xtreamHost: dto.xtreamHost,
                    xtreamUsername: dto.xtreamUsername,
                    xtreamPassword: nil,
                    epgURLString: dto.epgURLString,
                    isActive: dto.isActive,
                    liveCount: dto.liveCount,
                    movieCount: dto.movieCount,
                    seriesCount: dto.seriesCount,
                    xtreamLiveFormatRaw: dto.xtreamLiveFormatRaw,
                    createdAt: dto.createdAt
                )
                modelContext.insert(record)
                sourcesByID[dto.id] = record
            }

            if let secret = dto.xtreamPasswordSecret, !secret.isEmpty {
                KeychainHelper.saveSecret(secret, account: "xtream_pw_\(dto.id)")
            }
            sourcesRestored += 1
        }

        let existingFavs = (try? modelContext.fetch(FetchDescriptor<FavoriteRecord>())) ?? []
        var favIDs = Set(existingFavs.map(\.streamID))
        var favoritesRestored = 0
        for dto in payload.favorites where !favIDs.contains(dto.streamID) {
            let record = FavoriteRecord(
                streamID: dto.streamID,
                sourceID: dto.sourceID,
                kind: StreamKind(rawValue: dto.kindRaw) ?? .movie,
                title: dto.title,
                posterURLString: dto.posterURLString,
                createdAt: dto.createdAt
            )
            modelContext.insert(record)
            favIDs.insert(dto.streamID)
            favoritesRestored += 1
        }

        let existingProgress = (try? modelContext.fetch(FetchDescriptor<WatchProgressRecord>())) ?? []
        var progressByID = Dictionary(existingProgress.map { ($0.streamID, $0) }, uniquingKeysWith: { first, _ in first })
        var progressRestored = 0
        for dto in payload.watchProgress {
            if let existing = progressByID[dto.streamID] {
                if dto.updatedAt > existing.updatedAt {
                    existing.positionSeconds = dto.positionSeconds
                    existing.durationSeconds = dto.durationSeconds
                    existing.updatedAt = dto.updatedAt
                    progressRestored += 1
                }
            } else {
                let record = WatchProgressRecord(
                    streamID: dto.streamID,
                    sourceID: dto.sourceID,
                    kind: StreamKind(rawValue: dto.kindRaw) ?? .movie,
                    seriesKey: dto.seriesKey,
                    seasonNumber: dto.seasonNumber,
                    episodeNumber: dto.episodeNumber,
                    title: dto.title,
                    posterURLString: dto.posterURLString,
                    positionSeconds: dto.positionSeconds,
                    durationSeconds: dto.durationSeconds,
                    updatedAt: dto.updatedAt
                )
                modelContext.insert(record)
                progressByID[dto.streamID] = record
                progressRestored += 1
            }
        }

        let finalSources = (try? modelContext.fetch(FetchDescriptor<PlaylistSource>())) ?? []
        if let first = finalSources.first, !finalSources.contains(where: \.isActive) {
            first.isActive = true
        }
        if let hidden = payload.hiddenCategories {
            UserDefaults.standard.set(hidden, forKey: "prism_hidden_categories")
        }
        if let presetRaw = payload.userAgentPresetRaw,
           let preset = UserAgentPreset(rawValue: presetRaw) {
            NetworkConfig.setPreset(preset, customValue: payload.customUserAgent)
        } else if let customUA = payload.customUserAgent, !customUA.isEmpty {
            NetworkConfig.setCustomUserAgent(customUA)
        }

        try modelContext.save()
        return BackupImportSummary(
            sourcesRestored: sourcesRestored,
            favoritesRestored: favoritesRestored,
            watchProgressRestored: progressRestored,
            redactedSourcesCount: redactedSourcesCount
        )
    }
}
#endif
