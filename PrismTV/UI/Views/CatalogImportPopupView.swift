import SwiftUI

public struct CatalogImportPopupView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var haloAngle: Double = 0

    @Bindable private var viewModel: PlaylistViewModel

    public init(viewModel: PlaylistViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack {
            // Softly dimmed & frosted backdrop isolating the pop-up card
            PrismColors.oledBlack.opacity(0.68)
                .ignoresSafeArea()
                .background(.ultraThinMaterial)

            VStack(spacing: 20) {
                haloIconHeader

                VStack(spacing: 6) {
                    Text("Katalog Yükleniyor")
                        .font(PrismTypography.headlineMedium)
                        .foregroundStyle(PrismColors.textPrimary)

                    Text(viewModel.importProgress.phase)
                        .font(PrismTypography.bodyMedium)
                        .foregroundStyle(PrismColors.textSecondary)
                        .multilineTextAlignment(.center)
                }

                progressMeterSection

                liveCounterRow

                Button {
                    viewModel.cancelImport()
                } label: {
                    Text("İptal")
                        .font(PrismTypography.labelLarge)
                        .foregroundStyle(PrismColors.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .prismGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())
                .padding(.top, 2)
            }
            .padding(24)
            .frame(maxWidth: 342)
            .prismGlass(in: RoundedRectangle(cornerRadius: PrismRadii.xl, style: .continuous), interactive: false)
            .padding(.horizontal, 24)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) {
                haloAngle = 360
            }
        }
    }

    private var haloIconHeader: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    AngularGradient(
                        colors: [
                            PrismColors.primaryContainer,
                            PrismColors.editorialAmber,
                            PrismColors.primaryAccent.opacity(0.35),
                            PrismColors.primaryContainer
                        ],
                        center: .center
                    ),
                    lineWidth: 2.5
                )
                .frame(width: 80, height: 80)
                .rotationEffect(.degrees(haloAngle))

            Image("PrismBrandMark")
                .resizable()
                .scaledToFit()
                .frame(width: 62, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
    }

    private var progressMeterSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                GeometryReader { proxy in
                    let fraction = resolvedFraction
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(PrismColors.surfaceHighest)

                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white, PrismColors.primaryAccent],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(12, proxy.size.width * fraction))
                            .animation(.easeOut(duration: 0.25), value: fraction)
                    }
                }
                .frame(height: 5)

                if let pct = viewModel.importProgress.fractionCompleted {
                    Text("%\(Int((pct * 100).rounded()))")
                        .font(PrismTypography.monoBadge)
                        .monospacedDigit()
                        .foregroundStyle(PrismColors.primaryAccent)
                        .frame(minWidth: 38, alignment: .trailing)
                } else {
                    Text("Akışta")
                        .font(PrismTypography.monoBadge)
                        .foregroundStyle(PrismColors.primaryAccent)
                        .frame(minWidth: 46, alignment: .trailing)
                }
            }

            Text("\(formattedCount(viewModel.importProgress.parsedItems)) öğe işlendi")
                .font(PrismTypography.labelMedium)
                .foregroundStyle(PrismColors.textSecondary)
        }
    }

    private var liveCounterRow: some View {
        HStack(spacing: 8) {
            counterPill(
                value: viewModel.liveImportCounters.liveCount,
                label: "Canlı",
                accent: PrismColors.primaryAccent
            )
            counterPill(
                value: viewModel.liveImportCounters.movieCount,
                label: "Film",
                accent: PrismColors.editorialAmber
            )
            counterPill(
                value: viewModel.liveImportCounters.seriesCount,
                label: "Dizi",
                accent: PrismColors.textPrimary
            )
        }
    }

    private func counterPill(value: Int, label: String, accent: Color) -> some View {
        VStack(spacing: 3) {
            Text(formattedCount(value))
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(accent)
            Text(label)
                .font(PrismTypography.labelSmall)
                .foregroundStyle(PrismColors.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
                .fill(PrismColors.surfaceLow)
                .overlay(
                    RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
                        .strokeBorder(PrismColors.subtleBorder, lineWidth: 0.75)
                )
        )
    }

    private var resolvedFraction: Double {
        if let pct = viewModel.importProgress.fractionCompleted {
            return min(max(pct, 0.06), 1.0)
        }
        let parsed = Double(viewModel.importProgress.parsedItems)
        return min(0.92, 0.14 + (parsed / (parsed + 25_000)) * 0.78)
    }

    private func formattedCount(_ count: Int) -> String {
        Self.trFormatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }

    private static let trFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.numberStyle = .decimal
        return f
    }()
}
