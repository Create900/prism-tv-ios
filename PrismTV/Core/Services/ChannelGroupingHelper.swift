import Foundation

public struct GroupedChannel: Identifiable, Hashable, Sendable {
    public var id: String { primary.id }
    public let baseName: String
    public let primary: StreamItem
    public let variants: [StreamItem]

    public init(baseName: String, primary: StreamItem, variants: [StreamItem]) {
        self.baseName = baseName
        self.primary = primary
        self.variants = variants
    }

    public var hasMultipleQualities: Bool {
        variants.count > 1
    }
}

public enum ChannelGroupingHelper {
    public static let enabledDefaultsKey = "prism_group_channel_qualities"

    public static var isGroupingEnabled: Bool {
        if UserDefaults.standard.object(forKey: enabledDefaultsKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: enabledDefaultsKey)
    }

    private static let stripTokens: Set<String> = [
        "4K", "UHD", "QHD", "FHD", "HD", "SD", "RAW", "HEVC", "H265", "H.265",
        "H264", "1080P", "720P", "50FPS", "60FPS", "VIP", "BACKUP", "YEDEK"
    ]

    public static func normalizedBaseName(from rawTitle: String) -> String {
        var text = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        // Remove bracketed/parenthesized quality tags like [4K], (FHD), [VIP]
        if let regex = bracketPattern {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        }

        // Remove common prefix tags such as "TR:", "TR |", "TR -"
        if let prefixRegex = leadingCountryPattern {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = prefixRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        }

        let words = text
            .replacingOccurrences(of: "|", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)

        let filtered = words.filter { token in
            !stripTokens.contains(token.uppercased())
        }

        let joined = (filtered.isEmpty ? words : filtered).joined(separator: " ")
        return joined.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
    }

    public static func group(_ channels: [StreamItem]) -> [GroupedChannel] {
        var orderedKeys: [String] = []
        var buckets: [String: [StreamItem]] = [:]
        var displayBaseByKey: [String: String] = [:]

        for channel in channels {
            let base = normalizedBaseName(from: channel.cleanTitle)
            let key = (base.isEmpty ? channel.cleanTitle : base).lowercased()
            if buckets[key] == nil {
                orderedKeys.append(key)
                buckets[key] = [channel]
                displayBaseByKey[key] = base.isEmpty ? channel.cleanTitle : base
            } else {
                buckets[key]?.append(channel)
            }
        }

        return orderedKeys.compactMap { key in
            guard let items = buckets[key], !items.isEmpty else { return nil }
            let sortedVariants = items.sorted { lhs, rhs in
                let r1 = qualityRank(lhs.quality)
                let r2 = qualityRank(rhs.quality)
                if r1 != r2 { return r1 > r2 }
                return lhs.addedOrder < rhs.addedOrder
            }
            let primary = sortedVariants[0]
            let baseName = displayBaseByKey[key] ?? primary.cleanTitle
            return GroupedChannel(baseName: baseName, primary: primary, variants: sortedVariants)
        }
    }

    private static func qualityRank(_ q: StreamQuality) -> Int {
        switch q {
        case .uhd4K: return 5
        case .qhd: return 4
        case .fhd: return 3
        case .hd: return 2
        case .sd: return 1
        case .unknown: return 0
        }
    }

    private static let bracketPattern = try? NSRegularExpression(pattern: #"[\[\(][^\]\)]*(?:4K|UHD|QHD|FHD|HD|SD|RAW|HEVC|H265|VIP|50FPS|60FPS|1080|720)[^\]\)]*[\]\)]"#, options: [.caseInsensitive])
    private static let leadingCountryPattern = try? NSRegularExpression(pattern: #"^(?:TR|US|UK|DE|FR|NL|IT|ES)\s*[:\|\-]\s*"#, options: [.caseInsensitive])
}
