import Foundation

/// Xtream API servers frequently return numeric fields inconsistently as Int, Double, String, or Bool.
public struct FlexibleString: Decodable, Sendable, Hashable {
    public let value: String

    public init(_ value: String) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let str = try? container.decode(String.self) {
            value = str
        } else if let intVal = try? container.decode(Int.self) {
            value = String(intVal)
        } else if let doubleVal = try? container.decode(Double.self) {
            value = String(doubleVal)
        } else if let boolVal = try? container.decode(Bool.self) {
            value = boolVal ? "1" : "0"
        } else {
            value = ""
        }
    }

    public var intValue: Int? { Int(value.trimmingCharacters(in: .whitespacesAndNewlines)) }
    public var doubleValue: Double? {
        Double(value.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

public struct FlexibleStringArray: Decodable, Sendable, Hashable {
    public let values: [String]

    public init(_ values: [String] = []) {
        self.values = values
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            values = []
        } else if let array = try? container.decode([String].self) {
            values = array
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        } else if let single = try? container.decode(String.self) {
            let trimmed = single.trimmingCharacters(in: .whitespacesAndNewlines)
            values = trimmed.isEmpty ? [] : [trimmed]
        } else {
            values = []
        }
    }
}

public struct XtreamAuthResponse: Decodable, Sendable {
    public let userInfo: XtreamUserInfo?
    public let serverInfo: XtreamServerInfo?

    enum CodingKeys: String, CodingKey {
        case userInfo = "user_info"
        case serverInfo = "server_info"
    }
}

public struct XtreamUserInfo: Decodable, Sendable {
    public let username: String?
    public let status: String?
    public let auth: FlexibleString?
    public let expDate: FlexibleString?
    public let maxConnections: FlexibleString?
    public let activeCons: FlexibleString?

    enum CodingKeys: String, CodingKey {
        case username
        case status
        case auth
        case expDate = "exp_date"
        case maxConnections = "max_connections"
        case activeCons = "active_cons"
    }

    public var isAuthorized: Bool {
        if let authInt = auth?.intValue {
            return authInt == 1
        }
        return status?.lowercased() == "active"
    }
}

public struct XtreamServerInfo: Decodable, Sendable {
    public let url: String?
    public let port: FlexibleString?
    public let httpsPort: FlexibleString?
    public let serverProtocol: String?
    public let timezone: String?

    enum CodingKeys: String, CodingKey {
        case url
        case port
        case httpsPort = "https_port"
        case serverProtocol = "server_protocol"
        case timezone
    }
}

public struct XtreamCategoryDTO: Decodable, Sendable {
    public let categoryID: FlexibleString
    public let categoryName: String
    public let parentID: FlexibleString?

    enum CodingKeys: String, CodingKey {
        case categoryID = "category_id"
        case categoryName = "category_name"
        case parentID = "parent_id"
    }
}

public struct XtreamLiveStreamDTO: Decodable, Sendable {
    public let num: FlexibleString?
    public let name: String?
    public let streamID: FlexibleString
    public let streamIcon: String?
    public let epgChannelID: String?
    public let categoryID: FlexibleString?

    enum CodingKeys: String, CodingKey {
        case num
        case name
        case streamID = "stream_id"
        case streamIcon = "stream_icon"
        case epgChannelID = "epg_channel_id"
        case categoryID = "category_id"
    }
}

public struct XtreamVODStreamDTO: Decodable, Sendable {
    public let num: FlexibleString?
    public let name: String?
    public let streamID: FlexibleString
    public let streamIcon: String?
    public let rating: FlexibleString?
    public let categoryID: FlexibleString?
    public let containerExtension: String?
    public let added: FlexibleString?

    enum CodingKeys: String, CodingKey {
        case num
        case name
        case streamID = "stream_id"
        case streamIcon = "stream_icon"
        case rating
        case categoryID = "category_id"
        case containerExtension = "container_extension"
        case added
    }
}

public struct XtreamSeriesDTO: Decodable, Sendable {
    public let seriesID: FlexibleString
    public let name: String?
    public let cover: String?
    public let plot: String?
    public let rating: FlexibleString?
    public let releaseDate: String?
    public let categoryID: FlexibleString?
    public let backdropPath: [String]?

    enum CodingKeys: String, CodingKey {
        case seriesID = "series_id"
        case name
        case cover
        case plot
        case rating
        case releaseDate = "releaseDate"
        case categoryID = "category_id"
        case backdropPath = "backdrop_path"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        seriesID = try container.decode(FlexibleString.self, forKey: .seriesID)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        cover = try container.decodeIfPresent(String.self, forKey: .cover)
        plot = try container.decodeIfPresent(String.self, forKey: .plot)
        rating = try container.decodeIfPresent(FlexibleString.self, forKey: .rating)
        releaseDate = try container.decodeIfPresent(String.self, forKey: .releaseDate)
        categoryID = try container.decodeIfPresent(FlexibleString.self, forKey: .categoryID)
        let decodedBackdrops = try container.decodeIfPresent(FlexibleStringArray.self, forKey: .backdropPath)?.values
        backdropPath = (decodedBackdrops?.isEmpty == false) ? decodedBackdrops : nil
    }
}

public struct XtreamSeriesInfoResponse: Decodable, Sendable {
    public let seasons: [XtreamSeasonDTO]?
    public let info: XtreamSeriesInfoDetail?
    public let episodes: [String: [XtreamEpisodeDTO]]?
}

public struct XtreamSeasonDTO: Decodable, Sendable {
    public let seasonNumber: FlexibleString?
    public let name: String?
    public let cover: String?

    enum CodingKeys: String, CodingKey {
        case seasonNumber = "season_number"
        case name
        case cover
    }
}

public struct XtreamSeriesInfoDetail: Decodable, Sendable {
    public let name: String?
    public let cover: String?
    public let plot: String?
    public let genre: String?
    public let releaseDate: String?
    public let rating: FlexibleString?
    public let backdropPath: [String]?

    enum CodingKeys: String, CodingKey {
        case name
        case cover
        case plot
        case genre
        case releaseDate = "releaseDate"
        case rating
        case backdropPath = "backdrop_path"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        cover = try container.decodeIfPresent(String.self, forKey: .cover)
        plot = try container.decodeIfPresent(String.self, forKey: .plot)
        genre = try container.decodeIfPresent(String.self, forKey: .genre)
        releaseDate = try container.decodeIfPresent(String.self, forKey: .releaseDate)
        rating = try container.decodeIfPresent(FlexibleString.self, forKey: .rating)
        let decodedBackdrops = try container.decodeIfPresent(FlexibleStringArray.self, forKey: .backdropPath)?.values
        backdropPath = (decodedBackdrops?.isEmpty == false) ? decodedBackdrops : nil
    }
}

public struct XtreamEpisodeDTO: Decodable, Sendable {
    public let id: FlexibleString
    public let episodeNum: FlexibleString?
    public let title: String?
    public let containerExtension: String?
    public let season: FlexibleString?
    public let info: XtreamEpisodeInfoDTO?

    enum CodingKeys: String, CodingKey {
        case id
        case episodeNum = "episode_num"
        case title
        case containerExtension = "container_extension"
        case season
        case info
    }
}

public struct XtreamEpisodeInfoDTO: Decodable, Sendable {
    public let movieImage: String?
    public let plot: String?
    public let durationSecs: FlexibleString?
    public let duration: String?

    enum CodingKeys: String, CodingKey {
        case movieImage = "movie_image"
        case plot
        case durationSecs = "duration_secs"
        case duration
    }
}
