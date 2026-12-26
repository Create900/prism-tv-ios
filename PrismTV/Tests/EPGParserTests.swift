import XCTest
import zlib
#if canImport(PrismTVCore)
@testable import PrismTVCore
#else
@testable import PrismTV
#endif

final class EPGParserTests: XCTestCase {
    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: EPGParser.timeShiftHoursDefaultsKey)
        super.tearDown()
    }

    func testXMLTVTimezoneOffsetsAndUTC() async {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
            <programme start="20261225180000 +0300" stop="20261225193000 +0300" channel="trt1.tr">
                <title lang="tr">Ana Haber Bülteni</title>
                <desc lang="tr">Günün öne çıkan gelişmeleri.</desc>
            </programme>
            <programme start="20261225150000" stop="20261225160000" channel="bbc.uk">
                <title>Evening Report</title>
            </programme>
        </tv>
        """

        let parser = EPGParser()
        let result = await parser.parse(data: Data(xml.utf8), timeShiftHours: 0)

        let trtPrograms = result["trt1.tr"] ?? []
        XCTAssertEqual(trtPrograms.count, 1)
        XCTAssertEqual(trtPrograms.first?.title, "Ana Haber Bülteni")
        XCTAssertEqual(trtPrograms.first?.descriptionText, "Günün öne çıkan gelişmeleri.")

        // 18:00 +0300 == 15:00 UTC
        let utcProgram = result["bbc.uk"]?.first
        XCTAssertNotNil(utcProgram)
        XCTAssertEqual(trtPrograms.first?.startDate.timeIntervalSince1970, utcProgram?.startDate.timeIntervalSince1970)
    }

    func testGzipDecompressionAndTurkishTitles() async {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
            <programme start="20261225200000 +0300" stop="20261225210000 +0300" channel="atv.tr">
                <title>Akşam Kuşağı: Çiçek ve Şehir</title>
            </programme>
        </tv>
        """
        let rawData = Data(xml.utf8)
        let gzipped = gzipCompress(rawData)

        XCTAssertGreaterThan(gzipped.count, 2)
        XCTAssertEqual(gzipped[0], 0x1F)
        XCTAssertEqual(gzipped[1], 0x8B)

        let parser = EPGParser()
        let parsed = await parser.parse(data: gzipped, timeShiftHours: 0)
        let programs = parsed["atv.tr"] ?? []
        XCTAssertEqual(programs.count, 1)
        XCTAssertEqual(programs.first?.title, "Akşam Kuşağı: Çiçek ve Şehir")
    }

    func testTimeShiftPositiveAndNegativeViaDefaults() async {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
            <programme start="20261225120000 +0000" stop="20261225130000 +0000" channel="spor.tr">
                <title>Maç Özeti</title>
            </programme>
        </tv>
        """
        let data = Data(xml.utf8)
        let parser = EPGParser()

        let baseline = await parser.parse(data: data, timeShiftHours: 0)["spor.tr"]?.first
        XCTAssertNotNil(baseline)

        UserDefaults.standard.set(2, forKey: EPGParser.timeShiftHoursDefaultsKey)
        let plusTwo = await parser.parse(data: data)["spor.tr"]?.first
        XCTAssertEqual(plusTwo?.startDate.timeIntervalSince1970, (baseline?.startDate.timeIntervalSince1970 ?? 0) + 7_200)

        UserDefaults.standard.set(-3, forKey: EPGParser.timeShiftHoursDefaultsKey)
        let minusThree = await parser.parse(data: data)["spor.tr"]?.first
        XCTAssertEqual(minusThree?.startDate.timeIntervalSince1970, (baseline?.startDate.timeIntervalSince1970 ?? 0) - 10_800)
    }

    func testEPGMissingStopAttributeDerivesEndDate() async {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
            <programme start="20260401120000 +0300" channel="ch1">
                <title>Program A</title>
            </programme>
            <programme start="20260401133000 +0300" stop="20260401140000 +0300" channel="ch1">
                <title>Program B</title>
            </programme>
            <programme start="20260401140000 +0300" channel="ch1">
                <title>Program C</title>
            </programme>
        </tv>
        """
        let programs = await EPGParser().parse(data: Data(xml.utf8), timeShiftHours: 0)["ch1"] ?? []
        XCTAssertEqual(programs.count, 3)
        XCTAssertEqual(programs[0].title, "Program A")
        XCTAssertEqual(programs[0].endDate, programs[1].startDate)
        XCTAssertEqual(programs[2].title, "Program C")
        XCTAssertEqual(programs[2].endDate.timeIntervalSince(programs[2].startDate), 3_600, accuracy: 1)
    }

    private func gzipCompress(_ input: Data) -> Data {
        var stream = z_stream()
        let status = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            15 + 16,
            8,
            Z_DEFAULT_STRATEGY,
            zlibVersion(),
            Int32(MemoryLayout<z_stream>.size)
        )
        guard status == Z_OK else { return input }
        defer { deflateEnd(&stream) }

        return input.withUnsafeBytes { rawBuffer -> Data in
            guard let baseAddress = rawBuffer.bindMemory(to: Bytef.self).baseAddress else {
                return input
            }
            stream.next_in = UnsafeMutablePointer(mutating: baseAddress)
            stream.avail_in = uInt(input.count)

            var compressed = Data()
            let chunkSize = 16_384
            var outBuffer = [UInt8](repeating: 0, count: chunkSize)

            repeat {
                let produced = outBuffer.withUnsafeMutableBufferPointer { outPtr -> Int in
                    stream.next_out = outPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    _ = deflate(&stream, Z_FINISH)
                    return chunkSize - Int(stream.avail_out)
                }
                if produced > 0 {
                    compressed.append(outBuffer, count: produced)
                }
            } while stream.avail_out == 0

            return compressed
        }
    }
}
