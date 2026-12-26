import Foundation

public struct TMDBCastMember: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let character: String?
    public let profileURL: String?

    public init(id: Int, name: String, character: String? = nil, profileURL: String? = nil) {
        self.id = id
        self.name = name
        self.character = character
        self.profileURL = profileURL
    }
}

public struct TMDBPersonCredit: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let title: String
    public let originalTitle: String?
    public let mediaType: String
    public let year: Int?
    public let posterURL: String?
    public let character: String?

    public init(
        id: Int,
        title: String,
        originalTitle: String? = nil,
        mediaType: String,
        year: Int? = nil,
        posterURL: String? = nil,
        character: String? = nil
    ) {
        self.id = id
        self.title = title
        self.originalTitle = originalTitle
        self.mediaType = mediaType
        self.year = year
        self.posterURL = posterURL
        self.character = character
    }
}

public struct TMDBEnrichment: Hashable, Codable, Sendable {
    public let synopsis: String?
    public let rating: Double?
    public let backdropURL: String?
    public let posterURL: String?
    public let runtimeMinutes: Int?
    public let cast: [TMDBCastMember]

    public init(
        synopsis: String? = nil,
        rating: Double? = nil,
        backdropURL: String? = nil,
        posterURL: String? = nil,
        runtimeMinutes: Int? = nil,
        cast: [TMDBCastMember] = []
    ) {
        self.synopsis = synopsis
        self.rating = rating
        self.backdropURL = backdropURL
        self.posterURL = posterURL
        self.runtimeMinutes = runtimeMinutes
        self.cast = cast
    }
}

public actor TMDBService {
    public static let shared = TMDBService()
    public static let apiKeyAccount = "tmdb_api_key"
    private static let positiveTTL: TimeInterval = 86_400
    private static let negativeTTL: TimeInterval = 3_600

    private struct CacheEntry: Codable {
        let value: TMDBEnrichment?
        let cachedAt: Date
    }

    private let session: URLSession
    private var cache: [String: CacheEntry] = [:]
    private var personCreditsCache: [Int: [TMDBPersonCredit]] = [:]
    private var didLoadDiskCache = false

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public static var hasConfiguredAPIKey: Bool {
        guard let key = KeychainHelper.loadSecret(account: apiKeyAccount) else { return false }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static var cacheFileURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = caches.appendingPathComponent("PrismTMDBCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("tmdb_cache.json")
    }

    public static func diskCacheSizeBytes() -> Int64 {
        let url = cacheFileURL
        guard FileManager.default.fileExists(atPath: url.path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64 else {
            return 0
        }
        return size
    }

    public static func clearDiskCache() {
        let url = cacheFileURL
        try? FileManager.default.removeItem(at: url)
    }

    public func clearAllCache() {
        cache.removeAll()
        personCreditsCache.removeAll()
        didLoadDiskCache = true
        Self.clearDiskCache()
    }

    public func fetchPersonCredits(personID: Int) async -> [TMDBPersonCredit] {
        if let cached = personCreditsCache[personID] {
            return cached
        }
        guard let apiKey = KeychainHelper.loadSecret(account: Self.apiKeyAccount)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !apiKey.isEmpty else {
            return []
        }

        var components = URLComponents(string: "https://api.themoviedb.org/3/person/\(personID)/combined_credits")
        components?.queryItems = [
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "language", value: "tr-TR")
        ]
        guard let url = components?.url else { return [] }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return []
            }
            let decoded = try JSONDecoder().decode(TMDBPersonCreditsResponse.self, from: data)
            var seenKeys = Set<String>()
            var results: [TMDBPersonCredit] = []

            for raw in decoded.cast ?? [] {
                let mediaType = raw.mediaType ?? (raw.firstAirDate != nil ? "tv" : "movie")
                guard mediaType == "movie" || mediaType == "tv" else { continue }
                let resolvedTitle = (raw.title ?? raw.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !resolvedTitle.isEmpty else { continue }

                let dedupeKey = "\(mediaType)|\(raw.id)"
                guard seenKeys.insert(dedupeKey).inserted else { continue }

                let resolvedOriginal = (raw.originalTitle ?? raw.originalName)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let dateRaw = raw.releaseDate ?? raw.firstAirDate
                let year = dateRaw.flatMap { str -> Int? in
                    guard str.count >= 4 else { return nil }
                    return Int(str.prefix(4))
                }

                results.append(
                    TMDBPersonCredit(
                        id: raw.id,
                        title: resolvedTitle,
                        originalTitle: resolvedOriginal,
                        mediaType: mediaType,
                        year: year,
                        posterURL: raw.posterPath.map { "https://image.tmdb.org/t/p/w500\($0)" },
                        character: raw.character
                    )
                )
            }

            personCreditsCache[personID] = results
            return results
        } catch {
            return []
        }
    }

    public func enrich(title: String, year: Int?, isSeries: Bool) async -> TMDBEnrichment? {
        loadDiskCacheIfNeeded()

        guard let apiKey = KeychainHelper.loadSecret(account: Self.apiKeyAccount)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !apiKey.isEmpty else {
            return nil
        }

        let cleanQuery = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanQuery.isEmpty else { return nil }

        let cacheKey = "\(isSeries ? "tv" : "movie")|\(cleanQuery.lowercased())|\(year ?? 0)"
        if let entry = cache[cacheKey] {
            let ttl = entry.value == nil ? Self.negativeTTL : Self.positiveTTL
            if Date().timeIntervalSince(entry.cachedAt) < ttl {
                return entry.value
            }
        }

        do {
            guard let matchedID = try await searchBestID(
                query: cleanQuery,
                year: year,
                isSeries: isSeries,
                apiKey: apiKey
            ) else {
                cache[cacheKey] = CacheEntry(value: nil, cachedAt: Date())
                persistDiskCache()
                return nil
            }

            let detail = try await fetchDetail(id: matchedID, isSeries: isSeries, apiKey: apiKey)
            cache[cacheKey] = CacheEntry(value: detail, cachedAt: Date())
            persistDiskCache()
            return detail
        } catch {
            cache[cacheKey] = CacheEntry(value: nil, cachedAt: Date())
            persistDiskCache()
            return nil
        }
    }

    private func loadDiskCacheIfNeeded() {
        guard !didLoadDiskCache else { return }
        didLoadDiskCache = true
        let fileURL = Self.cacheFileURL
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: CacheEntry].self, from: data) else {
            return
        }
        let now = Date()
        cache = decoded.filter { _, entry in
            let ttl = entry.value == nil ? Self.negativeTTL : Self.positiveTTL
            return now.timeIntervalSince(entry.cachedAt) < ttl
        }
    }

    private func persistDiskCache() {
        let snapshot = cache
        let fileURL = Self.cacheFileURL
        guard let encoded = try? JSONEncoder().encode(snapshot) else { return }
        try? encoded.write(to: fileURL, options: .atomic)
    }

    private func searchBestID(query: String, year: Int?, isSeries: Bool, apiKey: String) async throws -> Int? {
        let mediaType = isSeries ? "tv" : "movie"
        var components = URLComponents(string: "https://api.themoviedb.org/3/search/\(mediaType)")
        var items = [
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "language", value: "tr-TR")
        ]
        if let year {
            items.append(URLQueryItem(name: isSeries ? "first_air_date_year" : "year", value: String(year)))
        }
        components?.queryItems = items
        guard let url = components?.url else { return nil }

        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        let decoded = try JSONDecoder().decode(TMDBSearchResponse.self, from: data)
        return decoded.results.first?.id
    }

    private func fetchDetail(id: Int, isSeries: Bool, apiKey: String) async throws -> TMDBEnrichment? {
        let mediaType = isSeries ? "tv" : "movie"
        var components = URLComponents(string: "https://api.themoviedb.org/3/\(mediaType)/\(id)")
        components?.queryItems = [
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "language", value: "tr-TR"),
            URLQueryItem(name: "append_to_response", value: "credits")
        ]
        guard let url = components?.url else { return nil }

        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        let detail = try JSONDecoder().decode(TMDBDetailResponse.self, from: data)

        let castMembers: [TMDBCastMember] = (detail.credits?.cast ?? []).prefix(12).map { person in
            TMDBCastMember(
                id: person.id,
                name: person.name,
                character: person.character,
                profileURL: person.profilePath.map { "https://image.tmdb.org/t/p/w185\($0)" }
            )
        }

        let synopsis = detail.overview?.trimmingCharacters(in: .whitespacesAndNewlines)
        return TMDBEnrichment(
            synopsis: (synopsis?.isEmpty == false) ? synopsis : nil,
            rating: detail.voteAverage.flatMap { $0 > 0 ? $0 : nil },
            backdropURL: detail.backdropPath.map { "https://image.tmdb.org/t/p/w1280\($0)" },
            posterURL: detail.posterPath.map { "https://image.tmdb.org/t/p/w500\($0)" },
            runtimeMinutes: detail.runtime ?? detail.episodeRunTime?.first,
            cast: castMembers
        )
    }
}

private struct TMDBSearchResponse: Decodable {
    let results: [TMDBSearchResult]
}

private struct TMDBSearchResult: Decodable {
    let id: Int
}

private struct TMDBDetailResponse: Decodable {
    let overview: String?
    let voteAverage: Double?
    let backdropPath: String?
    let posterPath: String?
    let runtime: Int?
    let episodeRunTime: [Int]?
    let credits: TMDBCreditsResponse?

    enum CodingKeys: String, CodingKey {
        case overview
        case voteAverage = "vote_average"
        case backdropPath = "backdrop_path"
        case posterPath = "poster_path"
        case runtime
        case episodeRunTime = "episode_run_time"
        case credits
    }
}

private struct TMDBCreditsResponse: Decodable {
    let cast: [TMDBCastDTO]
}

private struct TMDBCastDTO: Decodable {
    let id: Int
    let name: String
    let character: String?
    let profilePath: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case character
        case profilePath = "profile_path"
    }
}

private struct TMDBPersonCreditsResponse: Decodable {
    let cast: [TMDBPersonCreditDTO]?
}

private struct TMDBPersonCreditDTO: Decodable {
    let id: Int
    let title: String?
    let name: String?
    let originalTitle: String?
    let originalName: String?
    let mediaType: String?
    let releaseDate: String?
    let firstAirDate: String?
    let posterPath: String?
    let character: String?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case name
        case originalTitle = "original_title"
        case originalName = "original_name"
        case mediaType = "media_type"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case posterPath = "poster_path"
        case character
    }
}
