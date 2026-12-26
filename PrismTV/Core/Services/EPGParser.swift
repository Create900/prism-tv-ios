import Foundation
import zlib

public actor EPGParser {
    public static let timeShiftHoursDefaultsKey = "prism_epg_timeshift_hours"

    public static var currentTimeShiftHours: Int {
        let raw = UserDefaults.standard.integer(forKey: timeShiftHoursDefaultsKey)
        return max(-3, min(3, raw))
    }

    public init() {}

    public static func gunzipIfNeeded(_ data: Data) -> Data {
        guard data.count >= 2 else { return data }
        let isGzip = data.withUnsafeBytes { raw -> Bool in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            return ptr[0] == 0x1F && ptr[1] == 0x8B
        }
        guard isGzip else { return data }

        var stream = z_stream()
        let initCode = inflateInit2_(&stream, 15 + 32, zlibVersion(), Int32(MemoryLayout<z_stream>.size))
        guard initCode == Z_OK else { return data }
        defer { inflateEnd(&stream) }

        return data.withUnsafeBytes { rawBuffer -> Data in
            guard let baseAddress = rawBuffer.bindMemory(to: Bytef.self).baseAddress else {
                return data
            }
            stream.next_in = UnsafeMutablePointer(mutating: baseAddress)
            stream.avail_in = uInt(data.count)

            var decompressed = Data()
            let chunkSize = 65_536
            var outBuffer = [UInt8](repeating: 0, count: chunkSize)
            var status: Int32 = Z_OK
            var completedMembers = 0

            while true {
                let bytesProduced = outBuffer.withUnsafeMutableBufferPointer { outPtr -> Int in
                    stream.next_out = outPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return chunkSize - Int(stream.avail_out)
                }
                if bytesProduced > 0 {
                    decompressed.append(outBuffer, count: bytesProduced)
                }
                if status == Z_STREAM_END {
                    completedMembers += 1
                    if stream.avail_in > 0 {
                        if inflateReset(&stream) != Z_OK {
                            break
                        }
                        continue
                    }
                    break
                }
                if status != Z_OK {
                    break
                }
            }

            return (completedMembers > 0 && !decompressed.isEmpty) ? decompressed : data
        }
    }

    public func parse(data: Data, timeShiftHours: Int? = nil) async -> [String: [EPGProgram]] {
        let xmlData = Self.gunzipIfNeeded(data)
        let resolvedHours = max(-3, min(3, timeShiftHours ?? Self.currentTimeShiftHours))
        let delegate = XMLTVParserDelegate(timeShiftSeconds: TimeInterval(resolvedHours * 3600))
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        parser.parse()
        return delegate.finalizePrograms()
    }

    public static func currentAndNext(
        in programs: [EPGProgram],
        at date: Date = Date()
    ) -> ChannelEPGPair {
        let sorted = programs.sorted { $0.startDate < $1.startDate }
        if let currentIndex = sorted.firstIndex(where: { $0.startDate <= date && $0.endDate > date }) {
            let current = sorted[currentIndex]
            let next = (currentIndex + 1 < sorted.count) ? sorted[currentIndex + 1] : nil
            return ChannelEPGPair(current: current, next: next)
        }
        let upcoming = sorted.first(where: { $0.startDate > date })
        return ChannelEPGPair(current: nil, next: upcoming)
    }
}

private final class XMLTVParserDelegate: NSObject, XMLParserDelegate {
    private struct RawProgramme {
        let channel: String
        let title: String
        let descriptionText: String?
        let start: Date
        let stop: Date?
    }

    private var rawByChannel: [String: [RawProgramme]] = [:]

    private let timeShiftSeconds: TimeInterval
    private var currentElement = ""
    private var activeChannel: String?
    private var activeStart: Date?
    private var activeEnd: Date?
    private var titleBuffer = ""
    private var descBuffer = ""

    private let xmltvFormatterWithOffset: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMddHHmmss Z"
        return f
    }()

    private let xmltvFormatterUTC: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMddHHmmss"
        return f
    }()

    init(timeShiftSeconds: TimeInterval = 0) {
        self.timeShiftSeconds = timeShiftSeconds
        super.init()
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName.lowercased()
        if currentElement == "programme" {
            activeChannel = attributeDict["channel"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            activeStart = attributeDict["start"].flatMap(parseXMLTVDate)?.addingTimeInterval(timeShiftSeconds)
            activeEnd = attributeDict["stop"].flatMap(parseXMLTVDate)?.addingTimeInterval(timeShiftSeconds)
            titleBuffer = ""
            descBuffer = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        switch currentElement {
        case "title":
            titleBuffer += string
        case "desc":
            descBuffer += string
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let closing = elementName.lowercased()
        if closing == "programme",
           let channel = activeChannel,
           !channel.isEmpty,
           let start = activeStart {
            let cleanTitle = titleBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanTitle.isEmpty {
                let cleanDesc = descBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedStop = activeEnd.flatMap { $0 > start ? $0 : nil }
                rawByChannel[channel, default: []].append(
                    RawProgramme(
                        channel: channel,
                        title: cleanTitle,
                        descriptionText: cleanDesc.isEmpty ? nil : cleanDesc,
                        start: start,
                        stop: resolvedStop
                    )
                )
            }
            activeChannel = nil
            activeStart = nil
            activeEnd = nil
        }
        currentElement = ""
    }

    func finalizePrograms() -> [String: [EPGProgram]] {
        var result: [String: [EPGProgram]] = [:]
        for (channel, entries) in rawByChannel {
            let sorted = entries.sorted { $0.start < $1.start }
            var resolved: [EPGProgram] = []
            resolved.reserveCapacity(sorted.count)
            for idx in sorted.indices {
                let item = sorted[idx]
                let fallbackStop: Date
                if idx + 1 < sorted.count, sorted[idx + 1].start > item.start {
                    fallbackStop = sorted[idx + 1].start
                } else {
                    fallbackStop = item.start.addingTimeInterval(3_600)
                }
                let stopDate = item.stop ?? fallbackStop
                let id = "\(channel)_\(Int(item.start.timeIntervalSince1970))"
                resolved.append(
                    EPGProgram(
                        id: id,
                        channelTvgID: channel,
                        title: item.title,
                        descriptionText: item.descriptionText,
                        startDate: item.start,
                        endDate: stopDate
                    )
                )
            }
            if !resolved.isEmpty {
                result[channel] = resolved
            }
        }
        return result
    }

    private func parseXMLTVDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let dated = xmltvFormatterWithOffset.date(from: trimmed) {
            return dated
        }
        let compactPrefix = String(trimmed.prefix(14))
        return xmltvFormatterUTC.date(from: compactPrefix)
    }
}
