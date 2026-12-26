import AVFoundation
import Foundation
#if canImport(SwiftData)
import SwiftData
#endif

public struct StorageBreakdown: Equatable, Sendable {
    public let totalBytes: Int64
    public let moviesBytes: Int64
    public let seriesBytes: Int64
    public let completedCount: Int

    public init(
        totalBytes: Int64 = 0,
        moviesBytes: Int64 = 0,
        seriesBytes: Int64 = 0,
        completedCount: Int = 0
    ) {
        self.totalBytes = totalBytes
        self.moviesBytes = moviesBytes
        self.seriesBytes = seriesBytes
        self.completedCount = completedCount
    }
}

#if canImport(SwiftData)
@MainActor
public final class BackgroundSessionRegistry {
    public static let shared = BackgroundSessionRegistry()

    private var completionHandlers: [String: () -> Void] = [:]

    private init() {}

    public func storeCompletionHandler(_ handler: @escaping () -> Void, for identifier: String) {
        completionHandlers[identifier] = handler
    }

    public func completeSession(identifier: String) {
        let handler = completionHandlers.removeValue(forKey: identifier)
        handler?()
    }
}

@MainActor
public final class OfflineDownloadManager: NSObject {
    public static var standardSessionIdentifier: String {
        "\(Bundle.main.bundleIdentifier ?? "com.prismtv.ios").downloads"
    }

    public static var hlsSessionIdentifier: String {
        "\(Bundle.main.bundleIdentifier ?? "com.prismtv.ios").hlsdownloads"
    }

    private let modelContext: ModelContext
    private let notificationService: LocalNotificationService?
    private let downloadsDirectory: URL
    private let resumeDirectory: URL

    private var activeTasks: [String: URLSessionDownloadTask] = [:]
    #if os(iOS)
    private struct PendingHLSAsset {
        let taskIdentifier: Int
        let location: URL
        let bookmarkData: Data
        let fileSize: Int64?
    }
    private var activeAssetTasks: [String: URLSessionTask] = [:]
    private var hlsSession: AVAssetDownloadURLSession?
    private var pendingHLSBookmarks: [String: PendingHLSAsset] = [:]
    private var completedHLSTaskIDs: Set<Int> = []
    private var cancelledHLSTaskIDs: Set<Int> = []
    #endif

    private var observers: [UUID: @MainActor () -> Void] = [:]
    private var lastByteSampleByID: [String: (timestamp: TimeInterval, bytes: Int64)] = [:]
    private var bytesPerSecondByID: [String: Double] = [:]
    private var lastSavedProgressByID: [String: Double] = [:]
    private var pausedByPlaybackIDs: Set<String> = []
    private var pendingPauseWrites: [String: Task<Void, Never>] = [:]
    private var session: URLSession!

    public private(set) var allowsCellularDownloads: Bool
    public private(set) var isPausedForPlayback: Bool = false

    public init(
        modelContext: ModelContext,
        notificationService: LocalNotificationService? = nil,
        configuration: URLSessionConfiguration? = nil
    ) {
        self.modelContext = modelContext
        self.notificationService = notificationService
        let wifiOnly = UserDefaults.standard.bool(forKey: "prism_wifi_only_downloads")
        self.allowsCellularDownloads = !wifiOnly

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        var dir = appSupport.appendingPathComponent("PrismTV/Downloads", isDirectory: true)
        let rDir = dir.appendingPathComponent(".resume", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: rDir, withIntermediateDirectories: true)

        var exclusionValues = URLResourceValues()
        exclusionValues.isExcludedFromBackup = true
        try? dir.setResourceValues(exclusionValues)

        self.downloadsDirectory = dir
        self.resumeDirectory = rDir
        super.init()

        let resolvedConfig: URLSessionConfiguration
        if let configuration {
            resolvedConfig = configuration
        } else {
            #if os(iOS)
            let bg = URLSessionConfiguration.background(withIdentifier: Self.standardSessionIdentifier)
            bg.isDiscretionary = false
            bg.sessionSendsLaunchEvents = true
            bg.allowsCellularAccess = self.allowsCellularDownloads
            resolvedConfig = bg
            #else
            let cfg = URLSessionConfiguration.default
            cfg.allowsCellularAccess = self.allowsCellularDownloads
            resolvedConfig = cfg
            #endif
        }
        resolvedConfig.httpAdditionalHeaders = ["User-Agent": NetworkConfig.userAgent]
        self.session = URLSession(configuration: resolvedConfig, delegate: self, delegateQueue: nil)

        #if os(iOS)
        let hlsConfig = URLSessionConfiguration.background(withIdentifier: Self.hlsSessionIdentifier)
        hlsConfig.isDiscretionary = false
        hlsConfig.sessionSendsLaunchEvents = true
        hlsConfig.allowsCellularAccess = self.allowsCellularDownloads
        self.hlsSession = AVAssetDownloadURLSession(
            configuration: hlsConfig,
            assetDownloadDelegate: self,
            delegateQueue: nil
        )
        #endif

        Task { @MainActor [weak self] in
            await self?.reconcileActiveTasksOnLaunch()
        }
    }

    // MARK: - Multi-Observer Subscription

    @discardableResult
    public func addObserver(_ handler: @escaping @MainActor () -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        return id
    }

    public func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    private func notifyObservers() {
        for handler in observers.values {
            handler()
        }
    }

    // MARK: - Public Controls

    public func setAllowsCellular(_ allowed: Bool) {
        allowsCellularDownloads = allowed
        UserDefaults.standard.set(!allowed, forKey: "prism_wifi_only_downloads")
    }

    public func speedBytesPerSecond(for streamID: String) -> Double? {
        bytesPerSecondByID[streamID]
    }

    public func enqueue(item: StreamItem) {
        guard item.kind != .live, let url = URL(string: item.streamURL) else { return }

        if let existing = fetchRecord(streamID: item.id) {
            switch existing.state {
            case .downloading, .queued:
                return
            case .completed:
                if let local = localFileURL(for: existing), FileManager.default.fileExists(atPath: local.path) {
                    return
                }
            case .paused, .failed:
                break
            }
        }

        let isHLS = (item.containerFormat == .hls) || (url.pathExtension.lowercased() == "m3u8")
        let ext = isHLS ? "movpkg" : Self.fileExtension(from: url, fallback: item.containerFormat)
        let relativeName = Self.safeFilename(for: item.id, ext: ext)

        let record = fetchRecord(streamID: item.id) ?? OfflineDownloadRecord(
            streamID: item.id,
            sourceID: item.sourceID,
            kind: item.kind,
            seriesKey: item.seriesKey,
            seasonNumber: item.seasonNumber,
            episodeNumber: item.episodeNumber,
            title: item.cleanTitle,
            posterURLString: item.logoURL ?? item.backdropURL,
            sourceURLString: item.streamURL,
            localRelativePath: relativeName,
            state: .downloading
        )
        record.sourceURLString = item.streamURL
        record.localRelativePath = isHLS ? nil : relativeName
        record.bookmarkData = nil
        record.errorMessage = nil
        record.updatedAt = Date()
        if record.modelContext == nil {
            modelContext.insert(record)
        }

        if hasActiveTransfer || isPausedForPlayback {
            record.state = .queued
            try? modelContext.save()
            notifyObservers()
            return
        }

        record.state = .downloading
        try? modelContext.save()

        if let notifService = notificationService {
            Task { @MainActor in
                await notifService.requestAuthorizationIfNotDetermined()
            }
        }

        startTransfer(streamID: item.id, title: item.cleanTitle, url: url, isHLS: isHLS)
        notifyObservers()
    }

    public func enqueueEpisode(
        _ episode: EpisodeItem,
        sourceID: String,
        seriesTitle: String,
        posterURL: String?
    ) {
        let synthetic = StreamItem(
            id: episode.id,
            sourceID: sourceID,
            kind: .series,
            name: "\(seriesTitle) · \(episode.shortCode)",
            cleanTitle: "\(seriesTitle) — \(episode.title)",
            groupTitle: seriesTitle,
            cleanGroupTitle: seriesTitle,
            streamURL: episode.streamURL,
            logoURL: posterURL ?? episode.thumbnailURL,
            containerFormat: episode.containerFormat,
            seriesKey: episode.seriesKey,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber,
            durationSeconds: episode.durationSeconds
        )
        enqueue(item: synthetic)
    }

    public func pause(streamID: String) {
        bytesPerSecondByID.removeValue(forKey: streamID)
        lastByteSampleByID.removeValue(forKey: streamID)

        if let task = activeTasks.removeValue(forKey: streamID) {
            let resumeFileURL = resumeFile(for: streamID)
            pendingPauseWrites[streamID]?.cancel()
            let writeTask = Task { @MainActor [weak self] in
                let resumeData: Data? = await withCheckedContinuation { continuation in
                    task.cancel { data in
                        continuation.resume(returning: data)
                    }
                }
                guard !Task.isCancelled else {
                    self?.pendingPauseWrites.removeValue(forKey: streamID)
                    return
                }
                if let resumeData {
                    try? resumeData.write(to: resumeFileURL, options: .atomic)
                }
                self?.pendingPauseWrites.removeValue(forKey: streamID)
            }
            pendingPauseWrites[streamID] = writeTask
        }
        #if os(iOS)
        if let hlsTask = activeAssetTasks.removeValue(forKey: streamID) {
            hlsTask.cancel()
        }
        #endif

        if let record = fetchRecord(streamID: streamID) {
            record.state = .paused
            record.updatedAt = Date()
            try? modelContext.save()
            notifyObservers()
        }
        processNextQueuedDownloadIfNeeded()
    }

    public func resume(streamID: String) {
        guard let record = fetchRecord(streamID: streamID) else { return }
        if hasActiveTransfer || isPausedForPlayback {
            record.state = .queued
            record.errorMessage = nil
            record.updatedAt = Date()
            try? modelContext.save()
            notifyObservers()
            return
        }

        record.state = .downloading
        record.errorMessage = nil
        record.updatedAt = Date()
        try? modelContext.save()
        notifyObservers()

        if let pendingPause = pendingPauseWrites[streamID] {
            Task { @MainActor [weak self] in
                await pendingPause.value
                self?.executeResumeTransfer(streamID: streamID)
            }
            return
        }

        executeResumeTransfer(streamID: streamID)
    }

    private func executeResumeTransfer(streamID: String) {
        guard let record = fetchRecord(streamID: streamID) else { return }
        if hasActiveTransfer || isPausedForPlayback {
            record.state = .queued
            record.updatedAt = Date()
            try? modelContext.save()
            notifyObservers()
            return
        }

        let rFile = resumeFile(for: streamID)
        if let resumeData = try? Data(contentsOf: rFile) {
            try? FileManager.default.removeItem(at: rFile)
            let task = session.downloadTask(withResumeData: resumeData)
            task.taskDescription = streamID
            activeTasks[streamID] = task
            task.resume()
            notifyObservers()
            return
        }

        if let rawURL = record.sourceURLString, let url = URL(string: rawURL) {
            let isHLS = url.pathExtension.lowercased() == "m3u8" || record.localRelativePath?.hasSuffix(".movpkg") == true || record.bookmarkData != nil
            startTransfer(streamID: streamID, title: record.title, url: url, isHLS: isHLS)
        } else {
            record.state = .failed
            record.errorMessage = "Kaynak akış adresi bulunamadı."
            try? modelContext.save()
            processNextQueuedDownloadIfNeeded()
        }
        notifyObservers()
    }

    public func retry(streamID: String) {
        guard let record = fetchRecord(streamID: streamID),
              let rawURL = record.sourceURLString,
              let url = URL(string: rawURL) else {
            return
        }

        if let pendingPause = pendingPauseWrites[streamID] {
            record.errorMessage = nil
            record.state = .downloading
            record.updatedAt = Date()
            try? modelContext.save()
            notifyObservers()
            Task { @MainActor [weak self] in
                await pendingPause.value
                self?.retry(streamID: streamID)
            }
            return
        }

        let isHLS = url.pathExtension.lowercased() == "m3u8" || record.localRelativePath?.hasSuffix(".movpkg") == true || record.bookmarkData != nil
        let rFile = resumeFile(for: streamID)
        let hasResumeDataFile = !isHLS && FileManager.default.fileExists(atPath: rFile.path)

        record.errorMessage = nil
        record.updatedAt = Date()

        if hasActiveTransfer || isPausedForPlayback {
            if !hasResumeDataFile {
                record.progress = 0
            }
            record.state = .queued
            try? modelContext.save()
            notifyObservers()
            return
        }

        if hasResumeDataFile, let resumeData = try? Data(contentsOf: rFile) {
            try? FileManager.default.removeItem(at: rFile)
            record.state = .downloading
            try? modelContext.save()
            let task = session.downloadTask(withResumeData: resumeData)
            task.taskDescription = streamID
            activeTasks[streamID] = task
            task.resume()
            notifyObservers()
            return
        }

        record.progress = 0
        record.state = .downloading
        try? modelContext.save()

        startTransfer(streamID: streamID, title: record.title, url: url, isHLS: isHLS)
        notifyObservers()
    }

    public func pauseForPlayback() {
        isPausedForPlayback = true
        var activeIDs = Set(activeTasks.keys)
        #if os(iOS)
        activeIDs.formUnion(activeAssetTasks.keys)
        #endif
        for record in fetchAllRecords() where record.state == .downloading {
            activeIDs.insert(record.streamID)
        }
        guard !activeIDs.isEmpty else { return }
        pausedByPlaybackIDs.formUnion(activeIDs)
        for streamID in activeIDs {
            pause(streamID: streamID)
        }
    }

    public func resumeAfterPlayback() {
        guard isPausedForPlayback else { return }
        isPausedForPlayback = false
        let idsToRestore = Array(pausedByPlaybackIDs)
        pausedByPlaybackIDs.removeAll()
        for streamID in idsToRestore {
            resume(streamID: streamID)
        }
        processNextQueuedDownloadIfNeeded()
    }

    public func cancel(streamID: String) {
        pendingPauseWrites.removeValue(forKey: streamID)?.cancel()
        activeTasks.removeValue(forKey: streamID)?.cancel()
        #if os(iOS)
        if let hlsTask = activeAssetTasks.removeValue(forKey: streamID) {
            cancelledHLSTaskIDs.insert(hlsTask.taskIdentifier)
            completedHLSTaskIDs.remove(hlsTask.taskIdentifier)
            hlsTask.cancel()
        }
        if let pending = pendingHLSBookmarks.removeValue(forKey: streamID) {
            try? FileManager.default.removeItem(at: pending.location)
        }
        #endif
        bytesPerSecondByID.removeValue(forKey: streamID)
        lastByteSampleByID.removeValue(forKey: streamID)
        lastSavedProgressByID.removeValue(forKey: streamID)
        try? FileManager.default.removeItem(at: resumeFile(for: streamID))
        deleteDownload(streamID: streamID)
    }

    public func deleteDownload(streamID: String) {
        pendingPauseWrites.removeValue(forKey: streamID)?.cancel()
        lastSavedProgressByID.removeValue(forKey: streamID)
        #if os(iOS)
        if let pending = pendingHLSBookmarks.removeValue(forKey: streamID) {
            try? FileManager.default.removeItem(at: pending.location)
        }
        #endif
        guard let record = fetchRecord(streamID: streamID) else { return }
        if let local = localFileURL(for: record) {
            try? FileManager.default.removeItem(at: local)
        }
        try? FileManager.default.removeItem(at: resumeFile(for: streamID))
        modelContext.delete(record)
        try? modelContext.save()
        notifyObservers()
    }

    public func deleteDownloads(forSourceID sourceID: String) {
        let matching = fetchAllRecords().filter { $0.sourceID == sourceID }
        guard !matching.isEmpty else { return }

        for record in matching {
            let sid = record.streamID
            activeTasks.removeValue(forKey: sid)?.cancel()
            #if os(iOS)
            if let hlsTask = activeAssetTasks.removeValue(forKey: sid) {
                cancelledHLSTaskIDs.insert(hlsTask.taskIdentifier)
                completedHLSTaskIDs.remove(hlsTask.taskIdentifier)
                hlsTask.cancel()
            }
            if let pending = pendingHLSBookmarks.removeValue(forKey: sid) {
                try? FileManager.default.removeItem(at: pending.location)
            }
            #endif
            pendingPauseWrites.removeValue(forKey: sid)?.cancel()
            bytesPerSecondByID.removeValue(forKey: sid)
            lastByteSampleByID.removeValue(forKey: sid)
            lastSavedProgressByID.removeValue(forKey: sid)
            pausedByPlaybackIDs.remove(sid)

            if let local = localFileURL(for: record) {
                try? FileManager.default.removeItem(at: local)
            }
            try? FileManager.default.removeItem(at: resumeFile(for: sid))
            modelContext.delete(record)
        }
        try? modelContext.save()
        notifyObservers()
    }

    public func deleteAllDownloads() {
        for pauseTask in pendingPauseWrites.values { pauseTask.cancel() }
        pendingPauseWrites.removeAll()
        for task in activeTasks.values { task.cancel() }
        activeTasks.removeAll()
        #if os(iOS)
        for task in activeAssetTasks.values {
            cancelledHLSTaskIDs.insert(task.taskIdentifier)
            task.cancel()
        }
        activeAssetTasks.removeAll()
        for pending in pendingHLSBookmarks.values {
            try? FileManager.default.removeItem(at: pending.location)
        }
        pendingHLSBookmarks.removeAll()
        completedHLSTaskIDs.removeAll()
        #endif
        bytesPerSecondByID.removeAll()
        lastByteSampleByID.removeAll()
        lastSavedProgressByID.removeAll()

        for record in fetchAllRecords() {
            if let local = localFileURL(for: record) {
                try? FileManager.default.removeItem(at: local)
            }
            try? FileManager.default.removeItem(at: resumeFile(for: record.streamID))
            modelContext.delete(record)
        }
        try? modelContext.save()
        notifyObservers()
    }

    public func fetchAllRecords() -> [OfflineDownloadRecord] {
        let descriptor = FetchDescriptor<OfflineDownloadRecord>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    public func fetchRecord(streamID: String) -> OfflineDownloadRecord? {
        let descriptor = FetchDescriptor<OfflineDownloadRecord>(
            predicate: #Predicate { $0.streamID == streamID }
        )
        return try? modelContext.fetch(descriptor).first
    }

    public func localFileURL(for record: OfflineDownloadRecord) -> URL? {
        if let bookmarkData = record.bookmarkData {
            var isStale = false
            if let resolved = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                if isStale,
                   let refreshed = try? resolved.bookmarkData(
                       options: .minimalBookmark,
                       includingResourceValuesForKeys: nil,
                       relativeTo: nil
                   ) {
                    record.bookmarkData = refreshed
                    record.updatedAt = Date()
                    try? modelContext.save()
                }
                return resolved
            }
        }
        guard let rel = record.localRelativePath, !rel.isEmpty else { return nil }
        return downloadsDirectory.appendingPathComponent(rel)
    }

    public func localPlayableURL(streamID: String) -> URL? {
        guard let record = fetchRecord(streamID: streamID),
              record.state == .completed,
              let url = localFileURL(for: record),
              FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return url
    }

    public func storageBreakdown() -> StorageBreakdown {
        let completed = fetchAllRecords().filter { $0.state == .completed }
        var moviesBytes: Int64 = 0
        var seriesBytes: Int64 = 0
        for record in completed {
            if record.kind == .series {
                seriesBytes += record.fileSizeBytes
            } else {
                moviesBytes += record.fileSizeBytes
            }
        }
        return StorageBreakdown(
            totalBytes: moviesBytes + seriesBytes,
            moviesBytes: moviesBytes,
            seriesBytes: seriesBytes,
            completedCount: completed.count
        )
    }

    // MARK: - Transfer Internals

    private func startTransfer(streamID: String, title: String, url: URL, isHLS: Bool) {
        activeTasks.removeValue(forKey: streamID)?.cancel()
        #if os(iOS)
        activeAssetTasks.removeValue(forKey: streamID)?.cancel()

        if isHLS, let hlsSession {
            let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": NetworkConfig.userAgent]])
            if let task = hlsSession.makeAssetDownloadTask(
                asset: asset,
                assetTitle: title,
                assetArtworkData: nil,
                options: [AVAssetDownloadTaskMinimumRequiredMediaBitrateKey: 0]
            ) {
                task.taskDescription = streamID
                activeAssetTasks[streamID] = task
                task.resume()
                return
            }
        }
        #endif

        var request = URLRequest(url: url)
        request.allowsCellularAccess = allowsCellularDownloads
        request.setValue(NetworkConfig.userAgent, forHTTPHeaderField: "User-Agent")

        let task = session.downloadTask(with: request)
        task.taskDescription = streamID
        activeTasks[streamID] = task
        task.resume()
    }

    private func handleProgress(streamID: String, bytesWritten: Int64, totalExpected: Int64) {
        let now = Date().timeIntervalSinceReferenceDate
        if let prev = lastByteSampleByID[streamID] {
            let dt = now - prev.timestamp
            guard dt >= 0.4 else { return }
            let deltaBytes = Double(max(0, bytesWritten - prev.bytes))
            bytesPerSecondByID[streamID] = deltaBytes / dt
            lastByteSampleByID[streamID] = (now, bytesWritten)
        } else {
            lastByteSampleByID[streamID] = (now, bytesWritten)
        }

        guard let record = fetchRecord(streamID: streamID) else { return }
        if totalExpected > 0 {
            record.progress = min(max(Double(bytesWritten) / Double(totalExpected), 0), 1)
            record.fileSizeBytes = totalExpected
        }
        record.state = .downloading
        record.errorMessage = nil
        record.updatedAt = Date()
        if abs(record.progress - (lastSavedProgressByID[streamID] ?? -1)) >= 0.05 {
            lastSavedProgressByID[streamID] = record.progress
            try? modelContext.save()
        }
        notifyObservers()
    }

    private func handleHLSProgress(streamID: String, progress: Double) {
        guard let record = fetchRecord(streamID: streamID) else { return }
        record.progress = min(max(progress, 0), 1)
        record.state = .downloading
        record.errorMessage = nil
        record.updatedAt = Date()
        if abs(record.progress - (lastSavedProgressByID[streamID] ?? -1)) >= 0.05 {
            lastSavedProgressByID[streamID] = record.progress
            try? modelContext.save()
        }
        notifyObservers()
    }

    private func handleCompletion(
        streamID: String,
        savedRelativePath: String?,
        bookmarkData: Data? = nil,
        fileSize: Int64?,
        errorDescription: String?
    ) {
        activeTasks.removeValue(forKey: streamID)
        #if os(iOS)
        if let hlsTask = activeAssetTasks.removeValue(forKey: streamID) {
            completedHLSTaskIDs.remove(hlsTask.taskIdentifier)
        }
        pendingHLSBookmarks.removeValue(forKey: streamID)
        #endif
        bytesPerSecondByID.removeValue(forKey: streamID)
        lastByteSampleByID.removeValue(forKey: streamID)
        lastSavedProgressByID.removeValue(forKey: streamID)

        guard let record = fetchRecord(streamID: streamID) else {
            processNextQueuedDownloadIfNeeded()
            return
        }

        if let errorDescription {
            if record.state != .paused {
                record.state = .failed
                record.errorMessage = errorDescription
                notificationService?.notifyDownloadFailed(title: record.title, error: errorDescription)
            }
        } else {
            record.state = .completed
            record.progress = 1.0
            record.errorMessage = nil
            if let bookmarkData {
                record.bookmarkData = bookmarkData
                record.localRelativePath = nil
            } else if let savedRelativePath {
                record.localRelativePath = savedRelativePath
                record.bookmarkData = nil
            }
            if let fileSize {
                record.fileSizeBytes = fileSize
            }
            notificationService?.notifyDownloadCompleted(title: record.title)
        }
        record.updatedAt = Date()
        try? modelContext.save()
        notifyObservers()
        processNextQueuedDownloadIfNeeded()
    }

    private func handleTaskCancelled(streamID: String, taskIdentifier: Int) {
        if activeTasks[streamID]?.taskIdentifier == taskIdentifier {
            activeTasks.removeValue(forKey: streamID)
        }
        #if os(iOS)
        if activeAssetTasks[streamID]?.taskIdentifier == taskIdentifier {
            activeAssetTasks.removeValue(forKey: streamID)
        }
        cancelledHLSTaskIDs.insert(taskIdentifier)
        completedHLSTaskIDs.remove(taskIdentifier)
        if let pending = pendingHLSBookmarks[streamID], pending.taskIdentifier == taskIdentifier {
            pendingHLSBookmarks.removeValue(forKey: streamID)
            try? FileManager.default.removeItem(at: pending.location)
        }
        #endif
        bytesPerSecondByID.removeValue(forKey: streamID)
        lastByteSampleByID.removeValue(forKey: streamID)
        lastSavedProgressByID.removeValue(forKey: streamID)
    }

    private func finalizeStagedDownload(
        streamID: String,
        stagedURL: URL,
        movedSize: Int64?,
        moveError: String?
    ) {
        if let moveError {
            try? FileManager.default.removeItem(at: stagedURL)
            handleCompletion(
                streamID: streamID,
                savedRelativePath: nil,
                fileSize: nil,
                errorDescription: moveError
            )
            return
        }

        let record = fetchRecord(streamID: streamID)
        let existingExt = record?.localRelativePath.map {
            URL(fileURLWithPath: $0).pathExtension.lowercased()
        }
        let resolvedExt = (existingExt?.isEmpty == false ? existingExt! : "mp4")
        let finalRelName = Self.safeFilename(for: streamID, ext: resolvedExt)
        let finalDestination = downloadsDirectory.appendingPathComponent(finalRelName)

        do {
            if FileManager.default.fileExists(atPath: finalDestination.path) {
                try FileManager.default.removeItem(at: finalDestination)
            }
            try FileManager.default.moveItem(at: stagedURL, to: finalDestination)
            handleCompletion(
                streamID: streamID,
                savedRelativePath: finalRelName,
                fileSize: movedSize,
                errorDescription: nil
            )
        } catch {
            try? FileManager.default.removeItem(at: stagedURL)
            handleCompletion(
                streamID: streamID,
                savedRelativePath: nil,
                fileSize: nil,
                errorDescription: error.localizedDescription
            )
        }
    }

    private var hasActiveTransfer: Bool {
        #if os(iOS)
        return !activeTasks.isEmpty || !activeAssetTasks.isEmpty
        #else
        return !activeTasks.isEmpty
        #endif
    }

    private func processNextQueuedDownloadIfNeeded() {
        guard !isPausedForPlayback, !hasActiveTransfer else { return }
        let descriptor = FetchDescriptor<OfflineDownloadRecord>(
            sortBy: [SortDescriptor(\.updatedAt, order: .forward)]
        )
        let records = (try? modelContext.fetch(descriptor)) ?? []
        guard let nextRecord = records.first(where: { $0.state == .queued }) else { return }
        resume(streamID: nextRecord.streamID)
    }

    private func reconcileActiveTasksOnLaunch() async {
        let stdTasks = await session.allTasks
        var reattachedIDs = Set<String>()

        for task in stdTasks {
            guard let streamID = task.taskDescription, !streamID.isEmpty else { continue }
            if let dlTask = task as? URLSessionDownloadTask,
               task.state == .running || task.state == .suspended {
                activeTasks[streamID] = dlTask
                reattachedIDs.insert(streamID)
                if let record = fetchRecord(streamID: streamID) {
                    record.state = .downloading
                    record.updatedAt = Date()
                }
            }
        }

        #if os(iOS)
        if let hlsTasks = await hlsSession?.allTasks {
            for task in hlsTasks {
                guard let streamID = task.taskDescription, !streamID.isEmpty else { continue }
                if task.state == .running || task.state == .suspended {
                    activeAssetTasks[streamID] = task
                    reattachedIDs.insert(streamID)
                    if let record = fetchRecord(streamID: streamID) {
                        record.state = .downloading
                        record.updatedAt = Date()
                    }
                }
            }
        }
        #endif

        for record in fetchAllRecords() where record.state == .downloading && !reattachedIDs.contains(record.streamID) {
            record.state = .paused
            record.updatedAt = Date()
        }

        try? modelContext.save()
        notifyObservers()
        processNextQueuedDownloadIfNeeded()
    }

    private func resumeFile(for streamID: String) -> URL {
        resumeDirectory.appendingPathComponent(Self.safeFilename(for: streamID, ext: "resume"))
    }

    private nonisolated static func safeFilename(for streamID: String, ext: String) -> String {
        let cleaned = streamID.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" }
        return "\(String(cleaned)).\(ext)"
    }

    private nonisolated static func fileExtension(from url: URL, fallback: StreamContainerFormat) -> String {
        let raw = url.pathExtension.lowercased()
        if !raw.isEmpty { return raw }
        switch fallback {
        case .mp4: return "mp4"
        case .mkv: return "mkv"
        case .mpegTS: return "ts"
        case .avi: return "avi"
        case .hls: return "movpkg"
        case .other: return "mp4"
        }
    }

    private nonisolated static func directorySizeBytes(at url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else {
            return (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: Set(keys)),
               values.isRegularFile == true,
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }
}

extension OfflineDownloadManager: URLSessionDownloadDelegate {
    public nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let streamID = downloadTask.taskDescription, !streamID.isEmpty else { return }
        Task { @MainActor [weak self] in
            self?.handleProgress(
                streamID: streamID,
                bytesWritten: totalBytesWritten,
                totalExpected: totalBytesExpectedToWrite
            )
        }
    }

    public nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let streamID = downloadTask.taskDescription, !streamID.isEmpty else { return }

        if let httpResponse = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            try? FileManager.default.removeItem(at: location)
            let statusCode = httpResponse.statusCode
            Task { @MainActor [weak self] in
                self?.handleCompletion(
                    streamID: streamID,
                    savedRelativePath: nil,
                    fileSize: nil,
                    errorDescription: "Sunucu indirmeyi reddetti (HTTP \(statusCode))."
                )
            }
            return
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("PrismTV/Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let urlExt = [downloadTask.originalRequest?.url?.pathExtension, downloadTask.currentRequest?.url?.pathExtension]
            .compactMap { $0?.lowercased() }
            .first { !$0.isEmpty }

        if let urlExt {
            let relName = Self.safeFilename(for: streamID, ext: urlExt)
            let destination = dir.appendingPathComponent(relName)

            var movedSize: Int64?
            var moveError: String?
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: location, to: destination)
                let attrs = try FileManager.default.attributesOfItem(atPath: destination.path)
                movedSize = attrs[.size] as? Int64
            } catch {
                moveError = error.localizedDescription
            }

            Task { @MainActor [weak self] in
                self?.handleCompletion(
                    streamID: streamID,
                    savedRelativePath: relName,
                    fileSize: movedSize,
                    errorDescription: moveError
                )
            }
        } else {
            let stagedURL = dir.appendingPathComponent(Self.safeFilename(for: streamID, ext: "downloadtmp"))
            var movedSize: Int64?
            var moveError: String?
            do {
                if FileManager.default.fileExists(atPath: stagedURL.path) {
                    try FileManager.default.removeItem(at: stagedURL)
                }
                try FileManager.default.moveItem(at: location, to: stagedURL)
                let attrs = try FileManager.default.attributesOfItem(atPath: stagedURL.path)
                movedSize = attrs[.size] as? Int64
            } catch {
                moveError = error.localizedDescription
            }

            Task { @MainActor [weak self] in
                self?.finalizeStagedDownload(
                    streamID: streamID,
                    stagedURL: stagedURL,
                    movedSize: movedSize,
                    moveError: moveError
                )
            }
        }
    }

    public nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let streamID = task.taskDescription, !streamID.isEmpty else { return }
        let taskIdentifier = task.taskIdentifier
        guard let error else {
            #if os(iOS)
            if task is AVAssetDownloadTask {
                Task { @MainActor [weak self] in
                    self?.completeHLSIfReady(streamID: streamID, taskIdentifier: taskIdentifier)
                }
            }
            #endif
            return
        }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled {
            Task { @MainActor [weak self] in
                self?.handleTaskCancelled(streamID: streamID, taskIdentifier: taskIdentifier)
            }
            return
        }

        let resumeData = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let message = error.localizedDescription
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let resumeData {
                try? resumeData.write(to: self.resumeFile(for: streamID), options: .atomic)
            }
            self.handleCompletion(
                streamID: streamID,
                savedRelativePath: nil,
                fileSize: nil,
                errorDescription: message
            )
        }
    }

    #if os(iOS)
    private func stageHLSBookmark(
        streamID: String,
        taskIdentifier: Int,
        location: URL,
        bookmarkData: Data?,
        fileSize: Int64?,
        errorDescription: String?
    ) {
        if cancelledHLSTaskIDs.remove(taskIdentifier) != nil {
            try? FileManager.default.removeItem(at: location)
            return
        }
        if activeAssetTasks[streamID]?.taskIdentifier != taskIdentifier && !completedHLSTaskIDs.contains(taskIdentifier) {
            try? FileManager.default.removeItem(at: location)
            return
        }
        if let errorDescription {
            try? FileManager.default.removeItem(at: location)
            handleCompletion(
                streamID: streamID,
                savedRelativePath: nil,
                fileSize: nil,
                errorDescription: errorDescription
            )
            return
        }
        guard let bookmarkData else { return }
        let pending = PendingHLSAsset(
            taskIdentifier: taskIdentifier,
            location: location,
            bookmarkData: bookmarkData,
            fileSize: fileSize
        )
        pendingHLSBookmarks[streamID] = pending
        if completedHLSTaskIDs.remove(taskIdentifier) != nil {
            pendingHLSBookmarks.removeValue(forKey: streamID)
            handleCompletion(
                streamID: streamID,
                savedRelativePath: nil,
                bookmarkData: pending.bookmarkData,
                fileSize: pending.fileSize,
                errorDescription: nil
            )
        }
    }

    private func completeHLSIfReady(streamID: String, taskIdentifier: Int) {
        if let staged = pendingHLSBookmarks[streamID], staged.taskIdentifier == taskIdentifier {
            pendingHLSBookmarks.removeValue(forKey: streamID)
            handleCompletion(
                streamID: streamID,
                savedRelativePath: nil,
                bookmarkData: staged.bookmarkData,
                fileSize: staged.fileSize,
                errorDescription: nil
            )
        } else {
            completedHLSTaskIDs.insert(taskIdentifier)
        }
    }
    #endif

    public nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        guard let identifier = session.configuration.identifier else { return }
        Task { @MainActor in
            BackgroundSessionRegistry.shared.completeSession(identifier: identifier)
        }
    }
}

#if os(iOS)
extension OfflineDownloadManager: AVAssetDownloadDelegate {
    public nonisolated func urlSession(
        _ session: URLSession,
        assetDownloadTask: AVAssetDownloadTask,
        didLoad timeRange: CMTimeRange,
        totalTimeRangesLoaded loadedTimeRanges: [NSValue],
        timeRangeExpectedToLoad: CMTimeRange
    ) {
        guard let streamID = assetDownloadTask.taskDescription, !streamID.isEmpty else { return }
        let expected = CMTimeGetSeconds(timeRangeExpectedToLoad.duration)
        guard expected.isFinite, expected > 0 else { return }

        var loaded = 0.0
        for value in loadedTimeRanges {
            loaded += CMTimeGetSeconds(value.timeRangeValue.duration)
        }
        let fraction = min(max(loaded / expected, 0), 1)
        Task { @MainActor [weak self] in
            self?.handleHLSProgress(streamID: streamID, progress: fraction)
        }
    }

    public nonisolated func urlSession(
        _ session: URLSession,
        assetDownloadTask: AVAssetDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let streamID = assetDownloadTask.taskDescription, !streamID.isEmpty else { return }
        let taskIdentifier = assetDownloadTask.taskIdentifier

        let packageSize = Self.directorySizeBytes(at: location)
        var createdBookmark: Data?
        var bookmarkError: String?
        do {
            createdBookmark = try location.bookmarkData(
                options: .minimalBookmark,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } catch {
            bookmarkError = error.localizedDescription
        }

        Task { @MainActor [weak self] in
            self?.stageHLSBookmark(
                streamID: streamID,
                taskIdentifier: taskIdentifier,
                location: location,
                bookmarkData: createdBookmark,
                fileSize: packageSize,
                errorDescription: bookmarkError
            )
        }
    }
}
#endif
#endif
