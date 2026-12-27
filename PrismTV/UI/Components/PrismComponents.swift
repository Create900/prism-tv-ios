import SwiftUI

// MARK: - Top Overlay Header Bar (Left Category Selector Pill + Right Settings Button)

public struct PrismTopOverlayBar: View {
    private let categoryLabel: String
    private let categoryIcon: String
    private let onTapCategory: () -> Void
    private let onTapSettings: () -> Void

    public init(
        categoryLabel: String,
        categoryIcon: String,
        onTapCategory: @escaping () -> Void,
        onTapSettings: @escaping () -> Void
    ) {
        self.categoryLabel = categoryLabel
        self.categoryIcon = categoryIcon
        self.onTapCategory = onTapCategory
        self.onTapSettings = onTapSettings
    }

    public var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [
                    PrismColors.oledBlack.opacity(0.76),
                    PrismColors.oledBlack.opacity(0.32),
                    PrismColors.oledBlack.opacity(0.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 112)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)

            PrismGlassGroup(spacing: 10) {
                HStack(spacing: PrismSpacing.md) {
                    Button(action: onTapCategory) {
                        HStack(spacing: 7) {
                            Image(systemName: categoryIcon)
                                .font(.system(size: 13, weight: .medium))
                            Text(categoryLabel)
                                .font(PrismTypography.labelLarge)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(PrismColors.textSecondary)
                        }
                        .foregroundStyle(PrismColors.textPrimary)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .prismGlass(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                    .accessibilityLabel("Kategori Seç: \(categoryLabel)")

                    Spacer(minLength: 12)

                    Button(action: onTapSettings) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(PrismColors.textPrimary)
                            .frame(width: 38, height: 38)
                            .prismGlass(in: Circle(), interactive: true)
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                    .accessibilityLabel("Ayarlar")
                    .accessibilityIdentifier("top_settings_button")
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
                .padding(.top, 6)
            }
        }
    }
}

// MARK: - Section Header

public struct PrismSectionHeader: View {
    private let title: String
    private let showsChevron: Bool
    private let action: (() -> Void)?

    public init(title: String, showsChevron: Bool = true, action: (() -> Void)? = nil) {
        self.title = title
        self.showsChevron = showsChevron
        self.action = action
    }

    public var body: some View {
        Group {
            if let action {
                Button(action: action) {
                    headerContent
                }
                .buttonStyle(.plain)
            } else {
                headerContent
            }
        }
        .padding(.horizontal, PrismSpacing.pageMargin)
    }

    private var headerContent: some View {
        HStack(spacing: 5) {
            Text(title)
                .font(PrismTypography.titleLarge)
                .foregroundStyle(PrismColors.textPrimary)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PrismColors.textSecondary)
            }
            Spacer()
        }
    }
}

// MARK: - Poster & Backdrop Artwork with Specular Rim & Monogram Fallback

public struct PrismPosterArtwork: View {
    private struct FallbackPalette {
        let top: Color
        let bottom: Color
        let glow: Color
    }

    private let urlString: String?
    private let title: String
    private let cornerRadius: CGFloat
    private let tint: Color
    private let showsMonogram: Bool

    public init(
        urlString: String?,
        title: String,
        cornerRadius: CGFloat = PrismRadii.md,
        tint: Color = PrismColors.primaryContainer,
        showsMonogram: Bool = true
    ) {
        self.urlString = urlString
        self.title = title
        self.cornerRadius = cornerRadius
        self.tint = tint
        self.showsMonogram = showsMonogram
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        fallbackView
            .overlay {
                if let urlString, let url = URL(string: urlString), !urlString.isEmpty {
                    CachedAsyncImage(url: url) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                }
            }
            .clipped()
            .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [PrismColors.specularTop, PrismColors.subtleBorder],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.75
            )
        )
    }

    private var fallbackView: some View {
        let palette = seededPalette(for: title)
        return ZStack {
            LinearGradient(
                colors: [
                    palette.top,
                    PrismColors.surface,
                    palette.bottom
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [palette.glow.opacity(0.32), Color.clear],
                center: .topTrailing,
                startRadius: 8,
                endRadius: 170
            )
            if showsMonogram {
                Text(monogram(for: title))
                    .font(PrismTypography.headlineMedium)
                    .foregroundStyle(PrismColors.textSecondary.opacity(0.72))
            }
        }
    }

    private func seededPalette(for title: String) -> FallbackPalette {
        let palettes = [
            FallbackPalette(top: Color(hex: 0x2A1D12), bottom: Color(hex: 0x0B0908), glow: PrismColors.editorialAmber),
            FallbackPalette(top: Color(hex: 0x132033), bottom: Color(hex: 0x070B12), glow: PrismColors.primaryContainer),
            FallbackPalette(top: Color(hex: 0x152623), bottom: Color(hex: 0x070D0C), glow: Color(hex: 0x4FD1C5)),
            FallbackPalette(top: Color(hex: 0x241729), bottom: Color(hex: 0x0B080E), glow: Color(hex: 0xB794F4)),
            FallbackPalette(top: Color(hex: 0x2B1619), bottom: Color(hex: 0x0D0708), glow: Color(hex: 0xF56565)),
            FallbackPalette(top: Color(hex: 0x18212C), bottom: Color(hex: 0x080B0F), glow: PrismColors.primaryAccent)
        ]
        let hash = title.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        let idx = abs(hash) % palettes.count
        return palettes[idx]
    }

    private func monogram(for title: String) -> String {
        let words = title.split(whereSeparator: \.isWhitespace)
        let letters = words.prefix(2).compactMap { $0.first }
        if !letters.isEmpty {
            return String(letters).uppercased()
        }
        return String(title.prefix(2)).uppercased()
    }
}

// MARK: - Interactive Spring Press ButtonStyle

public struct PrismScaleButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("prism_reduce_motion_pref") private var calmMotionOnly: Bool = false

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let suppressScale = reduceMotion || calmMotionOnly
        return configuration.label
            .scaleEffect(configuration.isPressed && !suppressScale ? 0.965 : 1.0)
            .animation(suppressScale ? nil : PrismMotion.pressSpring, value: configuration.isPressed)
    }
}

// MARK: - Category Picker Sheet

public struct PrismCategoryPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var searchText: String = ""

    private let title: String
    private let allLabel: String
    private let categories: [CategorySummary]
    private let selectedCategory: String
    private let favoritesCount: Int
    private let onSelect: (String) -> Void

    public init(
        title: String,
        allLabel: String,
        categories: [CategorySummary],
        selectedCategory: String,
        favoritesCount: Int = 0,
        onSelect: @escaping (String) -> Void
    ) {
        self.title = title
        self.allLabel = allLabel
        self.categories = categories
        self.selectedCategory = selectedCategory
        self.favoritesCount = favoritesCount
        self.onSelect = onSelect
    }

    private var filteredCategories: [CategorySummary] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return categories }
        return categories.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    categoryRow(
                        name: allLabel,
                        count: nil,
                        isSelected: selectedCategory == "all"
                    ) {
                        onSelect("all")
                        dismiss()
                    }

                    if favoritesCount > 0 || selectedCategory == "__favorites__" {
                        categoryRow(
                            name: "Favorilerim",
                            count: favoritesCount,
                            isSelected: selectedCategory == "__favorites__"
                        ) {
                            onSelect("__favorites__")
                            dismiss()
                        }
                    }

                    ForEach(filteredCategories) { cat in
                        categoryRow(
                            name: cat.name,
                            count: cat.itemCount,
                            isSelected: selectedCategory == cat.name
                        ) {
                            onSelect(cat.name)
                            dismiss()
                        }
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
                .padding(.vertical, PrismSpacing.md)
            }
            .background(PrismColors.oledBlack)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Kategori ara")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Kapat") {
                        dismiss()
                    }
                    .foregroundStyle(PrismColors.primaryAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationBackground(PrismColors.surfaceLowest)
    }

    private func categoryRow(
        name: String,
        count: Int?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(name)
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(isSelected ? PrismColors.primaryAccent : PrismColors.textPrimary)
                    .lineLimit(1)

                Spacer()

                if let count {
                    Text("\(count)")
                        .font(PrismTypography.monoBadge)
                        .monospacedDigit()
                        .foregroundStyle(PrismColors.textSecondary)
                }

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PrismColors.primaryAccent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
                    .fill(isSelected ? PrismColors.primaryAccent.opacity(0.14) : PrismColors.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
                    .strokeBorder(
                        isSelected ? PrismColors.primaryAccent.opacity(0.42) : PrismColors.subtleBorder,
                        lineWidth: 0.75
                    )
            )
        }
        .buttonStyle(PrismScaleButtonStyle())
    }
}

// MARK: - Empty Catalog State

public struct PrismEmptyCatalogView: View {
    private let icon: String
    private let title: String
    private let subtitle: String
    private let resetTitle: String?
    private let onReset: (() -> Void)?

    public init(
        icon: String,
        title: String,
        subtitle: String,
        resetTitle: String? = nil,
        onReset: (() -> Void)? = nil
    ) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.resetTitle = resetTitle
        self.onReset = onReset
    }

    public var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(PrismColors.textSecondary)

            Text(title)
                .font(PrismTypography.titleLarge)
                .foregroundStyle(PrismColors.textPrimary)
                .multilineTextAlignment(.center)

            Text(subtitle)
                .font(PrismTypography.bodyMedium)
                .foregroundStyle(PrismColors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)

            if let resetTitle, let onReset {
                Button(action: onReset) {
                    Text(resetTitle)
                        .font(PrismTypography.labelLarge)
                        .foregroundStyle(PrismColors.textPrimary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .prismGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 64)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
    }
}
