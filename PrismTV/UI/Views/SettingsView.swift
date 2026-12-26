import SwiftUI
import UniformTypeIdentifiers

public struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage("prism_hw_decode") private var hardwareDecodeEnabled: Bool = true
    @AppStorage("prism_engine_pref") private var enginePreferenceRaw: String = PlayerEnginePreference.automatic.rawValue
    @AppStorage("prism_preferred_lang") private var preferredLanguage: String = "Türkçe"
    @AppStorage("prism_reduce_motion_pref") private var calmMotionOnly: Bool = false
    @AppStorage("prism_child_lock") private var childLockEnabled: Bool = false
    @AppStorage("prism_wifi_only_downloads") private var wifiOnlyDownloads: Bool = false
    @AppStorage("prism_sideloadly_reminder") private var sideloadlyReminderEnabled: Bool = false
    @AppStorage(XtreamLiveFormat.defaultsKey) private var xtreamLiveFormatRaw: String = XtreamLiveFormat.ts.rawValue
    @AppStorage(EPGParser.timeShiftHoursDefaultsKey) private var epgTimeShiftHours: Int = 0
    @AppStorage(ChannelGroupingHelper.enabledDefaultsKey) private var groupChannelQualities: Bool = true

    @Bindable private var playlistVM: PlaylistViewModel
    @Bindable private var archiveVM: ArchiveViewModel
    private let channelListVM: ChannelListViewModel?
    private let backupService: BackupService
    private let notificationService: LocalNotificationService

    @State private var isAddSourceSheetOpen: Bool = false
    @State private var isSourcesManagerOpen: Bool = false
    @State private var isEditSourceSheetOpen: Bool = false
    @State private var isLocalM3UReimportOpen: Bool = false
    @State private var isHiddenCategoriesSheetOpen: Bool = false
    @State private var isClearDownloadsConfirmOpen: Bool = false
    @State private var includeSecretsInBackup: Bool = false
    @State private var exportDocument: PrismBackupDocument?
    @State private var isExportBackupOpen: Bool = false
    @State private var isImportBackupOpen: Bool = false
    @State private var statusAlertMessage: String?
    @State private var tmdbKeyInput: String = ""
    @State private var tmdbSavedBadge: Bool = false
    @State private var selectedUserAgentPreset: UserAgentPreset = NetworkConfig.currentPreset
    @State private var customUserAgentInput: String = NetworkConfig.rawStoredUserAgent
    @State private var userAgentSavedBadge: Bool = false
    @State private var mediaCacheBytes: Int64 = 0
    @State private var lastAutoBackupDate: Date? = BackupService.lastAutoBackupDate

    private let onChildLockAuthenticated: @MainActor @Sendable () -> Void
    private let onSourceUpdated: @MainActor @Sendable () -> Void

    public init(
        playlistVM: PlaylistViewModel,
        archiveVM: ArchiveViewModel,
        channelListVM: ChannelListViewModel? = nil,
        backupService: BackupService,
        notificationService: LocalNotificationService,
        onChildLockAuthenticated: @escaping @MainActor @Sendable () -> Void = {},
        onSourceUpdated: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.playlistVM = playlistVM
        self.archiveVM = archiveVM
        self.channelListVM = channelListVM
        self.backupService = backupService
        self.notificationService = notificationService
        self.onChildLockAuthenticated = onChildLockAuthenticated
        self.onSourceUpdated = onSourceUpdated
    }

    public var body: some View {
        ZStack(alignment: .top) {
            AmbientAuraBackground(tint: PrismColors.primaryContainer, topHeight: 300)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: PrismSpacing.xl) {
                    Color.clear.frame(height: 52)

                    if let active = playlistVM.activeSource {
                        activeSourceHeroCard(active)
                    }

                    if playlistVM.sources.count > 1 {
                        sourcesListSection
                    }

                    playerSettingsSection

                    appearancePrivacySection

                    storageAndBackupSection
                }
                .padding(.horizontal, PrismSpacing.pageMargin)
                .padding(.bottom, 44)
            }

            topBar

            if playlistVM.isImporting && !isAddSourceSheetOpen {
                CatalogImportPopupView(viewModel: playlistVM)
                    .transition(.opacity)
                    .zIndex(20)
            }
        }
        .navigationBarBackButtonHidden(true)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $isAddSourceSheetOpen) {
            NavigationStack {
                OnboardingView(viewModel: playlistVM) {
                    isAddSourceSheetOpen = false
                    onSourceUpdated()
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Kapat") {
                            isAddSourceSheetOpen = false
                        }
                        .foregroundStyle(PrismColors.primaryAccent)
                    }
                }
            }
        }
        .sheet(isPresented: $isEditSourceSheetOpen) {
            if let active = playlistVM.activeSource {
                EditSourceSheet(
                    source: active,
                    playlistVM: playlistVM
                ) {
                    isEditSourceSheetOpen = false
                    onSourceUpdated()
                }
            }
        }
        .sheet(isPresented: $isHiddenCategoriesSheetOpen) {
            if let channelListVM {
                HiddenCategoriesSheet(
                    channelListVM: channelListVM,
                    onChanged: onSourceUpdated
                )
            }
        }
        .sheet(isPresented: $isSourcesManagerOpen) {
            sourcesManagerSheet
        }
        .fileExporter(
            isPresented: $isExportBackupOpen,
            document: exportDocument,
            contentType: .json,
            defaultFilename: "PrismTV-Yedek"
        ) { result in
            switch result {
            case .success:
                statusAlertMessage = "Yedek dosyası başarıyla kaydedildi."
            case .failure(let error):
                statusAlertMessage = "Yedek dışa aktarılamadı: \(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $isImportBackupOpen,
            allowedContentTypes: [.json]
        ) { result in
            switch result {
            case .success(let url):
                let didAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if didAccess {
                        url.stopAccessingSecurityScopedResource()
                    }
                }
                do {
                    let data = try Data(contentsOf: url)
                    let summary = try backupService.importBackup(from: data)
                    playlistVM.reloadSources()
                    onSourceUpdated()
                    var msg = "\(summary.sourcesRestored) kaynak, \(summary.favoritesRestored) favori ve \(summary.watchProgressRestored) izleme kaydı geri yüklendi."
                    if summary.redactedSourcesCount > 0 {
                        msg += "\n\nUyarı: \(summary.redactedSourcesCount) yeni kaynakta güvenlik gereği gizlenmiş (REDACTED) URL bulunuyor. Oynatma için Ayarlar > Kaynağı Düzenle üzerinden gerçek bağlantıyı girin."
                    }
                    statusAlertMessage = msg
                } catch {
                    statusAlertMessage = error.localizedDescription
                }
            case .failure(let error):
                statusAlertMessage = error.localizedDescription
            }
        }
        .onChange(of: playlistVM.errorMessage) { _, newError in
            if let newError, !newError.isEmpty {
                statusAlertMessage = newError
                playlistVM.errorMessage = nil
            }
        }
        .alert("Bilgi", isPresented: Binding(
            get: { statusAlertMessage != nil },
            set: { if !$0 { statusAlertMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) {}
        } message: {
            Text(statusAlertMessage ?? "")
        }
    }

    // MARK: - Top Header

    private var topBar: some View {
        HStack(spacing: 12) {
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

            Text("Ayarlar")
                .font(PrismTypography.headlineMedium)
                .foregroundStyle(PrismColors.textPrimary)

            Spacer()
        }
        .padding(.horizontal, PrismSpacing.pageMargin)
        .padding(.top, 8)
    }

    // MARK: - Signature Top BYOC IPTV Source Card

    private func activeSourceHeroCard(_ source: PlaylistSource) -> some View {
        let shape = RoundedRectangle(cornerRadius: PrismRadii.lg, style: .continuous)
        let stats = playlistVM.stats

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Circle()
                    .fill(PrismColors.primaryAccent)
                    .frame(width: 8, height: 8)

                Text(source.name)
                    .font(PrismTypography.titleLarge)
                    .foregroundStyle(PrismColors.textPrimary)
                    .lineLimit(1)

                Spacer()

                Text("AKTİF")
                    .font(PrismTypography.monoBadge)
                    .foregroundStyle(PrismColors.primaryAccent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(PrismColors.primaryAccent.opacity(0.16)))

                Button {
                    isEditSourceSheetOpen = true
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PrismColors.textPrimary)
                        .frame(width: 28, height: 28)
                        .prismGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())
                .accessibilityLabel("Kaynağı Düzenle")
            }

            Text(activeSourceSubtitle(source))
                .font(PrismTypography.labelMedium)
                .foregroundStyle(PrismColors.textSecondary)

            HStack(spacing: 8) {
                countChip("\(formatNumber(stats.liveCount)) Canlı")
                countChip("\(formatNumber(stats.movieCount)) Film")
                countChip("\(formatNumber(stats.seriesCount)) Dizi")
            }

            if source.sourceType == .xtreamCodes,
               (source.xtreamExpDate != nil || source.xtreamMaxConnections != nil) {
                HStack(spacing: 12) {
                    if let exp = source.xtreamExpDate {
                        Label("Bitiş: \(exp.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar")
                            .font(PrismTypography.labelSmall)
                            .foregroundStyle(PrismColors.textSecondary)
                    }
                    if let maxConn = source.xtreamMaxConnections {
                        let activeConn = source.xtreamActiveConnections ?? 0
                        Label("Bağlantı: \(activeConn)/\(maxConn)", systemImage: "person.2")
                            .font(PrismTypography.labelSmall)
                            .foregroundStyle(PrismColors.textSecondary)
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    isSourcesManagerOpen = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.stack")
                        Text("Kaynaklar")
                    }
                    .font(PrismTypography.labelLarge)
                    .foregroundStyle(PrismColors.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .prismGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())

                let isLocalM3U = source.sourceType == .m3uURL
                    && (source.m3uURLString?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false)
                Button {
                    if isLocalM3U {
                        isLocalM3UReimportOpen = true
                    } else {
                        playlistVM.refreshActiveSource {
                            onSourceUpdated()
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isLocalM3U ? "doc.badge.arrow.up" : "arrow.clockwise")
                        Text(isLocalM3U ? "Dosyayı Yeniden Seç" : "Yenile")
                    }
                    .font(PrismTypography.labelLarge)
                    .foregroundStyle(PrismColors.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .prismGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())
            }
        }
        .padding(16)
        .background(
            shape
                .fill(PrismColors.surface)
                .overlay(shape.strokeBorder(PrismColors.hairline, lineWidth: 0.75))
        )
        .fileImporter(
            isPresented: $isLocalM3UReimportOpen,
            allowedContentTypes: [.item]
        ) { result in
            switch result {
            case .success(let url):
                playlistVM.replaceLocalM3UFile(for: source, url: url) {
                    onSourceUpdated()
                }
            case .failure(let error):
                playlistVM.errorMessage = error.localizedDescription
            }
        }
    }

    private func countChip(_ label: String) -> some View {
        Text(label)
            .font(PrismTypography.monoBadge)
            .monospacedDigit()
            .foregroundStyle(PrismColors.primaryAccent)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(PrismColors.surfaceHigh)
                    .overlay(Capsule().strokeBorder(PrismColors.subtleBorder, lineWidth: 0.5))
            )
    }

    private var sourcesListSection: some View {
        groupedSection(title: "Kayıtlı Kaynaklar") {
            ForEach(playlistVM.sources, id: \.id) { source in
                HStack {
                    Button {
                        playlistVM.selectSource(source)
                        onSourceUpdated()
                    } label: {
                        HStack {
                            Image(systemName: source.isActive ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(source.isActive ? PrismColors.primaryAccent : PrismColors.textMuted)
                            Text(source.name)
                                .font(PrismTypography.titleMedium)
                                .foregroundStyle(PrismColors.textPrimary)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)

                    Button(role: .destructive) {
                        Task {
                            await playlistVM.deleteSource(source)
                            onSourceUpdated()
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 14))
                            .foregroundStyle(PrismColors.destructiveRed)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: - Inset-Grouped iOS 26 Control Sections

    private var playerSettingsSection: some View {
        groupedSection(title: "Oynatıcı") {
            Toggle(isOn: $hardwareDecodeEnabled) {
                Label("Donanım Kod Çözme", systemImage: "cpu")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
            }
            .tint(PrismColors.primaryContainer)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            dividerLine

            HStack {
                Label("Oynatıcı Motoru", systemImage: "play.rectangle")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                Spacer()
                Text(engineAvailabilityLabel)
                    .font(PrismTypography.labelSmall)
                    .foregroundStyle((HybridPlayerEngine.isVLCLinked || HybridPlayerEngine.isKSPlayerLinked) ? PrismColors.primaryAccent : PrismColors.textMuted)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            HStack {
                Spacer()
                Picker("", selection: $enginePreferenceRaw) {
                    ForEach(PlayerEnginePreference.availableCases, id: \.rawValue) { pref in
                        Text(pref.displayName).tag(pref.rawValue)
                    }
                }
                .tint(PrismColors.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)

            dividerLine

            HStack {
                Label("Varsayılan Ses & Altyazı", systemImage: "captions.bubble")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                Spacer()
                Picker("", selection: $preferredLanguage) {
                    Text("Türkçe").tag("Türkçe")
                    Text("İngilizce").tag("İngilizce")
                    Text("Orijinal").tag("Orijinal")
                }
                .tint(PrismColors.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            dividerLine

            HStack {
                Label("User-Agent", systemImage: "network")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                Spacer()
                Picker("", selection: $selectedUserAgentPreset) {
                    ForEach(UserAgentPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .tint(PrismColors.textSecondary)
                .onChange(of: selectedUserAgentPreset) { _, newPreset in
                    NetworkConfig.setPreset(newPreset, customValue: customUserAgentInput)
                    userAgentSavedBadge = false
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            if selectedUserAgentPreset == .custom {
                HStack(spacing: 10) {
                    TextField(
                        "",
                        text: $customUserAgentInput,
                        prompt: Text("Özel User-Agent (örn: PrismTV/1.0 iOS)").foregroundStyle(PrismColors.textMuted)
                    )
                    .font(PrismTypography.bodyMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif

                    Button {
                        NetworkConfig.setCustomUserAgent(customUserAgentInput)
                        userAgentSavedBadge = true
                    } label: {
                        Text(userAgentSavedBadge ? "Kaydedildi" : "Uygula")
                            .font(PrismTypography.labelSmall)
                            .foregroundStyle(PrismColors.oledBlack)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(PrismScaleButtonStyle())
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }

            dividerLine

            HStack {
                Label("Xtream Canlı Formatı", systemImage: "dot.radiowaves.left.and.right")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                Spacer()
                Picker("", selection: $xtreamLiveFormatRaw) {
                    ForEach(XtreamLiveFormat.allCases) { format in
                        Text(format.displayName).tag(format.rawValue)
                    }
                }
                .tint(PrismColors.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            dividerLine

            HStack {
                Label("EPG Saat Kayması", systemImage: "clock.arrow.2.circlepath")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                Spacer()
                Picker("", selection: $epgTimeShiftHours) {
                    ForEach(-3...3, id: \.self) { hour in
                        let title = hour == 0 ? "0 saat" : (hour > 0 ? "+\(hour) saat" : "\(hour) saat")
                        Text(title).tag(hour)
                    }
                }
                .tint(PrismColors.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            dividerLine

            Toggle(isOn: $groupChannelQualities) {
                Label("Aynı Kanalları Kaliteye Göre Grupla", systemImage: "square.stack.3d.down.right")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
            }
            .tint(PrismColors.primaryContainer)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .onChange(of: groupChannelQualities) { _, enabled in
                channelListVM?.setChannelQualityGrouping(enabled)
            }

            dividerLine

            Button {
                HybridPlayerEngine.clearFailoverMemory()
                statusAlertMessage = "Oynatıcı motor failover belleği sıfırlandı."
            } label: {
                HStack {
                    Label("Motor Failover Belleğini Sıfırla", systemImage: "arrow.triangle.2.circlepath")
                        .font(PrismTypography.titleMedium)
                        .foregroundStyle(PrismColors.primaryAccent)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
        }
        .onAppear {
            selectedUserAgentPreset = NetworkConfig.currentPreset
            customUserAgentInput = NetworkConfig.rawStoredUserAgent
        }
        .onChange(of: xtreamLiveFormatRaw) { _, newValue in
            if let source = playlistVM.activeSource,
               source.sourceType == .xtreamCodes,
               let format = XtreamLiveFormat(rawValue: newValue),
               source.xtreamLiveFormat != format {
                playlistVM.updateSource(source, name: source.name, liveFormat: format, refreshCatalog: true) {
                    onSourceUpdated()
                }
            }
        }
        .onChange(of: epgTimeShiftHours) { _, _ in
            playlistVM.refreshEPGForActiveSource {
                Task {
                    await channelListVM?.refreshLiveEPG()
                }
            }
        }
    }

    private var appearancePrivacySection: some View {
        groupedSection(title: "Görünüm ve Gizlilik") {
            Toggle(isOn: $calmMotionOnly) {
                Label("Sade Hareketler", systemImage: "sparkles")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
            }
            .tint(PrismColors.primaryContainer)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            dividerLine

            Toggle(
                isOn: Binding(
                    get: { childLockEnabled },
                    set: { newValue in
                        if !newValue {
                            childLockEnabled = false
                        } else if !childLockEnabled {
                            Task { @MainActor in
                                let ok = await BiometricAuthService().authenticate()
                                if ok {
                                    onChildLockAuthenticated()
                                    childLockEnabled = true
                                } else {
                                    statusAlertMessage = "Biyometrik doğrulama tamamlanmadığı için Çocuk Kilidi açılmadı."
                                }
                            }
                        }
                    }
                )
            ) {
                Label("Çocuk Kilidi", systemImage: "lock.shield")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
            }
            .tint(PrismColors.primaryContainer)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private var storageAndBackupSection: some View {
        groupedSection(title: "Depolama ve Yedek") {
            Toggle(isOn: $wifiOnlyDownloads) {
                Label("Yalnızca Wi-Fi ile İndir", systemImage: "wifi")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
            }
            .tint(PrismColors.primaryContainer)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .onChange(of: wifiOnlyDownloads) { _, newValue in
                archiveVM.setAllowsCellular(!newValue)
            }

            dividerLine

            Toggle(isOn: $sideloadlyReminderEnabled) {
                Label("Sideloadly Yenileme Hatırlatıcısı (6. Gün)", systemImage: "bell.badge")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
            }
            .tint(PrismColors.primaryContainer)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .onChange(of: sideloadlyReminderEnabled) { _, enabled in
                Task {
                    if enabled {
                        let scheduled = await notificationService.scheduleSideloadlyRenewalReminder(daysFromNow: 6)
                        if !scheduled {
                            sideloadlyReminderEnabled = false
                            statusAlertMessage = "Bildirim izni verilmedi. iPhone Ayarlar üzerinden PrismTV bildirimlerini açabilirsiniz."
                        }
                    } else {
                        notificationService.cancelSideloadlyReminder()
                    }
                }
            }

            if sideloadlyReminderEnabled {
                dividerLine

                Button {
                    Task {
                        let scheduled = await notificationService.scheduleSideloadlyRenewalReminder(daysFromNow: 6)
                        statusAlertMessage = scheduled
                            ? "6 günlük Sideloadly hatırlatma sayacı sıfırlandı."
                            : "Bildirim izni gerekli."
                    }
                } label: {
                    HStack {
                        Label("6 Günlük Sayacı Sıfırla", systemImage: "arrow.counterclockwise")
                            .font(PrismTypography.titleMedium)
                            .foregroundStyle(PrismColors.primaryAccent)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
            }

            dividerLine

            Toggle(isOn: $includeSecretsInBackup) {
                Label("Xtream Şifrelerini Yedeğe Dahil Et", systemImage: "key")
                    .font(PrismTypography.bodyLarge)
                    .foregroundStyle(PrismColors.textSecondary)
            }
            .tint(PrismColors.primaryContainer)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            dividerLine

            Button {
                do {
                    let data = try backupService.exportBackup(includeSecrets: includeSecretsInBackup)
                    exportDocument = PrismBackupDocument(data: data)
                    isExportBackupOpen = true
                } catch {
                    statusAlertMessage = error.localizedDescription
                }
            } label: {
                HStack {
                    Label("Profil ve Liste Yedeği (Dışa Aktar)", systemImage: "square.and.arrow.up")
                        .font(PrismTypography.titleMedium)
                        .foregroundStyle(PrismColors.primaryAccent)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PrismColors.textMuted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .buttonStyle(.plain)

            dividerLine

            Button {
                isImportBackupOpen = true
            } label: {
                HStack {
                    Label("Yedekten Geri Yükle", systemImage: "square.and.arrow.down")
                        .font(PrismTypography.titleMedium)
                        .foregroundStyle(PrismColors.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PrismColors.textMuted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .buttonStyle(.plain)

            dividerLine

            HStack {
                Label("Çevrimdışı İndirmeler", systemImage: "internaldrive")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                Spacer()
                Text(archiveVM.formattedBytes(archiveVM.storageBreakdown.totalBytes))
                    .font(PrismTypography.monoBadge)
                    .foregroundStyle(PrismColors.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            if archiveVM.storageBreakdown.totalBytes > 0 || !archiveVM.activeDownloads.isEmpty {
                dividerLine

                Button(role: .destructive) {
                    isClearDownloadsConfirmOpen = true
                } label: {
                    HStack {
                        Label("Tüm İndirmeleri Temizle", systemImage: "trash")
                            .font(PrismTypography.titleMedium)
                            .foregroundStyle(PrismColors.destructiveRed)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
            }

            dividerLine

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Otomatik Yerel Yedek (Dosyalar)", systemImage: "externaldrive.badge.checkmark")
                        .font(PrismTypography.titleMedium)
                        .foregroundStyle(PrismColors.textPrimary)
                    Text(lastAutoBackupSubtitle)
                        .font(PrismTypography.labelSmall)
                        .foregroundStyle(PrismColors.textSecondary)
                }
                Spacer()
                Button("Şimdi") {
                    if backupService.performAutoBackupIfNeeded(force: true) {
                        lastAutoBackupDate = BackupService.lastAutoBackupDate
                    }
                }
                .font(PrismTypography.labelSmall)
                .foregroundStyle(PrismColors.primaryAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            dividerLine

            HStack {
                Label("TMDB ve Afiş Önbelleği (\(archiveVM.formattedBytes(mediaCacheBytes)))", systemImage: "photo.stack")
                    .font(PrismTypography.titleMedium)
                    .foregroundStyle(PrismColors.textPrimary)
                Spacer()
                Button("Temizle") {
                    Task {
                        await ImageCacheManager.shared.clearCache()
                        await TMDBService.shared.clearAllCache()
                        let diskBytes = await ImageCacheManager.shared.diskCacheSizeBytes()
                        mediaCacheBytes = diskBytes + TMDBService.diskCacheSizeBytes()
                    }
                }
                .font(PrismTypography.labelSmall)
                .foregroundStyle(PrismColors.primaryAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if channelListVM != nil {
                dividerLine

                Button {
                    isHiddenCategoriesSheetOpen = true
                } label: {
                    HStack {
                        Label("Gizlenen Kategoriler", systemImage: "eye.slash")
                            .font(PrismTypography.titleMedium)
                            .foregroundStyle(PrismColors.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(PrismColors.textMuted)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
            }

            dividerLine

            Button {
                isAddSourceSheetOpen = true
            } label: {
                HStack {
                    Label("Yeni M3U / Xtream Ekle", systemImage: "plus.circle")
                        .font(PrismTypography.titleMedium)
                        .foregroundStyle(PrismColors.primaryAccent)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PrismColors.textMuted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .buttonStyle(.plain)

            dividerLine

            HStack(spacing: 10) {
                Image(systemName: "film.stack")
                    .font(.system(size: 15))
                    .foregroundStyle(PrismColors.textSecondary)
                    .frame(width: 22)

                SecureField(
                    "",
                    text: $tmdbKeyInput,
                    prompt: Text("TMDB API Anahtarı (İsteğe Bağlı)").foregroundStyle(PrismColors.textMuted)
                )
                .font(PrismTypography.bodyMedium)
                .foregroundStyle(PrismColors.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                Button {
                    let clean = tmdbKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if clean.isEmpty {
                        KeychainHelper.deleteSecret(account: TMDBService.apiKeyAccount)
                        tmdbSavedBadge = false
                    } else {
                        KeychainHelper.saveSecret(clean, account: TMDBService.apiKeyAccount)
                        tmdbSavedBadge = true
                    }
                } label: {
                    Text(tmdbSavedBadge ? "Kaydedildi" : "Kaydet")
                        .font(PrismTypography.labelSmall)
                        .foregroundStyle(PrismColors.oledBlack)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white))
                }
                .buttonStyle(PrismScaleButtonStyle())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .onAppear {
            let stored = KeychainHelper.loadSecret(account: TMDBService.apiKeyAccount) ?? ""
            tmdbKeyInput = stored
            tmdbSavedBadge = !stored.isEmpty
            lastAutoBackupDate = BackupService.lastAutoBackupDate
            Task {
                let diskBytes = await ImageCacheManager.shared.diskCacheSizeBytes()
                mediaCacheBytes = diskBytes + TMDBService.diskCacheSizeBytes()
            }
        }
        .confirmationDialog("Tüm İndirmeleri Temizle", isPresented: $isClearDownloadsConfirmOpen) {
            Button("Tümünü Sil", role: .destructive) {
                archiveVM.deleteAllDownloads()
            }
            Button("İptal", role: .cancel) {}
        }
    }

    private func groupedSection<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(PrismTypography.labelSmall)
                .foregroundStyle(PrismColors.textSecondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
                    .fill(PrismColors.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: PrismRadii.md, style: .continuous)
                            .strokeBorder(PrismColors.hairline, lineWidth: 0.75)
                    )
            )
        }
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(PrismColors.subtleBorder)
            .frame(height: 0.75)
            .padding(.leading, 44)
    }

    private var engineAvailabilityLabel: String {
        switch (HybridPlayerEngine.isKSPlayerLinked, HybridPlayerEngine.isVLCLinked) {
        case (true, true): return "KSPlayer + VLCKit Aktif"
        case (true, false): return "KSPlayer Aktif"
        case (false, true): return "VLCKit Aktif"
        case (false, false): return "AVPlayer Hazır"
        }
    }

    private var lastAutoBackupSubtitle: String {
        guard let lastAutoBackupDate else {
            return "Henüz alınmadı (Documents/PrismTV_Backups)"
        }
        return "Son yedek: \(lastAutoBackupDate.formatted(date: .abbreviated, time: .shortened))"
    }

    private func activeSourceSubtitle(_ source: PlaylistSource) -> String {
        let kindLabel: String
        if source.sourceType == .xtreamCodes {
            kindLabel = "Xtream Codes"
        } else if source.m3uURLString?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            kindLabel = "Yerel M3U Dosyası"
        } else {
            kindLabel = "M3U Bağlantısı"
        }
        if let synced = source.lastSyncedAt {
            return "\(kindLabel) · \(synced.formatted(.relative(presentation: .named))) güncellendi"
        }
        return "\(kindLabel) · BYOC"
    }

    private var sourcesManagerSheet: some View {
        NavigationStack {
            List {
                Section("Kayıtlı Kaynaklar") {
                    ForEach(playlistVM.sources, id: \.id) { source in
                        HStack {
                            Button {
                                playlistVM.selectSource(source)
                                onSourceUpdated()
                                isSourcesManagerOpen = false
                            } label: {
                                HStack {
                                    Image(systemName: source.isActive ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(source.isActive ? PrismColors.primaryAccent : PrismColors.textMuted)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(source.name)
                                            .font(PrismTypography.titleMedium)
                                            .foregroundStyle(PrismColors.textPrimary)
                                        Text(activeSourceSubtitle(source))
                                            .font(PrismTypography.labelSmall)
                                            .foregroundStyle(PrismColors.textSecondary)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)

                            Button(role: .destructive) {
                                Task {
                                    await playlistVM.deleteSource(source)
                                    onSourceUpdated()
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(PrismColors.destructiveRed)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    Button {
                        isSourcesManagerOpen = false
                        isAddSourceSheetOpen = true
                    } label: {
                        Label("Yeni M3U / Xtream Ekle", systemImage: "plus.circle.fill")
                            .foregroundStyle(PrismColors.primaryAccent)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PrismColors.oledBlack)
            .navigationTitle("Kaynaklar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Kapat") { isSourcesManagerOpen = false }
                        .foregroundStyle(PrismColors.primaryAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func formatNumber(_ value: Int) -> String {
        Self.trFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private static let trFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.numberStyle = .decimal
        return f
    }()
}

private struct PrismBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct EditSourceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let source: PlaylistSource
    @Bindable var playlistVM: PlaylistViewModel
    let onSaved: @MainActor @Sendable () -> Void

    @State private var name: String = ""
    @State private var m3uURL: String = ""
    @State private var host: String = ""
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var epgURL: String = ""
    @State private var liveFormat: XtreamLiveFormat = .ts
    @State private var refreshCatalogAfterSave: Bool = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Genel") {
                    TextField("Kaynak Adı", text: $name)
                    TextField("EPG XMLTV Linki (İsteğe Bağlı)", text: $epgURL)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                }

                if source.sourceType == .xtreamCodes {
                    Section("Xtream Codes Bilgileri") {
                        TextField("Sunucu Adresi (ör. panel.alanadi.com)", text: $host)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                        TextField("Kullanıcı Adı", text: $username)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                        SecureField("Şifre", text: $password)
                        Picker("Canlı Yayın Formatı", selection: $liveFormat) {
                            ForEach(XtreamLiveFormat.allCases) { fmt in
                                Text(fmt.displayName).tag(fmt)
                            }
                        }
                    }
                } else if (source.m3uURLString?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) {
                    Section("M3U Bağlantısı") {
                        TextField("M3U / M3U8 URL", text: $m3uURL)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                    }
                } else {
                    Section("Yerel M3U Dosyası") {
                        Text("Bu kaynak cihazdaki yerel bir M3U dosyasından içe aktarıldı. Dosyayı güncellemek için Ayarlar ekranındaki \"Dosyayı Yeniden Seç\" butonunu kullanın.")
                            .font(PrismTypography.bodyMedium)
                            .foregroundStyle(PrismColors.textSecondary)
                    }
                }

                if source.sourceType == .xtreamCodes || (source.m3uURLString?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) {
                    Section {
                        Toggle("Kaydettikten Sonra Kataloğu Yenile", isOn: $refreshCatalogAfterSave)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PrismColors.oledBlack)
            .navigationTitle("Kaynağı Düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("İptal") { dismiss() }
                        .foregroundStyle(PrismColors.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Kaydet") {
                        let hasRemoteURL = source.sourceType == .xtreamCodes
                            || (source.m3uURLString?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                        playlistVM.updateSource(
                            source,
                            name: name,
                            m3uURLString: (source.sourceType == .m3uURL && hasRemoteURL) ? m3uURL : nil,
                            xtreamHost: source.sourceType == .xtreamCodes ? host : nil,
                            xtreamUsername: source.sourceType == .xtreamCodes ? username : nil,
                            xtreamPassword: source.sourceType == .xtreamCodes ? password : nil,
                            epgURLString: epgURL,
                            liveFormat: source.sourceType == .xtreamCodes ? liveFormat : nil,
                            refreshCatalog: hasRemoteURL && refreshCatalogAfterSave,
                            onSuccess: onSaved
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(PrismColors.primaryAccent)
                }
            }
            .onAppear {
                name = source.name
                m3uURL = source.m3uURLString ?? ""
                host = source.xtreamHost ?? ""
                username = source.xtreamUsername ?? ""
                password = playlistVM.loadXtreamPassword(for: source)
                epgURL = source.epgURLString ?? ""
                liveFormat = source.xtreamLiveFormat
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct HiddenCategoriesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var channelListVM: ChannelListViewModel
    let onChanged: @MainActor @Sendable () -> Void

    @State private var categories: [CategorySummary] = []
    @State private var searchText: String = ""

    private var filteredCategories: [CategorySummary] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return categories }
        return categories.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if filteredCategories.isEmpty {
                    Text("Kategori bulunamadı.")
                        .foregroundStyle(PrismColors.textSecondary)
                } else {
                    ForEach(filteredCategories) { cat in
                        let hidden = channelListVM.isCategoryHidden(cat.name)
                        Button {
                            Task {
                                await channelListVM.toggleCategoryVisibility(cat.name)
                                onChanged()
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cat.name)
                                        .font(PrismTypography.titleMedium)
                                        .foregroundStyle(hidden ? PrismColors.textMuted : PrismColors.textPrimary)
                                    Text("\(cat.itemCount) öğe")
                                        .font(PrismTypography.labelSmall)
                                        .foregroundStyle(PrismColors.textSecondary)
                                }
                                Spacer()
                                Image(systemName: hidden ? "eye.slash.fill" : "eye")
                                    .foregroundStyle(hidden ? PrismColors.destructiveRed : PrismColors.primaryAccent)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PrismColors.oledBlack)
            .searchable(text: $searchText, prompt: "Kategori ara")
            .navigationTitle("Gizlenen Kategoriler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Bitti") { dismiss() }
                        .foregroundStyle(PrismColors.primaryAccent)
                }
            }
            .task {
                categories = await channelListVM.allUnfilteredCategories()
            }
        }
        .preferredColorScheme(.dark)
    }
}
