import SwiftUI

public struct SearchView: View {
    @Bindable private var viewModel: ChannelListViewModel
    @FocusState private var isSearchFocused: Bool

    private let onPlayLive: (StreamItem, [StreamItem], ChannelEPGPair?) -> Void
    private let onOpenMovieDetail: (StreamItem) -> Void
    private let onOpenSeriesQuery: (StreamItem) -> Void
    private let onBrowseCategory: (StreamKind, String) -> Void

    public init(
        viewModel: ChannelListViewModel,
        onPlayLive: @escaping (StreamItem, [StreamItem], ChannelEPGPair?) -> Void,
        onOpenMovieDetail: @escaping (StreamItem) -> Void,
        onOpenSeriesQuery: @escaping (StreamItem) -> Void,
        onBrowseCategory: @escaping (StreamKind, String) -> Void
    ) {
        self.viewModel = viewModel
        self.onPlayLive = onPlayLive
        self.onOpenMovieDetail = onOpenMovieDetail
        self.onOpenSeriesQuery = onOpenSeriesQuery
        self.onBrowseCategory = onBrowseCategory
    }

    private var trimmedQuery: String {
        viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var bestMatch: StreamItem? {
        viewModel.searchResults.first(where: { $0.kind != .live }) ?? viewModel.searchResults.first
    }

    private var liveMatches: [StreamItem] {
        viewModel.searchResults.filter { $0.kind == .live }
    }

    private var vodMatches: [StreamItem] {
        let leadID = bestMatch?.id
        return viewModel.searchResults.filter { $0.kind != .live && $0.id != leadID }
    }

    private var discoveryTiles: [CategorySummary] {
        var combined: [CategorySummary] = []
        combined.append(contentsOf: viewModel.movieCategories.prefix(4))
        combined.append(contentsOf: viewModel.seriesCategories.prefix(4))
        combined.append(contentsOf: viewModel.liveCategories.prefix(2))
        return combined
    }

    public var body: some View {
        ZStack(alignment: .top) {
            AmbientAuraBackground(tint: PrismColors.primaryContainer, topHeight: 320)

            VStack(spacing: 12) {
                searchHeaderBar
                    .padding(.top, 8)

                scopePillsRow

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: PrismSpacing.xl) {
                        if trimmedQuery.isEmpty {
                            if !viewModel.recentSearches.isEmpty {
                                recentSearchesSection
                            }
                            browseCategoriesSection
                        } else if viewModel.isSearching {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .tint(PrismColors.primaryAccent)
                                Text("Katalogda aranıyor...")
                                    .font(PrismTypography.bodyMedium)
                                    .foregroundStyle(PrismColors.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                        } else if viewModel.searchResults.isEmpty {
                            PrismEmptyCatalogView(
                                icon: "magnifyingglass",
                                title: "\"\(trimmedQuery)\" için sonuç bulunamadı",
                                subtitle: "Farklı bir anahtar kelime veya kapsam seçerek tekrar deneyin.",
                                resetTitle: "Aramayı Temizle"
                            ) {
                                viewModel.searchQuery = ""
                            }
                        } else {
                            if let lead = bestMatch {
                                bestMatchSection(lead)
                            }
                            if !liveMatches.isEmpty {
                                liveMatchesSection
                            }
                            if !vodMatches.isEmpty {
                                vodResultsSection
                            }
                            if viewModel.hasMoreSearchResults {
                                loadMoreResultsButton
                            }
                        }
                    }
                    .padding(.top, 6)
                    .padding(.bottom, PrismSpacing.bottomTabClearance)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Floating Liquid Glass Search Bar & Scope Pills

    private var searchHeaderBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(PrismColors.textSecondary)

            TextField(
                "",
                text: $viewModel.searchQuery,
                prompt: Text("Kanal, film veya dizi ara").foregroundStyle(PrismColors.textMuted)
            )
            .font(PrismTypography.bodyLarge)
            .foregroundStyle(PrismColors.textPrimary)
            .focused($isSearchFocused)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .accessibilityIdentifier("search_query_field")
            .onSubmit {
                isSearchFocused = false
                viewModel.recordSearchHistory(trimmedQuery)
            }

            if !viewModel.searchQuery.isEmpty {
                Button {
                    viewModel.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(PrismColors.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Temizle")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
        .prismGlass(in: Capsule(), interactive: true)
        .padding(.horizontal, PrismSpacing.pageMargin)
    }

    private var scopePillsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchScope.allCases, id: \.self) { scope in
                    let isSelected = viewModel.searchScope == scope
                    Button {
                        withAnimation(PrismMotion.stateChange) {
                            viewModel.searchScope = scope
                        }
                    } label: {
                        Text(scope.rawValue)
                            .font(PrismTypography.labelMedium)
                            .foregroundStyle(isSelected ? PrismColors.oledBlack : PrismColors.textPrimary)
                            .padding(.horizontal, 16)
                            .frame(height: 34)
                            .background {
                                if isSelected {
                                    Capsule().fill(Color.white)
                                } else {
                                    Capsule()
                                        .fill(PrismColors.surface)
                                        .overlay(Capsule().strokeBorder(PrismColors.subtleBorder, lineWidth: 0.75))
                                }
                            }
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                }
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }

    // MARK: - Grouped Results (Distinct Card Language per Type)

    private func bestMatchSection(_ item: StreamItem) -> some View {
        let shape = RoundedRectangle(cornerRadius: PrismRadii.lg, style: .continuous)
        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "En İyi Eşleşme", showsChevron: false)

            Button {
                openSearchItem(item)
            } label: {
                HStack(spacing: 14) {
                    PrismPosterArtwork(
                        urlString: item.logoURL ?? item.backdropURL,
                        title: item.cleanTitle,
                        cornerRadius: PrismRadii.regular,
                        tint: PrismColors.editorialAmber
                    )
                    .frame(width: 78, height: 116)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(kindDisplayLabel(item.kind))
                            .font(PrismTypography.labelSmall)
                            .foregroundStyle(PrismColors.primaryAccent)

                        Text(item.cleanTitle)
                            .font(PrismTypography.titleLarge)
                            .foregroundStyle(PrismColors.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text(metadataLine(for: item))
                            .font(PrismTypography.labelMedium)
                            .foregroundStyle(PrismColors.textSecondary)
                            .lineLimit(1)

                        Text(bestMatchSpecLine(for: item))
                            .font(PrismTypography.monoBadge)
                            .foregroundStyle(PrismColors.primaryAccent)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PrismColors.oledBlack)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(Color.white))
                }
                .padding(14)
                .background(
                    ZStack {
                        shape.fill(PrismColors.surface)
                        LinearGradient(
                            colors: [PrismColors.editorialAmber.opacity(0.14), Color.clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .clipShape(shape)
                    }
                    .overlay(shape.strokeBorder(PrismColors.hairline, lineWidth: 0.75))
                )
            }
            .buttonStyle(PrismScaleButtonStyle())
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }

    private var liveMatchesSection: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Canlı Kanallar", showsChevron: false)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(liveMatches) { channel in
                        let epg = channel.tvgID.flatMap { viewModel.epgMap[$0] }
                        Button {
                            viewModel.recordSearchHistory(trimmedQuery)
                            onPlayLive(channel, liveMatches, epg)
                        } label: {
                            HStack(spacing: 10) {
                                PrismPosterArtwork(
                                    urlString: channel.logoURL,
                                    title: channel.cleanTitle,
                                    cornerRadius: 16
                                )
                                .frame(width: 32, height: 32)
                                .clipShape(Circle())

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
                            .padding(.leading, 8)
                            .padding(.trailing, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(PrismColors.surface)
                                    .overlay(
                                        Capsule()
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

    private var vodResultsSection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Filmler ve Diziler", showsChevron: false)

            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(vodMatches) { item in
                    Button {
                        openSearchItem(item)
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

                            Text(item.year.map(String.init) ?? item.cleanGroupTitle)
                                .font(PrismTypography.labelSmall)
                                .foregroundStyle(PrismColors.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                }
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }

    private var recentSearchesSection: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            HStack {
                PrismSectionHeader(title: "Son Aramalar", showsChevron: false)
                Spacer()
                Button("Temizle") {
                    viewModel.clearSearchHistory()
                }
                .font(PrismTypography.labelMedium)
                .foregroundStyle(PrismColors.primaryAccent)
                .padding(.trailing, PrismSpacing.pageMargin)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(viewModel.recentSearches, id: \.self) { term in
                        HStack(spacing: 6) {
                            Button {
                                viewModel.searchQuery = term
                            } label: {
                                Text(term)
                                    .font(PrismTypography.labelMedium)
                                    .foregroundStyle(PrismColors.textPrimary)
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.removeSearchHistoryItem(term)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(PrismColors.textSecondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .prismGlass(in: Capsule(), interactive: true)
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
            }
        }
    }

    private var loadMoreResultsButton: some View {
        HStack {
            Spacer()
            Button {
                Task { await viewModel.loadMoreSearchResults() }
            } label: {
                HStack(spacing: 8) {
                    if viewModel.isLoadingMoreSearch {
                        ProgressView()
                            .scaleEffect(0.8)
                            .tint(PrismColors.textPrimary)
                    }
                    Text(viewModel.isLoadingMoreSearch ? "Yükleniyor..." : "Daha Fazla Yükle")
                        .font(PrismTypography.labelLarge)
                        .foregroundStyle(PrismColors.textPrimary)
                }
                .padding(.horizontal, 22)
                .frame(height: 40)
                .prismGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(PrismScaleButtonStyle())
            .disabled(viewModel.isLoadingMoreSearch)
            Spacer()
        }
    }

    // MARK: - Discovery Categories (Empty Search State)

    private var browseCategoriesSection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)
        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Kategorilere Göz At", showsChevron: false)

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(discoveryTiles) { tile in
                    let previewArt = categoryPreviewArtwork(for: tile)
                    Button {
                        onBrowseCategory(tile.kind, tile.name)
                    } label: {
                        ZStack(alignment: .trailing) {
                            if let previewArt, let url = URL(string: previewArt), !previewArt.isEmpty {
                                CachedAsyncImage(url: url) { img in
                                    img
                                        .resizable()
                                        .scaledToFill()
                                } placeholder: {
                                    Color.clear
                                }
                                .frame(width: 92, height: 84)
                                .clipped()
                                .opacity(0.45)
                                .mask(
                                    LinearGradient(
                                        colors: [.clear, .black.opacity(0.95)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(kindDisplayLabel(tile.kind))
                                        .font(PrismTypography.labelSmall)
                                        .foregroundStyle(PrismColors.primaryAccent)
                                    Spacer()
                                    Text("\(tile.itemCount)")
                                        .font(PrismTypography.monoBadge)
                                        .monospacedDigit()
                                        .foregroundStyle(PrismColors.textSecondary)
                                }
                                Text(tile.name)
                                    .font(PrismTypography.titleMedium)
                                    .foregroundStyle(PrismColors.textPrimary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(14)
                        }
                        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                        .background(
                            RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
                                .fill(PrismColors.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
                                        .strokeBorder(PrismColors.hairline, lineWidth: 0.75)
                                )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous))
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                }
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }

    // MARK: - Routing & Formatting Helpers

    private func openSearchItem(_ item: StreamItem) {
        viewModel.recordSearchHistory(trimmedQuery)
        switch item.kind {
        case .live:
            let epg = item.tvgID.flatMap { viewModel.epgMap[$0] }
            onPlayLive(item, viewModel.liveChannels, epg)
        case .movie:
            onOpenMovieDetail(item)
        case .series:
            onOpenSeriesQuery(item)
        }
    }

    private func kindDisplayLabel(_ kind: StreamKind) -> String {
        switch kind {
        case .live: return "Canlı Yayın"
        case .movie: return "Film"
        case .series: return "Dizi"
        }
    }

    private func metadataLine(for item: StreamItem) -> String {
        var parts = [item.cleanGroupTitle]
        if let year = item.year { parts.append(String(year)) }
        if let rating = item.rating, rating > 0 { parts.append(String(format: "★ %.1f", rating)) }
        return parts.joined(separator: " · ")
    }

    private func bestMatchSpecLine(for item: StreamItem) -> String {
        var specs: [String] = []
        if let badge = item.quality.badgeText {
            specs.append(badge)
        }
        specs.append(item.containerFormat.displayBadge)
        let preferredLang = UserDefaults.standard.string(forKey: "prism_preferred_lang") ?? "Türkçe"
        specs.append(preferredLang)
        return specs.joined(separator: " · ")
    }

    private func categoryPreviewArtwork(for tile: CategorySummary) -> String? {
        switch tile.kind {
        case .movie:
            return viewModel.movies.first(where: { $0.cleanGroupTitle == tile.name })?.logoURL
                ?? viewModel.movies.first?.logoURL
        case .series:
            return viewModel.seriesList.first(where: { $0.groupTitle == tile.name })?.posterURL
                ?? viewModel.seriesList.first?.posterURL
        case .live:
            return viewModel.liveChannels.first(where: { $0.cleanGroupTitle == tile.name })?.logoURL
                ?? viewModel.liveChannels.first?.logoURL
        }
    }
}
