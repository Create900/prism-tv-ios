import Foundation
import Observation

@Observable
@MainActor
public final class EPGViewModel {
    private let repository: PlaylistRepository

    public private(set) var channels: [StreamItem] = []
    public private(set) var schedules: [String: [EPGProgram]] = [:]
    public private(set) var windowStart: Date = Date()
    public private(set) var windowEnd: Date = Date().addingTimeInterval(12 * 3600)
    public private(set) var isLoading: Bool = false

    public init(repository: PlaylistRepository) {
        self.repository = repository
    }

    public func loadGuide(channels sourceChannels: [StreamItem]) async {
        let now = Date()
        let calendar = Calendar.current
        let comps = calendar.dateComponents([.year, .month, .day, .hour], from: now)
        let flooredHour = calendar.date(from: comps) ?? now

        self.windowStart = flooredHour
        self.windowEnd = flooredHour.addingTimeInterval(12 * 3600)

        let targetChannels = sourceChannels.filter { $0.tvgID != nil && !($0.tvgID?.isEmpty ?? true) }
        self.channels = targetChannels.isEmpty ? Array(sourceChannels.prefix(40)) : targetChannels

        let tvgIDs = self.channels.compactMap(\.tvgID)
        guard !tvgIDs.isEmpty else {
            schedules = [:]
            return
        }

        isLoading = true
        defer { isLoading = false }

        if let fetched = try? await repository.fetchEPGSchedule(
            forTvgIDs: tvgIDs,
            from: windowStart,
            to: windowEnd
        ) {
            self.schedules = fetched
        }
    }

    public func programs(for channel: StreamItem) -> [EPGProgram] {
        guard let tvgID = channel.tvgID, !tvgID.isEmpty else { return [] }
        return schedules[tvgID] ?? []
    }

    public func currentPair(for channel: StreamItem) -> ChannelEPGPair? {
        let list = programs(for: channel)
        guard !list.isEmpty else { return nil }
        return EPGParser.currentAndNext(in: list)
    }
}
