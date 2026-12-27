import SwiftUI

public struct EPGGuideView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable private var viewModel: EPGViewModel

    private let sourceChannels: [StreamItem]
    private let sourceID: String?
    private let onPlayChannel: (StreamItem, [StreamItem], ChannelEPGPair?) -> Void

    private let pointsPerMinute: CGFloat = 3.8
    private let leftColumnWidth: CGFloat = 134
    private let rowHeight: CGFloat = 68

    public init(
        viewModel: EPGViewModel,
        channels: [StreamItem],
        sourceID: String? = nil,
        onPlayChannel: @escaping (StreamItem, [StreamItem], ChannelEPGPair?) -> Void
    ) {
        self.viewModel = viewModel
        self.sourceChannels = channels
        self.sourceID = sourceID
        self.onPlayChannel = onPlayChannel
    }

    private var timelineTotalWidth: CGFloat {
        let minutes = max(60, viewModel.windowEnd.timeIntervalSince(viewModel.windowStart) / 60.0)
        return CGFloat(minutes) * pointsPerMinute
    }

    private var halfHourSlots: [Date] {
        var slots: [Date] = []
        var cursor = viewModel.windowStart
        while cursor < viewModel.windowEnd {
            slots.append(cursor)
            cursor = cursor.addingTimeInterval(1800)
        }
        return slots
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                PrismColors.oledBlack.ignoresSafeArea()

                if viewModel.isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(PrismColors.primaryAccent)
                        Text("12 saatlik yayın rehberi yükleniyor...")
                            .font(PrismTypography.bodyMedium)
                            .foregroundStyle(PrismColors.textSecondary)
                    }
                } else if viewModel.channels.isEmpty {
                    PrismEmptyCatalogView(
                        icon: "calendar.badge.clock",
                        title: "TV Rehberi Bulunamadı",
                        subtitle: "Bu kaynak için henüz EPG verisi yok veya Ayarlar'dan EPG bağlantısı eklenebilir."
                    )
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Kanallar")
                                    .font(PrismTypography.labelMedium)
                                    .foregroundStyle(PrismColors.textSecondary)
                                    .frame(width: leftColumnWidth - 8, height: 34, alignment: .leading)
                                    .padding(.horizontal, 6)
                                    .background(PrismColors.surfaceLow)

                                LazyVStack(alignment: .leading, spacing: 6) {
                                    ForEach(viewModel.channels) { channel in
                                        channelLeftCell(channel)
                                    }
                                }
                                .padding(.top, 8)
                                .padding(.bottom, 28)
                            }
                            .frame(width: leftColumnWidth - 8, alignment: .leading)

                            ScrollView(.horizontal, showsIndicators: true) {
                                VStack(alignment: .leading, spacing: 0) {
                                    timelineSlotsHeaderRow

                                    LazyVStack(alignment: .leading, spacing: 6) {
                                        ForEach(viewModel.channels) { channel in
                                            channelTimelineRow(channel)
                                        }
                                    }
                                    .padding(.top, 8)
                                    .padding(.bottom, 28)
                                }
                            }
                        }
                        .padding(.horizontal, PrismSpacing.pageMargin)
                    }
                }
            }
            .navigationTitle("TV Rehberi (12 Saat)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Kapat") {
                        dismiss()
                    }
                    .foregroundStyle(PrismColors.primaryAccent)
                    .accessibilityIdentifier("epg_close_button")
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await viewModel.loadGuide(channels: sourceChannels, sourceID: sourceID)
        }
    }

    private var timelineSlotsHeaderRow: some View {
        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                ForEach(halfHourSlots, id: \.self) { slot in
                    Text(Self.slotFormatter.string(from: slot))
                        .font(PrismTypography.monoBadge)
                        .monospacedDigit()
                        .foregroundStyle(PrismColors.textSecondary)
                        .frame(width: 30 * pointsPerMinute, height: 34, alignment: .leading)
                        .padding(.leading, 4)
                        .overlay(
                            Rectangle()
                                .fill(PrismColors.subtleBorder)
                                .frame(width: 0.75),
                            alignment: .leading
                        )
                }
            }

            let nowOffset = CGFloat(Date().timeIntervalSince(viewModel.windowStart) / 60.0) * pointsPerMinute
            if nowOffset >= 0 && nowOffset <= timelineTotalWidth {
                Rectangle()
                    .fill(PrismColors.primaryAccent)
                    .frame(width: 2, height: 34)
                    .offset(x: nowOffset)
            }
        }
        .frame(width: timelineTotalWidth, height: 34, alignment: .leading)
        .background(PrismColors.surfaceLow)
    }

    private func channelLeftCell(_ channel: StreamItem) -> some View {
        Button {
            let pair = viewModel.currentPair(for: channel)
            dismiss()
            onPlayChannel(channel, viewModel.channels.isEmpty ? sourceChannels : viewModel.channels, pair)
        } label: {
            HStack(spacing: 8) {
                if let logo = channel.logoURL, let url = URL(string: logo), !logo.isEmpty {
                    CachedAsyncImage(url: url) { img in
                        img.resizable().scaledToFit().padding(4)
                    } placeholder: {
                        channelInitials(channel.cleanTitle)
                    }
                    .frame(width: 36, height: 28)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                } else {
                    channelInitials(channel.cleanTitle)
                        .frame(width: 36, height: 28)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                }

                Text(channel.cleanTitle)
                    .font(PrismTypography.labelLarge)
                    .foregroundStyle(PrismColors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(width: leftColumnWidth - 8, height: rowHeight, alignment: .leading)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(PrismColors.surface)
            )
        }
        .buttonStyle(PrismScaleButtonStyle())
    }

    private func channelTimelineRow(_ channel: StreamItem) -> some View {
        let programs = viewModel.programs(for: channel)
        let now = Date()

        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.025))
                .frame(width: timelineTotalWidth, height: rowHeight)

            if programs.isEmpty {
                Text("Program akışı bulunamadı — Oynatmak için kanala dokunun")
                    .font(PrismTypography.labelSmall)
                    .foregroundStyle(PrismColors.textMuted)
                    .padding(.leading, 12)
            } else {
                ForEach(programs) { program in
                    let clampedStart = max(program.startDate, viewModel.windowStart)
                    let clampedEnd = min(program.endDate, viewModel.windowEnd)
                    let offsetMins = max(0, clampedStart.timeIntervalSince(viewModel.windowStart) / 60.0)
                    let durMins = max(12, clampedEnd.timeIntervalSince(clampedStart) / 60.0)
                    let xOffset = CGFloat(offsetMins) * pointsPerMinute
                    let blockWidth = max(46, CGFloat(durMins) * pointsPerMinute - 3)
                    let isLiveNow = program.isLive(at: now)

                    Button {
                        let pair = ChannelEPGPair(current: program, next: nil)
                        dismiss()
                        onPlayChannel(channel, viewModel.channels.isEmpty ? sourceChannels : viewModel.channels, pair)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(program.title)
                                .font(PrismTypography.labelMedium)
                                .foregroundStyle(isLiveNow ? PrismColors.textPrimary : PrismColors.textSecondary)
                                .lineLimit(1)

                            Text(program.timeRangeText)
                                .font(PrismTypography.labelSmall)
                                .foregroundStyle(isLiveNow ? PrismColors.primaryAccent : PrismColors.textMuted)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .frame(width: blockWidth, height: rowHeight - 6, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isLiveNow ? PrismColors.primaryAccent.opacity(0.18) : PrismColors.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(
                                            isLiveNow ? PrismColors.primaryAccent.opacity(0.6) : PrismColors.subtleBorder,
                                            lineWidth: 0.75
                                        )
                                )
                        )
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                    .offset(x: xOffset)
                }
            }
        }
        .frame(width: timelineTotalWidth, height: rowHeight, alignment: .leading)
    }

    private func channelInitials(_ title: String) -> some View {
        let letters = title.split(whereSeparator: \.isWhitespace).prefix(2).compactMap { $0.first }
        let txt = letters.isEmpty ? String(title.prefix(2)) : String(letters)
        return Text(txt.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(PrismColors.textSecondary)
    }

    private static let slotFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "HH:mm"
        return f
    }()
}
