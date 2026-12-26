import Foundation
import Observation

@Observable
@MainActor
public final class PlaylistViewModel {
    private let repository: PlaylistRepository
    private let backupService: BackupService?

    // Form Inputs (Onboarding & Add Source)
    public var selectedSourceType: PlaylistSourceType = .xtreamCodes
    public var nameInput: String = ""
    public var m3uURLInput: String = ""
    public var xtreamHostInput: String = ""
    public var xtreamUsernameInput: String = ""
    public var xtreamPasswordInput: String = ""
    public var epgURLInput: String = ""
    public var isEPGExpanded: Bool = false

    // Playlist State
    public private(set) var sources: [PlaylistSource] = []
    public private(set) var activeSource: PlaylistSource?
    public private(set) var stats: CatalogStats = CatalogStats()

    // Live Import Pop-up State
    public private(set) var isImporting: Bool = false
    public private(set) var importProgress: ImportProgress = ImportProgress(phase: "Hazırlanıyor...", parsedItems: 0)
    public private(set) var liveImportCounters: CatalogStats = CatalogStats()
    public var errorMessage: String?

    private var importTask: Task<Void, Never>?

    public init(repository: PlaylistRepository, backupService: BackupService? = nil) {
        self.repository = repository
        self.backupService = backupService
        reloadSources()
    }

    public var hasConfiguredSource: Bool {
        !sources.isEmpty
    }

    public var canSubmitForm: Bool {
        switch selectedSourceType {
        case .xtreamCodes:
            return !xtreamHostInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !xtreamUsernameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !xtreamPasswordInput.isEmpty
        case .m3uURL:
            return !m3uURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public func reloadSources() {
        sources = repository.fetchSources()
        activeSource = repository.activeSource()
        if let active = activeSource {
            stats = CatalogStats(
                liveCount: active.liveCount,
                movieCount: active.movieCount,
                seriesCount: active.seriesCount,
                episodeCount: 0
            )
            Task { [weak self] in
                guard let self else { return }
                if let loadedStats = try? await repository.fetchStats(sourceID: active.id) {
                    self.stats = loadedStats
                }
            }
        } else {
            stats = CatalogStats()
        }
    }

    public func connectAndImport(onSuccess: @MainActor @escaping () -> Void = {}) {
        guard !isImporting else { return }
        errorMessage = nil
        isImporting = true
        liveImportCounters = CatalogStats()
        importProgress = ImportProgress(phase: "Bağlanılıyor...", parsedItems: 0, fractionCompleted: 0.05)

        let sourceType = selectedSourceType
        let sourceName = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let m3uURL = m3uURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = xtreamHostInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = xtreamUsernameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = xtreamPasswordInput
        let epg = epgURLInput.trimmingCharacters(in: .whitespacesAndNewlines)

        importTask = Task { [weak self] in
            guard let self else { return }
            do {
                switch sourceType {
                case .m3uURL:
                    _ = try await repository.importM3U(
                        name: sourceName.isEmpty ? "M3U Listem" : sourceName,
                        urlString: m3uURL,
                        epgURLString: epg.isEmpty ? nil : epg
                    ) { [weak self] progress in
                        guard let self else { return }
                        self.importProgress = progress
                        self.refreshLiveCountersIfNeeded()
                    }
                case .xtreamCodes:
                    _ = try await repository.importXtream(
                        name: sourceName.isEmpty ? "Ev IPTV" : sourceName,
                        host: host,
                        username: username,
                        password: password,
                        epgURLString: epg.isEmpty ? nil : epg
                    ) { [weak self] progress in
                        guard let self else { return }
                        self.importProgress = progress
                        self.refreshLiveCountersIfNeeded()
                    }
                }

                guard !Task.isCancelled else { return }
                self.reloadSources()
                self.liveImportCounters = self.stats
                self.isImporting = false
                self.clearForm()
                self.backupService?.performAutoBackupIfNeeded(force: true)
                onSuccess()
            } catch is CancellationError {
                self.isImporting = false
            } catch {
                self.isImporting = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    public func replaceLocalM3UFile(
        for source: PlaylistSource,
        url: URL,
        onSuccess: @MainActor @escaping () -> Void = {}
    ) {
        guard !isImporting else { return }
        errorMessage = nil
        isImporting = true
        importProgress = ImportProgress(phase: "Yerel dosya okunuyor...", parsedItems: 0, fractionCompleted: 0.1)

        importTask = Task { [weak self] in
            guard let self else { return }
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let data = try Data(contentsOf: url)
                try await repository.replaceLocalM3UFile(for: source, data: data) { [weak self] progress in
                    self?.importProgress = progress
                }
                guard !Task.isCancelled else { return }
                self.reloadSources()
                self.isImporting = false
                self.backupService?.performAutoBackupIfNeeded(force: true)
                onSuccess()
            } catch is CancellationError {
                self.isImporting = false
            } catch {
                self.isImporting = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    public func importLocalM3UFile(url: URL, onSuccess: @MainActor @escaping () -> Void = {}) {
        guard !isImporting else { return }
        errorMessage = nil
        isImporting = true
        liveImportCounters = CatalogStats()
        importProgress = ImportProgress(phase: "Yerel dosya okunuyor...", parsedItems: 0, fractionCompleted: 0.08)

        let sourceName = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let epg = epgURLInput.trimmingCharacters(in: .whitespacesAndNewlines)

        importTask = Task { [weak self] in
            guard let self else { return }
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let data = try Data(contentsOf: url)
                let fallbackTitle = url.deletingPathExtension().lastPathComponent
                let resolvedName = sourceName.isEmpty ? (fallbackTitle.isEmpty ? "Yerel M3U" : fallbackTitle) : sourceName

                _ = try await repository.importM3UData(
                    name: resolvedName,
                    data: data,
                    sourceURLString: nil,
                    epgURLString: epg.isEmpty ? nil : epg
                ) { [weak self] progress in
                    guard let self else { return }
                    self.importProgress = progress
                    self.refreshLiveCountersIfNeeded()
                }

                guard !Task.isCancelled else { return }
                self.reloadSources()
                self.liveImportCounters = self.stats
                self.isImporting = false
                self.clearForm()
                self.backupService?.performAutoBackupIfNeeded(force: true)
                onSuccess()
            } catch is CancellationError {
                self.isImporting = false
            } catch {
                self.isImporting = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    public func replaceLocalM3UFile(
        for source: PlaylistSource,
        url: URL,
        onSuccess: @MainActor @escaping () -> Void = {}
    ) {
        guard !isImporting else { return }
        errorMessage = nil
        isImporting = true
        importProgress = ImportProgress(phase: "Yerel dosya okunuyor...", parsedItems: 0, fractionCompleted: 0.1)

        importTask = Task { [weak self] in
            guard let self else { return }
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let data = try Data(contentsOf: url)
                try await repository.replaceLocalM3UFile(for: source, data: data) { [weak self] progress in
                    self?.importProgress = progress
                }
                guard !Task.isCancelled else { return }
                self.reloadSources()
                self.isImporting = false
                self.backupService?.performAutoBackupIfNeeded(force: true)
                onSuccess()
            } catch is CancellationError {
                self.isImporting = false
            } catch {
                self.isImporting = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    public func cancelImport() {
        importTask?.cancel()
        importTask = nil
        isImporting = false
    }

    public func refreshActiveSource(onSuccess: @MainActor @escaping () -> Void = {}) {
        guard !isImporting, let source = activeSource else { return }
        errorMessage = nil
        isImporting = true
        importProgress = ImportProgress(phase: "Kaynak yenileniyor...", parsedItems: 0, fractionCompleted: 0.1)

        importTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await repository.refreshSource(source) { [weak self] progress in
                    self?.importProgress = progress
                }
                self.reloadSources()
                self.isImporting = false
                onSuccess()
            } catch is CancellationError {
                self.isImporting = false
            } catch {
                self.isImporting = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    public func replaceLocalM3UFile(
        for source: PlaylistSource,
        url: URL,
        onSuccess: @MainActor @escaping () -> Void = {}
    ) {
        guard !isImporting else { return }
        errorMessage = nil
        isImporting = true
        importProgress = ImportProgress(phase: "Yerel dosya okunuyor...", parsedItems: 0, fractionCompleted: 0.1)

        importTask = Task { [weak self] in
            guard let self else { return }
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let data = try Data(contentsOf: url)
                try await repository.replaceLocalM3UFile(for: source, data: data) { [weak self] progress in
                    self?.importProgress = progress
                }
                guard !Task.isCancelled else { return }
                self.reloadSources()
                self.isImporting = false
                self.backupService?.performAutoBackupIfNeeded(force: true)
                onSuccess()
            } catch is CancellationError {
                self.isImporting = false
            } catch {
                self.isImporting = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    public func selectSource(_ source: PlaylistSource) {
        do {
            try repository.setActiveSource(source)
            reloadSources()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteSource(_ source: PlaylistSource) async {
        do {
            try await repository.deleteSource(source)
            reloadSources()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func loadXtreamPassword(for source: PlaylistSource) -> String {
        repository.xtreamPassword(for: source)
    }

    public func updateSource(
        _ source: PlaylistSource,
        name: String,
        m3uURLString: String? = nil,
        xtreamHost: String? = nil,
        xtreamUsername: String? = nil,
        xtreamPassword: String? = nil,
        epgURLString: String? = nil,
        liveFormat: XtreamLiveFormat? = nil,
        refreshCatalog: Bool = false,
        onSuccess: @MainActor @escaping () -> Void = {}
    ) {
        do {
            try repository.updateSource(
                source,
                name: name,
                m3uURLString: m3uURLString,
                xtreamHost: xtreamHost,
                xtreamUsername: xtreamUsername,
                xtreamPassword: xtreamPassword,
                epgURLString: epgURLString,
                liveFormat: liveFormat
            )
            reloadSources()
            self.backupService?.performAutoBackupIfNeeded(force: true)
            if refreshCatalog && source.id == activeSource?.id {
                refreshActiveSource(onSuccess: onSuccess)
            } else {
                onSuccess()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func refreshEPGForActiveSource() {
        guard let source = activeSource else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                try await repository.refreshEPG(for: source)
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func refreshLiveCountersIfNeeded() {
        guard let active = repository.activeSource() else { return }
        Task { [weak self] in
            guard let self else { return }
            if let liveStats = try? await repository.fetchStats(sourceID: active.id) {
                self.liveImportCounters = liveStats
            }
        }
    }

    private func clearForm() {
        nameInput = ""
        m3uURLInput = ""
        xtreamHostInput = ""
        xtreamUsernameInput = ""
        xtreamPasswordInput = ""
        epgURLInput = ""
    }
}
