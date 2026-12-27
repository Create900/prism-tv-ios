import SwiftUI

public struct LiveTVView: View {
    @Bindable private var viewModel: ChannelListViewModel
    @Bindable private var epgViewModel: EPGViewModel
    @State private var isCategorySheetOpen = false
    @State private var isEPGGuideOpen = false

    private let onPlayChannel: (StreamItem, [StreamItem], ChannelEPGPair?) -> Void
    private let onOpenSettings: () -> Void

    public init(
        viewModel: ChannelListViewModel,
        epgViewModel: EPGViewModel,
        onPlayChannel: @escaping (StreamItem, [StreamItem], ChannelEPGPair?) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.epgViewModel = epgViewModel
        self.onPlayChannel = onPlayChannel
        self.onOpenSettings = onOpenSettings
    }

    private var activeCategoryLabel: String {
        if viewModel.selectedLiveCategory == ChannelListViewModel.favoritesFilterID {
            return "Favorilerim"
        }
        return viewModel.selectedLiveCategory == "all" ? "Tümü" : viewModel.selectedLiveCategory
    }

    private var featuredLiveChannels: [StreamItem] {
        let favorites = viewModel.liveChannels.filter { viewModel.isFavorite($0.id) }
        if favorites.count >= 3 {
            return Array(favorites.prefix(8))
        }
        return Array(viewModel.liveChannels.prefix(8))
    }

    public var body: some View {
        ZStack(alignment: .top) {
            AmbientAuraBackground(tint: PrismColors.primaryContainer, topHeight: 340)

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: PrismSpacing.xl) {
                    Color.clear.frame(height: 54)

                    if !viewModel.recentLiveChannels.isEmpty {
                        recentLiveSection
                    }

                    if !featuredLiveChannels.isEmpty {
                        nowOnAirSection
                    }

                    channelListSection
                }
                .padding(.bottom, PrismSpacing.bottomTabClearance)
            }

            PrismTopOverlayBar(
                categoryLabel: activeCategoryLabel,
                categoryIcon: "tv",
                onTapCategory: { isCategorySheetOpen = true },
                onTapSettings: onOpenSettings
            )
        }
        .sheet(isPresented: $isCategorySheetOpen) {
            PrismCategoryPickerSheet(
                title: "Canlı TV Kategorileri",
                allLabel: "Tümü",
                categories: viewModel.liveCategories,
                selectedCategory: viewModel.selectedLiveCategory,
                favoritesCount: viewModel.favoriteCount(for: .live)
            ) { chosen in
                Task {
                    await viewModel.selectLiveCategory(chosen)
                }
            }
        }
        .fullScreenCover(isPresented: $isEPGGuideOpen) {
            EPGGuideView(
                viewModel: epgViewModel,
                channels: viewModel.liveChannels,
                sourceID: viewModel.activeSourceID,
                onPlayChannel: onPlayChannel
            )
        }
    }

    // MARK: - Son İzlenen Kanallar Yatay Şeridi

    private var recentLiveSection: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            HStack {
                PrismSectionHeader(title: "Son İzlenen Kanallar", showsChevron: false)
                Spacer()
                Button {
                    isEPGGuideOpen = true
                } label: {
                    HStack(spacing: 4) {
                        Text("TV Rehberi")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .font(PrismTypography.labelMedium)
                    .foregroundStyle(PrismColors.textSecondary)
                }
                .buttonStyle(PrismScaleButtonStyle())
                .accessibilityIdentifier("live_epg_guide_button")
                .padding(.trailing, PrismSpacing.pageMargin)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(viewModel.recentLiveChannels) { channel in
                        let epg = channel.tvgID.flatMap { viewModel.epgMap[$0] }
                        Button {
                            onPlayChannel(channel, viewModel.liveChannels, epg)
                        } label: {
                            HStack(spacing: 10) {
                                LiveChannelLogoPlate(
                                    urlString: channel.logoURL,
                                    title: channel.cleanTitle,
                                    width: 40,
                                    height: 28,
                                    cornerRadius: 7
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(channel.cleanTitle)
                                        .font(PrismTypography.labelLarge)
                                        .foregroundStyle(PrismColors.textPrimary)
                                        .lineLimit(1)
                                    Text(epg?.current?.title ?? channel.cleanGroupTitle)
                                        .font(PrismTypography.labelSmall)
                                        .foregroundStyle(PrismColors.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.white.opacity(0.05))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(PrismColors.subtleBorder, lineWidth: 0.75)
                                    )
                            )
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
            }
        }
    }

    // MARK: - Top Horizontal 16:9 "Şu An Yayında" Stage

    private var nowOnAirSection: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            HStack {
                PrismSectionHeader(title: "Şu An Yayında", showsChevron: false)
                if viewModel.recentLiveChannels.isEmpty {
                    Spacer()
                    Button {
                        isEPGGuideOpen = true
                    } label: {
                        HStack(spacing: 4) {
                            Text("TV Rehberi")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .font(PrismTypography.labelMedium)
                        .foregroundStyle(PrismColors.textSecondary)
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                    .accessibilityIdentifier("live_epg_guide_button")
                    .padding(.trailing, PrismSpacing.pageMargin)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: PrismSpacing.md) {
                    ForEach(featuredLiveChannels) { channel in
                        let epg = channel.tvgID.flatMap { viewModel.epgMap[$0] }
                        Button {
                            onPlayChannel(channel, viewModel.liveChannels, epg)
                        } label: {
                            nowOnAirCard(channel: channel, epg: epg)
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                        .accessibilityIdentifier("live_channel_card_\(channel.id)")
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
            }
        }
    }

    private func nowOnAirCard(channel: StreamItem, epg: ChannelEPGPair?) -> some View {
        let shape = RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
        let artworkURL = channel.backdropURL ?? channel.logoURL

        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [
                        PrismColors.primaryContainer.opacity(0.26),
                        PrismColors.surfaceHigh,
                        PrismColors.surfaceLow
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                if let artworkURL, let url = URL(string: artworkURL), !artworkURL.isEmpty {
                    CachedAsyncImage(url: url) { img in
                        img
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                }

                LinearGradient(
                    colors: [
                        PrismColors.oledBlack.opacity(0.22),
                        PrismColors.oledBlack.opacity(0.10),
                        PrismColors.oledBlack.opacity(0.42)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(spacing: 7) {
                    LiveChannelLogoPlate(
                        urlString: channel.logoURL,
                        title: channel.cleanTitle,
                        width: 20,
                        height: 20,
                        cornerRadius: 10
                    )
                    Text(channel.cleanTitle)
                        .font(PrismTypography.labelMedium)
                        .foregroundStyle(PrismColors.textPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .prismGlass(in: Capsule(), interactive: false)
                .padding(10)
            }
            .frame(height: 112)
            .clipped()

            if let current = epg?.current {
                epgSeamProgressBar(fraction: current.progress())
            } else {
                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(height: 2.5)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(epg?.current?.title ?? channel.cleanTitle)
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                    .lineLimit(1)

                Text(epg?.current?.timeRangeText ?? channel.cleanGroupTitle)
                    .font(PrismTypography.labelSmall)
                    .monospacedDigit()
                    .foregroundStyle(PrismColors.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(PrismColors.surface)
        }
        .frame(width: 248)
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

    private func epgSeamProgressBar(fraction: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.white.opacity(0.20))
                Rectangle()
                    .fill(Color.white)
                    .frame(width: max(4, proxy.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 2.5)
    }

    // MARK: - Full-Width Single-Column UHF Channel Rows

    private var channelListSection: some View {
        let groups = viewModel.groupedLiveChannels
        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            HStack {
                PrismSectionHeader(title: "Kanallar", showsChevron: false)
                Spacer()
                Text("\(max(viewModel.totalLiveChannelCount, groups.count)) Kanal")
                    .font(PrismTypography.monoBadge)
                    .monospacedDigit()
                    .foregroundStyle(PrismColors.textSecondary)
                    .padding(.trailing, PrismSpacing.pageMargin)
            }

            if groups.isEmpty && !viewModel.isLoadingInitial {
                PrismEmptyCatalogView(
                    icon: "tv",
                    title: "Bu kategoride kanal bulunamadı",
                    subtitle: "Farklı bir yayın grubu seçerek tüm kanallara dönebilirsiniz.",
                    resetTitle: viewModel.selectedLiveCategory == "all" ? nil : "Tüm Kanalları Göster"
                ) {
                    Task { await viewModel.selectLiveCategory("all") }
                }
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { idx, group in
                        let channel = group.primary
                        let epg = channel.tvgID.flatMap { viewModel.epgMap[$0] }
                        uhfChannelRow(group: group, epg: epg)
                            .onAppear {
                                if let lastID = viewModel.liveChannels.last?.id,
                                   group.variants.contains(where: { $0.id == lastID }) {
                                    Task {
                                        await viewModel.loadMoreLiveChannels()
                                    }
                                }
                            }

                        if idx < groups.count - 1 {
                            Rectangle()
                                .fill(Color.white.opacity(0.08))
                                .frame(height: 0.75)
                                .padding(.leading, 60)
                        }
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
            }
        }
    }

    private func uhfChannelRow(group: GroupedChannel, epg: ChannelEPGPair?) -> some View {
        let channel = group.primary
        let isFav = viewModel.isFavorite(channel.id)
        let displayName = group.hasMultipleQualities ? group.baseName : channel.cleanTitle

        return HStack(spacing: 12) {
            Button {
                onPlayChannel(channel, viewModel.liveChannels, epg)
            } label: {
                HStack(spacing: 12) {
                    LiveChannelLogoPlate(
                        urlString: channel.logoURL,
                        title: displayName,
                        width: 54,
                        height: 54,
                        cornerRadius: 14
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(displayName)
                                .font(PrismTypography.titleMedium)
                                .foregroundStyle(PrismColors.textPrimary)
                                .lineLimit(1)

                            if group.hasMultipleQualities {
                                Text("\(group.variants.count) Kalite")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(PrismColors.primaryAccent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(PrismColors.primaryAccent.opacity(0.14)))
                            }

                            Spacer(minLength: 4)

                            if let current = epg?.current {
                                Text(current.timeRangeText)
                                    .font(PrismTypography.labelSmall)
                                    .monospacedDigit()
                                    .foregroundStyle(PrismColors.textSecondary)
                                    .lineLimit(1)
                            }
                        }

                        if let current = epg?.current {
                            Text(current.title)
                                .font(PrismTypography.labelMedium)
                                .foregroundStyle(PrismColors.textSecondary)
                                .lineLimit(1)

                            epgProgressBar(fraction: current.progress())
                                .padding(.vertical, 1)

                            if let next = epg?.next {
                                Text("Sıradaki: \(next.title)")
                                    .font(PrismTypography.labelSmall)
                                    .foregroundStyle(PrismColors.textMuted)
                                    .lineLimit(1)
                            }
                        } else {
                            Text(channel.cleanGroupTitle)
                                .font(PrismTypography.labelMedium)
                                .foregroundStyle(PrismColors.textSecondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PrismScaleButtonStyle())

            HStack(spacing: 8) {
                if let badge = channel.quality.badgeText {
                    Text(badge)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(PrismColors.textPrimary.opacity(0.88))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .overlay(Capsule().strokeBorder(PrismColors.subtleBorder, lineWidth: 0.5))
                }

                Button {
                    viewModel.toggleFavorite(channel)
                } label: {
                    Image(systemName: isFav ? "heart.fill" : "heart")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isFav ? PrismColors.editorialAmber : PrismColors.textSecondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(PrismScaleButtonStyle())
                .accessibilityLabel(isFav ? "Favoriden Çıkar" : "Favorilere Ekle")
            }
        }
        .padding(.vertical, 11)
    }

    private func epgProgressBar(fraction: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.24))
                Capsule()
                    .fill(Color.white)
                    .frame(width: max(4, proxy.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 2)
    }
}

private struct LiveChannelLogoPlate: View {
    let urlString: String?
    let title: String
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(Color.white.opacity(0.06))

            if let urlString, let url = URL(string: urlString), !urlString.isEmpty {
                let isPreview = url.scheme == "prismpreview"
                CachedAsyncImage(url: url) { image in
                    if isPreview {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(6)
                    }
                } placeholder: {
                    monogramLabel
                }
            } else {
                monogramLabel
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(PrismColors.subtleBorder, lineWidth: 0.5))
    }

    private var monogramLabel: some View {
        let initials = title
            .split(whereSeparator: \.isWhitespace)
            .prefix(2)
            .compactMap { $0.first }
        let label = initials.isEmpty ? String(title.prefix(2)) : String(initials)
        return Text(label.uppercased())
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(PrismColors.textPrimary.opacity(0.84))
    }
}
