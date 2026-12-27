import SwiftUI

public struct ArchiveView: View {
    @Bindable private var viewModel: ArchiveViewModel
    @State private var isFilterSheetOpen = false
    @State private var isClearConfirmOpen = false
    @State private var selectedSeasonGroup: DownloadedSeriesGroup?

    private let onPlayOfflineStream: (String) -> Void
    private let onOpenSettings: () -> Void

    public init(
        viewModel: ArchiveViewModel,
        onPlayOfflineStream: @escaping (String) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onPlayOfflineStream = onPlayOfflineStream
        self.onOpenSettings = onOpenSettings
    }

    private var showSeriesSection: Bool {
        (viewModel.selectedFilter == .all || viewModel.selectedFilter == .series)
            && !viewModel.downloadedSeriesGroups.isEmpty
    }

    private var showMoviesSection: Bool {
        (viewModel.selectedFilter == .all || viewModel.selectedFilter == .movies)
            && !viewModel.downloadedMovies.isEmpty
    }

    public var body: some View {
        ZStack(alignment: .top) {
            AmbientAuraBackground(tint: PrismColors.primaryContainer, topHeight: 320)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: PrismSpacing.xl) {
                    Color.clear.frame(height: 54)

                    storageOverviewCard
                        .padding(.horizontal, PrismSpacing.pageMargin)

                    if !viewModel.activeDownloads.isEmpty {
                        activeTransfersSection
                    }

                    if !viewModel.failedDownloads.isEmpty {
                        failedTransfersSection
                    }

                    if showSeriesSection {
                        stackedSeriesVaultSection
                    }

                    if showMoviesSection {
                        offlineMoviesSection
                    }

                    if viewModel.activeDownloads.isEmpty
                        && viewModel.failedDownloads.isEmpty
                        && viewModel.downloadedSeriesGroups.isEmpty
                        && viewModel.downloadedMovies.isEmpty {
                        PrismEmptyCatalogView(
                            icon: "arrow.down.circle",
                            title: "Çevrimdışı Arşiviniz Boş",
                            subtitle: "Film veya dizi detay sayfalarından indirdiğiniz içerikler burada toplanır ve internetsiz oynatılır."
                        )
                    }
                }
                .padding(.bottom, PrismSpacing.bottomTabClearance)
            }

            PrismTopOverlayBar(
                categoryLabel: viewModel.selectedFilter.rawValue,
                categoryIcon: "arrow.down.circle",
                onTapCategory: { isFilterSheetOpen = true },
                onTapSettings: onOpenSettings
            )
        }
        .onAppear {
            viewModel.reload()
        }
        .confirmationDialog("Arşivi Filtrele", isPresented: $isFilterSheetOpen) {
            ForEach(ArchiveFilter.allCases, id: \.self) { filter in
                Button(filter.rawValue) {
                    viewModel.selectedFilter = filter
                }
            }
            Button("İptal", role: .cancel) {}
        }
        .confirmationDialog(
            "Tüm İndirmeleri Temizle",
            isPresented: $isClearConfirmOpen,
            titleVisibility: .visible
        ) {
            Button("Tüm Çevrimdışı Dosyaları Sil", role: .destructive) {
                viewModel.deleteAllDownloads()
            }
            Button("İptal", role: .cancel) {}
        } message: {
            Text("Cihazınızdaki tüm indirilen film ve dizi bölümleri silinecektir.")
        }
        .sheet(item: $selectedSeasonGroup) { group in
            DownloadedSeasonSheet(
                group: group,
                viewModel: viewModel,
                onPlayEpisode: { streamID in
                    selectedSeasonGroup = nil
                    onPlayOfflineStream(streamID)
                }
            )
        }
    }

    // MARK: - Compact Liquid Glass Storage Overview Card

    private var storageOverviewCard: some View {
        let breakdown = viewModel.storageBreakdown
        let total = max(breakdown.totalBytes, 1)
        let moviesRatio = Double(breakdown.moviesBytes) / Double(total)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(viewModel.formattedBytes(breakdown.totalBytes)) Kullanıldı")
                        .font(PrismTypography.titleLarge)
                        .foregroundStyle(PrismColors.textPrimary)
                    Text("\(breakdown.completedCount) İçerik · Filmler \(viewModel.formattedBytes(breakdown.moviesBytes)) · Diziler \(viewModel.formattedBytes(breakdown.seriesBytes))")
                        .font(PrismTypography.labelSmall)
                        .foregroundStyle(PrismColors.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                if breakdown.completedCount > 0 || !viewModel.activeDownloads.isEmpty || !viewModel.failedDownloads.isEmpty {
                    Button {
                        isClearConfirmOpen = true
                    } label: {
                        Text("Yönet")
                            .font(PrismTypography.labelMedium)
                            .foregroundStyle(PrismColors.primaryAccent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(PrismColors.surfaceHigh))
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                } else {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(PrismColors.primaryAccent)
                }
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(PrismColors.surfaceHighest)

                    HStack(spacing: 2) {
                        if breakdown.moviesBytes > 0 {
                            Capsule()
                                .fill(Color.white)
                                .frame(width: max(8, proxy.size.width * moviesRatio))
                        }
                        if breakdown.seriesBytes > 0 {
                            Capsule()
                                .fill(PrismColors.primaryAccent)
                        }
                    }
                    .clipShape(Capsule())
                }
            }
            .frame(height: 6)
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
    }

    // MARK: - Active Transfers ("İndiriliyor")

    private var activeTransfersSection: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "İndiriliyor", showsChevron: false)

            VStack(spacing: 10) {
                ForEach(viewModel.activeDownloads, id: \.streamID) { record in
                    HStack(spacing: 12) {
                        PrismPosterArtwork(
                            urlString: record.posterURLString,
                            title: record.title,
                            cornerRadius: PrismRadii.sm,
                            showsMonogram: false
                        )
                        .frame(width: 96, height: 54)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(record.title)
                                    .font(PrismTypography.titleMedium)
                                    .foregroundStyle(PrismColors.textPrimary)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                Text("%\(Int((record.progress * 100).rounded()))")
                                    .font(PrismTypography.monoBadge)
                                    .monospacedDigit()
                                    .foregroundStyle(PrismColors.primaryAccent)
                            }

                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(PrismColors.surfaceHighest)
                                    Capsule()
                                        .fill(PrismColors.primaryAccent)
                                        .frame(width: max(8, proxy.size.width * record.progress))
                                }
                            }
                            .frame(height: 3.5)

                            Text(viewModel.progressDetailText(for: record))
                                .font(PrismTypography.labelSmall)
                                .foregroundStyle(PrismColors.textSecondary)
                                .lineLimit(1)
                        }

                        Button {
                            if record.state == .paused {
                                viewModel.resume(streamID: record.streamID)
                            } else {
                                viewModel.pause(streamID: record.streamID)
                            }
                        } label: {
                            Image(systemName: record.state == .paused ? "play.fill" : "pause.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PrismColors.textPrimary)
                                .frame(width: 36, height: 36)
                                .prismGlass(in: Circle(), interactive: true)
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                        .accessibilityLabel(record.state == .paused ? "Devam Et" : "Duraklat")
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
                            .fill(PrismColors.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
                                    .strokeBorder(PrismColors.subtleBorder, lineWidth: 0.75)
                            )
                    )
                    .contextMenu {
                        Button(role: .destructive) {
                            viewModel.cancel(streamID: record.streamID)
                        } label: {
                            Label("İndirmeyi İptal Et", systemImage: "xmark.circle")
                        }
                    }
                }
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }

    // MARK: - Failed Transfers ("Başarısız İndirmeler")

    private var failedTransfersSection: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "Tamamlanamayan İndirmeler", showsChevron: false)

            VStack(spacing: 10) {
                ForEach(viewModel.failedDownloads, id: \.streamID) { record in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(record.title)
                                .font(PrismTypography.titleMedium)
                                .foregroundStyle(PrismColors.textPrimary)
                                .lineLimit(1)
                            Text(record.errorMessage ?? "Bağlantı kesildi.")
                                .font(PrismTypography.labelSmall)
                                .foregroundStyle(PrismColors.destructiveRed)
                                .lineLimit(2)
                        }

                        Spacer(minLength: 8)

                        Button {
                            viewModel.retry(streamID: record.streamID)
                        } label: {
                            Text("Tekrar Dene")
                                .font(PrismTypography.labelMedium)
                                .foregroundStyle(PrismColors.oledBlack)
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .background(Capsule().fill(Color.white))
                        }
                        .buttonStyle(PrismScaleButtonStyle())

                        Button {
                            viewModel.deleteDownload(streamID: record.streamID)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 13))
                                .foregroundStyle(PrismColors.destructiveRed)
                                .frame(width: 32, height: 32)
                                .prismGlass(in: Circle(), interactive: true)
                        }
                        .buttonStyle(PrismScaleButtonStyle())
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
                            .fill(PrismColors.destructiveRed.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
                                    .strokeBorder(PrismColors.destructiveRed.opacity(0.28), lineWidth: 0.75)
                            )
                    )
                }
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }

    // MARK: - Stacked Season Vault Cards ("İndirilen Diziler")

    private var stackedSeriesVaultSection: some View {
        VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "İndirilen Diziler", showsChevron: false)

            VStack(spacing: 12) {
                ForEach(viewModel.downloadedSeriesGroups) { group in
                    Button {
                        selectedSeasonGroup = group
                    } label: {
                        HStack(spacing: 16) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(PrismColors.surfaceHighest)
                                    .frame(width: 56, height: 80)
                                    .offset(x: 6, y: -4)
                                    .opacity(0.55)

                                PrismPosterArtwork(
                                    urlString: group.posterURL,
                                    title: group.seriesTitle,
                                    cornerRadius: 10
                                )
                                .frame(width: 56, height: 80)
                            }
                            .padding(.trailing, 4)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.seriesTitle)
                                    .font(PrismTypography.titleMedium)
                                    .foregroundStyle(PrismColors.textPrimary)
                                    .lineLimit(1)

                                Text("\(group.seasonNumber). Sezon · \(group.episodeCount) Bölüm")
                                    .font(PrismTypography.labelMedium)
                                    .foregroundStyle(PrismColors.textSecondary)

                                Text("\(viewModel.formattedBytes(group.totalBytes)) · Çevrimdışı Hazır")
                                    .font(PrismTypography.monoBadge)
                                    .foregroundStyle(PrismColors.textSecondary)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PrismColors.textSecondary)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
                                .fill(PrismColors.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
                                        .strokeBorder(PrismColors.hairline, lineWidth: 0.75)
                                )
                        )
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                    .contextMenu {
                        Button("Sezon İndirmelerini Sil", role: .destructive) {
                            viewModel.deleteSeriesGroup(group)
                        }
                    }
                }
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }

    // MARK: - Offline Movies ("İndirilen Filmler")

    private var offlineMoviesSection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

        return VStack(alignment: .leading, spacing: PrismSpacing.md) {
            PrismSectionHeader(title: "İndirilen Filmler", showsChevron: false)

            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(viewModel.downloadedMovies, id: \.streamID) { record in
                    Button {
                        onPlayOfflineStream(record.streamID)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack(alignment: .topTrailing) {
                                PrismPosterArtwork(
                                    urlString: record.posterURLString,
                                    title: record.title,
                                    cornerRadius: PrismRadii.regular
                                )
                                .aspectRatio(2.0 / 3.0, contentMode: .fit)

                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 24, height: 24)
                                    .background(
                                        Circle()
                                            .fill(PrismColors.oledBlack.opacity(0.65))
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                                            )
                                    )
                                    .padding(6)
                            }

                            Text(record.title)
                                .font(PrismTypography.labelMedium)
                                .foregroundStyle(PrismColors.textPrimary)
                                .lineLimit(1)

                            Text(viewModel.formattedBytes(record.fileSizeBytes))
                                .font(PrismTypography.monoBadge)
                                .foregroundStyle(PrismColors.textSecondary)
                        }
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                    .contextMenu {
                        Button("İndirmeyi Sil", role: .destructive) {
                            viewModel.deleteDownload(streamID: record.streamID)
                        }
                    }
                }
            }
            .padding(.horizontal, PrismSpacing.pageMargin)
        }
    }
}

private struct DownloadedSeasonSheet: View {
    @Environment(\.dismiss) private var dismiss
    let group: DownloadedSeriesGroup
    @Bindable var viewModel: ArchiveViewModel
    let onPlayEpisode: (String) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(group.episodes) { ep in
                    HStack(spacing: 12) {
                        Button {
                            onPlayEpisode(ep.streamID)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 24))
                                    .foregroundStyle(Color.white)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(ep.episodeNumber). \(ep.title)")
                                        .font(PrismTypography.titleMedium)
                                        .foregroundStyle(PrismColors.textPrimary)
                                        .lineLimit(1)
                                    Text(viewModel.formattedBytes(ep.fileSizeBytes))
                                        .font(PrismTypography.monoBadge)
                                        .foregroundStyle(PrismColors.textSecondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button(role: .destructive) {
                            viewModel.deleteDownload(streamID: ep.streamID)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 14))
                                .foregroundStyle(PrismColors.destructiveRed)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("\(group.seriesTitle) · \(group.seasonNumber). Sezon")
            .navigationBarTitleDisplayMode(.inline)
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
    }
}
