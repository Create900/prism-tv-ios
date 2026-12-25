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

            repeat {
                let bytesProduced = outBuffer.withUnsafeMutableBufferPointer { outPtr -> Int in
                    stream.next_out = outPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return chunkSize - Int(stream.avail_out)
                }
                if bytesProduced > 0 {
                    decompressed.append(outBuffer, count: bytesProduced)
                }
            } while status == Z_OK

            return (status == Z_STREAM_END) ? decompressed : data
        }
    }

    public func parse(data: Data, timeShiftHours: Int? = nil) async -> [String: [EPGProgram]] {
        let xmlData = Self.gunzipIfNeeded(data)
        let resolvedHours = max(-3, min(3, timeShiftHours ?? Self.currentTimeShiftHours))
        let delegate = XMLTVParserDelegate(timeShiftSeconds: TimeInterval(resolvedHours * 3600))
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        parser.parse()
        return delegate.programsByChannel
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
    var programsByChannel: [String: [EPGProgram]] = [:]

    private let timeShiftSeconds: TimeInterval
    private var currentElement = ""
    private var activeChannel: String?
    private var activeStart: Date?
    private var activeEnd: Date?
    private var titleBuffer = ""
    private var descBuffer = ""

    init(timeShiftSeconds: TimeInterval = 0) {
        self.timeShiftSeconds = timeShiftSeconds
        super.init()
    }

    private static let xmltvFormatterWithOffset: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMddHHmmss Z"
        return f
    }()

    private static let xmltvFormatterUTC: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMddHHmmss"
        return f
    }()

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
            activeStart = attributeDict["start"].flatMap(Self.parseXMLTVDate)?.addingTimeInterval(timeShiftSeconds)
            activeEnd = attributeDict["stop"].flatMap(Self.parseXMLTVDate)?.addingTimeInterval(timeShiftSeconds)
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
           let start = activeStart,
           let stop = activeEnd {
            let cleanTitle = titleBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanTitle.isEmpty {
                let cleanDesc = descBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                let id = "\(channel)_\(Int(start.timeIntervalSince1970))"
                let program = EPGProgram(
                    id: id,
                    channelTvgID: channel,
                    title: cleanTitle,
                    descriptionText: cleanDesc.isEmpty ? nil : cleanDesc,
                    startDate: start,
                    endDate: stop
                )
                programsByChannel[channel, default: []].append(program)
            }
            activeChannel = nil
            activeStart = nil
            activeEnd = nil
        }
        currentElement = ""
    }

    private static func parseXMLTVDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let dated = xmltvFormatterWithOffset.date(from: trimmed) {
            return dated
        }
        let compactPrefix = String(trimmed.prefix(14))
        return xmltvFormatterUTC.date(from: compactPrefix)
    }
}
