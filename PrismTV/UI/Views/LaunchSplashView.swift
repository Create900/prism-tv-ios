import SwiftUI

public struct LaunchSplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("prism_reduce_motion_pref") private var calmMotionOnly: Bool = false

    @State private var incomingBeamProgress: CGFloat = 0
    @State private var prismScale: CGFloat = 0.90
    @State private var prismOpacity: Double = 0
    @State private var spectrumBloom: Double = 0
    @State private var wordmarkOpacity: Double = 0
    @State private var wordmarkOffset: CGFloat = 10

    private let onFinished: () -> Void

    public init(onFinished: @escaping () -> Void) {
        self.onFinished = onFinished
    }

    public var body: some View {
        ZStack {
            PrismColors.oledBlack
                .ignoresSafeArea()

            // Subtle refracted sapphire + amber aura blooming behind the crystal prism
            ZStack {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                PrismColors.editorialAmber.opacity(0.28),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: 170
                        )
                    )
                    .frame(width: 280, height: 180)
                    .offset(x: 54, y: -22)

                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                PrismColors.primaryContainer.opacity(0.30),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: 190
                        )
                    )
                    .frame(width: 300, height: 210)
                    .offset(x: 62, y: 12)
            }
            .opacity(spectrumBloom)
            .blur(radius: 26)
            .allowsHitTesting(false)

            // Hairline incoming white light beam gliding toward prism apex
            GeometryReader { proxy in
                let midY = proxy.size.height * 0.43
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.clear,
                                Color.white.opacity(0.75),
                                Color.white.opacity(0.10)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: proxy.size.width * 0.48 * incomingBeamProgress, height: 1.5)
                    .blur(radius: 0.6)
                    .position(
                        x: (proxy.size.width * 0.48 * incomingBeamProgress) / 2,
                        y: midY
                    )
                    .opacity(spectrumBloom > 0.6 ? 0.35 : 0.85)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 28) {
                Spacer()

                Image("PrismBrandMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 176, height: 176)
                    .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 40, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                    )
                    .scaleEffect(prismScale)
                    .opacity(prismOpacity)

                VStack(spacing: 6) {
                    Text("PrismTV")
                        .font(PrismTypography.headlineLarge)
                        .foregroundStyle(PrismColors.textPrimary)
                        .tracking(-0.6)

                    Text("Kişisel Sinema ve Canlı Yayın")
                        .font(PrismTypography.bodyMedium)
                        .foregroundStyle(PrismColors.textSecondary)
                }
                .opacity(wordmarkOpacity)
                .offset(y: wordmarkOffset)

                Spacer()
                Spacer()
            }
            .padding(.horizontal, PrismSpacing.xl)
        }
        .task {
            await runLaunchChoreography()
        }
    }

    private func runLaunchChoreography() async {
        if reduceMotion || calmMotionOnly {
            incomingBeamProgress = 1.0
            prismScale = 1.0
            prismOpacity = 1.0
            spectrumBloom = 1.0
            wordmarkOpacity = 1.0
            wordmarkOffset = 0
            try? await Task.sleep(nanoseconds: 700_000_000)
            onFinished()
            return
        }

        withAnimation(.easeOut(duration: 0.42)) {
            incomingBeamProgress = 1.0
            prismOpacity = 1.0
        }

        try? await Task.sleep(nanoseconds: 220_000_000)

        withAnimation(.spring(response: 0.62, dampingFraction: 0.84)) {
            prismScale = 1.0
            spectrumBloom = 1.0
        }

        try? await Task.sleep(nanoseconds: 260_000_000)

        withAnimation(.spring(response: 0.48, dampingFraction: 0.90)) {
            wordmarkOpacity = 1.0
            wordmarkOffset = 0
        }

        try? await Task.sleep(nanoseconds: 950_000_000)
        onFinished()
    }
}
