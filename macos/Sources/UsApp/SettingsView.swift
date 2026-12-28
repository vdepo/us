import AppKit
import SwiftUI
import UniformTypeIdentifiers

private let avatarPresets = ["🍿", "🦊", "🐱", "🌙", "🎧", "🎮", "🌿", "⚡️"]

struct SettingsView: View {
    @Bindable var store: RoomStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var address: String = ""
    @State private var secret: String = ""
    @State private var nickname: String = ""
    @State private var avatar: String = ""
    @State private var avatarBgHex: String? = nil
    @State private var customBgColor: Color = Color(hex: 0x5C6BC0)
    @State private var vkSignedIn: Bool = false
    @State private var youtubeSignedIn: Bool = false
    @State private var activeLoginProvider: AccountProvider?
    @State private var showClearConfirm: Bool = false

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    private var isPhotoAvatar: Bool {
        avatar.hasPrefix("data:image/")
    }

    private var currentEmoji: String {
        AvatarStyleHelper.parse(avatar).symbol
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("настройки")
                            .font(AppTypography.sheetTitle)
                            .foregroundStyle(palette.foreground)
                        Spacer()
                    }

                    // Theme selector
                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("тема")
                        HStack(spacing: 4) {
                            ForEach(ThemeMode.allCases) { mode in
                                let isSelected = store.themeMode == mode
                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        store.themeMode = mode
                                    }
                                } label: {
                                    Text(mode.label)
                                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                        .foregroundStyle(isSelected ? Color.white : palette.foreground.opacity(0.8))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule()
                                                .fill(isSelected ? AnyShapeStyle(AppPalette.accentGradient) : AnyShapeStyle(Color.clear))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(
                            Capsule()
                                .fill(palette.surfaceMuted)
                                .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                        )
                    }

                    // Server settings
                    VStack(alignment: .leading, spacing: 10) {
                        sectionLabel("сервер (tailscale ip:порт)")
                        styledField {
                            TextField("100.x.y.z:8765", text: $address)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13))
                        }

                        sectionLabel("секрет комнаты (необязательно)")
                        styledField {
                            SecureField("оставь пустым если не задан", text: $secret)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13))
                        }
                    }

                    // Profile settings
                    VStack(alignment: .leading, spacing: 10) {
                        sectionLabel("профиль")

                        HStack(alignment: .top, spacing: 12) {
                            AvatarView(avatar: avatar, name: nickname, size: 52)

                            VStack(alignment: .leading, spacing: 8) {
                                styledField {
                                    TextField("ник", text: $nickname)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 13))
                                }

                                HStack(spacing: 4) {
                                    ForEach(avatarPresets, id: \.self) { emoji in
                                        let selected = !isPhotoAvatar && currentEmoji == emoji
                                        Button {
                                            avatar = AvatarStyleHelper.encode(symbol: emoji, hexColor: avatarBgHex)
                                        } label: {
                                            Text(emoji)
                                                .font(.system(size: 15))
                                                .frame(width: 26, height: 26)
                                                .background(
                                                    Circle()
                                                        .fill(selected ? AppPalette.accent.opacity(0.22) : Color.clear)
                                                )
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(selected ? AppPalette.accent : Color.clear, lineWidth: 1.2)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Spacer()
                                    Button {
                                        pickAvatarImage()
                                    } label: {
                                        Text("фото...")
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(palette.foreground)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(
                                                Capsule()
                                                    .fill(palette.surfaceMuted)
                                                    .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }

                                if !isPhotoAvatar {
                                    HStack(spacing: 6) {
                                        Text("фон")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(palette.secondary)

                                        ForEach(AvatarStyleHelper.colorPresets, id: \.self) { hex in
                                            let selected = avatarBgHex?.uppercased() == hex.uppercased()
                                            let swatch = AvatarStyleHelper.color(fromHex: hex) ?? AppPalette.accent
                                            Button {
                                                avatarBgHex = hex
                                                customBgColor = swatch
                                                let sym = currentEmoji.isEmpty ? "🍿" : currentEmoji
                                                avatar = AvatarStyleHelper.encode(symbol: sym, hexColor: hex)
                                            } label: {
                                                Circle()
                                                    .fill(swatch.gradient)
                                                    .frame(width: 18, height: 18)
                                                    .overlay(
                                                        Circle()
                                                            .strokeBorder(selected ? Color.white : Color.clear, lineWidth: 1.8)
                                                    )
                                                    .shadow(color: selected ? swatch.opacity(0.6) : .clear, radius: 3)
                                            }
                                            .buttonStyle(.plain)
                                        }

                                        ColorPicker("", selection: $customBgColor, supportsOpacity: false)
                                            .labelsHidden()
                                            .frame(width: 22, height: 22)
                                            .help("выбрать свой цвет фона")
                                            .onChange(of: customBgColor) { _, newColor in
                                                if let hex = AvatarStyleHelper.hexString(from: newColor) {
                                                    avatarBgHex = hex
                                                    let sym = currentEmoji.isEmpty ? "🍿" : currentEmoji
                                                    avatar = AvatarStyleHelper.encode(symbol: sym, hexColor: hex)
                                                }
                                            }
                                    }
                                    .padding(.top, 2)
                                }
                            }
                        }
                    }

                    // Accounts section (VK & YouTube cookies shared with PlayerWebView)
                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("аккаунты (для 18+ и ограниченных видео)")
                        accountRow(provider: .vk, isSignedIn: vkSignedIn)
                        accountRow(provider: .youtube, isSignedIn: youtubeSignedIn)
                    }

                    // Player actions (moved out of topBar to keep it uncluttered)
                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("плеер")
                        HStack(spacing: 10) {
                            Image(systemName: "trash")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(store.hasActiveMedia ? AppPalette.danger : palette.secondary.opacity(0.5))

                            VStack(alignment: .leading, spacing: 1) {
                                Text("очистить плеер")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.foreground)
                                Text(store.hasActiveMedia ? "убрать текущее видео у всех в комнате" : "сейчас ничего не воспроизводится")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.secondary)
                            }

                            Spacer()

                            Button {
                                showClearConfirm = true
                            } label: {
                                Text("очистить")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(store.hasActiveMedia ? AppPalette.danger : palette.secondary.opacity(0.5))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule()
                                            .fill(palette.surfaceMuted)
                                            .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(!store.hasActiveMedia)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.inputBackground)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(palette.border, lineWidth: 0.85)
                                )
                        )
                    }
                }
                .padding(22)
            }

            Rectangle()
                .fill(palette.divider)
                .frame(height: 1)

            // Pinned footer buttons (never clipped)
            HStack(spacing: 10) {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("отмена")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.foreground.opacity(0.85))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(palette.surfaceMuted)
                                .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                        )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)

                Button {
                    store.saveSettings(
                        address: address,
                        secret: secret,
                        nickname: nickname,
                        avatar: avatar
                    )
                    dismiss()
                } label: {
                    Text("сохранить")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(AppPalette.accentGradient)
                        )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(palette.background)
        }
        .frame(width: 460, height: 610)
        .background(palette.background)
        .foregroundStyle(palette.foreground)
        .confirmationDialog(
            "очистить плеер?",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("очистить для всех", role: .destructive) {
                store.clearVideo()
                dismiss()
            }
            Button("отмена", role: .cancel) {}
        } message: {
            Text("текущее видео будет убрано у всех участников комнаты")
        }
        .sheet(item: $activeLoginProvider) { provider in
            AccountLoginSheet(provider: provider) {
                Task {
                    await refreshAccountStatuses()
                    store.reloadPlayerForAccounts()
                }
            }
            .preferredColorScheme(store.themeMode.colorScheme)
            .tint(AppPalette.accent)
        }
        .onAppear {
            address = store.serverAddress
            secret = store.roomSecret
            nickname = store.nickname
            avatar = store.avatar
            let parsed = AvatarStyleHelper.parse(store.avatar)
            avatarBgHex = parsed.hexColor
            if let hex = parsed.hexColor, let col = AvatarStyleHelper.color(fromHex: hex) {
                customBgColor = col
            }
            Task {
                await refreshAccountStatuses()
            }
        }
    }

    private func accountRow(provider: AccountProvider, isSignedIn: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(isSignedIn ? AppPalette.success : palette.secondary.opacity(0.4))
                .frame(width: 7, height: 7)

            VStack(alignment: .leading, spacing: 1) {
                Text(provider.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.foreground)
                Text(isSignedIn ? "аккаунт подключён" : provider.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if isSignedIn {
                Button {
                    Task {
                        await AccountCookieHelper.signOut(provider)
                        await refreshAccountStatuses()
                    }
                } label: {
                    Text("выйти")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.foreground.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(palette.surfaceMuted)
                                .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                        )
                }
                .buttonStyle(.plain)
            }

            Button {
                activeLoginProvider = provider
            } label: {
                Text(isSignedIn ? "открыть" : "войти")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSignedIn ? palette.foreground : .white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(isSignedIn ? AnyShapeStyle(palette.surfaceMuted) : AnyShapeStyle(AppPalette.accentGradient))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(isSignedIn ? palette.border : Color.clear, lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.inputBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 0.85)
                )
        )
    }

    private func refreshAccountStatuses() async {
        vkSignedIn = await AccountCookieHelper.isSignedIn(.vk)
        youtubeSignedIn = await AccountCookieHelper.isSignedIn(.youtube)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(AppTypography.sectionTitle)
            .foregroundStyle(palette.secondary)
    }

    private func styledField<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .foregroundStyle(palette.foreground)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.inputBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(palette.border, lineWidth: 0.85)
                    )
            )
    }

    private func pickAvatarImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            if let encoded = AvatarImageHelper.encodeImageToDataURL(url: url) {
                avatar = encoded
            }
        }
    }
}
