import AVFoundation
import Foundation
#if os(iOS)
import MediaPlayer
import UIKit
#endif
#if os(iOS) && canImport(KSPlayer)
import KSPlayer
#endif

public enum KSPlayerAvailability {
    public static var isLinked: Bool {
        #if os(iOS) && canImport(KSPlayer)
        return true
        #else
        return false
        #endif
    }
}

#if os(iOS) && canImport(KSPlayer)
@MainActor
public final class KSPlayerAdapter: NSObject, PlayerEngineProtocol {
    private var playerLayer: KSPlayerLayer?
    private weak var containerView: UIView?

    private var pendingStartTimeSeconds: Double = 0
    private var didApplyInitialSeek = false
    private var didApplyPreferredTracks = false
    private var nowPlayingTitle: String = "PrismTV"
    private var nowPlayingSubtitle: String?
    private var lastNowPlayingSyncTime: TimeInterval = 0

    public private(set) var snapshot = PlayerSnapshot() {
        didSet {
            onSnapshotChange?(snapshot)
        }
    }

    public var onSnapshotChange: (@MainActor (PlayerSnapshot) -> Void)?

    public override init() {
        super.init()
    }

    public func attachDrawable(_ view: UIView?) {
        if containerView !== view {
            playerLayer?.playerView?.removeFromSuperview()
            containerView = view
        }
        guard let view, let playerView = playerLayer?.playerView else { return }
        if playerView.superview !== view {
            playerView.removeFromSuperview()
            playerView.frame = view.bounds
            playerView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(playerView)
        }
    }

    public func load(
        url: URL,
        isLive: Bool,
        startTimeSeconds: Double = 0,
        containerFormat: StreamContainerFormat = .other
    ) {
        stop()
        pendingStartTimeSeconds = isLive ? 0 : max(0, startTimeSeconds)
        didApplyInitialSeek = false
        didApplyPreferredTracks = false
        lastNowPlayingSyncTime = 0

        snapshot = PlayerSnapshot(
            state: .loading,
            currentTimeSeconds: pendingStartTimeSeconds,
            playbackRate: isLive ? 1.0 : snapshot.playbackRate,
            isPiPActive: false,
            isPiPPossible: AVPictureInPictureController.isPictureInPictureSupported(),
            aspectMode: snapshot.aspectMode,
            isLive: isLive
        )

        let options = KSOptions()
        let hwDecodeObj = UserDefaults.standard.object(forKey: "prism_hw_decode")
        let useHW = (hwDecodeObj as? Bool) ?? true
        options.userAgent = NetworkConfig.userAgent
        options.isAutoPlay = true
        options.isSecondOpen = true
        options.hardwareDecode = useHW
        options.asynchronousDecompression = true
        options.display = .plane
        options.canStartPictureInPictureAutomaticallyFromInline = true

        let layer = KSPlayerLayer(url: url, options: options, delegate: self)
        self.playerLayer = layer
        if let containerView, let playerView = layer.playerView {
            playerView.frame = containerView.bounds
            playerView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            containerView.addSubview(playerView)
        }
        applyAspectMode(snapshot.aspectMode)
        layer.play()
        refreshNowPlayingInfo()
    }

    public func play() {
        playerLayer?.play()
        snapshot.state = .playing
        refreshNowPlayingInfo()
    }

    public func pause() {
        playerLayer?.pause()
        snapshot.state = .paused
        refreshNowPlayingInfo()
    }

    public func togglePlayPause() {
        if snapshot.state == .playing {
            pause()
        } else {
            play()
        }
    }

    public func stop() {
        playerLayer?.pause()
        playerLayer?.playerView?.removeFromSuperview()
        playerLayer = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        snapshot = PlayerSnapshot(aspectMode: snapshot.aspectMode)
    }

    public func seek(to seconds: Double) {
        guard !snapshot.isLive else { return }
        let clamped = max(0, seconds)
        playerLayer?.seek(time: clamped, autoPlay: true) { _ in }
        snapshot.currentTimeSeconds = clamped
        refreshNowPlayingInfo()
    }

    public func seekBy(deltaSeconds: Double) {
        seek(to: snapshot.currentTimeSeconds + deltaSeconds)
    }

    public func setPlaybackRate(_ rate: Float) {
        guard !snapshot.isLive else { return }
        let clamped = min(max(rate, 0.5), 2.0)
        playerLayer?.player.playbackRate = clamped
        snapshot.playbackRate = clamped
        refreshNowPlayingInfo()
    }

    public func setVolume(_ volume: Float) {
        let clamped = min(max(volume, 0), 1)
        playerLayer?.player.playbackVolume = clamped
    }

    public func setAspectMode(_ mode: PlayerAspectMode) {
        snapshot.aspectMode = mode
        applyAspectMode(mode)
    }

    public func selectAudioTrack(id: String) {
        guard let tracks = playerLayer?.player.tracks(mediaType: .audio),
              let match = tracks.first(where: { "\($0.trackID)" == id }) else {
            return
        }
        playerLayer?.player.select(track: match)
        refreshTracks()
    }

    public func selectSubtitleTrack(id: String?) {
        guard let tracks = playerLayer?.player.tracks(mediaType: .subtitle) else { return }
        if let id, let match = tracks.first(where: { "\($0.trackID)" == id }) {
            playerLayer?.player.select(track: match)
        } else {
            for track in tracks where track.isEnabled {
                track.isEnabled = false
            }
        }
        refreshTracks()
    }

    public func togglePictureInPicture() {
        guard let playerLayer else { return }
        if playerLayer.isPipActive {
            playerLayer.player.pipController?.stopPictureInPicture()
        } else {
            playerLayer.player.pipController?.startPictureInPicture()
        }
        snapshot.isPiPActive = playerLayer.isPipActive
    }

    public func updateNowPlayingMetadata(title: String, subtitle: String?, isLive: Bool) {
        nowPlayingTitle = title
        nowPlayingSubtitle = subtitle
        snapshot.isLive = isLive
        refreshNowPlayingInfo()
    }

    private func applyAspectMode(_ mode: PlayerAspectMode) {
        switch mode {
        case .fit:
            playerLayer?.player.contentMode = .scaleAspectFit
        case .fill:
            playerLayer?.player.contentMode = .scaleAspectFill
        case .stretch:
            playerLayer?.player.contentMode = .scaleToFill
        }
    }

    private func refreshTracks() {
        guard let player = playerLayer?.player else { return }
        snapshot.audioTracks = player.tracks(mediaType: .audio).map { track in
            MediaTrackOption(
                id: "\(track.trackID)",
                displayName: track.name,
                languageCode: track.language,
                isSelected: track.isEnabled
            )
        }
        snapshot.subtitleTracks = player.tracks(mediaType: .subtitle).map { track in
            MediaTrackOption(
                id: "\(track.trackID)",
                displayName: track.name,
                languageCode: track.language,
                isSelected: track.isEnabled
            )
        }
    }

    private func applyPreferredTrackLanguage() {
        let pref = UserDefaults.standard.string(forKey: "prism_preferred_lang") ?? "Türkçe"
        let matchTokens: [String]
        switch pref {
        case "Türkçe":
            matchTokens = ["tr", "tur", "türk", "turk"]
        case "İngilizce":
            matchTokens = ["en", "eng", "ingiliz", "english"]
        default:
            return
        }

        if let audioMatch = snapshot.audioTracks.first(where: { track in
            let lang = (track.languageCode ?? "").lowercased()
            let name = track.displayName.lowercased()
            return matchTokens.contains { lang.hasPrefix($0) || name.contains($0) }
        }) {
            selectAudioTrack(id: audioMatch.id)
        }

        if let subMatch = snapshot.subtitleTracks.first(where: { track in
            let lang = (track.languageCode ?? "").lowercased()
            let name = track.displayName.lowercased()
            return matchTokens.contains { lang.hasPrefix($0) || name.contains($0) }
        }) {
            selectSubtitleTrack(id: subMatch.id)
        }
    }

    private func refreshNowPlayingInfo() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: nowPlayingTitle,
            MPNowPlayingInfoPropertyIsLiveStream: snapshot.isLive,
            MPNowPlayingInfoPropertyPlaybackRate: (snapshot.state == .playing ? snapshot.playbackRate : 0.0)
        ]
        if let subtitle = nowPlayingSubtitle, !subtitle.isEmpty {
            info[MPMediaItemPropertyArtist] = subtitle
        }
        if !snapshot.isLive && snapshot.durationSeconds > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = snapshot.durationSeconds
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = snapshot.currentTimeSeconds
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

extension KSPlayerAdapter: KSPlayerLayerDelegate {
    public nonisolated func player(layer: KSPlayerLayer, state: KSPlayerState) {
        Task { @MainActor [weak self] in
            guard let self, self.playerLayer === layer else { return }
            switch state {
            case .initialized, .preparing, .buffering:
                self.snapshot.state = .buffering
            case .readyToPlay:
                self.applyAspectMode(self.snapshot.aspectMode)
                if !self.didApplyInitialSeek && self.pendingStartTimeSeconds > 1 && !self.snapshot.isLive {
                    self.didApplyInitialSeek = true
                    self.seek(to: self.pendingStartTimeSeconds)
                }
                self.refreshTracks()
                if !self.didApplyPreferredTracks {
                    self.didApplyPreferredTracks = true
                    self.applyPreferredTrackLanguage()
                }
                let natural = layer.player.naturalSize
                if natural.width > 0 && natural.height > 0 {
                    self.snapshot.videoWidth = Int(natural.width)
                    self.snapshot.videoHeight = Int(natural.height)
                }
                self.snapshot.isPiPPossible = AVPictureInPictureController.isPictureInPictureSupported()
                self.snapshot.state = .playing
                self.refreshNowPlayingInfo()
            case .bufferFinished:
                self.snapshot.state = .playing
                self.refreshNowPlayingInfo()
            case .paused:
                self.snapshot.state = .paused
                self.refreshNowPlayingInfo()
            case .playedToTheEnd:
                self.snapshot.state = .ended
                self.refreshNowPlayingInfo()
            case .error:
                self.snapshot.state = .failed("KSPlayer akışı oynatılamadı.")
            @unknown default:
                break
            }
        }
    }

    public nonisolated func player(layer: KSPlayerLayer, currentTime: TimeInterval, totalTime: TimeInterval) {
        Task { @MainActor [weak self] in
            guard let self, self.playerLayer === layer else { return }
            if currentTime.isFinite && currentTime >= 0 {
                self.snapshot.currentTimeSeconds = currentTime
            }
            if totalTime.isFinite && totalTime > 0 {
                self.snapshot.durationSeconds = totalTime
            }
            self.snapshot.isPiPActive = layer.isPipActive
            let now = Date().timeIntervalSinceReferenceDate
            if now - self.lastNowPlayingSyncTime >= 5.0 {
                self.lastNowPlayingSyncTime = now
                self.refreshNowPlayingInfo()
            }
        }
    }

    public nonisolated func player(layer: KSPlayerLayer, finish error: Error?) {
        guard let error else { return }
        let message = error.localizedDescription
        Task { @MainActor [weak self] in
            guard let self, self.playerLayer === layer else { return }
            self.snapshot.state = .failed(message)
        }
    }

    public nonisolated func player(layer: KSPlayerLayer, bufferedCount: Int, consumeTime: TimeInterval) {
        // KSPlayer reports buffering telemetry through state transitions.
        _ = (layer, bufferedCount, consumeTime)
    }
}
#endif
