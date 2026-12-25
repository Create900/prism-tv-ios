import Foundation

public enum UserAgentPreset: String, CaseIterable, Identifiable, Sendable {
    case prism = "PrismTV/1.0 iOS"
    case vlc = "VLC/3.0.20"
    case ffmpeg = "Lavf/60.3.100"
    case custom = "Özel"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .prism: return "PrismTV Varsayılan"
        case .vlc: return "VLC Media Player"
        case .ffmpeg: return "FFmpeg (Lavf)"
        case .custom: return "Özel User-Agent"
        }
    }
}

public enum NetworkConfig {
    public static let userAgentDefaultsKey = "prism_custom_user_agent"
    public static let presetDefaultsKey = "prism_user_agent_preset"
    public static let defaultUserAgent = UserAgentPreset.prism.rawValue

    public static var currentPreset: UserAgentPreset {
        if let raw = UserDefaults.standard.string(forKey: presetDefaultsKey),
           let preset = UserAgentPreset(rawValue: raw) {
            return preset
        }
        let stored = rawStoredUserAgent
        if let matched = UserAgentPreset.allCases.first(where: { $0 != .custom && $0.rawValue == stored }) {
            return matched
        }
        return stored.isEmpty ? .prism : .custom
    }

    public static var rawStoredUserAgent: String {
        UserDefaults.standard.string(forKey: userAgentDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    public static var userAgent: String {
        let stored = rawStoredUserAgent
        if !stored.isEmpty {
            return stored
        }
        let preset = currentPreset
        return preset == .custom ? defaultUserAgent : preset.rawValue
    }

    public static func setPreset(_ preset: UserAgentPreset, customValue: String? = nil) {
        UserDefaults.standard.set(preset.rawValue, forKey: presetDefaultsKey)
        if preset == .custom {
            let trimmed = (customValue ?? rawStoredUserAgent).trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(trimmed, forKey: userAgentDefaultsKey)
        } else {
            UserDefaults.standard.set(preset.rawValue, forKey: userAgentDefaultsKey)
        }
    }

    public static func setCustomUserAgent(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(UserAgentPreset.custom.rawValue, forKey: presetDefaultsKey)
        UserDefaults.standard.set(trimmed, forKey: userAgentDefaultsKey)
    }
}
