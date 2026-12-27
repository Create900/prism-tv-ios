import SwiftUI

public struct SeriesDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var viewModel: DetailViewModel
    @State private var isSynopsisExpanded: Bool = false

    private var isLandscapeCompact: Bool {
        verticalSizeClass == .compact
    }

    private let series: SeriesSummary
    private let sourceID: String
    private let onPlayEpisode: (EpisodeItem, SeriesSummary, [EpisodeItem], Double) -> Void
    private let onSelectActor: (TMDBCastMember) -> Void
    private let onBack: (() -> Void)?

    public init(
        series: SeriesSummary,
        sourceID: String,
        repository: PlaylistRepository,
        downloadManager: OfflineDownloadManager,
        onPlayEpisode: @escaping (EpisodeItem, SeriesSummary, [EpisodeItem], Double) -> Void,
        onSelectActor: @escaping (TMDBCastMember) -> Void = { _ in },
        onBack: (() -> Void)? = nil
    ) {
        self.series = series
        self.sourceID = sourceID
        _viewModel = State(initialValue: DetailViewModel(repository: repository, downloadManager: downloadManager))
        self.onPlayEpisode = onPlayEpisode
        self.onSelectActor = onSelectActor
        self.onBack = onBack
    }

    public var body: some View {
        ZStack(alignment: .top) {
            PrismColors.oledBlack
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: PrismSpacing.xl) {
                    seriesHeroHeader

                    VStack(alignment: .leading, spacing: 18) {
                        primarySeriesCTA

                        actionRow

                        synopsisSection
                    }
                    .padding(.horizontal, PrismSpacing.pageMargin)

                    if let cast = viewModel.tmdbEnrichment?.cast, !cast.isEmpty {
                        castRailSection(cast)
                    }

                    seasonTabsBar

                    episodeListSection
                }
                .padding(.bottom, 42)
            }

            topBar
                .zIndex(10)
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .task(id: series.id) {
            await viewModel.loadSeries(series, sourceID: sourceID)
        }
        .onReceive(NotificationCenter.default.publisher(for: .prismPlaybackDidFinish)) { _ in
            viewModel.refreshEpisodeProgress()
        }
    }

    private var topBar: some View {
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
                .accessibilityIdentifier("series_detail_back_button")

                Spacer()

                Button {
                    viewModel.toggleFavorite()
                } label: {
                    Image(systemName: viewModel.isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(viewModel.isFavorite ? PrismColors.editorialAmber : PrismColors.textPrimary)
                        .frame(width: 38, height: 38)
                        .prismGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())
                .accessibilityLabel("Favori")
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
            .padding(.top, 8)
        }
    }

    private var seriesHeroHeader: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: isLandscapeCompact ? 196 : 340)
                .background {
                    ZStack {
                        if let art = viewModel.tmdbEnrichment?.backdropURL ?? series.backdropURL ?? series.posterURL,
                           let url = URL(string: art), !art.isEmpty {
                            CachedAsyncImage(url: url) { image in
                                image
                                    .resizable()
                                    .scaledToFill()
                            } placeholder: {
                                heroFallback
                            }
                        } else {
                            heroFallback
                        }

                        LinearGradient(
                            colors: [
                                PrismColors.oledBlack.opacity(0.24),
                                PrismColors.oledBlack.opacity(0.40),
                                PrismColors.oledBlack.opacity(0.92),
                                PrismColors.oledBlack
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                }
                .clipped()

            VStack(alignment: .leading, spacing: 7) {
                Text(series.title)
                    .font(PrismTypography.headlineLarge)
                    .foregroundStyle(PrismColors.textPrimary)
                    .multilineTextAlignment(.leading)

                Text(seriesMetadataLine)
                    .font(PrismTypography.labelMedium)
                    .foregroundStyle(PrismColors.textSecondary)
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
            .padding(.bottom, 6)
        }
    }

    private var heroFallback: some View {
        ZStack {
            PrismColors.surfaceLow
            RadialGradient(
                colors: [PrismColors.primaryContainer.opacity(0.28), PrismColors.editorialAmber.opacity(0.14), .clear],
                center: .top,
                startRadius: 20,
                endRadius: 340
            )
        }
    }

    private var primarySeriesCTA: some View {
        Button {
            if let ep = viewModel.resumeEpisode ?? viewModel.episodesForSelectedSeason.first ?? viewModel.allEpisodes.first {
                let startSec = (ep.id == viewModel.resumeEpisode?.id) ? viewModel.resumeSeconds : 0
                onPlayEpisode(ep, series, viewModel.allEpisodes, startSec)
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                Text(viewModel.primarySeriesCTA)
                    .font(PrismTypography.titleMedium)
                    .fontWeight(.semibold)
            }
            .foregroundStyle(PrismColors.oledBlack)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Capsule().fill(Color.white))
        }
        .buttonStyle(PrismScaleButtonStyle())
        .disabled(viewModel.allEpisodes.isEmpty)
    }

    private var actionRow: some View {
        HStack(spacing: 0) {
            actionButton(
                icon: viewModel.isFavorite ? "checkmark" : "plus",
                label: viewModel.isFavorite ? "Listemde" : "Listem"
            ) {
                viewModel.toggleFavorite()
            }

            actionButton(
                icon: "arrow.down",
                label: "Sezonu İndir"
            ) {
                viewModel.downloadSelectedSeason()
            }

            ShareLink(item: series.title) {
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

    private func actionButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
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

    @ViewBuilder
    private var synopsisSection: some View {
        let synopsis = viewModel.tmdbEnrichment?.synopsis ?? series.synopsis
        if let synopsis, !synopsis.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(synopsis)
                    .font(PrismTypography.bodyLarge)
                    .foregroundStyle(PrismColors.textSecondary)
                    .lineLimit(isSynopsisExpanded ? nil : 3)

                if synopsis.count > 100 {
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
                                    .lineLimit(1)

                                if let role = member.character, !role.isEmpty {
                                    Text(role)
                                        .font(.system(size: 10))
                                        .foregroundStyle(PrismColors.textMuted)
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

    // MARK: - Underlined Horizontal Season Tabs

    private var seasonTabsBar: some View {
        VStack(spacing: 0) {
            HStack {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 22) {
                        ForEach(viewModel.availableSeasons, id: \.self) { season in
                            let isSelected = viewModel.selectedSeason == season
                            Button {
                                withAnimation(PrismMotion.stateChange) {
                                    viewModel.selectedSeason = season
                                }
                            } label: {
                                VStack(spacing: 8) {
                                    Text("\(season). Sezon")
                                        .font(PrismTypography.titleMedium)
                                        .foregroundStyle(isSelected ? PrismColors.textPrimary : PrismColors.textSecondary)

                                    Rectangle()
                                        .fill(isSelected ? Color.white : Color.clear)
                                        .frame(height: 2)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, PrismSpacing.pageMargin)
                }

                Text("\(viewModel.episodesForSelectedSeason.count) Bölüm")
                    .font(PrismTypography.labelSmall)
                    .foregroundStyle(PrismColors.textMuted)
                    .padding(.trailing, PrismSpacing.pageMargin)
            }

            Rectangle()
                .fill(PrismColors.hairline)
                .frame(height: 0.75)
        }
    }

    // MARK: - Rich 16:9 Episode List

    private var episodeListSection: some View {
        let episodes = viewModel.episodesForSelectedSeason
        return LazyVStack(spacing: 0) {
            if viewModel.isLoading && viewModel.allEpisodes.isEmpty {
                ProgressView()
                    .tint(PrismColors.primaryAccent)
                    .padding(.vertical, 32)
            } else {
                ForEach(Array(episodes.enumerated()), id: \.element.id) { idx, episode in
                    episodeRow(episode)
                    if idx < episodes.count - 1 {
                        Rectangle()
                            .fill(Color.white.opacity(0.08))
                            .frame(height: 0.75)
                    }
                }
            }
        }
        .padding(.horizontal, PrismSpacing.pageMargin)
    }

    private func episodeRow(_ episode: EpisodeItem) -> some View {
        let dlRecord = viewModel.episodeDownloadStates[episode.id]
        let dlState = dlRecord?.state
        let watchProgress = viewModel.episodeProgressMap[episode.id]
        let watchedFraction = watchProgress?.progressFraction ?? 0
        let isCompleted = watchedFraction >= 0.90
        let isInProgress = !isCompleted && watchedFraction > 0.02
        let resumeSec = isInProgress ? (watchProgress?.positionSeconds ?? 0) : 0

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    onPlayEpisode(episode, series, viewModel.allEpisodes, resumeSec)
                } label: {
                    HStack(spacing: 12) {
                        ZStack(alignment: .bottom) {
                            ZStack {
                                PrismPosterArtwork(
                                    urlString: episode.thumbnailURL ?? series.backdropURL ?? series.posterURL,
                                    title: episode.title,
                                    cornerRadius: PrismRadii.sm,
                                    showsMonogram: false
                                )
                                .frame(width: 118, height: 68)

                                Circle()
                                    .fill(PrismColors.oledBlack.opacity(0.55))
                                    .frame(width: 30, height: 30)
                                    .overlay(
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(Color.white)
                                    )

                                if isCompleted {
                                    VStack {
                                        HStack {
                                            Spacer()
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 15))
                                                .foregroundStyle(PrismColors.primaryAccent)
                                                .background(Circle().fill(PrismColors.oledBlack))
                                        }
                                        Spacer()
                                    }
                                    .padding(5)
                                }
                            }
                            .frame(width: 118, height: 68)

                            if isInProgress {
                                GeometryReader { proxy in
                                    ZStack(alignment: .leading) {
                                        Rectangle().fill(Color.black.opacity(0.5))
                                        Rectangle()
                                            .fill(Color.white)
                                            .frame(width: max(4, proxy.size.width * min(max(watchedFraction, 0), 1)))
                                    }
                                }
                                .frame(height: 3)
                                .clipShape(Capsule())
                                .padding(.horizontal, 6)
                                .padding(.bottom, 5)
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(cleanEpisodeDisplayTitle(episode))
                                .font(PrismTypography.titleMedium)
                                .foregroundStyle(PrismColors.textPrimary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            HStack(spacing: 6) {
                                if let secs = episode.durationSeconds, secs > 60 {
                                    Text("\(secs / 60) dk")
                                        .font(PrismTypography.labelSmall)
                                        .foregroundStyle(PrismColors.textSecondary)
                                } else {
                                    Text(episode.shortCode)
                                        .font(PrismTypography.monoBadge)
                                        .foregroundStyle(PrismColors.textSecondary)
                                }

                                if isCompleted {
                                    Text("· İzlendi")
                                        .font(PrismTypography.labelSmall)
                                        .foregroundStyle(PrismColors.primaryAccent)
                                } else if isInProgress, let wp = watchProgress {
                                    Text("· \(wp.remainingMinutes) dk kaldı")
                                        .font(PrismTypography.labelSmall)
                                        .foregroundStyle(PrismColors.primaryAccent)
                                }
                            }
                        }

                        Spacer(minLength: 6)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PrismScaleButtonStyle())

                Button {
                    viewModel.toggleEpisodeDownload(episode)
                } label: {
                    Group {
                        if dlState == .downloading || dlState == .queued {
                            let pct = Int(((dlRecord?.progress ?? 0) * 100).rounded())
                            Text("%\(pct)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(PrismColors.primaryAccent)
                        } else {
                            Image(systemName: episodeDownloadIcon(dlState))
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(dlState == .completed ? PrismColors.primaryAccent : PrismColors.textSecondary)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .prismGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())
                .accessibilityLabel("Bölümü İndir")
            }

            if let epSynopsis = episode.synopsis, !epSynopsis.isEmpty {
                Text(epSynopsis)
                    .font(PrismTypography.bodyMedium)
                    .foregroundStyle(PrismColors.textSecondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 12)
    }

    private func cleanEpisodeDisplayTitle(_ episode: EpisodeItem) -> String {
        let parts = episode.title.components(separatedBy: " — ")
        let cleanTitle = parts.count > 1 ? parts.dropFirst().joined(separator: " — ") : episode.title
        return "\(episode.episodeNumber). Bölüm: \(cleanTitle)"
    }

    private func episodeDownloadIcon(_ state: OfflineDownloadState?) -> String {
        switch state {
        case .completed: return "checkmark"
        case .downloading, .queued: return "pause.fill"
        case .paused: return "play.fill"
        case .failed: return "arrow.clockwise"
        case .none: return "arrow.down"
        }
    }

    private var seriesMetadataLine: String {
        var parts = [series.groupTitle, "\(series.seasonCount) Sezon", "\(series.episodeCount) Bölüm"]
        if let year = series.year {
            parts.append(String(year))
        }
        if let rating = viewModel.tmdbEnrichment?.rating ?? series.rating, rating > 0 {
            parts.append(String(format: "★ %.1f", rating))
        }
        return parts.joined(separator: " · ")
    }
}
