import SwiftUI

public struct SeriesView: View {
    @Bindable private var viewModel: ChannelListViewModel
    @State private var isCategorySheetOpen: Bool = false

    private let onOpenSeriesDetail: (SeriesSummary) -> Void
    private let onResumeEpisodeRecord: (WatchProgressRecord) -> Void
    private let onOpenSettings: () -> Void

    public init(
        viewModel: ChannelListViewModel,
        onOpenSeriesDetail: @escaping (SeriesSummary) -> Void,
        onResumeEpisodeRecord: @escaping (WatchProgressRecord) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onOpenSeriesDetail = onOpenSeriesDetail
        self.onResumeEpisodeRecord = onResumeEpisodeRecord
        self.onOpenSettings = onOpenSettings
    }

    private var activeCategoryLabel: String {
        if viewModel.selectedSeriesCategory == ChannelListViewModel.favoritesFilterID {
            return "Favorilerim"
        }
        return viewModel.selectedSeriesCategory == "all" ? "Tüm Diziler" : viewModel.selectedSeriesCategory
    }

    private var isFiltered: Bool {
        viewModel.selectedSeriesCategory != "all"
    }

    private var heroSeries: SeriesSummary? {
        guard !isFiltered else { return nil }
        return viewModel.seriesList.first
    }

    private var platformPills: [String] {
        ["Tümü"] + viewModel.seriesCategories.prefix(10).map(\.name)
    }

    private var platformShelfSeries: [SeriesSummary] {
        let leadID = heroSeries?.id
        return Array(viewModel.seriesList.filter { $0.id != leadID }.prefix(14))
    }

    public var body: some View {
        ZStack(alignment: .top) {
            PrismColors.oledBlack
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: PrismSpacing.section) {
                    if let hero = heroSeries {
                        episodeFirstHero(hero)
                    } else {
                        Color.clear.frame(height: 62)
                    }

                    if !viewModel.continueWatchingEpisodes.isEmpty && !isFiltered {
                        continueEpisodesSection
                    }

                    if !viewModel.seriesCategories.isEmpty {
                        platformCollectionsSection
                    }

                    allSeriesGridSection
                }
                .padding(.bottom, PrismSpacing.bottomTabClearance)
            }

            PrismTopOverlayBar(
                categoryLabel: activeCategoryLabel,
                categoryIcon: "square.stack.3d.up",
                onTapCategory: { isCategorySheetOpen = true },
                onTapSettings: onOpenSettings
            )
        }
        .sheet(isPresented: $isCategorySheetOpen) {
            PrismCategoryPickerSheet(
                title: "Dizi Platformları & Türler",
                allLabel: "Tüm Diziler",
                categories: viewModel.seriesCategories,
                selectedCategory: viewModel.selectedSeriesCategory,
                favoritesCount: viewModel.favoriteCount(for: .series)
            ) { chosen in
                Task {
                    await viewModel.selectSeriesCategory(chosen)
                }
            }
        }
    }

    // MARK: - Episode-First Full-Bleed Hero (Distinct from Filmler)

    private func episodeFirstHero(_ series: SeriesSummary) -> some View {
        ZStack(alignment: .bottomLeading) {
            ZStack {
                if let art = series.backdropURL ?? series.posterURL, let url = URL(string: art), !art.isEmpty {
                    CachedAsyncImage(url: url) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        heroFallbackGradient
                    }
                } else {
                    heroFallbackGradient
                }

                LinearGradient(
                    colors: [
                        PrismColors.oledBlack.opacity(0.28),
                        PrismColors.oledBlack.opacity(0.45),
                        PrismColors.oledBlack.opacity(0.88),
                        PrismColors.oledBlack
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(height: 448)
            .clipped()

            VStack(alignment: .leading, spacing: 10) {
                Text(series.title)
                    .font(PrismTypography.headlineLarge)
                    .foregroundStyle(PrismColors.textPrimary)
                    .lineLimit(2)

                Text(seriesHeroMetadata(series))
                    .font(PrismTypography.labelMedium)
                    .foregroundStyle(PrismColors.textSecondary)

                if let synopsis = series.synopsis, !synopsis.isEmpty {
                    Text(synopsis)
                        .font(PrismTypography.bodyMedium)
                        .foregroundStyle(PrismColors.textSecondary)
                        .lineLimit(2)
                }

                HStack(spacing: 10) {
                    let activeProgress = viewModel.continueWatchingEpisodes.first(where: { $0.seriesKey == series.id })
                    Button {
                        if let activeProgress {
                            onResumeEpisodeRecord(activeProgress)
                        } else {
                            onOpenSeriesDetail(series)
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text(heroCTALabel(for: series))
                                .font(PrismTypography.labelLarge)
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(PrismColors.oledBlack)
                        .padding(.horizontal, 20)
                        .frame(height: 42)
                        .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                    .accessibilityIdentifier("series_hero_cta_button")

                    let isFav = viewModel.isFavorite(series.id)
                    Button {
                        let synthetic = StreamItem(
                            id: series.id,
                            sourceID: viewModel.activeSourceID ?? "",
                            kind: .series,
                            name: series.title,
                            cleanTitle: series.title,
                            groupTitle: series.groupTitle,
                            cleanGroupTitle: series.groupTitle,
                            streamURL: "",
                            logoURL: series.posterURL,
                            seriesKey: series.id
                        )
                        viewModel.toggleFavorite(synthetic)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isFav ? "checkmark" : "plus")
                                .font(.system(size: 13, weight: .semibold))
                            Text(isFav ? "Listemde" : "Listem")
                                .font(PrismTypography.labelLarge)
                        }
                        .foregroundStyle(PrismColors.textPrimary)
                        .padding(.horizontal, 16)
                        .frame(height: 42)
                        .prismGlass(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(PrismScaleButtonStyle())

                    Button {
                        onOpenSeriesDetail(series)
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(PrismColors.textPrimary)
                            .frame(width: 42, height: 42)
                            .prismGlass(in: Circle(), interactive: true)
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                    .accessibilityLabel("Bölümler ve Bilgi")
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
            .padding(.bottom, 10)
        }
    }

    private var heroFallbackGradient: some View {
        ZStack {
            PrismColors.surfaceLow
            RadialGradient(
                colors: [
                    PrismColors.primaryContainer.opacity(0.30),
                    PrismColors.editorialAmber.opacity(0.14),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 24,
                endRadius: 340
            )
        }
    }

    // MARK: - "Kaldığın Bölümler" Widescreen Episode Cards

    private var continueEpisodesSection: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Kaldığın Bölümler")

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: PrismSpacing.md) {
                    ForEach(viewModel.continueWatchingEpisodes, id: \.streamID) { record in
                        Button {
                            onResumeEpisodeRecord(record)
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                PrismPosterArtwork(
                                    urlString: record.posterURLString,
                                    title: record.title,
                                    cornerRadius: PrismRadii.regular
                                )
                                .frame(width: 236, height: 133)

                                LinearGradient(
                                    colors: [
                                        .clear,
                                        PrismColors.oledBlack.opacity(0.45),
                                        PrismColors.oledBlack.opacity(0.92)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .frame(height: 76)
                                .clipShape(RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous))

                                if let s = record.seasonNumber, let e = record.episodeNumber {
                                    VStack {
                                        HStack {
                                            Text("S\(s) · B\(e)")
                                                .font(PrismTypography.monoBadge)
                                                .foregroundStyle(PrismColors.textPrimary)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .prismGlass(in: Capsule(), interactive: false)
                                            Spacer()
                                        }
                                        Spacer()
                                    }
                                    .padding(9)
                                }

                                VStack(alignment: .leading, spacing: 6) {
                                    GeometryReader { proxy in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.white.opacity(0.28))
                                            Capsule()
                                                .fill(Color.white)
                                                .frame(width: max(4, proxy.size.width * record.progressFraction))
                                        }
                                    }
                                    .frame(height: 3)

                                    HStack(alignment: .bottom, spacing: 6) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            let parts = record.title.components(separatedBy: " · ")
                                            Text(parts.first ?? record.title)
                                                .font(PrismTypography.labelLarge)
                                                .foregroundStyle(PrismColors.textPrimary)
                                                .lineLimit(1)
                                            if parts.count > 1 {
                                                Text(parts.dropFirst().joined(separator: " · "))
                                                    .font(PrismTypography.labelSmall)
                                                    .foregroundStyle(PrismColors.textSecondary)
                                                    .lineLimit(1)
                                            }
                                        }

                                        Spacer(minLength: 4)

                                        Text("\(record.remainingMinutes) dk kaldı")
                                            .font(PrismTypography.labelSmall)
                                            .foregroundStyle(PrismColors.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.bottom, 9)
                            }
                            .frame(width: 236, height: 133)
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                        .contextMenu {
                            Button(role: .destructive) {
                                viewModel.removeFromContinueWatching(record)
                            } label: {
                                Label("Devam Et Listesinden Kaldır", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
            }
        }
    }

    // MARK: - "Platform Koleksiyonları" Filter Chips + Poster Shelf

    private var platformCollectionsSection: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Platform Koleksiyonları", showsChevron: false)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(platformPills, id: \.self) { pill in
                        let targetValue = (pill == "Tümü") ? "all" : pill
                        let isSelected = viewModel.selectedSeriesCategory == targetValue
                        Button {
                            Task { await viewModel.selectSeriesCategory(targetValue) }
                        } label: {
                            Text(pill)
                                .font(PrismTypography.labelMedium)
                                .foregroundStyle(isSelected ? PrismColors.oledBlack : PrismColors.textSecondary)
                                .padding(.horizontal, 14)
                                .frame(height: 30)
                                .background {
                                    if isSelected {
                                        Capsule().fill(Color.white)
                                    }
                                }
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                    }
                }
                .padding(4)
                .background(
                    Capsule()
                        .fill(PrismColors.surface)
                        .overlay(Capsule().strokeBorder(PrismColors.subtleBorder, lineWidth: 0.75))
                )
                .padding(.horizontal, PrismSpacing.pageMargin)
            }

            if !platformShelfSeries.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(platformShelfSeries) { item in
                            Button {
                                onOpenSeriesDetail(item)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    PrismPosterArtwork(
                                        urlString: item.posterURL ?? item.backdropURL,
                                        title: item.title,
                                        cornerRadius: PrismRadii.regular,
                                        tint: PrismColors.primaryContainer
                                    )
                                    .frame(width: 118, height: 177)

                                    Text(item.title)
                                        .font(PrismTypography.labelLarge)
                                        .foregroundStyle(PrismColors.textPrimary)
                                        .lineLimit(1)

                                    Text("\(item.seasonCount) Sezon")
                                        .font(PrismTypography.labelSmall)
                                        .foregroundStyle(PrismColors.textSecondary)
                                }
                                .frame(width: 118)
                            }
                            .buttonStyle(PrismScaleButtonStyle())
                        }
                    }
                    .padding(.horizontal, PrismSpacing.pageMargin)
                }
            }
        }
    }

    // MARK: - Paginated 3-Column Series Catalog

    private var allSeriesGridSection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            HStack {
                PrismSectionHeader(
                    title: isFiltered ? activeCategoryLabel : "Tüm Diziler",
                    showsChevron: false
                )

                Spacer()

                Menu {
                    ForEach(CatalogSortOrder.allCases) { order in
                        Button {
                            Task { await viewModel.selectSeriesSortOrder(order) }
                        } label: {
                            if viewModel.seriesSortOrder == order {
                                Label(order.rawValue, systemImage: "checkmark")
                            } else {
                                Text(order.rawValue)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                        Text(viewModel.seriesSortOrder.rawValue)
                            .font(PrismTypography.labelSmall)
                    }
                    .foregroundStyle(PrismColors.textPrimary)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .prismGlass(in: Capsule(), interactive: true)
                }
                .padding(.trailing, PrismSpacing.pageMargin)
            }

            if viewModel.seriesList.isEmpty && !viewModel.isLoadingInitial {
                PrismEmptyCatalogView(
                    icon: "square.stack.3d.up",
                    title: "Bu platformda dizi bulunamadı",
                    subtitle: "Farklı bir kategori seçerek tüm dizilere dönebilirsiniz.",
                    resetTitle: isFiltered ? "Tüm Dizileri Göster" : nil
                ) {
                    Task { await viewModel.selectSeriesCategory("all") }
                }
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(viewModel.seriesList) { item in
                        Button {
                            onOpenSeriesDetail(item)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PrismPosterArtwork(
                                    urlString: item.posterURL ?? item.backdropURL,
                                    title: item.title,
                                    cornerRadius: PrismRadii.regular
                                )
                                .aspectRatio(2.0 / 3.0, contentMode: .fit)

                                Text(item.title)
                                    .font(PrismTypography.labelMedium)
                                    .foregroundStyle(PrismColors.textPrimary)
                                    .lineLimit(1)

                                Text("\(item.seasonCount) Sezon · \(item.episodeCount) Bölüm")
                                    .font(PrismTypography.labelSmall)
                                    .foregroundStyle(PrismColors.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                        .onAppear {
                            Task {
                                await viewModel.loadMoreSeriesIfNeeded(currentSeries: item)
                            }
                        }
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
            }
        }
    }

    private func heroCTALabel(for series: SeriesSummary) -> String {
        if let activeProgress = viewModel.continueWatchingEpisodes.first(where: { $0.seriesKey == series.id }),
           let s = activeProgress.seasonNumber,
           let e = activeProgress.episodeNumber {
            return "S\(s) · B\(e)'e Devam Et"
        }
        return "1. Sezona Başla"
    }

    private func seriesHeroMetadata(_ series: SeriesSummary) -> String {
        var parts = [series.groupTitle, "\(series.seasonCount) Sezon"]
        if let year = series.year {
            parts.append(String(year))
        }
        return parts.joined(separator: " · ")
    }
}
