import SwiftUI
import UniformTypeIdentifiers

public struct OnboardingView: View {
    private enum FieldFocus: Hashable {
        case name, m3uURL, host, username, password, epgURL
    }

    @Bindable private var viewModel: PlaylistViewModel
    @State private var revealPassword: Bool = false
    @State private var isFileImporterOpen: Bool = false
    @FocusState private var focusedField: FieldFocus?

    private let onImportCompleted: @MainActor @Sendable () -> Void

    public init(
        viewModel: PlaylistViewModel,
        onImportCompleted: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.viewModel = viewModel
        self.onImportCompleted = onImportCompleted
    }

    public var body: some View {
        ZStack {
            AmbientAuraBackground(tint: PrismColors.primaryContainer, topHeight: 380)

            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        headerEmblem
                            .padding(.top, 28)

                        sourceTypeSwitcher

                        formFieldsCard

                        if let error = viewModel.errorMessage, !error.isEmpty {
                            errorBanner(error)
                        }

                        connectButton

                        footerPrivacyNote
                            .padding(.bottom, 28)
                    }
                    .padding(.horizontal, PrismSpacing.pageMargin)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: focusedField) { _, newField in
                    guard let newField else { return }
                    withAnimation(PrismMotion.surfaceSpring) {
                        scrollProxy.scrollTo(newField, anchor: .center)
                    }
                }
            }

            if viewModel.isImporting {
                CatalogImportPopupView(viewModel: viewModel)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(20)
            }
        }
        .animation(PrismMotion.surfaceSpring, value: viewModel.isImporting)
        .animation(PrismMotion.stateChange, value: viewModel.selectedSourceType)
        .preferredColorScheme(.dark)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Kapat") {
                    focusedField = nil
                }
                .fontWeight(.semibold)
                .foregroundStyle(PrismColors.primaryAccent)
            }
        }
        .fileImporter(
            isPresented: $isFileImporterOpen,
            allowedContentTypes: [.item]
        ) { result in
            switch result {
            case .success(let url):
                viewModel.importLocalM3UFile(url: url, onSuccess: onImportCompleted)
            case .failure(let error):
                viewModel.errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Subviews

    private var headerEmblem: some View {
        VStack(spacing: 14) {
            Image("PrismBrandMark")
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [PrismColors.specularTop, PrismColors.subtleBorder],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                )
                .shadow(color: PrismColors.primaryContainer.opacity(0.24), radius: 22, y: 6)

            VStack(spacing: 6) {
                Text("Yayın Kaynağını Bağla")
                    .font(PrismTypography.headlineMedium)
                    .foregroundStyle(PrismColors.textPrimary)

                Text("Kendi Xtream Codes veya M3U bağlantınızla başlayın.")
                    .font(PrismTypography.bodyMedium)
                    .foregroundStyle(PrismColors.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var sourceTypeSwitcher: some View {
        HStack(spacing: 6) {
            sourceSegmentPill(title: "Xtream Codes", type: .xtreamCodes)
            sourceSegmentPill(title: "M3U Bağlantısı", type: .m3uURL)
        }
        .padding(4)
        .background(
            Capsule()
                .fill(PrismColors.surfaceLow)
                .overlay(Capsule().strokeBorder(PrismColors.subtleBorder, lineWidth: 0.75))
        )
    }

    private func sourceSegmentPill(title: String, type: PlaylistSourceType) -> some View {
        let isSelected = viewModel.selectedSourceType == type
        return Button {
            viewModel.selectedSourceType = type
        } label: {
            Text(title)
                .font(PrismTypography.labelLarge)
                .foregroundStyle(isSelected ? PrismColors.textPrimary : PrismColors.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(PrismColors.surfaceHighest)
                            .overlay(
                                Capsule().strokeBorder(PrismColors.specularTop, lineWidth: 0.75)
                            )
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private var formFieldsCard: some View {
        VStack(spacing: 12) {
            recessedField(
                label: "Liste Adı",
                icon: "tag",
                placeholder: "Örn. Ev IPTV",
                text: $viewModel.nameInput,
                capitalization: .words,
                focusID: .name,
                submitLabel: .next
            ) {
                focusedField = viewModel.selectedSourceType == .xtreamCodes ? .host : .m3uURL
            }
            .id(FieldFocus.name)

            if viewModel.selectedSourceType == .xtreamCodes {
                recessedField(
                    label: "Sunucu Adresi",
                    icon: "server.rack",
                    placeholder: "Örn. http://sunucu:8080",
                    text: $viewModel.xtreamHostInput,
                    keyboardType: .URL,
                    focusID: .host,
                    submitLabel: .next
                ) {
                    focusedField = .username
                }
                .id(FieldFocus.host)

                recessedField(
                    label: "Kullanıcı Adı",
                    icon: "person",
                    placeholder: "Kullanıcı adınız",
                    text: $viewModel.xtreamUsernameInput,
                    focusID: .username,
                    submitLabel: .next
                ) {
                    focusedField = .password
                }
                .id(FieldFocus.username)

                recessedPasswordField
                    .id(FieldFocus.password)
            } else {
                recessedField(
                    label: "M3U / M3U8 Bağlantısı",
                    icon: "link",
                    placeholder: "Örn. http://sunucu:8080/playlist.m3u",
                    text: $viewModel.m3uURLInput,
                    keyboardType: .URL,
                    focusID: .m3uURL,
                    submitLabel: viewModel.isEPGExpanded ? .next : .go
                ) {
                    if viewModel.isEPGExpanded {
                        focusedField = .epgURL
                    } else if viewModel.canSubmitForm {
                        focusedField = nil
                        viewModel.connectAndImport(onSuccess: onImportCompleted)
                    } else {
                        focusedField = nil
                    }
                }
                .id(FieldFocus.m3uURL)

                Button {
                    isFileImporterOpen = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 14, weight: .medium))
                        Text("Cihazdan .m3u / .m3u8 Dosyası Seç")
                            .font(PrismTypography.labelLarge)
                    }
                    .foregroundStyle(PrismColors.primaryAccent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .prismGlass(in: RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous), interactive: true)
                }
                .buttonStyle(PrismScaleButtonStyle())
            }

            Button {
                withAnimation(PrismMotion.surfaceSpring) {
                    viewModel.isEPGExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PrismColors.primaryAccent)
                    Text("EPG Rehberi Ekle (İsteğe Bağlı)")
                        .font(PrismTypography.labelMedium)
                        .foregroundStyle(PrismColors.textSecondary)
                    Spacer()
                    Image(systemName: viewModel.isEPGExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(PrismColors.textMuted)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)

            if viewModel.isEPGExpanded {
                recessedField(
                    label: "XMLTV EPG Bağlantısı",
                    icon: "tv.and.mediabox",
                    placeholder: "Örn. http://sunucu:8080/epg.xml",
                    text: $viewModel.epgURLInput,
                    keyboardType: .URL,
                    focusID: .epgURL,
                    submitLabel: .go
                ) {
                    focusedField = nil
                    if viewModel.canSubmitForm {
                        viewModel.connectAndImport(onSuccess: onImportCompleted)
                    }
                }
                .id(FieldFocus.epgURL)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func recessedField(
        label: String,
        icon: String,
        placeholder: String,
        text: Binding<String>,
        keyboardType: UIKeyboardType = .default,
        capitalization: TextInputAutocapitalization = .never,
        focusID: FieldFocus,
        submitLabel: SubmitLabel = .next,
        onSubmit: @escaping () -> Void = {}
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(PrismTypography.labelMedium)
                .foregroundStyle(PrismColors.textSecondary)
                .padding(.horizontal, 4)

            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PrismColors.textSecondary)
                    .frame(width: 20)

                TextField("", text: text, prompt: Text(placeholder).foregroundStyle(PrismColors.textMuted))
                    .font(PrismTypography.bodyLarge)
                    .foregroundStyle(PrismColors.textPrimary)
                    .keyboardType(keyboardType)
                    .textInputAutocapitalization(capitalization)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: focusID)
                    .submitLabel(submitLabel)
                    .onSubmit(onSubmit)
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
                    .fill(PrismColors.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
                            .strokeBorder(PrismColors.hairline, lineWidth: 0.75)
                    )
            )
        }
    }

    private var recessedPasswordField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Parola")
                .font(PrismTypography.labelMedium)
                .foregroundStyle(PrismColors.textSecondary)
                .padding(.horizontal, 4)

            HStack(spacing: 12) {
                Image(systemName: "lock")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PrismColors.textSecondary)
                    .frame(width: 20)

                Group {
                    if revealPassword {
                        TextField("", text: $viewModel.xtreamPasswordInput, prompt: Text("Parolanız").foregroundStyle(PrismColors.textMuted))
                    } else {
                        SecureField("", text: $viewModel.xtreamPasswordInput, prompt: Text("Parolanız").foregroundStyle(PrismColors.textMuted))
                    }
                }
                .font(PrismTypography.bodyLarge)
                .foregroundStyle(PrismColors.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: .password)
                .submitLabel(viewModel.isEPGExpanded ? .next : .go)
                .onSubmit {
                    if viewModel.isEPGExpanded {
                        focusedField = .epgURL
                    } else if viewModel.canSubmitForm {
                        focusedField = nil
                        viewModel.connectAndImport(onSuccess: onImportCompleted)
                    } else {
                        focusedField = nil
                    }
                }

                Button {
                    revealPassword.toggle()
                } label: {
                    Image(systemName: revealPassword ? "eye.slash" : "eye")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(PrismColors.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(revealPassword ? "Parolayı Gizle" : "Parolayı Göster")
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
                    .fill(PrismColors.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
                            .strokeBorder(PrismColors.hairline, lineWidth: 0.75)
                    )
            )
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(PrismColors.destructiveRed)
            Text(message)
                .font(PrismTypography.bodyMedium)
                .foregroundStyle(PrismColors.destructiveRed)
            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
                .fill(PrismColors.destructiveRed.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: PrismRadii.regular, style: .continuous)
                        .strokeBorder(PrismColors.destructiveRed.opacity(0.32), lineWidth: 0.75)
                )
        )
    }

    private var connectButton: some View {
        Button {
            focusedField = nil
            viewModel.connectAndImport(onSuccess: onImportCompleted)
        } label: {
            Text("Bağlan ve Kataloğu Yükle")
                .font(PrismTypography.titleMedium)
                .fontWeight(.semibold)
                .foregroundStyle(PrismColors.oledBlack)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(
                    Capsule()
                        .fill(viewModel.canSubmitForm ? Color.white : Color.white.opacity(0.36))
                )
        }
        .buttonStyle(PrismScaleButtonStyle())
        .disabled(!viewModel.canSubmitForm || viewModel.isImporting)
        .padding(.top, 4)
    }

    private var footerPrivacyNote: some View {
        Text("PrismTV hazır yayın içermez. Bilgileriniz yalnızca cihazınızda saklanır.")
            .font(PrismTypography.bodyMedium)
            .foregroundStyle(PrismColors.textMuted)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
    }
}
