import SwiftUI

public struct ActorFilmographyView: View {
    @Environment(\.dismiss) private var dismiss

    private let actor: TMDBCastMember
    @Bindable private var channelListVM: ChannelListViewModel
    private let onSelectMovie: (StreamItem) -> Void
    private let onSelectSeries: (SeriesSummary) -> Void

    @State private var matchedMovies: [StreamItem] = []
    @State private var matchedSeries: [SeriesSummary] = []
    @State private var totalCreditCount: Int = 0
    @State private var isLoading: Bool = true

    public init(
        actor: TMDBCastMember,
        channelListVM: ChannelListViewModel,
        onSelectMovie: @escaping (StreamItem) -> Void,
        onSelectSeries: @escaping (SeriesSummary) -> Void
    ) {
        self.actor = actor
        self.channelListVM = channelListVM
        self.onSelectMovie = onSelectMovie
        self.onSelectSeries = onSelectSeries
    }

    public var body: some View {
        ZStack(alignment: .top) {
            AmbientAuraBackground(tint: PrismColors.editorialAmber, topHeight: 300)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: PrismSpacing.xl) {
                    Color.clear.frame(height: 54)

                    actorHeaderCard

                    if isLoading {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(PrismColors.primaryAccent)
                            Text("Kütüphanenizdeki yapımlar eşleştiriliyor...")
                                .font(PrismTypography.bodyMedium)
                                .foregroundStyle(PrismColors.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else if matchedMovies.isEmpty && matchedSeries.isEmpty {
                        PrismEmptyCatalogView(
                            icon: "film.stack",
                            title: "Kütüphanende Yapım Bulunamadı",
                            subtitle: "\(actor.name) için TMDb'de \(totalCreditCount) yapım bulundu ancak aktif IPTV listenizde eşleşen film veya dizi yok."
                        )
                    } else {
                        if !matchedMovies.isEmpty {
                            matchedMoviesSection
                        }
                        if !matchedSeries.isEmpty {
                            matchedSeriesSection
                        }
                    }
                }
                .padding(.bottom, 42)
            }

            topBar
        }
        .navigationBarBackButtonHidden(true)
        .preferredColorScheme(.dark)
        .task(id: actor.id) {
            await loadMatches()
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PrismColors.textPrimary)
                    .frame(width: 38, height: 38)
                    .prismGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(PrismScaleButtonStyle())
            .accessibilityLabel("Geri")

            Spacer()
        }
        .padding(.horizontal, PrismSpacing.pageMargin)
        .padding(.top, 8)
    }

    private var actorHeaderCard: some View {
        HStack(spacing: 16) {
            PrismPosterArtwork(
                urlString: actor.profileURL,
                title: actor.name,
                cornerRadius: 42,
                tint: PrismColors.editorialAmber
            )
            .frame(width: 84, height: 84)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(actor.name)
                    .font(PrismTypography.headlineMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                    .lineLimit(2)

                if let role = actor.character, !role.isEmpty {
                    Text(role)
                        .font(PrismTypography.bodyMedium)
                        .foregroundStyle(PrismColors.textSecondary)
                        .lineLimit(1)
                }

                Text("Kütüphanendeki Yapımları")
                    .font(PrismTypography.labelSmall)
                    .foregroundStyle(PrismColors.primaryAccent)
                    .padding(.top, 2)
            }

            Spacer()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: PrismRadii.lg, style: .continuous)
                .fill(PrismColors.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: PrismRadii.lg, style: .continuous)
                        .strokeBorder(PrismColors.hairline, lineWidth: 0.75)
                )
        )
        .padding(.horizontal, PrismSpacing.pageMargin)
    }

    private var matchedMoviesSection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Kütüphanendeki Filmler (\(matchedMovies.count))", showsChevron: false)

            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(matchedMovies) { movie in
                    Button {
                        onSelectMovie(movie)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            PrismPosterArtwork(
                                urlString: movie.logoURL ?? movie.backdropURL,
                                title: movie.cleanTitle,
                                cornerRadius: PrismRadii.regular
                            )
                            .aspectRatio(2.0 / 3.0, contentMode: .fit)

                            Text(movie.cleanTitle)
                                .font(PrismTypography.labelMedium)
                                .foregroundStyle(PrismColors.textPrimary)
                                .lineLimit(1)

                            if let year = movie.year {
                                Text(String(year))
                                    .font(PrismTypography.labelSmall)
                                    .foregroundStyle(PrismColors.textSecondary)
                            }
                        }
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                }
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }

    private var matchedSeriesSection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Kütüphanendeki Diziler (\(matchedSeries.count))", showsChevron: false)

            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(matchedSeries) { series in
                    Button {
                        onSelectSeries(series)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            PrismPosterArtwork(
                                urlString: series.posterURL ?? series.backdropURL,
                                title: series.title,
                                cornerRadius: PrismRadii.regular
                            )
                            .aspectRatio(2.0 / 3.0, contentMode: .fit)

                            Text(series.title)
                                .font(PrismTypography.labelMedium)
                                .foregroundStyle(PrismColors.textPrimary)
                                .lineLimit(1)

                            Text("\(series.seasonCount) Sezon")
                                .font(PrismTypography.labelSmall)
                                .foregroundStyle(PrismColors.textSecondary)
                        }
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                }
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }

    private func loadMatches() async {
        isLoading = true
        defer { isLoading = false }

        let credits = await TMDBService.shared.fetchPersonCredits(personID: actor.id)
        totalCreditCount = credits.count

        var queryTitles: [String] = []
        for credit in credits {
            queryTitles.append(credit.title)
            if let orig = credit.originalTitle, !orig.isEmpty {
                queryTitles.append(orig)
            }
        }

        let matches = await channelListVM.matchCatalogItems(titles: queryTitles)
        matchedMovies = matches.movies
        matchedSeries = matches.series
    }
}
