import AVFoundation
import AVKit
import Foundation
#if os(iOS)
import MediaPlayer
#endif

@MainActor
public final class AVPlayerEngine: NSObject, PlayerEngineProtocol {
    public private(set) var snapshot = PlayerSnapshot() {
        didSet {
            onSnapshotChange?(snapshot)
        }
    }

    public var onSnapshotChange: (@MainActor (PlayerSnapshot) -> Void)?

    public let player: AVPlayer
    private weak var playerLayer: AVPlayerLayer?
    private var pipController: AVPictureInPictureController?

    private var timeObserverToken: Any?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?

    private var activeContainerFormat: StreamContainerFormat = .other
    private var pendingStartTimeSeconds: Double = 0
    private var didApplyInitialSeek = false
    private var didApplyPreferredTracks = false

    private var nowPlayingTitle: String = "PrismTV"
    private var nowPlayingSubtitle: String?
    private let audioSessionManager = AudioSessionManager()

    public override init() {
        self.player = AVPlayer()
        self.player.automaticallyWaitsToMinimizeStalling = true
        super.init()
        audioSessionManager.onPause = { [weak self] in
            guard let self, self.player.currentItem != nil, self.snapshot.state == .playing else { return }
            self.pause()
        }
        audioSessionManager.onResume = { [weak self] in
            guard let self, self.player.currentItem != nil, self.snapshot.state == .paused else { return }
            self.play()
        }
        configureAudioSession()
        audioSessionManager.startObserving()
        observePlayerTimeControl()
        configureRemoteCommands()
    }

    deinit {
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        itemStatusObservation?.invalidate()
        timeControlObservation?.invalidate()
    }

    public func attachPlayerLayer(_ layer: AVPlayerLayer) {
        self.playerLayer = layer
        layer.player = player
        layer.videoGravity = snapshot.aspectMode.videoGravity
        setupPictureInPictureIfSupported(for: layer)
    }

    // MARK: - PlayerEngineProtocol

    public func load(
        url: URL,
        isLive: Bool,
        startTimeSeconds: Double = 0,
        containerFormat: StreamContainerFormat = .other
    ) {
        clearCurrentItemObservers()
        activeContainerFormat = containerFormat
        pendingStartTimeSeconds = isLive ? 0 : max(0, startTimeSeconds)
        didApplyInitialSeek = false
        didApplyPreferredTracks = false

        snapshot = PlayerSnapshot(
            state: .loading,
            currentTimeSeconds: pendingStartTimeSeconds,
            playbackRate: isLive ? 1.0 : snapshot.playbackRate,
            isPiPActive: false,
            isPiPPossible: pipController?.isPictureInPicturePossible ?? false,
            aspectMode: snapshot.aspectMode,
            isLive: isLive
        )

        let headers = ["User-Agent": NetworkConfig.userAgent]
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = isLive ? 4.0 : 12.0

        configureAudioSession()
        observePlayerItem(item)
        player.replaceCurrentItem(with: item)
        player.play()
        if !isLive && snapshot.playbackRate != 1.0 {
            player.rate = snapshot.playbackRate
        }
        refreshNowPlayingInfo()
    }

    public func play() {
        player.play()
        if !snapshot.isLive && snapshot.playbackRate != 1.0 {
            player.rate = snapshot.playbackRate
        }
        snapshot.state = .playing
        refreshNowPlayingInfo()
    }

    public func pause() {
        player.pause()
        snapshot.state = .paused
        refreshNowPlayingInfo()
    }

    public func togglePlayPause() {
        if snapshot.state == .playing || player.timeControlStatus == .playing {
            pause()
        } else {
            play()
        }
    }

    public func stop() {
        clearCurrentItemObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        snapshot = PlayerSnapshot(aspectMode: snapshot.aspectMode)
        #if os(iOS)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #endif
    }

    public func seek(to seconds: Double) {
        guard !snapshot.isLive else { return }
        let upper = snapshot.durationSeconds > 0 ? snapshot.durationSeconds : seconds
        let clamped = min(max(0, seconds), upper)
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            guard finished else { return }
            Task { @MainActor [weak self] in
                self?.snapshot.currentTimeSeconds = clamped
                self?.refreshNowPlayingInfo()
            }
        }
    }

    public func seekBy(deltaSeconds: Double) {
        seek(to: snapshot.currentTimeSeconds + deltaSeconds)
    }

    public func setPlaybackRate(_ rate: Float) {
        guard !snapshot.isLive else {
            snapshot.playbackRate = 1.0
            return
        }
        let clamped = min(max(rate, 0.5), 2.0)
        snapshot.playbackRate = clamped
        if player.timeControlStatus == .playing {
            player.rate = clamped
        }
        refreshNowPlayingInfo()
    }

    public func setVolume(_ volume: Float) {
        player.volume = min(max(volume, 0), 1)
    }

    public func setAspectMode(_ mode: PlayerAspectMode) {
        snapshot.aspectMode = mode
        playerLayer?.videoGravity = mode.videoGravity
    }

    public func selectAudioTrack(id: String) {
        guard let item = player.currentItem,
              let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible),
              let option = group.options.first(where: { Self.optionID($0) == id }) else {
            return
        }
        didApplyPreferredTracks = true
        item.select(option, in: group)
        refreshMediaTracks()
    }

    public func selectSubtitleTrack(id: String?) {
        guard let item = player.currentItem,
              let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) else {
            return
        }
        didApplyPreferredTracks = true
        if let id, let option = group.options.first(where: { Self.optionID($0) == id }) {
            item.select(option, in: group)
        } else {
            item.select(nil, in: group)
        }
        refreshMediaTracks()
    }

    public func togglePictureInPicture() {
        guard let pipController else { return }
        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        } else if pipController.isPictureInPicturePossible {
            pipController.startPictureInPicture()
        }
    }

    public func updateNowPlayingMetadata(title: String, subtitle: String?, isLive: Bool) {
        nowPlayingTitle = title
        nowPlayingSubtitle = subtitle
        snapshot.isLive = isLive
        refreshNowPlayingInfo()
    }

    // MARK: - Private Setup & Observations

    private func configureAudioSession() {
        audioSessionManager.configureAndActivate()
    }

    private func configureRemoteCommands() {
        #if os(iOS)
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [10]

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.togglePlayPause() }
            return .success
        }
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.seekBy(deltaSeconds: 10) }
            return .success
        }
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.seekBy(deltaSeconds: -10) }
            return .success
        }
        #endif
    }

    private func refreshNowPlayingInfo() {
        #if os(iOS)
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
        #endif
    }

    private func setupPictureInPictureIfSupported(for layer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            snapshot.isPiPPossible = false
            return
        }
        let controller = AVPictureInPictureController(playerLayer: layer)
        controller?.delegate = self
        self.pipController = controller
        snapshot.isPiPPossible = controller?.isPictureInPicturePossible ?? false
    }

    private func observePlayerTimeControl() {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { player, _ in
            let control = player.timeControlStatus
            let itemFailed = (player.currentItem?.status == .failed)
            Task { @MainActor [weak self] in
                guard let self, !itemFailed else { return }
                switch control {
                case .playing:
                    self.snapshot.state = .playing
                    self.refreshNowPlayingInfo()
                case .paused:
                    if self.snapshot.state != .ended && self.snapshot.state != .idle {
                        self.snapshot.state = .paused
                        self.refreshNowPlayingInfo()
                    }
                case .waitingToPlayAtSpecifiedRate:
                    if self.snapshot.state != .idle {
                        self.snapshot.state = .buffering
                    }
                @unknown default:
                    break
                }
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            let secs = CMTimeGetSeconds(time)
            Task { @MainActor [weak self] in
                self?.handlePeriodicTick(secs)
            }
        }
    }

    private func observePlayerItem(_ item: AVPlayerItem) {
        itemStatusObservation = item.observe(\.status, options: [.new]) { observedItem, _ in
            let status = observedItem.status
            let errText = observedItem.error?.localizedDescription
            let durationSecs = CMTimeGetSeconds(observedItem.duration)
            Task { @MainActor [weak self] in
                self?.handleItemStatusChange(status: status, errorText: errText, durationSeconds: durationSecs)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.snapshot.state = .ended
                self?.refreshNowPlayingInfo()
            }
        }
    }

    private func clearCurrentItemObservers() {
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }

    private func handleItemStatusChange(
        status: AVPlayerItem.Status,
        errorText: String?,
        durationSeconds: Double
    ) {
        switch status {
        case .readyToPlay:
            if durationSeconds.isFinite && durationSeconds > 0 {
                snapshot.durationSeconds = durationSeconds
            }
            if !didApplyInitialSeek && pendingStartTimeSeconds > 1 && !snapshot.isLive {
                didApplyInitialSeek = true
                seek(to: pendingStartTimeSeconds)
            }
            refreshMediaTracks()
            extractVideoMetadata()
            snapshot.isPiPPossible = pipController?.isPictureInPicturePossible ?? false
            refreshNowPlayingInfo()
        case .failed:
            let message: String
            if activeContainerFormat.requiresExternalDecoder {
                message = "Bu \(activeContainerFormat.displayBadge) akışı yerleşik AVPlayer ile açılamadı. MKV/TS/AVI için Xcode projesine resmi VideoLAN VLCKit paketini (https://github.com/videolan/vlckit.git) eklediğinizde HybridPlayerEngine otomatik devreye girer."
            } else {
                message = errorText ?? "Yayın bağlantısı açılamadı."
            }
            snapshot.state = .failed(message)
        case .unknown:
            break
        @unknown default:
            break
        }
    }

    private func handlePeriodicTick(_ currentSeconds: Double) {
        guard currentSeconds.isFinite else { return }
        snapshot.currentTimeSeconds = max(0, currentSeconds)

        if let item = player.currentItem {
            let duration = CMTimeGetSeconds(item.duration)
            if duration.isFinite && duration > 0 {
                snapshot.durationSeconds = duration
            }
            if let range = item.loadedTimeRanges.first?.timeRangeValue {
                let bufferedEnd = CMTimeGetSeconds(range.start) + CMTimeGetSeconds(range.duration)
                if bufferedEnd.isFinite {
                    snapshot.bufferedSeconds = max(0, bufferedEnd)
                }
            }
        }
        snapshot.isPiPPossible = pipController?.isPictureInPicturePossible ?? false
    }

    private func refreshMediaTracks() {
        guard let item = player.currentItem else { return }

        if !didApplyPreferredTracks {
            didApplyPreferredTracks = true
            applyPreferredTrackLanguage(on: item)
        }

        let selection = item.currentMediaSelection

        if let audioGroup = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible) {
            let selectedAudio = selection.selectedMediaOption(in: audioGroup)
            snapshot.audioTracks = audioGroup.options.map { opt in
                MediaTrackOption(
                    id: Self.optionID(opt),
                    displayName: opt.displayName,
                    languageCode: opt.locale?.identifier,
                    isSelected: opt == selectedAudio
                )
            }
        } else {
            snapshot.audioTracks = []
        }

        if let subtitleGroup = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) {
            let selectedSub = selection.selectedMediaOption(in: subtitleGroup)
            snapshot.subtitleTracks = subtitleGroup.options.map { opt in
                MediaTrackOption(
                    id: Self.optionID(opt),
                    displayName: opt.displayName,
                    languageCode: opt.locale?.identifier,
                    isSelected: opt == selectedSub
                )
            }
        } else {
            snapshot.subtitleTracks = []
        }
    }

    private func applyPreferredTrackLanguage(on item: AVPlayerItem) {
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

        if let audioGroup = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible),
           let audioMatch = Self.matchingOption(in: audioGroup.options, tokens: matchTokens) {
            item.select(audioMatch, in: audioGroup)
        }
        if let subGroup = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible),
           let subMatch = Self.matchingOption(in: subGroup.options, tokens: matchTokens) {
            item.select(subMatch, in: subGroup)
        }
    }

    private static func matchingOption(in options: [AVMediaSelectionOption], tokens: [String]) -> AVMediaSelectionOption? {
        options.first { option in
            let lang = option.locale?.identifier.lowercased() ?? ""
            let name = option.displayName.lowercased()
            return tokens.contains { lang.hasPrefix($0) || name.contains($0) }
        }
    }

    private func extractVideoMetadata() {
        guard let asset = player.currentItem?.asset else { return }
        Task { [weak self] in
            let metrics = await Self.loadVideoTrackMetrics(asset: asset)
            guard let self else { return }
            if let size = metrics.size {
                self.snapshot.videoWidth = Int(abs(size.width))
                self.snapshot.videoHeight = Int(abs(size.height))
            }
            if let fps = metrics.fps, fps > 0 {
                self.snapshot.estimatedFPS = Double(fps).rounded()
            }
        }
    }

    private nonisolated static func loadVideoTrackMetrics(asset: AVAsset) async -> (size: CGSize?, fps: Float?) {
        guard let track = try? await asset.loadTracks(withMediaType: .video).first else {
            return (nil, nil)
        }
        let size = try? await track.load(.naturalSize)
        let fps = try? await track.load(.nominalFrameRate)
        return (size, fps)
    }

    private static func optionID(_ option: AVMediaSelectionOption) -> String {
        let lang = option.locale?.identifier ?? "und"
        return "\(lang)::\(option.displayName)"
    }
}

extension AVPlayerEngine: AVPictureInPictureControllerDelegate {
    public nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor [weak self] in
            self?.snapshot.isPiPActive = true
        }
    }

    public nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor [weak self] in
            self?.snapshot.isPiPActive = false
        }
    }
}
