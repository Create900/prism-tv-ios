import SwiftUI
#if os(iOS)
import UIKit
#endif

public struct PlayerOverlayView: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable private var viewModel: PlayerViewModel

    private var isCompactPortrait: Bool {
        horizontalSizeClass == .compact && verticalSizeClass == .regular
    }
    @State private var scrubFraction: Double?
    @State private var hudMeterIcon: String?
    @State private var hudMeterValue: Double = 0
    @State private var hudBadgeIcon: String?
    @State private var hudBadgeText: String?
    @State private var hudHideTask: Task<Void, Never>?
    @State private var dragStartBrightness: Double?
    @State private var dragStartVolume: Float?
    @State private var currentVolume: Float = 1.0
    @State private var isInfoOrEpisodesSheetOpen: Bool = false
    @State private var isPinchingGesture: Bool = false

    public init(viewModel: PlayerViewModel) {
        self.viewModel = viewModel
    }

    private var snap: PlayerSnapshot {
        viewModel.snapshot
    }

    private var isLive: Bool {
        snap.isLive || viewModel.currentItem?.kind == .live
    }

    public var body: some View {
        ZStack {
            PrismColors.oledBlack
                .ignoresSafeArea()

            VideoSurfaceView(engine: viewModel.engine, aspectMode: snap.aspectMode)
                .ignoresSafeArea()
                .overlay {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-UITesting"),
                       let art = viewModel.currentItem?.backdropURL ?? viewModel.currentItem?.logoURL,
                       let url = URL(string: art),
                       !art.isEmpty {
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background {
                                CachedAsyncImage(url: url) { image in
                                    image
                                        .resizable()
                                        .scaledToFill()
                                } placeholder: {
                                    Color.clear
                                }
                            }
                            .overlay(Color.black.opacity(0.18))
                            .clipped()
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                    #endif
                }
                .overlay {
                    GeometryReader { proxy in
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                SpatialTapGesture(count: 2)
                                    .onEnded { value in
                                        guard !viewModel.isScreenLocked, !isLive else { return }
                                        let isRightSide = value.location.x >= (proxy.size.width * 0.5)
                                        if isRightSide {
                                            viewModel.seekBy(10)
                                            showBadgeHUD(icon: "goforward.10", text: "+10 sn")
                                        } else {
                                            viewModel.seekBy(-10)
                                            showBadgeHUD(icon: "gobackward.10", text: "-10 sn")
                                        }
                                    }
                                    .exclusively(
                                        before: TapGesture(count: 1)
                                            .onEnded {
                                                withAnimation(PrismMotion.surfaceSpring) {
                                                    viewModel.toggleOverlay()
                                                }
                                            }
                                    )
                            )
                            .simultaneousGesture(
                                MagnificationGesture()
                                    .onChanged { _ in
                                        isPinchingGesture = true
                                    }
                                    .onEnded { scale in
                                        isPinchingGesture = false
                                        guard !viewModel.isScreenLocked else { return }
                                        if scale > 1.12 {
                                            viewModel.setAspectMode(.fill)
                                            showBadgeHUD(icon: "arrow.up.left.and.arrow.down.right", text: PlayerAspectMode.fill.displayName)
                                        } else if scale < 0.88 {
                                            viewModel.setAspectMode(.fit)
                                            showBadgeHUD(icon: "arrow.down.right.and.arrow.up.left", text: PlayerAspectMode.fit.displayName)
                                        }
                                    }
                            )
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 16)
                                    .onChanged { value in
                                        guard !viewModel.isScreenLocked,
                                              !isPinchingGesture,
                                              abs(value.translation.height) > abs(value.translation.width) * 1.3 else {
                                            return
                                        }
                                        let isLeftSide = value.startLocation.x < (proxy.size.width * 0.5)
                                        let deltaY = Double(-value.translation.height / max(proxy.size.height * 0.6, 1))
                                        if isLeftSide {
                                            if dragStartBrightness == nil {
                                                dragStartBrightness = Double(activeScreen()?.brightness ?? 0.6)
                                            }
                                            let base = dragStartBrightness ?? 0.6
                                            let next = min(max(base + deltaY, 0.05), 1.0)
                                            activeScreen()?.brightness = CGFloat(next)
                                            showGestureHUD(icon: "sun.max.fill", value: next)
                                        } else {
                                            if dragStartVolume == nil {
                                                dragStartVolume = currentVolume
                                            }
                                            let base = Double(dragStartVolume ?? 1.0)
                                            let next = min(max(base + deltaY, 0.0), 1.0)
                                            currentVolume = Float(next)
                                            viewModel.setVolume(Float(next))
                                            showGestureHUD(icon: "speaker.wave.2.fill", value: next)
                                        }
                                    }
                                    .onEnded { _ in
                                        dragStartBrightness = nil
                                        dragStartVolume = nil
                                    }
                            )
                    }
                }

            if let hudIcon = hudMeterIcon {
                HStack(spacing: 10) {
                    Image(systemName: hudIcon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                    GeometryReader { p in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.24))
                            Capsule().fill(Color.white).frame(width: max(6, p.size.width * hudMeterValue))
                        }
                    }
                    .frame(width: 90, height: 4)
                    Text("%\(Int((hudMeterValue * 100).rounded()))")
                        .font(PrismTypography.monoBadge)
                        .foregroundStyle(Color.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .prismGlass(in: Capsule(), interactive: false)
                .transition(.opacity)
                .allowsHitTesting(false)
            } else if let badgeText = hudBadgeText, let badgeIcon = hudBadgeIcon {
                HStack(spacing: 8) {
                    Image(systemName: badgeIcon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                    Text(badgeText)
                        .font(PrismTypography.labelLarge)
                        .foregroundStyle(Color.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .prismGlass(in: Capsule(), interactive: false)
                .transition(.opacity)
                .allowsHitTesting(false)
            }

            if let reconnectText = viewModel.reconnectingStatusText {
                VStack {
                    HStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(0.8)
                            .tint(Color.white)
                        Text(reconnectText)
                            .font(PrismTypography.labelMedium)
                            .foregroundStyle(Color.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .prismGlass(in: Capsule(), interactive: false)
                    .padding(.top, 16)
                    Spacer()
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }

            if viewModel.isOverlayVisible {
                if viewModel.isScreenLocked {
                    lockedOverlay
                        .transition(.opacity)
                } else {
                    if isLive {
                        livePlayerChrome
                            .transition(.opacity)
                    } else {
                        cinemaPlayerChrome
                            .transition(.opacity)
                    }
                }
            }

            if let countdown = viewModel.nextEpisodeCountdown,
               let nextEp = viewModel.nextEpisode,
               !isLive {
                nextEpisodeCountdownCard(episode: nextEp, secondsRemaining: countdown)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if snap.state == .loading || snap.state == .buffering {
                ProgressView()
                    .scaleEffect(1.25)
                    .tint(Color.white)
                    .padding(18)
                    .prismGlass(in: Circle(), interactive: false)
                    .allowsHitTesting(false)
            }

            if let errorMessage = snap.state.errorMessage, viewModel.reconnectingStatusText == nil {
                playerErrorCard(errorMessage)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $viewModel.isTrackSheetOpen) {
            tracksPickerSheet
        }
        .sheet(isPresented: $isInfoOrEpisodesSheetOpen) {
            infoOrEpisodesSheet
        }
        .onAppear {
            #if DEBUG
            if !ProcessInfo.processInfo.arguments.contains("-UITesting") {
                requestOrientation(.landscape)
            }
            #else
            requestOrientation(.landscape)
            #endif
        }
        .onDisappear {
            requestOrientation(.allButUpsideDown)
        }
    }

    #if os(iOS)
    private func activeScreen() -> UIScreen? {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen
    }

    private func requestOrientation(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
    }
    #else
    private func activeScreen() -> Any? { nil }
    private func requestOrientation(_ mask: Int) {
        _ = mask
    }
    #endif

    private func showGestureHUD(icon: String, value: Double) {
        hudBadgeIcon = nil
        hudBadgeText = nil
        hudMeterIcon = icon
        hudMeterValue = min(max(value, 0), 1)
        hudHideTask?.cancel()
        hudHideTask = Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(PrismMotion.stateChange) {
                hudMeterIcon = nil
            }
        }
    }

    private func showBadgeHUD(icon: String, text: String) {
        hudMeterIcon = nil
        hudBadgeIcon = icon
        hudBadgeText = text
        hudHideTask?.cancel()
        hudHideTask = Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(PrismMotion.stateChange) {
                hudBadgeIcon = nil
                hudBadgeText = nil
            }
        }
    }

    // MARK: - Screen 9: Landscape Cinema / VOD Chrome

    private var cinemaPlayerChrome: some View {
        ZStack {
            topBottomEdgeVignettes

            VStack(spacing: 0) {
                cinemaTopFloatingBar

                Spacer()

                centerTransportCluster

                Spacer()

                floatingCinemaDeck
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
    }

    private var cinemaTopFloatingBar: some View {
        PrismGlassGroup(spacing: 10) {
            HStack(spacing: 12) {
                closeButton

                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.currentItem?.cleanTitle ?? "PrismTV")
                        .font(PrismTypography.titleLarge)
                        .foregroundStyle(PrismColors.textPrimary)
                        .lineLimit(1)

                    if let tech = technicalSpecSubtitle {
                        Text(tech)
                            .font(PrismTypography.monoBadge)
                            .foregroundStyle(PrismColors.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .layoutPriority(1)

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    if snap.isPiPPossible {
                        capsuleBarButton("pip.enter", label: "Resim İçinde Resim") {
                            viewModel.togglePiP()
                        }
                    }

                    AirPlayRouteButton()
                        .frame(width: 34, height: 34)

                    if !isCompactPortrait {
                        compactSleepTimerMenu
                    }

                    capsuleBarButton("lock.open", label: "Ekranı Kilitle") {
                        withAnimation(PrismMotion.surfaceSpring) {
                            viewModel.toggleLock()
                        }
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 40)
                .prismGlass(in: Capsule(), interactive: true)
            }
        }
    }

    private var centerTransportCluster: some View {
        PrismGlassGroup(spacing: 26) {
            HStack(spacing: 28) {
                Button {
                    viewModel.seekBy(-10)
                } label: {
                    Image(systemName: "gobackward.10")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Color.white)
                        .frame(width: 54, height: 54)
                        .prismGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())
                .accessibilityLabel("10 saniye geri")

                Button {
                    viewModel.togglePlayPause()
                } label: {
                    Image(systemName: snap.state == .playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 68, height: 68)
                        .prismGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())
                .accessibilityLabel(snap.state == .playing ? "Duraklat" : "Oynat")

                Button {
                    viewModel.seekBy(10)
                } label: {
                    Image(systemName: "goforward.10")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Color.white)
                        .frame(width: 54, height: 54)
                        .prismGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())
                .accessibilityLabel("10 saniye ileri")
            }
        }
    }

    private var floatingCinemaDeck: some View {
        let displayedFraction = scrubFraction ?? snap.progressFraction
        let duration = max(snap.durationSeconds, 1)
        let currentSecs = displayedFraction * duration
        let remainingSecs = max(0, duration - currentSecs)

        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                Text(PlayerViewModel.formatTimecode(currentSecs))
                    .font(PrismTypography.monoBadge)
                    .monospacedDigit()
                    .foregroundStyle(PrismColors.textPrimary)

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.24))
                            .frame(height: 5)

                        Capsule()
                            .fill(Color.white)
                            .frame(width: max(8, proxy.size.width * min(max(displayedFraction, 0), 1)), height: 5)

                        Circle()
                            .fill(Color.white)
                            .frame(width: 13, height: 13)
                            .shadow(color: .white.opacity(0.5), radius: 6)
                            .offset(x: max(0, min(proxy.size.width - 13, proxy.size.width * displayedFraction - 6.5)))
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let pct = min(max(value.location.x / max(proxy.size.width, 1), 0), 1)
                                scrubFraction = pct
                            }
                            .onEnded { value in
                                let pct = min(max(value.location.x / max(proxy.size.width, 1), 0), 1)
                                scrubFraction = nil
                                viewModel.seek(to: pct * snap.durationSeconds)
                            }
                    )
                }
                .frame(height: 22)

                Text("-\(PlayerViewModel.formatTimecode(remainingSecs))")
                    .font(PrismTypography.monoBadge)
                    .monospacedDigit()
                    .foregroundStyle(PrismColors.textSecondary)
            }

            HStack(spacing: isCompactPortrait ? 6 : 10) {
                Button {
                    viewModel.isTrackSheetOpen = true
                } label: {
                    Label(
                        isCompactPortrait ? "Ses & Altyazı" : "Ses & Altyazı · \(activeLanguageLabel)",
                        systemImage: "captions.bubble"
                    )
                    .font(PrismTypography.labelMedium)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(PrismColors.textPrimary)
                    .padding(.horizontal, isCompactPortrait ? 9 : 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(PrismScaleButtonStyle())

                Spacer(minLength: 4)

                Button {
                    viewModel.cyclePlaybackRate()
                } label: {
                    Text(String(format: "%.2gx", snap.playbackRate))
                        .font(PrismTypography.monoBadge)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(PrismColors.textPrimary)
                        .padding(.horizontal, isCompactPortrait ? 8 : 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(PrismScaleButtonStyle())

                Button {
                    viewModel.cycleAspectMode()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "aspectratio")
                            .font(.system(size: 11, weight: .semibold))
                        Text(snap.aspectMode.displayName)
                            .font(PrismTypography.labelMedium)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(PrismColors.textPrimary)
                    .padding(.horizontal, isCompactPortrait ? 8 : 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(PrismScaleButtonStyle())

                Button {
                    isInfoOrEpisodesSheetOpen = true
                } label: {
                    Label(viewModel.episodesQueue.isEmpty ? "Bilgi" : "Bölümler", systemImage: "info.circle")
                        .font(PrismTypography.labelMedium)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(PrismColors.textPrimary)
                        .padding(.horizontal, isCompactPortrait ? 8 : 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(PrismScaleButtonStyle())

                if viewModel.hasNextEpisode {
                    Button {
                        viewModel.playNextEpisode()
                    } label: {
                        Label("Sonraki Bölüm", systemImage: "forward.end.fill")
                            .font(PrismTypography.labelMedium)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(PrismColors.oledBlack)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .prismGlass(in: RoundedRectangle(cornerRadius: PrismRadii.xl, style: .continuous), interactive: true)
    }

    // MARK: - Screen 10: Landscape Live TV Zapping Chrome

    private var livePlayerChrome: some View {
        ZStack {
            topBottomEdgeVignettes

            HStack(spacing: 14) {
                VStack(alignment: .leading) {
                    liveTopFloatingBar

                    Spacer()

                    liveBottomEPGDock
                }

                if viewModel.isChannelDrawerOpen && !viewModel.quickZapChannels.isEmpty {
                    quickZapDrawer
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
    }

    private var liveTopFloatingBar: some View {
        PrismGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                closeButton

                if let item = viewModel.currentItem {
                    HStack(spacing: 10) {
                        PrismPosterArtwork(
                            urlString: item.logoURL,
                            title: item.cleanTitle,
                            cornerRadius: 14
                        )
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(item.cleanTitle)
                                    .font(PrismTypography.labelLarge)
                                    .foregroundStyle(PrismColors.textPrimary)
                                    .lineLimit(1)

                                if let badge = item.quality.badgeText {
                                    Text(badge)
                                        .font(PrismTypography.monoBadge)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .foregroundStyle(PrismColors.primaryAccent)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(Color.white.opacity(0.12)))
                                }
                            }

                            if let current = viewModel.currentEPG?.current {
                                Text("\(current.title) · \(current.timeRangeText)")
                                    .font(PrismTypography.labelSmall)
                                    .foregroundStyle(PrismColors.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .prismGlass(in: Capsule(), interactive: true)
                    .layoutPriority(1)
                }

                Spacer(minLength: 8)

                if isCompactPortrait {
                    HStack(spacing: 2) {
                        capsuleBarButton(viewModel.isFavorite ? "heart.fill" : "heart", label: "Favori") {
                            viewModel.toggleFavorite()
                        }

                        Menu {
                            if snap.isPiPPossible {
                                Button {
                                    viewModel.togglePiP()
                                } label: {
                                    Label("Resim İçinde Resim", systemImage: "pip.enter")
                                }
                            }

                            Button {
                                viewModel.isTrackSheetOpen = true
                            } label: {
                                Label("Ses ve Altyazı", systemImage: "captions.bubble")
                            }

                            Button {
                                viewModel.cycleAspectMode()
                            } label: {
                                Label("En-Boy: \(snap.aspectMode.displayName)", systemImage: "aspectratio")
                            }

                            Button {
                                viewModel.setSleepTimer(minutes: viewModel.activeSleepTimerMinutes == nil ? 30 : nil)
                            } label: {
                                Label(
                                    viewModel.activeSleepTimerMinutes == nil ? "Uyku Zamanlayıcısı (30 dk)" : "Zamanlayıcıyı Kapat",
                                    systemImage: viewModel.activeSleepTimerMinutes == nil ? "moon.zzz" : "moon.zzz.fill"
                                )
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(PrismColors.textPrimary)
                                .frame(width: 34, height: 34)
                        }
                        .accessibilityLabel("Oynatıcı Seçenekleri")
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 40)
                    .prismGlass(in: Capsule(), interactive: true)
                } else {
                    HStack(spacing: 4) {
                        if snap.isPiPPossible {
                            capsuleBarButton("pip.enter", label: "PiP") {
                                viewModel.togglePiP()
                            }
                        }

                        AirPlayRouteButton()
                            .frame(width: 34, height: 34)

                        capsuleBarButton(viewModel.isFavorite ? "heart.fill" : "heart", label: "Favori") {
                            viewModel.toggleFavorite()
                        }

                        capsuleBarButton("captions.bubble", label: "Ses ve Altyazı") {
                            viewModel.isTrackSheetOpen = true
                        }

                        capsuleBarButton("aspectratio", label: snap.aspectMode.displayName) {
                            viewModel.cycleAspectMode()
                        }

                        compactSleepTimerMenu
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 40)
                    .prismGlass(in: Capsule(), interactive: true)
                }
            }
        }
    }

    private var liveBottomEPGDock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    if let current = viewModel.currentEPG?.current {
                        Text("Şu An: \(current.title)")
                            .font(PrismTypography.labelLarge)
                            .foregroundStyle(PrismColors.textPrimary)
                            .lineLimit(1)

                        if let next = viewModel.currentEPG?.next {
                            Text("Sıradaki: \(next.title) · \(next.timeRangeText)")
                                .font(PrismTypography.labelSmall)
                                .foregroundStyle(PrismColors.textSecondary)
                                .lineLimit(1)
                        }
                    } else {
                        Text(viewModel.currentItem?.cleanTitle ?? "Canlı Yayın")
                            .font(PrismTypography.labelLarge)
                            .foregroundStyle(PrismColors.textPrimary)
                            .lineLimit(1)
                        Text(viewModel.currentItem?.cleanGroupTitle ?? "Yayın Akışı")
                            .font(PrismTypography.labelSmall)
                            .foregroundStyle(PrismColors.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    Button {
                        viewModel.zapPrevious()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                    }
                    .buttonStyle(PrismScaleButtonStyle())

                    Button {
                        viewModel.zapNext()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                    }
                    .buttonStyle(PrismScaleButtonStyle())

                    if viewModel.qualityVariants.count > 1 {
                        Menu {
                            ForEach(viewModel.qualityVariants) { variant in
                                let isCurrent = variant.id == viewModel.currentItem?.id
                                Button {
                                    viewModel.switchQuality(to: variant)
                                } label: {
                                    let label = "\(variant.quality.badgeText ?? "Standart") · \(variant.cleanTitle)"
                                    if isCurrent {
                                        Label(label, systemImage: "checkmark")
                                    } else {
                                        Text(label)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(viewModel.currentItem?.quality.badgeText ?? "Kalite")
                                    .font(PrismTypography.monoBadge)
                            }
                            .foregroundStyle(PrismColors.primaryAccent)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(Capsule().fill(PrismColors.primaryAccent.opacity(0.16)))
                        }
                        .accessibilityLabel("Yayın Kalitesi Seç")
                    }

                    if !viewModel.quickZapChannels.isEmpty {
                        Button {
                            withAnimation(PrismMotion.surfaceSpring) {
                                viewModel.toggleChannelDrawer()
                            }
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(viewModel.isChannelDrawerOpen ? PrismColors.oledBlack : Color.white)
                                .frame(width: 34, height: 34)
                                .background(
                                    Circle().fill(viewModel.isChannelDrawerOpen ? Color.white : Color.white.opacity(0.14))
                                )
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                        .accessibilityLabel("Hızlı Geçiş Kanal Listesi")
                    }
                }
            }

            if let current = viewModel.currentEPG?.current {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.24))
                        Capsule()
                            .fill(Color.white)
                            .frame(width: max(6, proxy.size.width * current.progress()))
                    }
                }
                .frame(height: 2.5)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .prismGlass(in: RoundedRectangle(cornerRadius: PrismRadii.lg, style: .continuous), interactive: true)
    }

    private var quickZapDrawer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Hızlı Geçiş")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                Spacer()
                Button {
                    withAnimation(PrismMotion.surfaceSpring) {
                        viewModel.toggleChannelDrawer()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PrismColors.textSecondary)
                }
                .buttonStyle(.plain)
            }

            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 6) {
                    ForEach(viewModel.quickZapChannels) { channel in
                        let isActive = channel.id == viewModel.currentItem?.id
                        let channelEPG = channel.tvgID.flatMap { viewModel.quickZapEPGMap[$0] }?.current
                        Button {
                            viewModel.zapTo(channel)
                        } label: {
                            HStack(spacing: 10) {
                                PrismPosterArtwork(
                                    urlString: channel.logoURL,
                                    title: channel.cleanTitle,
                                    cornerRadius: 6
                                )
                                .frame(width: 36, height: 26)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(channel.cleanTitle)
                                        .font(PrismTypography.labelLarge)
                                        .foregroundStyle(isActive ? PrismColors.primaryAccent : PrismColors.textPrimary)
                                        .lineLimit(1)

                                    if let channelEPG {
                                        Text(channelEPG.title)
                                            .font(PrismTypography.labelSmall)
                                            .foregroundStyle(PrismColors.textSecondary)
                                            .lineLimit(1)

                                        GeometryReader { proxy in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(Color.white.opacity(0.20))
                                                Capsule()
                                                    .fill(Color.white)
                                                    .frame(width: max(4, proxy.size.width * channelEPG.progress()))
                                            }
                                        }
                                        .frame(height: 2)
                                    } else {
                                        Text(channel.cleanGroupTitle)
                                            .font(PrismTypography.labelSmall)
                                            .foregroundStyle(PrismColors.textSecondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer(minLength: 4)

                                if let badge = channel.quality.badgeText {
                                    Text(badge)
                                        .font(PrismTypography.monoBadge)
                                        .foregroundStyle(isActive ? PrismColors.primaryAccent : PrismColors.textSecondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(
                                            Capsule()
                                                .fill(Color.white.opacity(0.08))
                                        )
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isActive ? PrismColors.primaryAccent.opacity(0.16) : Color.white.opacity(0.05))
                            )
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 260)
        .frame(maxHeight: .infinity)
        .prismGlass(in: RoundedRectangle(cornerRadius: PrismRadii.lg, style: .continuous), interactive: true)
    }

    private func nextEpisodeCountdownCard(episode: EpisodeItem, secondsRemaining: Int) -> some View {
        VStack(alignment: .trailing, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("SONRAKİ BÖLÜM · \(secondsRemaining) SN")
                    .font(PrismTypography.monoBadge)
                    .foregroundStyle(PrismColors.primaryAccent)

                Text("\(episode.shortCode) — \(episode.title)")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                    .lineLimit(2)

                HStack(spacing: 10) {
                    Button {
                        viewModel.cancelNextEpisodeCountdown()
                    } label: {
                        Text("İptal")
                            .font(PrismTypography.labelMedium)
                            .foregroundStyle(PrismColors.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Capsule().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(PrismScaleButtonStyle())

                    Button {
                        viewModel.playNextEpisode()
                    } label: {
                        Label("Şimdi Oynat", systemImage: "play.fill")
                            .font(PrismTypography.labelMedium)
                            .foregroundStyle(PrismColors.oledBlack)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                }
                .padding(.top, 4)
            }
            .padding(16)
            .frame(maxWidth: 320, alignment: .leading)
            .prismGlass(in: RoundedRectangle(cornerRadius: PrismRadii.lg, style: .continuous), interactive: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.trailing, 24)
        .padding(.bottom, 24)
    }

    // MARK: - Shared Helpers, Locked Overlay, Error Card & Tracks Sheet

    private var lockedOverlay: some View {
        VStack {
            Spacer()
            Button {
                withAnimation(PrismMotion.surfaceSpring) {
                    viewModel.toggleLock()
                }
            } label: {
                Label("Kilidi Aç", systemImage: "lock.fill")
                    .font(PrismTypography.labelLarge)
                    .foregroundStyle(PrismColors.textPrimary)
                    .padding(.horizontal, 18)
                    .frame(height: 42)
                    .prismGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(PrismScaleButtonStyle())
            .padding(.bottom, 28)
        }
    }

    private func playerErrorCard(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(PrismColors.editorialAmber)

            Text("Oynatılamadı")
                .font(PrismTypography.titleLarge)
                .foregroundStyle(PrismColors.textPrimary)

            Text(message)
                .font(PrismTypography.bodyMedium)
                .foregroundStyle(PrismColors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            Button {
                viewModel.close()
            } label: {
                Text("Kapat")
                    .font(PrismTypography.labelLarge)
                    .foregroundStyle(PrismColors.oledBlack)
                    .padding(.horizontal, 24)
                    .frame(height: 40)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(PrismScaleButtonStyle())
        }
        .padding(24)
        .prismGlass(in: RoundedRectangle(cornerRadius: PrismRadii.xl, style: .continuous), interactive: false)
        .padding(24)
    }

    private var tracksPickerSheet: some View {
        NavigationStack {
            List {
                Section("Ses Parçaları") {
                    if snap.audioTracks.isEmpty {
                        Text("Varsayılan Ses Akışı")
                            .foregroundStyle(PrismColors.textSecondary)
                    } else {
                        ForEach(snap.audioTracks) { track in
                            Button {
                                viewModel.selectAudioTrack(track.id)
                            } label: {
                                HStack {
                                    Text(track.displayName)
                                        .foregroundStyle(PrismColors.textPrimary)
                                    Spacer()
                                    if track.isSelected {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(PrismColors.primaryAccent)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Altyazı") {
                    let hasSelectedSub = snap.subtitleTracks.contains(where: \.isSelected)
                    Button {
                        viewModel.selectSubtitleTrack(nil)
                    } label: {
                        HStack {
                            Text("Kapalı")
                                .foregroundStyle(PrismColors.textPrimary)
                            Spacer()
                            if !hasSelectedSub {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(PrismColors.primaryAccent)
                            }
                        }
                    }

                    ForEach(snap.subtitleTracks) { sub in
                        Button {
                            viewModel.selectSubtitleTrack(sub.id)
                        } label: {
                            HStack {
                                Text(sub.displayName)
                                    .foregroundStyle(PrismColors.textPrimary)
                                Spacer()
                                if sub.isSelected {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(PrismColors.primaryAccent)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Ses ve Altyazı")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Bitti") {
                        viewModel.isTrackSheetOpen = false
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }

    private var topBottomEdgeVignettes: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [PrismColors.oledBlack.opacity(0.68), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 110)

            Spacer()

            LinearGradient(
                colors: [.clear, PrismColors.oledBlack.opacity(0.74)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 150)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var closeButton: some View {
        Button {
            viewModel.close()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PrismColors.textPrimary)
                .frame(width: 38, height: 38)
                .prismGlass(in: Circle(), interactive: true)
        }
        .frame(width: 44, height: 44)
        .contentShape(Circle())
        .buttonStyle(PrismScaleButtonStyle())
        .accessibilityLabel("Oynatıcıyı Kapat")
        .accessibilityIdentifier("player_close_button")
    }

    private var activeLanguageLabel: String {
        if let selectedAudio = snap.audioTracks.first(where: \.isSelected) {
            return selectedAudio.displayName
        }
        return UserDefaults.standard.string(forKey: "prism_preferred_lang") ?? "Türkçe"
    }

    private func capsuleBarButton(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(PrismColors.textPrimary)
                .frame(width: 34, height: 34)
        }
        .buttonStyle(PrismScaleButtonStyle())
        .accessibilityLabel(label)
    }

    private var compactSleepTimerMenu: some View {
        Menu {
            if let remaining = viewModel.sleepTimerRemainingSeconds {
                Text("Kalan: \(PlayerViewModel.formatTimecode(Double(remaining)))")
            }
            ForEach([15, 30, 45, 60], id: \.self) { mins in
                Button {
                    viewModel.setSleepTimer(minutes: mins)
                } label: {
                    if viewModel.activeSleepTimerMinutes == mins {
                        Label("\(mins) Dakika", systemImage: "checkmark")
                    } else {
                        Text("\(mins) Dakika")
                    }
                }
            }
            if viewModel.activeSleepTimerMinutes != nil {
                Button(role: .destructive) {
                    viewModel.setSleepTimer(minutes: nil)
                } label: {
                    Text("Zamanlayıcıyı Kapat")
                }
            }
        } label: {
            Image(systemName: viewModel.activeSleepTimerMinutes != nil ? "moon.zzz.fill" : "moon.zzz")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(viewModel.activeSleepTimerMinutes != nil ? PrismColors.primaryAccent : PrismColors.textPrimary)
                .frame(width: 34, height: 34)
        }
        .accessibilityLabel("Uyku Zamanlayıcısı")
    }

    private var infoOrEpisodesSheet: some View {
        NavigationStack {
            Group {
                if !viewModel.episodesQueue.isEmpty {
                    List {
                        ForEach(viewModel.episodesQueue) { episode in
                            let isCurrent = episode.id == viewModel.currentItem?.id
                            Button {
                                viewModel.selectEpisodeFromPlayer(episode)
                                isInfoOrEpisodesSheetOpen = false
                            } label: {
                                HStack(spacing: 12) {
                                    Text(episode.shortCode)
                                        .font(PrismTypography.monoBadge)
                                        .foregroundStyle(isCurrent ? PrismColors.primaryAccent : PrismColors.textSecondary)
                                        .frame(width: 64, alignment: .leading)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(episode.title)
                                            .font(PrismTypography.titleMedium)
                                            .foregroundStyle(isCurrent ? PrismColors.primaryAccent : PrismColors.textPrimary)
                                            .lineLimit(1)
                                        if let secs = episode.durationSeconds, secs > 60 {
                                            Text("\(secs / 60) dk")
                                                .font(PrismTypography.labelSmall)
                                                .foregroundStyle(PrismColors.textSecondary)
                                        }
                                    }

                                    Spacer()

                                    if isCurrent {
                                        Image(systemName: "waveform")
                                            .foregroundStyle(PrismColors.primaryAccent)
                                    }
                                }
                            }
                        }
                    }
                    .navigationTitle(viewModel.currentSeriesTitle ?? "Bölümler")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(viewModel.currentItem?.cleanTitle ?? "PrismTV")
                                .font(PrismTypography.headlineMedium)
                                .foregroundStyle(PrismColors.textPrimary)

                            if let tech = technicalSpecSubtitle {
                                Text(tech)
                                    .font(PrismTypography.monoBadge)
                                    .foregroundStyle(PrismColors.primaryAccent)
                            }

                            if let synopsis = viewModel.currentItem?.synopsis, !synopsis.isEmpty {
                                Text(synopsis)
                                    .font(PrismTypography.bodyLarge)
                                    .foregroundStyle(PrismColors.textSecondary)
                            } else {
                                Text("Yüksek çözünürlüklü medya akışı aktif.")
                                    .font(PrismTypography.bodyMedium)
                                    .foregroundStyle(PrismColors.textSecondary)
                            }
                        }
                        .padding(20)
                    }
                    .navigationTitle("İçerik Bilgisi")
                }
            }
            .scrollContentBackground(.hidden)
            .background(PrismColors.oledBlack)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Kapat") {
                        isInfoOrEpisodesSheetOpen = false
                    }
                    .foregroundStyle(PrismColors.primaryAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }

    private var technicalSpecSubtitle: String? {
        var parts: [String] = []
        if let h = snap.videoHeight, h > 0 {
            if h >= 2100 { parts.append("4K") }
            else if h >= 1000 { parts.append("1080p") }
            else { parts.append("\(h)p") }
        } else if let q = viewModel.currentItem?.quality.badgeText {
            parts.append(q)
        }
        if let container = viewModel.currentItem?.containerFormat.displayBadge {
            parts.append(container)
        }
        if let fps = snap.estimatedFPS, fps > 0 {
            parts.append("\(Int(fps)) fps")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
