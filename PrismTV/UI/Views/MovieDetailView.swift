import SwiftUI

public struct MovieDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var viewModel: DetailViewModel
    @State private var isSynopsisExpanded: Bool = false

    private var isLandscapeCompact: Bool {
        verticalSizeClass == .compact
    }

    private let initialMovie: StreamItem
    private let onPlayMovie: (StreamItem, Double) -> Void
    private let onSelectSimilar: (StreamItem) -> Void
    private let onSelectActor: (TMDBCastMember) -> Void
    private let onBack: (() -> Void)?

    public init(
        movie: StreamItem,
        repository: PlaylistRepository,
        downloadManager: OfflineDownloadManager,
        onPlayMovie: @escaping (StreamItem, Double) -> Void,
        onSelectSimilar: @escaping (StreamItem) -> Void,
        onSelectActor: @escaping (TMDBCastMember) -> Void = { _ in },
        onBack: (() -> Void)? = nil
    ) {
        self.initialMovie = movie
        _viewModel = State(initialValue: DetailViewModel(repository: repository, downloadManager: downloadManager))
        self.onPlayMovie = onPlayMovie
        self.onSelectSimilar = onSelectSimilar
        self.onSelectActor = onSelectActor
        self.onBack = onBack
    }

    private var activeMovie: StreamItem {
        viewModel.movie ?? initialMovie
    }

    public var body: some View {
        ZStack(alignment: .top) {
            PrismColors.oledBlack
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: PrismSpacing.xl) {
                    heroHeader(activeMovie)

                    VStack(alignment: .leading, spacing: 18) {
                        primaryCTA(activeMovie)

                        actionIconRow(activeMovie)

                        streamSpecStrip(activeMovie)

                        synopsisBlock(activeMovie)
                    }
                    .padding(.horizontal, PrismSpacing.pageMargin)

                    if let cast = viewModel.tmdbEnrichment?.cast, !cast.isEmpty {
                        castRailSection(cast)
                    }

                    if !viewModel.similarMovies.isEmpty {
                        similarMoviesSection
                    }
                }
                .padding(.bottom, 42)
            }

            topFloatingNavigationBar
                .zIndex(10)
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .task(id: initialMovie.id) {
            await viewModel.loadMovie(initialMovie)
        }
        .onReceive(NotificationCenter.default.publisher(for: .prismPlaybackDidFinish)) { _ in
            viewModel.refreshEpisodeProgress()
        }
    }

    // MARK: - Top Navigation Bar

    private var topFloatingNavigationBar: some View {
        PrismGlassGroup(spacing: 10) {
            HStack {
                Button {
                    if let onBack {
                        onBack()
                    } else {
                        dismiss()
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PrismColors.textPrimary)
                        .frame(width: 38, height: 38)
                        .prismGlass(in: Circle(), interactive: true)
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .buttonStyle(PrismScaleButtonStyle())
                .accessibilityLabel("Geri")
                .accessibilityIdentifier("movie_detail_back_button")

                Spacer()

                Menu {
                    Button {
                        viewModel.toggleFavorite()
                    } label: {
                        Label(
                            viewModel.isFavorite ? "Listemden Çıkar" : "Listeme Ekle",
                            systemImage: viewModel.isFavorite ? "checkmark" : "plus"
                        )
                    }

                    Button {
                        viewModel.toggleOrCancelMovieDownload()
                    } label: {
                        Label(downloadButtonLabel, systemImage: downloadIconName)
                    }

                    Button {
                        onPlayMovie(activeMovie, viewModel.resumeSeconds)
                    } label: {
                        Label("Oynat", systemImage: "play.fill")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PrismColors.textPrimary)
                        .frame(width: 38, height: 38)
                        .prismGlass(in: Circle(), interactive: false)
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .accessibilityLabel("Seçenekler")
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
            .padding(.top, 8)
        }
    }

    // MARK: - Hero Artwork & Title

    private func heroHeader(_ item: StreamItem) -> some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: isLandscapeCompact ? 196 : 360)
                .background {
                    ZStack {
                        if let art = viewModel.tmdbEnrichment?.backdropURL ?? item.backdropURL ?? item.logoURL,
                           let url = URL(string: art), !art.isEmpty {
                            CachedAsyncImage(url: url) { image in
                                image
                                    .resizable()
                                    .scaledToFill()
                            } placeholder: {
                                fallbackHeroAura
                            }
                        } else {
                            fallbackHeroAura
                        }

                        LinearGradient(
                            colors: [
                                PrismColors.oledBlack.opacity(0.25),
                                PrismColors.oledBlack.opacity(0.35),
                                PrismColors.oledBlack.opacity(0.92),
                                PrismColors.oledBlack
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                }
                .clipped()

            VStack(spacing: 8) {
                Text(item.cleanTitle)
                    .font(PrismTypography.headlineLarge)
                    .foregroundStyle(PrismColors.textPrimary)
                    .multilineTextAlignment(.center)

                Text(movieMetadata(item))
                    .font(PrismTypography.labelMedium)
                    .foregroundStyle(PrismColors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 6)
        }
    }

    private var fallbackHeroAura: some View {
        ZStack {
            PrismColors.surfaceLow
            RadialGradient(
                colors: [PrismColors.editorialAmber.opacity(0.28), PrismColors.primaryContainer.opacity(0.16), .clear],
                center: .top,
                startRadius: 20,
                endRadius: 340
            )
        }
    }

    // MARK: - Primary CTA & 3-Icon Action Row

    private func primaryCTA(_ item: StreamItem) -> some View {
        let isResuming = viewModel.resumeSeconds > 20
        return Button {
            onPlayMovie(item, viewModel.resumeSeconds)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                Text(isResuming ? "Devam Et" : "Oynat")
                    .font(PrismTypography.titleMedium)
                    .fontWeight(.semibold)
            }
            .foregroundStyle(PrismColors.oledBlack)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Capsule().fill(Color.white))
        }
        .buttonStyle(PrismScaleButtonStyle())
    }

    private func actionIconRow(_ item: StreamItem) -> some View {
        HStack(spacing: 0) {
            detailActionItem(
                icon: viewModel.isFavorite ? "checkmark" : "plus",
                label: viewModel.isFavorite ? "Listemde" : "Listem"
            ) {
                viewModel.toggleFavorite()
            }

            detailActionItem(
                icon: downloadIconName,
                label: downloadButtonLabel
            ) {
                viewModel.toggleOrCancelMovieDownload()
            }

            ShareLink(item: item.cleanTitle) {
                VStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(PrismColors.textPrimary)
                        .frame(width: 44, height: 44)
                        .prismGlass(in: Circle(), interactive: true)
                    Text("Paylaş")
                        .font(PrismTypography.labelSmall)
                        .foregroundStyle(PrismColors.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(PrismScaleButtonStyle())
        }
    }

    private func detailActionItem(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(PrismColors.textPrimary)
                    .frame(width: 44, height: 44)
                    .prismGlass(in: Circle(), interactive: true)
                Text(label)
                    .font(PrismTypography.labelSmall)
                    .foregroundStyle(PrismColors.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(PrismScaleButtonStyle())
    }

    // MARK: - Subtle Stream Spec Strip & Synopsis

    private func streamSpecStrip(_ item: StreamItem) -> some View {
        let primarySpec: String
        if let qualityBadge = item.quality.badgeText {
            primarySpec = "\(qualityBadge) · \(item.containerFormat.displayBadge)"
        } else {
            primarySpec = item.containerFormat.displayBadge
        }

        return HStack(spacing: 8) {
            Spacer(minLength: 0)
            specPill(primarySpec)
            specPill("Çoklu Ses")
            specPill("Türkçe Altyazı")
            Spacer(minLength: 0)
        }
    }

    private func specPill(_ text: String) -> some View {
        Text(text)
            .font(PrismTypography.monoBadge)
            .foregroundStyle(PrismColors.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(PrismColors.surface)
                    .overlay(Capsule().strokeBorder(PrismColors.subtleBorder, lineWidth: 0.75))
            )
    }

    @ViewBuilder
    private func synopsisBlock(_ item: StreamItem) -> some View {
        let copy = viewModel.tmdbEnrichment?.synopsis
            ?? item.synopsis
            ?? "Kişisel IPTV arşivinizdeki bu yapım yüksek kaliteli ses ve görüntü seçenekleriyle izlenmeye hazır."
        VStack(alignment: .leading, spacing: 6) {
            Text(copy)
                .font(PrismTypography.bodyLarge)
                .foregroundStyle(PrismColors.textSecondary)
                .lineLimit(isSynopsisExpanded ? nil : 3)

            if copy.count > 100 {
                Button {
                    withAnimation(PrismMotion.surfaceSpring) {
                        isSynopsisExpanded.toggle()
                    }
                } label: {
                    Text(isSynopsisExpanded ? "daha az" : "devamı...")
                        .font(PrismTypography.labelMedium)
                        .fontWeight(.semibold)
                        .foregroundStyle(PrismColors.textPrimary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func castRailSection(_ cast: [TMDBCastMember]) -> some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Oyuncular", showsChevron: false)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(cast) { member in
                        Button {
                            onSelectActor(member)
                        } label: {
                            VStack(spacing: 6) {
                                PrismPosterArtwork(
                                    urlString: member.profileURL,
                                    title: member.name,
                                    cornerRadius: 34
                                )
                                .frame(width: 68, height: 68)
                                .clipShape(Circle())

                                Text(member.name)
                                    .font(PrismTypography.labelSmall)
                                    .foregroundStyle(PrismColors.textPrimary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)

                                if let role = member.character, !role.isEmpty {
                                    Text(role)
                                        .font(.system(size: 10))
                                        .foregroundStyle(PrismColors.textMuted)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 76)
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
            }
        }
    }

    // MARK: - Similar Movies Rail

    private var similarMoviesSection: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Benzer Filmler")

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(viewModel.similarMovies) { sim in
                        Button {
                            onSelectSimilar(sim)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PrismPosterArtwork(
                                    urlString: sim.logoURL ?? sim.backdropURL,
                                    title: sim.cleanTitle,
                                    cornerRadius: PrismRadii.regular
                                )
                                .frame(width: 116, height: 174)

                                Text(sim.cleanTitle)
                                    .font(PrismTypography.labelLarge)
                                    .foregroundStyle(PrismColors.textPrimary)
                                    .lineLimit(1)

                                let sub = similarSubline(for: sim)
                                if !sub.isEmpty {
                                    Text(sub)
                                        .font(PrismTypography.labelSmall)
                                        .foregroundStyle(PrismColors.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 116)
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                    }
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
            }
        }
    }

    private var downloadIconName: String {
        switch viewModel.downloadRecord?.state {
        case .completed: return "checkmark.circle.fill"
        case .downloading, .queued: return "pause.circle"
        case .paused: return "play.circle"
        case .failed: return "arrow.clockwise.circle"
        case .none: return "arrow.down.to.line"
        }
    }

    private var downloadButtonLabel: String {
        switch viewModel.downloadRecord?.state {
        case .completed:
            return "İndirildi"
        case .downloading, .queued:
            let pct = Int(((viewModel.downloadRecord?.progress ?? 0) * 100).rounded())
            return "%\(pct)"
        case .paused:
            return "Duraklatıldı"
        case .failed:
            return "Tekrar Dene"
        case .none:
            return "İndir"
        }
    }

    private func similarSubline(for item: StreamItem) -> String {
        var parts: [String] = []
        if let year = item.year { parts.append(String(year)) }
        if let rating = item.rating, rating > 0 {
            parts.append(String(format: "★ %.1f", rating))
        }
        return parts.joined(separator: " · ")
    }

    private func movieMetadata(_ item: StreamItem) -> String {
        var parts = [item.cleanGroupTitle]
        if let year = item.year { parts.append(String(year)) }
        if let tmdbMins = viewModel.tmdbEnrichment?.runtimeMinutes, tmdbMins > 0 {
            let hrs = tmdbMins / 60
            let rem = tmdbMins % 60
            parts.append(hrs > 0 ? "\(hrs) sa \(rem) dk" : "\(tmdbMins) dk")
        } else if let secs = item.durationSeconds, secs > 60 {
            let mins = secs / 60
            let hrs = mins / 60
            let rem = mins % 60
            parts.append(hrs > 0 ? "\(hrs) sa \(rem) dk" : "\(mins) dk")
        }
        if let rating = viewModel.tmdbEnrichment?.rating ?? item.rating, rating > 0 {
            parts.append(String(format: "★ %.1f", rating))
        }
        return parts.joined(separator: " · ")
    }
}
