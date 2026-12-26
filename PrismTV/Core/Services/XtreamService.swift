import Foundation

public enum XtreamError: Error, LocalizedError, Sendable {
    case invalidHost
    case authenticationFailed
    case httpStatus(Int)
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidHost:
            return "Geçersiz Xtream sunucu adresi."
        case .authenticationFailed:
            return "Kullanıcı adı veya parola doğrulanamadı."
        case .httpStatus(let code):
            return "Sunucu HTTP \(code) hatası döndürdü."
        case .decodingFailed(let detail):
            return "Xtream yanıtı okunamadı: \(detail)"
        }
    }
}

public actor XtreamService {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func normalizeBaseURL(_ rawHost: String) throws -> URL {
        var cleaned = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw XtreamError.invalidHost }
        if !cleaned.lowercased().hasPrefix("http://") && !cleaned.lowercased().hasPrefix("https://") {
            cleaned = "http://\(cleaned)"
        }
        while cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        guard let url = URL(string: cleaned), url.host != nil else {
            throw XtreamError.invalidHost
        }
        return url
    }

    public func authenticate(host: String, username: String, password: String) async throws -> XtreamAuthResponse {
        let url = try buildAPIURL(host: host, username: username, password: password, action: nil)
        let response: XtreamAuthResponse = try await fetchJSON(from: url)
        guard response.userInfo?.isAuthorized == true else {
            throw XtreamError.authenticationFailed
        }
        return response
    }

    public func fetchLiveCategories(host: String, username: String, password: String) async throws -> [XtreamCategoryDTO] {
        let url = try buildAPIURL(host: host, username: username, password: password, action: "get_live_categories")
        return try await fetchJSON(from: url)
    }

    public func fetchVODCategories(host: String, username: String, password: String) async throws -> [XtreamCategoryDTO] {
        let url = try buildAPIURL(host: host, username: username, password: password, action: "get_vod_categories")
        return try await fetchJSON(from: url)
    }

    public func fetchSeriesCategories(host: String, username: String, password: String) async throws -> [XtreamCategoryDTO] {
        let url = try buildAPIURL(host: host, username: username, password: password, action: "get_series_categories")
        return try await fetchJSON(from: url)
    }

    public func fetchLiveStreams(host: String, username: String, password: String) async throws -> [XtreamLiveStreamDTO] {
        let url = try buildAPIURL(host: host, username: username, password: password, action: "get_live_streams")
        return try await fetchJSON(from: url)
    }

    public func fetchVODStreams(host: String, username: String, password: String) async throws -> [XtreamVODStreamDTO] {
        let url = try buildAPIURL(host: host, username: username, password: password, action: "get_vod_streams")
        return try await fetchJSON(from: url)
    }

    public func fetchSeries(host: String, username: String, password: String) async throws -> [XtreamSeriesDTO] {
        let url = try buildAPIURL(host: host, username: username, password: password, action: "get_series")
        return try await fetchJSON(from: url)
    }

    public func fetchSeriesInfo(
        host: String,
        username: String,
        password: String,
        seriesID: String
    ) async throws -> XtreamSeriesInfoResponse {
        let url = try buildAPIURL(
            host: host,
            username: username,
            password: password,
            action: "get_series_info",
            extraQuery: [URLQueryItem(name: "series_id", value: seriesID)]
        )
        return try await fetchJSON(from: url)
    }

    private static func encodedPathSegment(_ raw: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#%+")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }

    public func buildLiveStreamURL(host: String, username: String, password: String, streamID: String, ext: String = "ts") throws -> String {
        let base = try normalizeBaseURL(host)
        let u = Self.encodedPathSegment(username.trimmingCharacters(in: .whitespacesAndNewlines))
        let p = Self.encodedPathSegment(password)
        return "\(base.absoluteString)/live/\(u)/\(p)/\(streamID).\(ext)"
    }

    public func buildMovieStreamURL(host: String, username: String, password: String, streamID: String, ext: String?) throws -> String {
        let base = try normalizeBaseURL(host)
        let resolvedExt = (ext?.isEmpty == false ? ext! : "mp4")
        let u = Self.encodedPathSegment(username.trimmingCharacters(in: .whitespacesAndNewlines))
        let p = Self.encodedPathSegment(password)
        return "\(base.absoluteString)/movie/\(u)/\(p)/\(streamID).\(resolvedExt)"
    }

    public func buildEpisodeStreamURL(host: String, username: String, password: String, episodeID: String, ext: String?) throws -> String {
        let base = try normalizeBaseURL(host)
        let resolvedExt = (ext?.isEmpty == false ? ext! : "mkv")
        let u = Self.encodedPathSegment(username.trimmingCharacters(in: .whitespacesAndNewlines))
        let p = Self.encodedPathSegment(password)
        return "\(base.absoluteString)/series/\(u)/\(p)/\(episodeID).\(resolvedExt)"
    }

    public func buildXMLTVURL(host: String, username: String, password: String) throws -> URL {
        let base = try normalizeBaseURL(host)
        var components = URLComponents(url: base.appendingPathComponent("xmltv.php"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "username", value: username),
            URLQueryItem(name: "password", value: password)
        ]
        guard let finalURL = components?.url else {
            throw XtreamError.invalidHost
        }
        return finalURL
    }

    // MARK: - Private HTTP Helpers

    private func buildAPIURL(
        host: String,
        username: String,
        password: String,
        action: String?,
        extraQuery: [URLQueryItem] = []
    ) throws -> URL {
        let base = try normalizeBaseURL(host)
        var components = URLComponents(url: base.appendingPathComponent("player_api.php"), resolvingAgainstBaseURL: false)
        var items = [
            URLQueryItem(name: "username", value: username),
            URLQueryItem(name: "password", value: password)
        ]
        if let action {
            items.append(URLQueryItem(name: "action", value: action))
        }
        items.append(contentsOf: extraQuery)
        components?.queryItems = items

        guard let finalURL = components?.url else {
            throw XtreamError.invalidHost
        }
        return finalURL
    }

    private func fetchJSON<T: Decodable>(from url: URL) async throws -> T {
        var request = URLRequest(url: url)
        request.timeoutInterval = 90
        request.setValue(NetworkConfig.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw XtreamError.httpStatus(http.statusCode)
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let text = TextEncodingHelper.decodeUTF8OrWindows1254(data)
            if let sanitizedData = text.data(using: .utf8) {
                do {
                    return try JSONDecoder().decode(T.self, from: sanitizedData)
                } catch {
                    throw XtreamError.decodingFailed(error.localizedDescription)
                }
            }
            throw XtreamError.decodingFailed(error.localizedDescription)
        }
    }
}
