import Foundation

public actor M3UParser {
    public init() {}

    public func parse(text: String, sourceID: String) async -> [StreamItem] {
        let collector = StreamBatchCollector()
        _ = try? await parse(text: text, sourceID: sourceID, batchSize: 5_000) { batch in
            await collector.append(batch)
        }
        return await collector.items
    }

    public func parse(
        data: Data,
        sourceID: String,
        batchSize: Int = 2_500,
        onBatch: @Sendable ([StreamItem]) async throws -> Void
    ) async throws -> CatalogStats {
        let text = TextEncodingHelper.decodeUTF8OrWindows1254(data)
        return try await parse(text: text, sourceID: sourceID, batchSize: batchSize, onBatch: onBatch)
    }

    public func parse(
        text: String,
        sourceID: String,
        batchSize: Int = 2_500,
        onBatch: @Sendable ([StreamItem]) async throws -> Void
    ) async throws -> CatalogStats {
        var pendingMeta: ExtInfMetadata?
        var batch: [StreamItem] = []
        batch.reserveCapacity(batchSize)

        var seenKeys = Set<String>()
        var seriesKeys = Set<String>()
        var liveCount = 0
        var movieCount = 0
        var episodeCount = 0
        var addedOrder = 0

        let effectiveBatchSize = max(1, batchSize)

        var lineStart = text.startIndex
        while lineStart < text.endIndex {
            try Task.checkCancellation()
            let lineEnd: String.Index
            var nextStart: String.Index
            if let nlIdx = text[lineStart...].firstIndex(where: \.isNewline) {
                lineEnd = nlIdx
                nextStart = text.index(after: nlIdx)
                while nextStart < text.endIndex && text[nextStart].isNewline {
                    nextStart = text.index(after: nextStart)
                }
            } else {
                lineEnd = text.endIndex
                nextStart = text.endIndex
            }
            let rawSubstring = text[lineStart..<lineEnd]
            lineStart = nextStart

            let line = rawSubstring.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("#EXTINF:") {
                pendingMeta = Self.parseExtInf(line)
                continue
            }

            if line.hasPrefix("#") {
                continue
            }

            guard Self.isValidStreamURL(line) else {
                pendingMeta = nil
                continue
            }

            let meta = pendingMeta ?? ExtInfMetadata(displayName: Self.fallbackTitle(from: line), attributes: [:])
            pendingMeta = nil

            let item = Self.buildStreamItem(
                metadata: meta,
                streamURL: line,
                sourceID: sourceID,
                addedOrder: addedOrder
            )

            let dedupeKey = "\(item.kind.rawValue)|\(item.streamURL)|\(item.name)"
            guard seenKeys.insert(dedupeKey).inserted else {
                continue
            }

            addedOrder += 1
            switch item.kind {
            case .live:
                liveCount += 1
            case .movie:
                movieCount += 1
            case .series:
                episodeCount += 1
                if let sk = item.seriesKey {
                    seriesKeys.insert(sk)
                }
            }

            batch.append(item)
            if batch.count >= effectiveBatchSize {
                try await onBatch(batch)
                batch.removeAll(keepingCapacity: true)
            }
        }

        if !batch.isEmpty {
            try await onBatch(batch)
        }

        return CatalogStats(
            liveCount: liveCount,
            movieCount: movieCount,
            seriesCount: seriesKeys.count,
            episodeCount: episodeCount
        )
    }

    // MARK: - Parsing Helpers

    private struct ExtInfMetadata {
        let displayName: String
        let attributes: [String: String]
    }

    private static func parseExtInf(_ line: String) -> ExtInfMetadata {
        var attributes: [String: String] = [:]
        var inQuotes = false
        var activeQuote: Character = "\""
        var headerSplitIndex: String.Index?

        let bodyStart = line.index(line.startIndex, offsetBy: min(8, line.count))
        var idx = bodyStart
        while idx < line.endIndex {
            let ch = line[idx]
            if inQuotes {
                if ch == activeQuote {
                    inQuotes = false
                }
            } else if ch == "\"" || ch == "'" {
                inQuotes = true
                activeQuote = ch
            } else if ch == "," {
                headerSplitIndex = idx
                break
            }
            idx = line.index(after: idx)
        }

        let attrSection: Substring
        let displayName: String
        if let split = headerSplitIndex {
            attrSection = line[bodyStart..<split]
            let afterComma = line.index(after: split)
            displayName = String(line[afterComma...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            attrSection = line[bodyStart...]
            displayName = ""
        }

        parseAttributes(in: attrSection, into: &attributes)

        let resolvedName = displayName.isEmpty
            ? (attributes["tvg-name"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
            : displayName

        return ExtInfMetadata(displayName: resolvedName, attributes: attributes)
    }

    private static func parseAttributes(in section: Substring, into storage: inout [String: String]) {
        var cursor = section.startIndex
        let end = section.endIndex

        while cursor < end {
            while cursor < end && (section[cursor].isWhitespace || section[cursor] == "-" || section[cursor].isNumber) {
                if section[cursor] == "-" {
                    let next = section.index(after: cursor)
                    if next < end && (section[next].isNumber || section[next].isWhitespace) {
                        cursor = next
                        continue
                    }
                    break
                }
                if section[cursor].isWhitespace {
                    cursor = section.index(after: cursor)
                    continue
                }
                // Duration prefix digits before first attribute
                let afterDigits = section[cursor...].firstIndex(where: { !$0.isNumber }) ?? end
                if afterDigits < end && section[afterDigits] == "=" {
                    break
                }
                cursor = afterDigits
            }

            guard cursor < end else { break }

            guard let eqIndex = section[cursor...].firstIndex(of: "=") else { break }
            let rawKey = section[cursor..<eqIndex].trimmingCharacters(in: .whitespaces).lowercased()
            cursor = section.index(after: eqIndex)

            while cursor < end && section[cursor].isWhitespace {
                cursor = section.index(after: cursor)
            }
            guard cursor < end else { break }

            let value: String
            if section[cursor] == "\"" || section[cursor] == "'" {
                let quote = section[cursor]
                cursor = section.index(after: cursor)
                if let closeIdx = section[cursor...].firstIndex(of: quote) {
                    value = String(section[cursor..<closeIdx])
                    cursor = section.index(after: closeIdx)
                } else {
                    value = String(section[cursor..<end])
                    cursor = end
                }
            } else {
                let spaceIdx = section[cursor...].firstIndex(where: \.isWhitespace) ?? end
                value = String(section[cursor..<spaceIdx])
                cursor = spaceIdx
            }

            if !rawKey.isEmpty {
                storage[rawKey] = value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    private static func buildStreamItem(
        metadata: ExtInfMetadata,
        streamURL: String,
        sourceID: String,
        addedOrder: Int
    ) -> StreamItem {
        let rawName = metadata.displayName.isEmpty
            ? (metadata.attributes["tvg-name"] ?? fallbackTitle(from: streamURL))
            : metadata.displayName
        let rawGroup = metadata.attributes["group-title"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let groupTitle = (rawGroup?.isEmpty == false ? rawGroup! : "Genel")
        let cleanGroup = cleanGroupTitle(groupTitle)

        let tvgID = nonEmpty(metadata.attributes["tvg-id"])
        let logoURL = nonEmpty(metadata.attributes["tvg-logo"])
        let container = StreamContainerFormat.detect(from: streamURL)
        let episodeMatch = extractSeasonEpisode(from: rawName)
        let kind = classifyKind(streamURL: streamURL, groupTitle: groupTitle, episodeMatch: episodeMatch, container: container)
        let quality = StreamQuality.detect(from: rawName, groupTitle: groupTitle)
        let year = extractYear(from: rawName)
        let cleanName = cleanDisplayTitle(rawName, stripEpisodeSuffix: kind == .series)

        let seriesKey: String?
        let seasonNum: Int?
        let episodeNum: Int?
        if kind == .series {
            seasonNum = episodeMatch?.season ?? 1
            episodeNum = episodeMatch?.episode ?? 1
            seriesKey = makeSeriesKey(sourceID: sourceID, cleanSeriesTitle: cleanName)
        } else {
            seasonNum = nil
            episodeNum = nil
            seriesKey = nil
        }

        let stableID = makeStableID(sourceID: sourceID, kind: kind, streamURL: streamURL, name: rawName)

        return StreamItem(
            id: stableID,
            sourceID: sourceID,
            kind: kind,
            name: rawName,
            cleanTitle: cleanName,
            groupTitle: groupTitle,
            cleanGroupTitle: cleanGroup,
            streamURL: streamURL,
            logoURL: logoURL,
            backdropURL: nil,
            tvgID: tvgID,
            quality: quality,
            containerFormat: container,
            year: year,
            rating: nil,
            synopsis: nil,
            seriesKey: seriesKey,
            seasonNumber: seasonNum,
            episodeNumber: episodeNum,
            durationSeconds: nil,
            addedOrder: addedOrder
        )
    }

    public static func classifyKind(
        streamURL: String,
        groupTitle: String,
        episodeMatch: (season: Int, episode: Int)? = nil,
        container: StreamContainerFormat? = nil
    ) -> StreamKind {
        let lowerURL = streamURL.lowercased()
        let lowerGroup = groupTitle.lowercased()
        let resolvedContainer = container ?? StreamContainerFormat.detect(from: streamURL)
        let detectedEpisode = episodeMatch ?? extractSeasonEpisode(from: streamURL)

        if lowerURL.contains("/series/") {
            return .series
        }
        if lowerURL.contains("/movie/") {
            return .movie
        }
        if lowerURL.contains("/live/") {
            return .live
        }
        if detectedEpisode != nil {
            return .series
        }

        if containsWord(in: lowerGroup, candidates: ["dizi", "diziler", "series", "anime", "netflix dizileri"]) {
            return .series
        }
        if containsWord(in: lowerGroup, candidates: ["film", "filmler", "movie", "movies", "sinema", "cinema", "vod"]) {
            return .movie
        }

        switch resolvedContainer {
        case .mkv, .avi, .mp4:
            return .movie
        case .mpegTS, .hls, .other:
            return .live
        }
    }

    public static func extractSeasonEpisode(from text: String) -> (season: Int, episode: Int)? {
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)

        if let seMatch = seRegex.firstMatch(in: text, options: [], range: range),
           seMatch.numberOfRanges >= 3 {
            let sStr = nsText.substring(with: seMatch.range(at: 1))
            let eStr = nsText.substring(with: seMatch.range(at: 2))
            if let s = Int(sStr), let e = Int(eStr) {
                return (s, e)
            }
        }

        if let trMatch = trEpisodeRegex.firstMatch(in: text, options: [], range: range),
           trMatch.numberOfRanges >= 3 {
            let sStr = nsText.substring(with: trMatch.range(at: 1))
            let eStr = nsText.substring(with: trMatch.range(at: 2))
            if let s = Int(sStr), let e = Int(eStr) {
                return (s, e)
            }
        }

        if let trOrdMatch = trOrdinalEpisodeRegex.firstMatch(in: text, options: [], range: range),
           trOrdMatch.numberOfRanges >= 3 {
            let sStr = nsText.substring(with: trOrdMatch.range(at: 1))
            let eStr = nsText.substring(with: trOrdMatch.range(at: 2))
            if let s = Int(sStr), let e = Int(eStr) {
                return (s, e)
            }
        }

        return nil
    }

    public static func cleanGroupTitle(_ raw: String) -> String {
        var value = raw
            .replacingOccurrences(of: "⚡️", with: " ")
            .replacingOccurrences(of: "⚡", with: " ")

        let prefixes = [
            "TR/Dizi", "TR/Film", "MULTI/Series", "MULTI/Movie",
            "TR / Dizi", "TR / Film", "TR:", "TR "
        ]
        for prefix in prefixes {
            if value.localizedCaseInsensitiveContains(prefix) {
                if let range = value.range(of: prefix, options: [.caseInsensitive]) {
                    if range.lowerBound == value.startIndex {
                        value.removeSubrange(range)
                    }
                }
            }
        }

        value = bracketsRegex.stringByReplacingMatches(
            in: value,
            options: [],
            range: NSRange(location: 0, length: value.utf16.count),
            withTemplate: " "
        )
        let collapsed = value
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -/|•:"))

        return collapsed.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : collapsed
    }

    public static func cleanDisplayTitle(_ raw: String, stripEpisodeSuffix: Bool) -> String {
        var value = raw
        if stripEpisodeSuffix {
            value = seTailRegex.stringByReplacingMatches(
                in: value,
                options: [],
                range: NSRange(location: 0, length: value.utf16.count),
                withTemplate: ""
            )
            value = trEpisodeRegex.stringByReplacingMatches(
                in: value,
                options: [],
                range: NSRange(location: 0, length: value.utf16.count),
                withTemplate: ""
            )
            value = trOrdinalEpisodeRegex.stringByReplacingMatches(
                in: value,
                options: [],
                range: NSRange(location: 0, length: value.utf16.count),
                withTemplate: ""
            )
        }

        value = trailingYearQualityRegex.stringByReplacingMatches(
            in: value,
            options: [],
            range: NSRange(location: 0, length: value.utf16.count),
            withTemplate: ""
        )

        let lowerPrefix = value.lowercased()
        if lowerPrefix.hasPrefix("tr:") || lowerPrefix.hasPrefix("tr ") {
            value = String(value.dropFirst(3))
        }

        let collapsed = value
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -_|•:"))

        return collapsed.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : collapsed
    }

    public static func extractYear(from text: String) -> Int? {
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        guard let match = yearRegex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2 else {
            return nil
        }
        return Int(nsText.substring(with: match.range(at: 1)))
    }

    private static func makeSeriesKey(sourceID: String, cleanSeriesTitle: String) -> String {
        let slug = cleanSeriesTitle
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "tr_TR"))
            .unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" }
        let normalized = String(slug)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        let base = normalized.isEmpty ? "series" : normalized
        return "\(sourceID)_ser_\(base)"
    }

    private static func makeStableID(sourceID: String, kind: StreamKind, streamURL: String, name: String) -> String {
        var hash: UInt64 = 14695981039346656037
        let input = "\(sourceID)|\(kind.rawValue)|\(streamURL)|\(name)"
        for byte in input.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return "\(sourceID)_\(kind.rawValue)_\(String(hash, radix: 16))"
    }

    private static func fallbackTitle(from streamURL: String) -> String {
        let url = URL(string: streamURL)
        let last = url?.deletingPathExtension().lastPathComponent ?? "Kanal"
        return last.isEmpty ? "Yayın" : last
    }

    private static func isValidStreamURL(_ line: String) -> Bool {
        let lower = line.lowercased()
        return lower.hasPrefix("http://")
            || lower.hasPrefix("https://")
            || lower.hasPrefix("rtsp://")
            || lower.hasPrefix("rtmp://")
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func containsWord(in haystack: String, candidates: [String]) -> Bool {
        let tokens = Set(haystack.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
        for candidate in candidates {
            if candidate.contains(" ") {
                if haystack.contains(candidate) { return true }
            } else if tokens.contains(candidate) {
                return true
            }
        }
        return false
    }

    // Compiled regexes
    private static let seRegex = try! NSRegularExpression(
        pattern: #"(?:^|[^A-Za-z0-9])S(\d{1,2})\s*[-_.]?\s*E(\d{1,4})(?:[^A-Za-z0-9]|$)"#,
        options: [.caseInsensitive]
    )
    private static let seTailRegex = try! NSRegularExpression(
        pattern: #"\s*[-_.]?\s*S\d{1,2}\s*[-_.]?\s*E\d{1,4}.*$"#,
        options: [.caseInsensitive]
    )
    private static let trEpisodeRegex = try! NSRegularExpression(
        pattern: #"(?:Sezon|Season)\s*(\d{1,2})\s*[-_.,:]?\s*(?:Bölüm|Bolum|Episode)\s*(\d{1,4})"#,
        options: [.caseInsensitive]
    )
    private static let trOrdinalEpisodeRegex = try! NSRegularExpression(
        pattern: #"(\d{1,2})\s*\.?\s*(?:Sezon|Season)\s*[-_.,:]?\s*(\d{1,4})\s*\.?\s*(?:Bölüm|Bolum|Episode)"#,
        options: [.caseInsensitive]
    )
    private static let yearRegex = try! NSRegularExpression(
        pattern: #"\b(19\d{2}|20[0-3]\d)\b"#
    )
    private static let bracketsRegex = try! NSRegularExpression(
        pattern: #"\[[^\]]+\]"#
    )
    private static let trailingYearQualityRegex = try! NSRegularExpression(
        pattern: #"\s*(?:\(\d{4}\)|\[(?:4K|QHD|FHD|HD|UHD|SD|TR|DUBLAJ|ALTYAZI)[^\]]*\])"#,
        options: [.caseInsensitive]
    )
}

private actor StreamBatchCollector {
    var items: [StreamItem] = []

    func append(_ batch: [StreamItem]) {
        items.append(contentsOf: batch)
    }
}
