import AVFoundation
import Foundation

public enum PlayerPlaybackState: Equatable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case buffering
    case ended
    case failed(String)

    public var isPlayingOrLoading: Bool {
        switch self {
        case .playing, .loading, .buffering:
            return true
        case .idle, .paused, .ended, .failed:
            return false
        }
    }

    public var errorMessage: String? {
        if case .failed(let message) = self {
            return message
        }
        return nil
    }
}

public enum PlayerAspectMode: String, Codable, Sendable, CaseIterable {
    case fit
    case fill
    case stretch

    public var displayName: String {
        switch self {
        case .fit: return "Sığdır"
        case .fill: return "19.5:9 Doldur"
        case .stretch: return "19.5:9 Uzat"
        }
    }

    public var next: PlayerAspectMode {
        switch self {
        case .fit: return .fill
        case .fill: return .stretch
        case .stretch: return .fit
        }
    }

    public var videoGravity: AVLayerVideoGravity {
        switch self {
        case .fit: return .resizeAspect
        case .fill: return .resizeAspectFill
        case .stretch: return .resize
        }
    }
}

public struct MediaTrackOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let languageCode: String?
    public let isSelected: Bool

    public init(id: String, displayName: String, languageCode: String? = nil, isSelected: Bool = false) {
        self.id = id
        self.displayName = displayName
        self.languageCode = languageCode
        self.isSelected = isSelected
    }
}

public struct PlayerSnapshot: Equatable, Sendable {
    public var state: PlayerPlaybackState
    public var currentTimeSeconds: Double
    public var durationSeconds: Double
    public var bufferedSeconds: Double
    public var playbackRate: Float
    public var isPiPActive: Bool
    public var isPiPPossible: Bool
    public var aspectMode: PlayerAspectMode
    public var audioTracks: [MediaTrackOption]
    public var subtitleTracks: [MediaTrackOption]
    public var videoWidth: Int?
    public var videoHeight: Int?
    public var estimatedFPS: Double?
    public var isLive: Bool

    public init(
        state: PlayerPlaybackState = .idle,
        currentTimeSeconds: Double = 0,
        durationSeconds: Double = 0,
        bufferedSeconds: Double = 0,
        playbackRate: Float = 1.0,
        isPiPActive: Bool = false,
        isPiPPossible: Bool = false,
        aspectMode: PlayerAspectMode = .fit,
        audioTracks: [MediaTrackOption] = [],
        subtitleTracks: [MediaTrackOption] = [],
        videoWidth: Int? = nil,
        videoHeight: Int? = nil,
        estimatedFPS: Double? = nil,
        isLive: Bool = false
    ) {
        self.state = state
        self.currentTimeSeconds = currentTimeSeconds
        self.durationSeconds = durationSeconds
        self.bufferedSeconds = bufferedSeconds
        self.playbackRate = playbackRate
        self.isPiPActive = isPiPActive
        self.isPiPPossible = isPiPPossible
        self.aspectMode = aspectMode
        self.audioTracks = audioTracks
        self.subtitleTracks = subtitleTracks
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
        self.estimatedFPS = estimatedFPS
        self.isLive = isLive
    }

    public var progressFraction: Double {
        guard !isLive, durationSeconds > 0 else { return 0 }
        return min(max(currentTimeSeconds / durationSeconds, 0), 1)
    }

    public var remainingSeconds: Double {
        guard !isLive, durationSeconds > 0 else { return 0 }
        return max(0, durationSeconds - currentTimeSeconds)
    }
}

public enum PlayerEnginePreference: String, Codable, Sendable, CaseIterable {
    case automatic
    case avPlayer
    case ksPlayer
    case externalAdapter

    public static var availableCases: [PlayerEnginePreference] {
        allCases.filter { pref in
            if pref == .ksPlayer {
                #if canImport(KSPlayer)
                return true
                #else
                return false
                #endif
            }
            return true
        }
    }

    public var displayName: String {
        switch self {
        case .automatic:
            var parts = ["AVPlayer"]
            #if canImport(KSPlayer)
            parts.append("KSPlayer")
            #endif
            #if canImport(VLCKit)
            parts.append("VLC")
            #endif
            return "Otomatik (\(parts.joined(separator: " · ")))"
        case .avPlayer: return "Yerleşik AVPlayer (HLS · MP4 · PiP)"
        case .ksPlayer: return "KSPlayer (4K / HDR / PiP)"
        case .externalAdapter: return "VLCKit (MKV · TS · AVI)"
        }
    }
}

@MainActor
public protocol PlayerEngineProtocol: AnyObject {
    var snapshot: PlayerSnapshot { get }
    var onSnapshotChange: (@MainActor (PlayerSnapshot) -> Void)? { get set }

    func load(
        url: URL,
        isLive: Bool,
        startTimeSeconds: Double,
        containerFormat: StreamContainerFormat
    )
    func play()
    func pause()
    func togglePlayPause()
    func stop()
    func seek(to seconds: Double)
    func seekBy(deltaSeconds: Double)
    func setPlaybackRate(_ rate: Float)
    func setVolume(_ volume: Float)
    func setAspectMode(_ mode: PlayerAspectMode)
    func selectAudioTrack(id: String)
    func selectSubtitleTrack(id: String?)
    func togglePictureInPicture()
    func updateNowPlayingMetadata(title: String, subtitle: String?, isLive: Bool)
}

@MainActor
public enum PlayerEngineFactory {
    /// Single isolation point to swap in KSPlayer or MobileVLCKit in future phases
    /// without touching any ViewModel or SwiftUI view.
    public static func makeEngine(preference: PlayerEnginePreference = .automatic) -> any PlayerEngineProtocol {
        HybridPlayerEngine(preference: preference)
    }
}
