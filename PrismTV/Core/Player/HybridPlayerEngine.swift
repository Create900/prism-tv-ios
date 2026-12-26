import AVFoundation
import Foundation
#if os(iOS)
import MediaPlayer
import UIKit
#endif
#if canImport(VLCKit)
import VLCKit
#endif

public enum ActivePlayerBackend: String, Sendable {
    case avPlayer = "AVPlayer"
    case ksPlayer = "KSPlayer"
    case vlcKit = "VLCKit"
}

@MainActor
public final class HybridPlayerEngine: NSObject, PlayerEngineProtocol {
    public static var isVLCLinked: Bool {
        #if canImport(VLCKit)
        return true
        #else
        return false
        #endif
    }

    public static var isKSPlayerLinked: Bool {
        KSPlayerAvailability.isLinked
    }

    private static let failoverMemoryDefaultsKey = "prism_engine_failover_memory"
    private static let failoverMemoryTimestampKey = "prism_engine_failover_memory_ts"
    private static let failoverMemoryTTLSeconds: TimeInterval = 7 * 86_400

    public static func clearFailoverMemory() {
        UserDefaults.standard.removeObject(forKey: failoverMemoryDefaultsKey)
        UserDefaults.standard.removeObject(forKey: failoverMemoryTimestampKey)
    }

    public let avEngine = AVPlayerEngine(ownsAudioSession: false)
    #if os(iOS) && canImport(KSPlayer)
    private let ksAdapter = KSPlayerAdapter()
    #endif
    #if os(iOS) && canImport(VLCKit)
    private let vlcAdapter = VLCPlayerAdapter()
    #endif
    private let audioSessionManager = AudioSessionManager()

    private var preference: PlayerEnginePreference
    public private(set) var activeBackend: ActivePlayerBackend = .avPlayer
    public var onBackendSwitch: (@MainActor () -> Void)?

    #if os(iOS)
    private weak var attachedPlayerLayer: AVPlayerLayer?
    private weak var attachedVLCSurface: UIView?
    private weak var attachedKSSurface: UIView?
    private var lastAttachedBackend: ActivePlayerBackend?
    #endif

    private var failoverQueue: [ActivePlayerBackend] = [.avPlayer]
    private var currentFailoverIndex: Int = 0
    private var failReasons: [String] = []
    private var currentMemoryKey: String?
    private var lastLoadURL: URL?
    private var lastIsLive: Bool = false
    private var lastStartTimeSeconds: Double = 0
    private var latestObservedTimeSeconds: Double = 0
    private var lastContainerFormat: StreamContainerFormat = .other
    private var lastMetadata: (title: String, subtitle: String?, isLive: Bool)?
    private var desiredAspectMode: PlayerAspectMode = .fit
    private var desiredPlaybackRate: Float = 1.0
    private var isPerformingFailoverTransition: Bool = false

    public var onSnapshotChange: (@MainActor (PlayerSnapshot) -> Void)?

    public var snapshot: PlayerSnapshot {
        activeEngine.snapshot
    }

    public var isUsingExternalDecoder: Bool {
        activeBackend != .avPlayer
    }

    public init(preference: PlayerEnginePreference = .automatic) {
        self.preference = preference
        super.init()

        audioSessionManager.onPause = { [weak self] in
            guard let self, self.snapshot.state == .playing else { return }
            self.pause()
        }
        audioSessionManager.onResume = { [weak self] in
            guard let self, self.snapshot.state == .paused else { return }
            self.play()
        }
        audioSessionManager.startObserving()
        configureRemoteCommands()

        avEngine.onSnapshotChange = { [weak self] newSnap in
            self?.handleBackendSnapshot(newSnap, from: .avPlayer)
        }

        #if os(iOS) && canImport(KSPlayer)
        ksAdapter.onSnapshotChange = { [weak self] newSnap in
            self?.handleBackendSnapshot(newSnap, from: .ksPlayer)
        }
        #endif

        #if os(iOS) && canImport(VLCKit)
        vlcAdapter.onSnapshotChange = { [weak self] newSnap in
            self?.handleBackendSnapshot(newSnap, from: .vlcKit)
        }
        #endif
    }

    #if os(iOS)
    public func attach(playerLayer: AVPlayerLayer, vlcSurfaceView: UIView, ksSurfaceView: UIView? = nil) {
        let sameSurfaces = (attachedPlayerLayer === playerLayer)
            && (attachedVLCSurface === vlcSurfaceView)
            && (attachedKSSurface === ksSurfaceView)
        if sameSurfaces && lastAttachedBackend == activeBackend {
            return
        }
        attachedPlayerLayer = playerLayer
        attachedVLCSurface = vlcSurfaceView
        attachedKSSurface = ksSurfaceView
        syncAttachedSurfaces()
    }

    private func syncAttachedSurfaces() {
        attachedVLCSurface?.isHidden = (activeBackend != .vlcKit)
        attachedKSSurface?.isHidden = (activeBackend != .ksPlayer)

        switch activeBackend {
        case .avPlayer:
            #if canImport(VLCKit)
            vlcAdapter.attachDrawable(nil)
            #endif
            #if canImport(KSPlayer)
            ksAdapter.attachDrawable(nil)
            #endif
            if let attachedPlayerLayer {
                avEngine.attachPlayerLayer(attachedPlayerLayer)
            }
        case .ksPlayer:
            attachedPlayerLayer?.player = nil
            #if canImport(VLCKit)
            vlcAdapter.attachDrawable(nil)
            #endif
            #if canImport(KSPlayer)
            ksAdapter.attachDrawable(attachedKSSurface)
            #endif
        case .vlcKit:
            attachedPlayerLayer?.player = nil
            #if canImport(KSPlayer)
            ksAdapter.attachDrawable(nil)
            #endif
            #if canImport(VLCKit)
            vlcAdapter.attachDrawable(attachedVLCSurface)
            #endif
        }

        if attachedPlayerLayer != nil || attachedVLCSurface != nil || attachedKSSurface != nil {
            lastAttachedBackend = activeBackend
        } else {
            lastAttachedBackend = nil
        }
    }
    #endif

    private func configureRemoteCommands() {
        #if os(iOS)
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)
        center.skipForwardCommand.removeTarget(nil)
        center.skipBackwardCommand.removeTarget(nil)

        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [10]

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.activeEngine.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.activeEngine.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.activeEngine.togglePlayPause() }
            return .success
        }
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.activeEngine.seekBy(deltaSeconds: 10) }
            return .success
        }
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.activeEngine.seekBy(deltaSeconds: -10) }
            return .success
        }
        #endif
    }

    public func load(
        url: URL,
        isLive: Bool,
        startTimeSeconds: Double,
        containerFormat: StreamContainerFormat
    ) {
        if let stored = UserDefaults.standard.string(forKey: "prism_engine_pref"),
           let resolvedPref = PlayerEnginePreference(rawValue: stored) {
            preference = resolvedPref
        }

        lastLoadURL = url
        lastIsLive = isLive
        lastStartTimeSeconds = startTimeSeconds
        latestObservedTimeSeconds = startTimeSeconds
        lastContainerFormat = containerFormat
        failReasons = []

        let isLocalMovpkg = url.isFileURL && url.pathExtension.lowercased() == "movpkg"
        if isLocalMovpkg {
            currentMemoryKey = nil
            failoverQueue = [.avPlayer]
        } else {
            let memKey = "\(url.host ?? "local")|\(containerFormat.rawValue)"
            currentMemoryKey = memKey
            failoverQueue = buildFailoverQueue(memoryKey: memKey, containerFormat: containerFormat)
        }
        currentFailoverIndex = 0
        activeBackend = failoverQueue.first ?? .avPlayer

        audioSessionManager.configureAndActivate()
        startCurrentBackend(url: url, isLive: isLive, startTimeSeconds: startTimeSeconds, containerFormat: containerFormat)
    }

    public func play() {
        activeEngine.play()
    }

    public func pause() {
        activeEngine.pause()
    }

    public func togglePlayPause() {
        activeEngine.togglePlayPause()
    }

    public func stop() {
        isPerformingFailoverTransition = true
        avEngine.stop()
        #if os(iOS) && canImport(KSPlayer)
        ksAdapter.stop()
        #endif
        #if os(iOS) && canImport(VLCKit)
        vlcAdapter.stop()
        #endif
        isPerformingFailoverTransition = false
        failReasons = []
        lastLoadURL = nil
        onSnapshotChange?(PlayerSnapshot(aspectMode: desiredAspectMode))
    }

    public func seek(to seconds: Double) {
        if seconds.isFinite && seconds >= 0 {
            latestObservedTimeSeconds = seconds
        }
        activeEngine.seek(to: seconds)
    }

    public func seekBy(deltaSeconds: Double) {
        let base = max(0, snapshot.currentTimeSeconds)
        latestObservedTimeSeconds = max(0, base + deltaSeconds)
        activeEngine.seekBy(deltaSeconds: deltaSeconds)
    }

    public func setPlaybackRate(_ rate: Float) {
        desiredPlaybackRate = rate
        activeEngine.setPlaybackRate(rate)
    }

    public func setVolume(_ volume: Float) {
        activeEngine.setVolume(volume)
    }

    public func setAspectMode(_ mode: PlayerAspectMode) {
        desiredAspectMode = mode
        activeEngine.setAspectMode(mode)
    }

    public func reapplyAspectMode() {
        activeEngine.setAspectMode(desiredAspectMode)
    }

    public func selectAudioTrack(id: String) {
        activeEngine.selectAudioTrack(id: id)
    }

    public func selectSubtitleTrack(id: String?) {
        activeEngine.selectSubtitleTrack(id: id)
    }

    public func togglePictureInPicture() {
        activeEngine.togglePictureInPicture()
    }

    public func updateNowPlayingMetadata(title: String, subtitle: String?, isLive: Bool) {
        lastMetadata = (title, subtitle, isLive)
        activeEngine.updateNowPlayingMetadata(title: title, subtitle: subtitle, isLive: isLive)
    }

    private var activeEngine: any PlayerEngineProtocol {
        switch activeBackend {
        case .avPlayer:
            return avEngine
        case .ksPlayer:
            #if os(iOS) && canImport(KSPlayer)
            return ksAdapter
            #else
            return avEngine
            #endif
        case .vlcKit:
            #if os(iOS) && canImport(VLCKit)
            return vlcAdapter
            #else
            return avEngine
            #endif
        }
    }

    private func isBackendLinked(_ backend: ActivePlayerBackend) -> Bool {
        switch backend {
        case .avPlayer: return true
        case .ksPlayer: return Self.isKSPlayerLinked
        case .vlcKit: return Self.isVLCLinked
        }
    }

    private func buildFailoverQueue(
        memoryKey: String,
        containerFormat: StreamContainerFormat
    ) -> [ActivePlayerBackend] {
        var order: [ActivePlayerBackend]
        switch preference {
        case .avPlayer:
            order = [.avPlayer, .ksPlayer, .vlcKit]
        case .ksPlayer:
            order = [.ksPlayer, .vlcKit, .avPlayer]
        case .externalAdapter:
            order = [.vlcKit, .ksPlayer, .avPlayer]
        case .automatic:
            order = containerFormat.requiresExternalDecoder
                ? [.ksPlayer, .vlcKit, .avPlayer]
                : [.avPlayer, .ksPlayer, .vlcKit]

            let nowTS = Date().timeIntervalSince1970
            if let dict = UserDefaults.standard.dictionary(forKey: Self.failoverMemoryDefaultsKey) as? [String: String],
               let raw = dict[memoryKey],
               let remembered = ActivePlayerBackend(rawValue: raw) {
                let tsDict = (UserDefaults.standard.dictionary(forKey: Self.failoverMemoryTimestampKey) as? [String: Double]) ?? [:]
                let recordedTS = tsDict[memoryKey] ?? 0
                if (recordedTS == 0 || (nowTS - recordedTS) <= Self.failoverMemoryTTLSeconds),
                   let idx = order.firstIndex(of: remembered) {
                    order.remove(at: idx)
                    order.insert(remembered, at: 0)
                } else {
                    var cleanedDict = dict
                    cleanedDict.removeValue(forKey: memoryKey)
                    UserDefaults.standard.set(cleanedDict, forKey: Self.failoverMemoryDefaultsKey)
                    var cleanedTS = tsDict
                    cleanedTS.removeValue(forKey: memoryKey)
                    UserDefaults.standard.set(cleanedTS, forKey: Self.failoverMemoryTimestampKey)
                }
            }
        }

        let linked = order.filter { isBackendLinked($0) }
        return linked.isEmpty ? [.avPlayer] : linked
    }

    private func startCurrentBackend(
        url: URL,
        isLive: Bool,
        startTimeSeconds: Double,
        containerFormat: StreamContainerFormat
    ) {
        isPerformingFailoverTransition = true
        if activeBackend != .avPlayer {
            avEngine.stop()
        }
        #if os(iOS) && canImport(KSPlayer)
        if activeBackend != .ksPlayer {
            ksAdapter.stop()
        }
        #endif
        #if os(iOS) && canImport(VLCKit)
        if activeBackend != .vlcKit {
            vlcAdapter.stop()
        }
        #endif
        isPerformingFailoverTransition = false

        #if os(iOS)
        syncAttachedSurfaces()
        #endif
        onBackendSwitch?()

        activeEngine.load(
            url: url,
            isLive: isLive,
            startTimeSeconds: startTimeSeconds,
            containerFormat: containerFormat
        )
        activeEngine.setAspectMode(desiredAspectMode)
        if !isLive && desiredPlaybackRate != 1.0 {
            activeEngine.setPlaybackRate(desiredPlaybackRate)
        }
        if let meta = lastMetadata {
            activeEngine.updateNowPlayingMetadata(title: meta.title, subtitle: meta.subtitle, isLive: meta.isLive)
        }
    }

    private func handleBackendSnapshot(_ newSnap: PlayerSnapshot, from backend: ActivePlayerBackend) {
        guard !isPerformingFailoverTransition, backend == activeBackend else { return }

        if newSnap.currentTimeSeconds.isFinite && newSnap.currentTimeSeconds > 0 {
            latestObservedTimeSeconds = newSnap.currentTimeSeconds
        }

        if newSnap.state == .playing, let key = currentMemoryKey {
            rememberWinningBackend(backend, forKey: key)
        }

        if case .failed(let reason) = newSnap.state {
            failReasons.append("\(backend.rawValue): \(reason)")
            if currentFailoverIndex + 1 < failoverQueue.count, let url = lastLoadURL {
                currentFailoverIndex += 1
                activeBackend = failoverQueue[currentFailoverIndex]
                var loadingSnap = newSnap
                loadingSnap.state = .loading
                onSnapshotChange?(loadingSnap)
                let resumeTime = lastIsLive ? 0 : (latestObservedTimeSeconds > 0 ? latestObservedTimeSeconds : lastStartTimeSeconds)
                lastStartTimeSeconds = resumeTime
                startCurrentBackend(
                    url: url,
                    isLive: lastIsLive,
                    startTimeSeconds: resumeTime,
                    containerFormat: lastContainerFormat
                )
                return
            } else if failReasons.count > 1 {
                var exhausted = newSnap
                exhausted.state = .failed("Oynatma motorları akışı açamadı (\(failReasons.joined(separator: " · "))).")
                onSnapshotChange?(exhausted)
                return
            }
        }

        onSnapshotChange?(newSnap)
    }

    private func rememberWinningBackend(_ backend: ActivePlayerBackend, forKey key: String) {
        var dict = (UserDefaults.standard.dictionary(forKey: Self.failoverMemoryDefaultsKey) as? [String: String]) ?? [:]
        var tsDict = (UserDefaults.standard.dictionary(forKey: Self.failoverMemoryTimestampKey) as? [String: Double]) ?? [:]
        if dict[key] != backend.rawValue {
            dict[key] = backend.rawValue
            UserDefaults.standard.set(dict, forKey: Self.failoverMemoryDefaultsKey)
        }
        tsDict[key] = Date().timeIntervalSince1970
        UserDefaults.standard.set(tsDict, forKey: Self.failoverMemoryTimestampKey)
    }
}

#if os(iOS) && canImport(VLCKit)
@MainActor
private final class VLCPlayerAdapter: NSObject, PlayerEngineProtocol, VLCMediaPlayerDelegate {
    private let vlcPlayer = VLCMediaPlayer()
    private weak var drawableView: UIView?
    private var pendingStartTimeSeconds: Double = 0
    private var didApplyInitialSeek = false
    private var didApplyPreferredTracks = false
    private var isExplicitStop = false

    private var nowPlayingTitle: String = "PrismTV"
    private var nowPlayingSubtitle: String?
    private var lastNowPlayingSyncTime: TimeInterval = 0

    private(set) var snapshot = PlayerSnapshot() {
        didSet {
            onSnapshotChange?(snapshot)
        }
    }

    var onSnapshotChange: (@MainActor (PlayerSnapshot) -> Void)?

    override init() {
        super.init()
        vlcPlayer.delegate = self
    }

    func attachDrawable(_ view: UIView?) {
        drawableView = view
        vlcPlayer.drawable = view
        applyAspectModeToPlayer(snapshot.aspectMode)
    }

    func load(
        url: URL,
        isLive: Bool,
        startTimeSeconds: Double,
        containerFormat: StreamContainerFormat
    ) {
        isExplicitStop = true
        vlcPlayer.stop()
        pendingStartTimeSeconds = isLive ? 0 : max(0, startTimeSeconds)
        didApplyInitialSeek = false
        didApplyPreferredTracks = false
        lastNowPlayingSyncTime = 0

        snapshot = PlayerSnapshot(
            state: .loading,
            currentTimeSeconds: pendingStartTimeSeconds,
            playbackRate: 1.0,
            isPiPActive: false,
            isPiPPossible: false,
            aspectMode: snapshot.aspectMode,
            isLive: isLive
        )

        guard let media = VLCMedia(url: url) else {
            snapshot.state = .failed("VLCKit medya nesnesi oluşturulamadı.")
            return
        }
        let hwDecodeObj = UserDefaults.standard.object(forKey: "prism_hw_decode")
        let useHW = (hwDecodeObj as? Bool) ?? true
        media.addOptions([
            "network-caching": isLive ? 1500 : 2500,
            "avcodec-hw": useHW ? "any" : "none",
            "http-user-agent": NetworkConfig.userAgent,
            "no-drop-late-frames": "",
            "no-skip-frames": ""
        ])
        vlcPlayer.media = media
        applyAspectModeToPlayer(snapshot.aspectMode)
        isExplicitStop = false
        vlcPlayer.play()
        refreshNowPlayingInfo()
    }

    func play() {
        vlcPlayer.play()
        snapshot.state = .playing
        refreshNowPlayingInfo()
    }

    func pause() {
        vlcPlayer.pause()
        snapshot.state = .paused
        refreshNowPlayingInfo()
    }

    func togglePlayPause() {
        if vlcPlayer.isPlaying {
            pause()
        } else {
            play()
        }
    }

    func stop() {
        isExplicitStop = true
        vlcPlayer.stop()
        vlcPlayer.media = nil
        vlcPlayer.videoAspectRatio = nil
        vlcPlayer.scaleFactor = 0
        drawableView?.transform = .identity
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        snapshot = PlayerSnapshot(aspectMode: snapshot.aspectMode)
    }

    func seek(to seconds: Double) {
        guard !snapshot.isLive else { return }
        let clamped = max(0, seconds)
        vlcPlayer.time = VLCTime(int: Int32(clamped * 1000))
        snapshot.currentTimeSeconds = clamped
        refreshNowPlayingInfo()
    }

    func seekBy(deltaSeconds: Double) {
        seek(to: snapshot.currentTimeSeconds + deltaSeconds)
    }

    func setPlaybackRate(_ rate: Float) {
        guard !snapshot.isLive else { return }
        let clamped = min(max(rate, 0.5), 2.0)
        vlcPlayer.rate = clamped
        snapshot.playbackRate = clamped
        refreshNowPlayingInfo()
    }

    func setVolume(_ volume: Float) {
        let clamped = min(max(volume, 0), 1)
        vlcPlayer.audio?.volume = Int32(clamped * 100)
    }

    func setAspectMode(_ mode: PlayerAspectMode) {
        snapshot.aspectMode = mode
        applyAspectModeToPlayer(mode)
    }

    func selectAudioTrack(id: String) {
        if let target = vlcPlayer.audioTracks.first(where: { $0.trackId == id }) {
            target.isSelected = true
            refreshTracks()
        }
    }

    func selectSubtitleTrack(id: String?) {
        if let id {
            if let target = vlcPlayer.textTracks.first(where: { $0.trackId == id }) {
                target.isSelected = true
            }
        } else {
            vlcPlayer.deselectAllTextTracks()
        }
        refreshTracks()
    }

    func togglePictureInPicture() {
        // Picture-in-Picture is supported natively on AVPlayer streams (HLS/MP4).
    }

    func updateNowPlayingMetadata(title: String, subtitle: String?, isLive: Bool) {
        nowPlayingTitle = title
        nowPlayingSubtitle = subtitle
        snapshot.isLive = isLive
        refreshNowPlayingInfo()
    }

    private func applyAspectModeToPlayer(_ mode: PlayerAspectMode) {
        let containerSize = drawableView?.superview?.bounds.size ?? drawableView?.bounds.size ?? .zero
        switch mode {
        case .fit:
            vlcPlayer.videoAspectRatio = nil
            vlcPlayer.scaleFactor = 0
            drawableView?.transform = .identity
        case .fill:
            vlcPlayer.videoAspectRatio = nil
            vlcPlayer.scaleFactor = 0
            if containerSize.width > 0 && containerSize.height > 0 {
                let containerRatio = Double(containerSize.width / containerSize.height)
                let videoRatio: Double
                if let w = snapshot.videoWidth, let h = snapshot.videoHeight, w > 0, h > 0 {
                    videoRatio = Double(w) / Double(h)
                } else {
                    videoRatio = 16.0 / 9.0
                }
                let scale = min(max(max(containerRatio / videoRatio, videoRatio / containerRatio), 1.0), 2.2)
                drawableView?.transform = CGAffineTransform(scaleX: scale, y: scale)
            } else {
                drawableView?.transform = .identity
            }
        case .stretch:
            drawableView?.transform = .identity
            vlcPlayer.scaleFactor = 0
            if containerSize.width > 0 && containerSize.height > 0 {
                vlcPlayer.videoAspectRatio = "\(Int(containerSize.width.rounded())):\(Int(containerSize.height.rounded()))"
            } else {
                vlcPlayer.videoAspectRatio = "195:90"
            }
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

    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch newState {
            case .opening:
                self.snapshot.state = .buffering
            case .playing:
                self.snapshot.state = .playing
                let vSize = self.vlcPlayer.videoSize
                if vSize.width > 0 && vSize.height > 0 {
                    self.snapshot.videoWidth = Int(vSize.width.rounded())
                    self.snapshot.videoHeight = Int(vSize.height.rounded())
                }
                self.applyAspectModeToPlayer(self.snapshot.aspectMode)
                if !self.didApplyInitialSeek && self.pendingStartTimeSeconds > 1 && !self.snapshot.isLive {
                    self.didApplyInitialSeek = true
                    self.seek(to: self.pendingStartTimeSeconds)
                }
                self.refreshTracks()
                if !self.didApplyPreferredTracks {
                    self.didApplyPreferredTracks = true
                    self.applyPreferredTrackLanguage()
                }
                self.refreshNowPlayingInfo()
            case .paused:
                self.snapshot.state = .paused
                self.refreshNowPlayingInfo()
            case .error:
                self.snapshot.state = .failed("VLCKit akışı çözümlenemedi.")
            case .stopped:
                if !self.isExplicitStop && (self.snapshot.state == .playing || self.snapshot.state == .buffering) {
                    if self.snapshot.isLive {
                        self.snapshot.state = .failed("Canlı yayın akışı kesildi.")
                    } else {
                        self.snapshot.state = .ended
                        self.refreshNowPlayingInfo()
                    }
                }
            case .nothingSpecial, .stopping:
                break
            @unknown default:
                break
            }
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let ms = Double(self.vlcPlayer.time.intValue)
            if ms >= 0 {
                self.snapshot.currentTimeSeconds = ms / 1000.0
            }
            if let totalMs = self.vlcPlayer.media?.length.intValue, totalMs > 0 {
                self.snapshot.durationSeconds = Double(totalMs) / 1000.0
            }
            let now = Date().timeIntervalSinceReferenceDate
            if now - self.lastNowPlayingSyncTime >= 5.0 {
                self.lastNowPlayingSyncTime = now
                self.refreshNowPlayingInfo()
            }
        }
    }

    private func refreshTracks() {
        snapshot.audioTracks = vlcPlayer.audioTracks.map { track in
            MediaTrackOption(
                id: track.trackId,
                displayName: track.trackName,
                languageCode: nil,
                isSelected: track.isSelected
            )
        }

        snapshot.subtitleTracks = vlcPlayer.textTracks.map { track in
            MediaTrackOption(
                id: track.trackId,
                displayName: track.trackName,
                languageCode: nil,
                isSelected: track.isSelected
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
            let lowered = track.displayName.lowercased()
            return matchTokens.contains { lowered.contains($0) }
        }) {
            selectAudioTrack(id: audioMatch.id)
        }

        if let subMatch = snapshot.subtitleTracks.first(where: { track in
            let lowered = track.displayName.lowercased()
            return matchTokens.contains { lowered.contains($0) }
        }) {
            selectSubtitleTrack(id: subMatch.id)
        }
    }
}
#endif
