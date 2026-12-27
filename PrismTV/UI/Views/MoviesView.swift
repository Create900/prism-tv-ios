import SwiftUI

public struct MoviesView: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Bindable private var viewModel: ChannelListViewModel
    @State private var activeHeroIndex: Int = 0
    @State private var isCategorySheetOpen: Bool = false

    private var isLandscapeCompact: Bool {
        verticalSizeClass == .compact
    }

    private let onOpenDetail: (StreamItem) -> Void
    private let onPlayMovie: (StreamItem, Double) -> Void
    private let onResumeMovieRecord: (WatchProgressRecord) -> Void
    private let onOpenSettings: () -> Void

    public init(
        viewModel: ChannelListViewModel,
        onOpenDetail: @escaping (StreamItem) -> Void,
        onPlayMovie: @escaping (StreamItem, Double) -> Void,
        onResumeMovieRecord: @escaping (WatchProgressRecord) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onOpenDetail = onOpenDetail
        self.onPlayMovie = onPlayMovie
        self.onResumeMovieRecord = onResumeMovieRecord
        self.onOpenSettings = onOpenSettings
    }

    private var activeCategoryLabel: String {
        if viewModel.selectedMovieCategory == ChannelListViewModel.favoritesFilterID {
            return "Favorilerim"
        }
        return viewModel.selectedMovieCategory == "all" ? "Tüm Filmler" : viewModel.selectedMovieCategory
    }

    private var isFiltered: Bool {
        viewModel.selectedMovieCategory != "all"
    }

    private var heroMovies: [StreamItem] {
        guard !isFiltered else { return [] }
        return Array(viewModel.movies.prefix(5))
    }

    private var spotlightBlockMovies: [StreamItem] {
        guard !isFiltered else { return [] }
        let heroIDs = Set(heroMovies.map(\.id))
        let distinct = viewModel.movies.filter { !heroIDs.contains($0.id) }
        if distinct.count >= 3 {
            return Array(distinct.prefix(3))
        }
        guard viewModel.movies.count > 4 else { return [] }
        return Array(viewModel.movies.dropFirst(1).prefix(3))
    }

    private var newReleases: [StreamItem] {
        guard !isFiltered else { return [] }
        let excluded = Set(heroMovies.map(\.id) + spotlightBlockMovies.map(\.id))
        let distinct = viewModel.movies.filter { !excluded.contains($0.id) }
        if !distinct.isEmpty {
            return Array(distinct.prefix(16))
        }
        let leadID = heroMovies.first?.id
        return Array(viewModel.movies.filter { $0.id != leadID }.prefix(16))
    }

    private var catalogMovies: [StreamItem] {
        guard !isFiltered else { return viewModel.movies }
        let exclude = Set(
            heroMovies.map(\.id) +
            spotlightBlockMovies.map(\.id) +
            newReleases.map(\.id)
        )
        let remaining = viewModel.movies.filter { !exclude.contains($0.id) }
        return remaining.isEmpty ? viewModel.movies : remaining
    }

    public var body: some View {
        ZStack(alignment: .top) {
            PrismColors.oledBlack
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    if !heroMovies.isEmpty {
                        editorialPosterStageHero
                    } else {
                        Color.clear.frame(height: 62)
                    }

                    if !viewModel.continueWatchingMovies.isEmpty && !isFiltered {
                        continueWatchingSection
                    }

                    if spotlightBlockMovies.count == 3 {
                        asymmetricCinemaSpotlight(movies: spotlightBlockMovies)
                    }

                    if !newReleases.isEmpty {
                        newReleasesShelf
                    }

                    catalogGridSection
                }
                .padding(.bottom, PrismSpacing.bottomTabClearance)
            }

            PrismTopOverlayBar(
                categoryLabel: activeCategoryLabel,
                categoryIcon: "film",
                onTapCategory: { isCategorySheetOpen = true },
                onTapSettings: onOpenSettings
            )
        }
        .sheet(isPresented: $isCategorySheetOpen) {
            PrismCategoryPickerSheet(
                title: "Film Kategorileri",
                allLabel: "Tüm Filmler",
                categories: viewModel.movieCategories,
                selectedCategory: viewModel.selectedMovieCategory,
                favoritesCount: viewModel.favoriteCount(for: .movie)
            ) { chosen in
                Task {
                    await viewModel.selectMovieCategory(chosen)
                }
            }
        }
    }

    // MARK: - Editorial Poster Stage Hero

    private var editorialPosterStageHero: some View {
        VStack(spacing: 12) {
            TabView(selection: $activeHeroIndex) {
                ForEach(Array(heroMovies.enumerated()), id: \.element.id) { index, item in
                    heroStageSlide(for: item)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: isLandscapeCompact ? 256 : 464)

            if heroMovies.count > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<heroMovies.count, id: \.self) { index in
                        let isCurrent = index == activeHeroIndex
                        Capsule()
                            .fill(isCurrent ? Color.white : Color.white.opacity(0.28))
                            .frame(width: isCurrent ? 16 : 5, height: 5)
                            .animation(PrismMotion.surfaceSpring, value: activeHeroIndex)
                    }
                }
            }
        }
    }

    private func heroStageSlide(for item: StreamItem) -> some View {
        ZStack(alignment: .bottom) {
            heroBackdropAura(for: item)

            if isLandscapeCompact {
                HStack(alignment: .center, spacing: 20) {
                    heroPosterButton(for: item, width: 112, height: 168, cornerRadius: PrismRadii.md)

                    VStack(alignment: .leading, spacing: 8) {
                        heroInfoBlock(for: item, alignment: .leading)
                        heroPlayButton(for: item)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 28)
                .padding(.top, 42)
                .padding(.bottom, 8)
            } else {
                VStack(spacing: 10) {
                    heroPosterButton(for: item, width: 184, height: 274, cornerRadius: PrismRadii.lg)
                    heroInfoBlock(for: item, alignment: .center)
                        .padding(.horizontal, 28)
                    heroPlayButton(for: item)
                }
                .padding(.top, 44)
                .padding(.bottom, 4)
            }
        }
    }

    private func heroBackdropAura(for item: StreamItem) -> some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    if let art = item.backdropURL ?? item.logoURL, let url = URL(string: art), !art.isEmpty {
                        CachedAsyncImage(url: url) { image in
                            image
                                .resizable()
                                .scaledToFill()
                                .blur(radius: 42)
                                .opacity(0.46)
                        } placeholder: {
                            Color.clear
                        }
                    } else {
                        RadialGradient(
                            colors: [PrismColors.editorialAmber.opacity(0.26), PrismColors.primaryContainer.opacity(0.14), .clear],
                            center: .top,
                            startRadius: 20,
                            endRadius: 340
                        )
                    }

                    LinearGradient(
                        colors: [
                            PrismColors.oledBlack.opacity(0.22),
                            PrismColors.oledBlack.opacity(0.58),
                            PrismColors.oledBlack
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .clipped()
            .ignoresSafeArea(edges: .top)
    }

    private func heroPosterButton(for item: StreamItem, width: CGFloat, height: CGFloat, cornerRadius: CGFloat) -> some View {
        Button {
            onOpenDetail(item)
        } label: {
            PrismPosterArtwork(
                urlString: item.logoURL ?? item.backdropURL,
                title: item.cleanTitle,
                cornerRadius: cornerRadius,
                tint: PrismColors.editorialAmber
            )
            .frame(width: width, height: height)
            .shadow(color: .black.opacity(0.65), radius: 26, y: 12)
        }
        .buttonStyle(PrismScaleButtonStyle())
        .accessibilityIdentifier("movies_hero_detail_button")
    }

    private func heroInfoBlock(for item: StreamItem, alignment: HorizontalAlignment) -> some View {
        let textAlignment: TextAlignment = alignment == .center ? .center : .leading
        return VStack(alignment: alignment, spacing: 4) {
            Text(item.cleanTitle)
                .font(PrismTypography.headlineMedium)
                .foregroundStyle(PrismColors.textPrimary)
                .multilineTextAlignment(textAlignment)
                .lineLimit(2)

            Text(metadataLine(for: item))
                .font(PrismTypography.labelMedium)
                .foregroundStyle(PrismColors.textSecondary)
                .lineLimit(1)

            if let synopsis = item.synopsis, !synopsis.isEmpty {
                Text(synopsis)
                    .font(PrismTypography.bodyMedium)
                    .foregroundStyle(PrismColors.textSecondary.opacity(0.85))
                    .multilineTextAlignment(textAlignment)
                    .lineLimit(isLandscapeCompact ? 1 : 2)
            }
        }
    }

    private func heroPlayButton(for item: StreamItem) -> some View {
        Button {
            onPlayMovie(item, 0)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                Text("Oynat")
                    .font(PrismTypography.labelLarge)
                    .fontWeight(.semibold)
            }
            .foregroundStyle(PrismColors.oledBlack)
            .padding(.horizontal, 28)
            .frame(height: 40)
            .background(Capsule().fill(Color.white))
        }
        .buttonStyle(PrismScaleButtonStyle())
        .accessibilityIdentifier("movies_hero_play_button")
    }

    // MARK: - "İzlemeye Devam Et" 16:9 Shelf

    private var continueWatchingSection: some View {
        let shape = RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "İzlemeye Devam Et")

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: PrismSpacing.md) {
                    ForEach(viewModel.continueWatchingMovies, id: \.streamID) { record in
                        Button {
                            onResumeMovieRecord(record)
                        } label: {
                            VStack(spacing: 0) {
                                PrismPosterArtwork(
                                    urlString: record.posterURLString,
                                    title: record.title,
                                    cornerRadius: 0,
                                    showsMonogram: false
                                )
                                .frame(width: 242, height: 108)
                                .clipped()

                                GeometryReader { proxy in
                                    ZStack(alignment: .leading) {
                                        Rectangle().fill(Color.white.opacity(0.22))
                                        Rectangle()
                                            .fill(Color.white)
                                            .frame(width: max(4, proxy.size.width * record.progressFraction))
                                    }
                                }
                                .frame(height: 2.5)

                                HStack(spacing: 6) {
                                    Text(record.title)
                                        .font(PrismTypography.labelLarge)
                                        .foregroundStyle(PrismColors.textPrimary)
                                        .lineLimit(1)

                                    Spacer(minLength: 4)

                                    Text("\(record.remainingMinutes) dk kaldı")
                                        .font(PrismTypography.labelSmall)
                                        .foregroundStyle(PrismColors.textSecondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .background(PrismColors.surfaceLow)
                            }
                            .frame(width: 242)
                            .clipShape(shape)
                            .overlay(shape.strokeBorder(PrismColors.subtleBorder, lineWidth: 0.75))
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

    // MARK: - Signature Asymmetric Editorial Block ("Sinema Vitrini")

    private func asymmetricCinemaSpotlight(movies: [StreamItem]) -> some View {
        let lead = movies[0]
        let topRight = movies[1]
        let bottomRight = movies[2]

        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Sinema Vitrini", showsChevron: false)

            HStack(spacing: 10) {
                Button {
                    onOpenDetail(lead)
                } label: {
                    ZStack(alignment: .bottomLeading) {
                        PrismPosterArtwork(
                            urlString: lead.logoURL ?? lead.backdropURL,
                            title: lead.cleanTitle,
                            cornerRadius: PrismRadii.md,
                            tint: PrismColors.editorialAmber
                        )

                        LinearGradient(
                            colors: [.clear, PrismColors.oledBlack.opacity(0.82)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                        .clipShape(RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(lead.cleanTitle)
                                .font(PrismTypography.titleMedium)
                                .foregroundStyle(PrismColors.textPrimary)
                                .lineLimit(2)
                            Text(metadataLine(for: lead))
                                .font(PrismTypography.labelSmall)
                                .foregroundStyle(PrismColors.textSecondary)
                                .lineLimit(1)
                        }
                        .padding(12)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 248)
                }
                .buttonStyle(PrismScaleButtonStyle())

                VStack(spacing: 10) {
                    spotlightCompactCard(topRight)
                    spotlightCompactCard(bottomRight)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }

    private func spotlightCompactCard(_ item: StreamItem) -> some View {
        Button {
            onOpenDetail(item)
        } label: {
            ZStack(alignment: .bottomLeading) {
                PrismPosterArtwork(
                    urlString: item.backdropURL ?? item.logoURL,
                    title: item.cleanTitle,
                    cornerRadius: PrismRadii.regular,
                    tint: PrismColors.primaryAccent
                )

                LinearGradient(
                    colors: [.clear, PrismColors.oledBlack.opacity(0.82)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .clipShape(RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.cleanTitle)
                        .font(PrismTypography.labelLarge)
                        .foregroundStyle(PrismColors.textPrimary)
                        .lineLimit(1)
                    Text(compactSubline(for: item))
                        .font(PrismTypography.labelSmall)
                        .foregroundStyle(PrismColors.textSecondary)
                        .lineLimit(1)
                }
                .padding(10)
            }
            .frame(height: 119)
        }
        .buttonStyle(PrismScaleButtonStyle())
    }

    // MARK: - "Yeni Eklenenler" Horizontal Shelf

    private var newReleasesShelf: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Yeni Eklenenler")

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(newReleases) { item in
                        moviePosterCard(item, width: 116)
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
            }
        }
    }

    // MARK: - Paginated 3-Column Catalog Grid

    private var catalogGridSection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            HStack {
                PrismSectionHeader(
                    title: isFiltered ? activeCategoryLabel : "Katalog",
                    showsChevron: false
                )

                Spacer()

                Menu {
                    ForEach(CatalogSortOrder.allCases) { order in
                        Button {
                            Task { await viewModel.selectMovieSortOrder(order) }
                        } label: {
                            if viewModel.movieSortOrder == order {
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
                        Text(viewModel.movieSortOrder.rawValue)
                            .font(PrismTypography.labelSmall)
                    }
                    .foregroundStyle(PrismColors.textPrimary)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .prismGlass(in: Capsule(), interactive: true)
                }
                .padding(.trailing, PrismSpacing.pageMargin)
            }

            if catalogMovies.isEmpty && !viewModel.isLoadingInitial {
                PrismEmptyCatalogView(
                    icon: "film",
                    title: "Bu kategoride film yok",
                    subtitle: "Farklı bir kategori seçerek tüm film arşivinize dönebilirsiniz.",
                    resetTitle: isFiltered ? "Tüm Filmleri Göster" : nil
                ) {
                    Task { await viewModel.selectMovieCategory("all") }
                }
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(catalogMovies) { item in
                        movieGridCell(item)
                            .onAppear {
                                Task {
                                    await viewModel.loadMoreMoviesIfNeeded(currentItem: item)
                                }
                            }
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
            }
        }
    }

    private func moviePosterCard(_ item: StreamItem, width: CGFloat) -> some View {
        Button {
            onOpenDetail(item)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                PrismPosterArtwork(
                    urlString: item.logoURL ?? item.backdropURL,
                    title: item.cleanTitle,
                    cornerRadius: PrismRadii.regular
                )
                .frame(width: width, height: width * 1.5)

                Text(item.cleanTitle)
                    .font(PrismTypography.labelLarge)
                    .foregroundStyle(PrismColors.textPrimary)
                    .lineLimit(1)

                Text(compactSubline(for: item))
                    .font(PrismTypography.labelSmall)
                    .foregroundStyle(PrismColors.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: width)
        }
        .buttonStyle(PrismScaleButtonStyle())
    }

    private func movieGridCell(_ item: StreamItem) -> some View {
        Button {
            onOpenDetail(item)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                PrismPosterArtwork(
                    urlString: item.logoURL ?? item.backdropURL,
                    title: item.cleanTitle,
                    cornerRadius: PrismRadii.regular
                )
                .aspectRatio(2.0 / 3.0, contentMode: .fit)

                Text(item.cleanTitle)
                    .font(PrismTypography.labelMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                    .lineLimit(1)

                Text(compactSubline(for: item))
                    .font(PrismTypography.labelSmall)
                    .foregroundStyle(PrismColors.textSecondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(PrismScaleButtonStyle())
    }

    private func metadataLine(for item: StreamItem) -> String {
        var parts: [String] = [item.cleanGroupTitle]
        if let year = item.year {
            parts.append(String(year))
        }
        if let rating = item.rating, rating > 0 {
            parts.append(String(format: "★ %.1f", rating))
        }
        return parts.joined(separator: " · ")
    }

    private func compactSubline(for item: StreamItem) -> String {
        var parts: [String] = []
        if let year = item.year {
            parts.append(String(year))
        }
        if let rating = item.rating, rating > 0 {
            parts.append(String(format: "★ %.1f", rating))
        }
        return parts.isEmpty ? item.cleanGroupTitle : parts.joined(separator: " · ")
    }
}
