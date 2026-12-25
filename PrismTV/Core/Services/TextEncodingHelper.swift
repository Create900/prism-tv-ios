import Foundation

public enum TextEncodingHelper {
    /// Decodes strict UTF-8 bytes first (stripping an optional BOM) and falls back
    /// byte-accurately to Windows-1254 (Turkish) when legacy IPTV playlists use ANSI encoding.
    public static func decodeUTF8OrWindows1254(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }

        let payload: Data
        if data.count >= 3, data[0] == 0xEF, data[1] == 0xBB, data[2] == 0xBF {
            payload = data.subdata(in: 3..<data.count)
        } else {
            payload = data
        }

        if let utf8 = String(data: payload, encoding: .utf8) {
            return utf8
        }

        return decodeWindows1254(payload)
    }

    public static func decodeWindows1254(_ data: Data) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(data.count)

        for byte in data {
            switch byte {
            case 0x00...0x7F:
                scalars.append(UnicodeScalar(byte))
            case 0x80: scalars.append("\u{20AC}") // €
            case 0x82: scalars.append("\u{201A}")
            case 0x83: scalars.append("\u{0192}")
            case 0x84: scalars.append("\u{201E}")
            case 0x85: scalars.append("\u{2026}")
            case 0x86: scalars.append("\u{2020}")
            case 0x87: scalars.append("\u{2021}")
            case 0x88: scalars.append("\u{02C6}")
            case 0x89: scalars.append("\u{2030}")
            case 0x8A: scalars.append("\u{0160}")
            case 0x8B: scalars.append("\u{2039}")
            case 0x8C: scalars.append("\u{0152}")
            case 0x91: scalars.append("\u{2018}")
            case 0x92: scalars.append("\u{2019}")
            case 0x93: scalars.append("\u{201C}")
            case 0x94: scalars.append("\u{201D}")
            case 0x95: scalars.append("\u{2022}")
            case 0x96: scalars.append("\u{2013}")
            case 0x97: scalars.append("\u{2014}")
            case 0x98: scalars.append("\u{02DC}")
            case 0x99: scalars.append("\u{2122}")
            case 0x9A: scalars.append("\u{0161}")
            case 0x9B: scalars.append("\u{203A}")
            case 0x9C: scalars.append("\u{0153}")
            case 0x9F: scalars.append("\u{0178}")
            case 0xD0: scalars.append("\u{011E}") // Ğ
            case 0xDD: scalars.append("\u{0130}") // İ
            case 0xDE: scalars.append("\u{015E}") // Ş
            case 0xF0: scalars.append("\u{011F}") // ğ
            case 0xFD: scalars.append("\u{0131}") // ı
            case 0xFE: scalars.append("\u{015F}") // ş
            case 0x81, 0x8D, 0x8E, 0x8F, 0x90, 0x9D, 0x9E:
                scalars.append("\u{FFFD}")
            default:
                // Remaining 0xA0...0xFF Windows-1254 code points match ISO-8859-1 / Unicode directly (Ç, Ö, Ü, ç, ö, ü, etc.)
                scalars.append(UnicodeScalar(byte))
            }
        }

        return String(scalars)
    }
}
