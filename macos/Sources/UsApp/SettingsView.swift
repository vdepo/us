import AppKit
import SwiftUI
import UniformTypeIdentifiers

private let avatarPresets = ["🍿", "🦊", "🐱", "🌙", "🎧", "🎮", "🌿", "⚡️"]

struct SettingsView: View {
    private enum SettingsTab: String, CaseIterable, Identifiable {
        case general
        case shortcuts

        var id: String { rawValue }
        var label: String {
            switch self {
            case .general: return "основные"
            case .shortcuts: return "клавиши"
            }
        }
    }

    @Bindable var store: RoomStore
    @Environment(AppUpdater.self) private var updater
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var activeTab: SettingsTab = .general
    @State private var recordingAction: AppShortcutAction? = nil
    @State private var address: String = ""
    @State private var secret: String = ""
    @State private var nickname: String = ""
    @State private var avatar: String = ""
    @State private var avatarBgHex: String? = nil
    @State private var customBgColor: Color = Color(hex: 0x5C6BC0)
    @State private var vkSignedIn: Bool = false
    @State private var youtubeSignedIn: Bool = false
    @State private var showQuickReactionPicker: Bool = false
    @State private var customQuickReactionInput: String = ""
    @State private var activeLoginProvider: AccountProvider?
    @State private var showClearConfirm: Bool = false
    @State private var inviteFeedback: String? = nil

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme, contrast: colorSchemeContrast)
    }

    private var appVersionText: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        switch (short, build) {
        case let (s?, b?) where !s.isEmpty && !b.isEmpty && b != s:
            return "v\(s) (\(b))"
        case let (s?, _) where !s.isEmpty:
            return "v\(s)"
        default:
            return "dev"
        }
    }

    private var isPhotoAvatar: Bool {
        avatar.hasPrefix("data:image/")
    }

    private var currentEmoji: String {
        AvatarStyleHelper.parse(avatar).symbol
    }

    private var trimmedAddress: String {
        address.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isAddressValid: Bool {
        trimmedAddress.isEmpty || ServerEndpoint.parse(address: trimmedAddress, secret: secret) != nil
    }

    private var connectionStatusColor: Color {
        switch store.connectionState {
        case .connected: return AppPalette.success
        case .connecting: return AppPalette.warning
        case .disconnected: return palette.secondary
        case .error: return AppPalette.danger
        }
    }

    private var inviteControlsRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    let raw = NSPasteboard.general.string(forType: .string) ?? ""
                    if let invite = ServerEndpoint.parseInvite(raw) {
                        address = invite.address
                        secret = invite.secret
                        inviteFeedback = "приглашение вставлено"
                    } else {
                        inviteFeedback = "в буфере нет us:// ссылки"
                    }
                } label: {
                    Label("вставить приглашение", systemImage: "doc.on.clipboard")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.foreground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(palette.surfaceMuted, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(palette.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    if let invite = ServerEndpoint.parse(address: trimmedAddress, secret: secret)?.inviteURLString {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(invite, forType: .string)
                        inviteFeedback = "приглашение скопировано"
                    } else {
                        inviteFeedback = "сначала укажи адрес сервера"
                    }
                } label: {
                    Label("скопировать приглашение", systemImage: "link")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.foreground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(palette.surfaceMuted, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(palette.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(trimmedAddress.isEmpty || !isAddressValid)

                Spacer(minLength: 0)
            }
            .padding(.top, 2)

            if let inviteFeedback {
                Text(inviteFeedback)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.secondary)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("настройки")
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.foreground)
                        Spacer()

                        HStack(spacing: 2) {
                            ForEach(SettingsTab.allCases) { tab in
                                let isSelected = activeTab == tab
                                Button {
                                    recordingAction = nil
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                                        activeTab = tab
                                    }
                                } label: {
                                    Text(tab.label)
                                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                        .foregroundStyle(isSelected ? palette.foreground : palette.secondary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(isSelected ? palette.activeSegmentBg : Color.clear)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                        .strokeBorder(isSelected ? AnyShapeStyle(palette.specularBorder) : AnyShapeStyle(Color.clear), lineWidth: 0.7)
                                                )
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.glassCardBg)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(palette.border, lineWidth: 0.75)
                                )
                        )
                    }

                    if activeTab == .shortcuts {
                        shortcutsSettingsSection
                    } else {

                    // Appearance card (Theme + Visual Style)
                    settingsCard("внешний вид") {
                        HStack(spacing: 12) {
                            Text("тема")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.foreground.opacity(0.9))
                            Spacer()
                            HStack(spacing: 2) {
                                ForEach(ThemeMode.allCases) { mode in
                                    let isSelected = store.themeMode == mode
                                    Button {
                                        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                            store.themeMode = mode
                                        }
                                    } label: {
                                        Text(mode.label)
                                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                            .foregroundStyle(isSelected ? palette.foreground : palette.secondary)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                    .fill(isSelected ? palette.activeSegmentBg : Color.clear)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                            .strokeBorder(isSelected ? AnyShapeStyle(palette.specularBorder) : AnyShapeStyle(Color.clear), lineWidth: 0.7)
                                                    )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(3)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.black.opacity(palette.isDark ? 0.28 : 0.05))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(palette.border, lineWidth: 0.65)
                                    )
                            )
                        }

                        Divider().opacity(0.35)

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text("акцент")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(palette.foreground.opacity(0.9))
                                Text(store.accentTheme.label)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(palette.secondary)
                            }
                            Spacer()
                            HStack(spacing: 8) {
                                ForEach(AccentTheme.allCases) { accent in
                                    let isSelected = store.accentTheme == accent
                                    Button {
                                        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                            store.accentTheme = accent
                                        }
                                    } label: {
                                        ZStack {
                                            Circle()
                                                .fill(accent.swatchGradient(isDark: palette.isDark))
                                                .frame(width: 22, height: 22)
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(
                                                            Color.white.opacity(palette.isDark ? 0.16 : 0.35),
                                                            lineWidth: 0.7
                                                        )
                                                )
                                            if isSelected {
                                                Circle()
                                                    .strokeBorder(
                                                        accent == .monochrome ? palette.foreground : accent.accent(isDark: palette.isDark),
                                                        lineWidth: 1.8
                                                    )
                                                    .frame(width: 28, height: 28)
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 9.5, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .shadow(color: Color.black.opacity(0.45), radius: 1.5)
                                            }
                                        }
                                        .frame(width: 28, height: 28)
                                        .contentShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .help(accent.label)
                                }
                            }
                        }

                        Divider().opacity(0.35)

                        HStack(spacing: 12) {
                            Text("стиль")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.foreground.opacity(0.9))
                            Spacer()
                            HStack(spacing: 2) {
                                ForEach(VisualStyle.allCases) { style in
                                    let isSelected = store.visualStyle == style
                                    Button {
                                        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                            store.visualStyle = style
                                        }
                                    } label: {
                                        Text(style.label)
                                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                            .foregroundStyle(isSelected ? palette.foreground : palette.secondary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                    .fill(isSelected ? palette.activeSegmentBg : Color.clear)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                            .strokeBorder(isSelected ? AnyShapeStyle(palette.specularBorder) : AnyShapeStyle(Color.clear), lineWidth: 0.7)
                                                    )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(3)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.black.opacity(palette.isDark ? 0.28 : 0.05))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(palette.border, lineWidth: 0.65)
                                    )
                            )
                        }

                        Divider().opacity(0.35)

                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text("иконка")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(palette.foreground.opacity(0.9))
                                    Text(store.appIconPreset.label)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(palette.secondary)
                                }
                                Spacer()
                                HStack(spacing: 8) {
                                    ForEach(AppIconPreset.allCases) { preset in
                                        let isSelected = store.appIconPreset == preset
                                        let preview = AppIconManager.shared.previewImage(
                                            preset: preset,
                                            appearance: store.appIconAppearance,
                                            themeMode: store.themeMode,
                                            accentTheme: store.accentTheme
                                        )
                                        Button {
                                            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                                store.appIconPreset = preset
                                            }
                                        } label: {
                                            VStack(spacing: 4) {
                                                Group {
                                                    if let preview {
                                                        Image(nsImage: preview)
                                                            .resizable()
                                                            .interpolation(.high)
                                                            .aspectRatio(contentMode: .fit)
                                                    } else {
                                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                            .fill(palette.activeSegmentBg)
                                                    }
                                                }
                                                .frame(width: 40, height: 40)
                                                Text(preset.label)
                                                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                                                    .foregroundStyle(isSelected ? palette.foreground : palette.secondary)
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 68)
                                            .padding(.vertical, 6)
                                            .background(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .fill(isSelected ? palette.activeSegmentBg : Color.black.opacity(palette.isDark ? 0.16 : 0.03))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                            .strokeBorder(
                                                                isSelected ? AnyShapeStyle(palette.accent.opacity(0.85)) : AnyShapeStyle(palette.border),
                                                                lineWidth: isSelected ? 1.2 : 0.65
                                                            )
                                                    )
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            HStack(spacing: 12) {
                                Text("полярность")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(palette.secondary)
                                Spacer()
                                HStack(spacing: 2) {
                                    ForEach(AppIconAppearance.allCases) { mode in
                                        let isSelected = store.appIconAppearance == mode
                                        Button {
                                            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                                store.appIconAppearance = mode
                                            }
                                        } label: {
                                            Text(mode.label)
                                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                                .foregroundStyle(isSelected ? palette.foreground : palette.secondary)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                                        .fill(isSelected ? palette.activeSegmentBg : Color.clear)
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                                                .strokeBorder(isSelected ? AnyShapeStyle(palette.specularBorder) : AnyShapeStyle(Color.clear), lineWidth: 0.7)
                                                        )
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(3)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color.black.opacity(palette.isDark ? 0.28 : 0.05))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .strokeBorder(palette.border, lineWidth: 0.65)
                                        )
                                )
                            }
                            .opacity(store.appIconPreset == .classic ? 0.45 : 1.0)
                            .disabled(store.appIconPreset == .classic)
                        }
                    }

                    // Server settings card
                    settingsCard("подключение") {
                        HStack(spacing: 6) {
                            Text("сервер (https://... или host:порт)")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.secondary)
                            Spacer()
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(connectionStatusColor)
                                    .frame(width: 6, height: 6)
                                    .shadow(color: connectionStatusColor.opacity(0.6), radius: 3)
                                Text(store.connectionState.label)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(palette.secondary)
                            }
                        }
                        styledField {
                            TextField("https://us.onrender.com или host:8765", text: $address)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13))
                                .onChange(of: address) { _, newValue in
                                    if newValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("us://"),
                                       let invite = ServerEndpoint.parseInvite(newValue) {
                                        address = invite.address
                                        if !invite.secret.isEmpty {
                                            secret = invite.secret
                                        }
                                        inviteFeedback = "приглашение распознано"
                                    }
                                }
                        }

                        if !isAddressValid {
                            Text("неверный формат — укажи ip:порт, https://адрес или us://ссылку")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(AppPalette.danger)
                        }

                        Text("секрет комнаты (необязательно)")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.secondary)
                            .padding(.top, 2)
                        styledField {
                            SecureField("оставь пустым если не задан", text: $secret)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13))
                        }

                        inviteControlsRow
                    }

                    // Profile settings card
                    settingsCard("профиль") {
                        HStack(alignment: .top, spacing: 14) {
                            AvatarView(avatar: avatar, name: nickname, size: 52)

                            VStack(alignment: .leading, spacing: 9) {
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
                                                        .fill(selected ? palette.activeSegmentBg : Color.clear)
                                                )
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(selected ? AnyShapeStyle(palette.specularBorder) : AnyShapeStyle(Color.clear), lineWidth: 1)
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
                                            .foregroundStyle(palette.foreground.opacity(0.9))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(palette.glassControlBg)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                            .strokeBorder(palette.specularBorder, lineWidth: 0.7)
                                                    )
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
                                            let swatch = AvatarStyleHelper.color(fromHex: hex) ?? palette.accent
                                            Button {
                                                avatarBgHex = hex
                                                customBgColor = swatch
                                                let sym = currentEmoji.isEmpty ? "🍿" : currentEmoji
                                                avatar = AvatarStyleHelper.encode(symbol: sym, hexColor: hex)
                                            } label: {
                                                Circle()
                                                    .fill(swatch.gradient)
                                                    .frame(width: 17, height: 17)
                                                    .overlay(
                                                        Circle()
                                                            .strokeBorder(selected ? palette.background : Color.clear, lineWidth: 1.6)
                                                    )
                                                    .overlay(
                                                        Circle()
                                                            .stroke(selected ? palette.foreground.opacity(0.85) : Color.clear, lineWidth: 1.5)
                                                            .padding(-1.5)
                                                    )
                                                    .shadow(color: selected ? swatch.opacity(0.45) : .clear, radius: 3)
                                            }
                                            .buttonStyle(.plain)
                                        }

                                        Spacer(minLength: 4)

                                        ColorPicker("", selection: $customBgColor, supportsOpacity: false)
                                            .labelsHidden()
                                            .scaleEffect(0.88)
                                            .frame(width: 24, height: 20)
                                            .help("выбрать свой цвет фона")
                                            .onChange(of: customBgColor) { _, newColor in
                                                if let hex = AvatarStyleHelper.hexString(from: newColor) {
                                                    avatarBgHex = hex
                                                    let sym = currentEmoji.isEmpty ? "🍿" : currentEmoji
                                                    avatar = AvatarStyleHelper.encode(symbol: sym, hexColor: hex)
                                                }
                                            }
                                    }
                                    .padding(.top, 1)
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

                    // Overlay & HUD layout controls
                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("оверлей и панели")

                        HStack(spacing: 10) {
                            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.accent)

                            VStack(alignment: .leading, spacing: 1) {
                                Text("расположение таблеток")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.foreground)
                                Text("перетащи реакции, кнопки и уведомления поверх окна")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.secondary)
                            }

                            Spacer()

                            Button {
                                if store.isMiniMode {
                                    store.toggleMiniMode()
                                }
                                store.isLayoutEditMode = true
                                dismiss()
                            } label: {
                                Text("настроить")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(palette.foreground.opacity(0.92))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(palette.glassControlBg)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .strokeBorder(palette.specularBorder, lineWidth: 0.7)
                                            )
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

                        HStack(spacing: 10) {
                            Image(systemName: "speaker.wave.2")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.secondary)

                            VStack(alignment: .leading, spacing: 1) {
                                Text("звук уведомлений")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.foreground)
                                Text("при новом сообщении в скрытом чате")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.secondary)
                            }

                            Spacer()

                            Picker("", selection: $store.notificationSound) {
                                ForEach(NotificationSoundOption.allCases) { option in
                                    Text(option.label).tag(option)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(width: 116)

                            Button {
                                store.previewNotificationSound(store.notificationSound)
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(store.notificationSound == .none ? palette.secondary.opacity(0.45) : palette.foreground.opacity(0.9))
                                    .frame(width: 26, height: 26)
                                    .background(
                                        Circle()
                                            .fill(palette.glassControlBg)
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(palette.specularBorder, lineWidth: 0.7)
                                            )
                                    )
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(store.notificationSound == .none)
                            .help("проверить звук")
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

                        HStack(spacing: 10) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.secondary)

                            VStack(alignment: .leading, spacing: 1) {
                                Text("вид сообщений")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.foreground)
                                Text("баблы как в мессенджере или обычный текст")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.secondary)
                            }

                            Spacer()

                            Picker("", selection: $store.chatMessageStyle) {
                                ForEach(ChatMessageStyle.allCases) { style in
                                    Text(style.label).tag(style)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 176)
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

                        HStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.secondary)

                            VStack(alignment: .leading, spacing: 1) {
                                Text("анимация сообщений")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.foreground)
                                Text("плавное появление новых сообщений в чате")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.secondary)
                            }

                            Spacer()

                            Toggle("", isOn: $store.chatMessageAnimationsEnabled)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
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

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Image(systemName: "hand.tap")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(palette.secondary)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text("быстрая реакция")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(palette.foreground)
                                    Text("по Force Touch на сообщении в чате")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.secondary)
                                }

                                Spacer()

                                if store.chatQuickReactionEmoji != RoomStore.defaultChatQuickReactionEmoji {
                                    Button {
                                        store.resetChatQuickReactionEmoji()
                                    } label: {
                                        Text("сброс на ❤️")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(palette.secondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule()
                                                    .fill(palette.surfaceMuted)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    showQuickReactionPicker.toggle()
                                } label: {
                                    HStack(spacing: 5) {
                                        Text(store.chatQuickReactionEmoji)
                                            .font(.system(size: 16))
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(palette.secondary)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule()
                                            .fill(palette.glassControlBg)
                                            .overlay(
                                                Capsule()
                                                    .strokeBorder(palette.border, lineWidth: 0.75)
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                                .help("выбрать эмодзи")
                                .popover(isPresented: $showQuickReactionPicker, arrowEdge: .bottom) {
                                    quickReactionPickerPopover
                                }
                            }

                            HStack(spacing: 6) {
                                ForEach(RoomStore.chatQuickReactionPresets, id: \.self) { emoji in
                                    let isSelected = store.chatQuickReactionEmoji == emoji
                                    Button {
                                        store.setChatQuickReactionEmoji(emoji)
                                    } label: {
                                        Text(emoji)
                                            .font(.system(size: 15))
                                            .frame(width: 28, height: 28)
                                            .background(
                                                Circle()
                                                    .fill(isSelected ? palette.accent.opacity(0.24) : palette.surfaceMuted)
                                            )
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(isSelected ? palette.accent : Color.clear, lineWidth: 1.1)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }

                                Spacer()

                                Button {
                                    showQuickReactionPicker.toggle()
                                } label: {
                                    Text("все эмодзи…")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(palette.secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule()
                                                .fill(palette.surfaceMuted)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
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

                        HStack(spacing: 10) {
                            Image(systemName: "face.smiling")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.secondary)

                            VStack(alignment: .leading, spacing: 1) {
                                Text("панель реакций")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.foreground)
                                let hint = store.shortcut(for: .toggleReactions)?.displayString ?? "не задано"
                                Text("также в меню Вид и по клавише \(hint)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.secondary)
                            }

                            Spacer()

                            Toggle("", isOn: $store.showVideoReactionsBar)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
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

                    // Player actions (moved out of topBar to keep it uncluttered)
                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("плеер")
                        HStack(spacing: 10) {
                            Image(systemName: "hourglass")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.secondary)

                            VStack(alignment: .leading, spacing: 1) {
                                Text("мягкая пауза при буферизации")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.foreground)
                                Text("ставить видео на паузу, пока партнёр подгружает")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.secondary)
                            }

                            Spacer()

                            Toggle("", isOn: $store.autoPauseOnPartnerBuffering)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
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

                    settingsCard("обновления") {
                        VStack(spacing: 8) {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("us \(appVersionText)")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(palette.foreground)
                                    Text(updater.isPackagedApp ? "обновления через GitHub Releases" : "доступно в собранном .app")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.secondary)
                                }
                                Spacer()
                                Button {
                                    updater.checkForUpdates()
                                } label: {
                                    Text("проверить обновления")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(palette.foreground)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5)
                                        .background(
                                            Capsule()
                                                .fill(palette.surfaceMuted)
                                                .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                                        )
                                }
                                .buttonStyle(.plain)
                                .disabled(!updater.canCheckForUpdates)
                                .opacity(updater.canCheckForUpdates ? 1.0 : 0.45)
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

                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("автообновление")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(palette.foreground)
                                    Text(updater.automaticallyChecksForUpdates ? "тихо проверять и устанавливать обновления в фоне" : "только ручная проверка по кнопке выше")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.secondary)
                                }

                                Spacer()

                                Toggle("", isOn: Binding(
                                    get: { updater.automaticallyChecksForUpdates },
                                    set: { updater.automaticallyChecksForUpdates = $0 }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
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
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.foreground.opacity(0.85))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(palette.glassControlBg)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(palette.border, lineWidth: 0.75)
                                )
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
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.primaryButtonFg)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(palette.primaryButtonBg)
                        )
                        .shadow(color: Color.black.opacity(palette.isDark ? 0.28 : 0.10), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .disabled(!isAddressValid)
                .opacity(isAddressValid ? 1.0 : 0.45)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(palette.surface)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(palette.border)
                    .frame(height: 0.85)
            }
        }
        .background(
            ShortcutCaptureOverlay(
                isRecording: recordingAction != nil,
                onCapture: { combo in
                    if let action = recordingAction {
                        store.setShortcut(combo, for: action)
                    }
                    recordingAction = nil
                },
                onCancel: {
                    recordingAction = nil
                }
            )
        )
        .frame(
            minWidth: 440,
            idealWidth: 480,
            maxWidth: 560,
            minHeight: 540,
            idealHeight: 640,
            maxHeight: 760
        )
        .background {
            ZStack {
                palette.background
                if !reduceTransparency && colorSchemeContrast != .increased {
                    Rectangle().fill(.ultraThinMaterial).opacity(palette.isDark ? 0.55 : 0.85)
                }
                RadialGradient(
                    colors: [
                        Color.white.opacity(palette.isDark ? 0.065 : 0.35),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.5, y: 0.0),
                    startRadius: 10,
                    endRadius: 340
                )
            }
            .ignoresSafeArea()
        }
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
        .sheet(item: $activeLoginProvider, onDismiss: {
            Task {
                await refreshAccountStatuses()
                store.reloadPlayerForAccounts()
            }
        }) { provider in
            let alreadySignedIn = provider == .vk ? vkSignedIn : youtubeSignedIn
            AccountLoginSheet(provider: provider, initialSignedIn: alreadySignedIn) {}
            .preferredColorScheme(store.themeMode.colorScheme)
            .tint(palette.accent)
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
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.foreground.opacity(0.92))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.glassControlBg)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(palette.specularBorder, lineWidth: 0.7)
                            )
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(palette.glassCardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 0.75)
                )
        )
    }

    private func settingsCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel(title)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(palette.glassCardBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(palette.specularBorder, lineWidth: 0.75)
                    )
            )
        }
    }

    private func refreshAccountStatuses() async {
        vkSignedIn = await AccountCookieHelper.isSignedIn(.vk)
        youtubeSignedIn = await AccountCookieHelper.isSignedIn(.youtube)
    }

    private var shortcutsSettingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionLabel("сочетания клавиш")
                Spacer()
                Button {
                    recordingAction = nil
                    store.resetShortcuts()
                } label: {
                    Text("сбросить по умолчанию")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondary)
                }
                .buttonStyle(.plain)
            }

            Text("нажми на клавишу справа и введи новое сочетание · Esc — отмена")
                .font(.system(size: 11))
                .foregroundStyle(palette.secondary)

            VStack(spacing: 6) {
                ForEach(AppShortcutAction.allCases) { action in
                    let isRecording = recordingAction == action
                    let currentCombo = store.shortcut(for: action)

                    HStack(spacing: 10) {
                        Text(action.title)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.foreground)

                        Spacer()

                        Button {
                            recordingAction = isRecording ? nil : action
                        } label: {
                            Text(isRecording ? "нажми клавишу…" : (currentCombo?.displayString ?? "не задано"))
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(
                                    isRecording
                                        ? Color.white
                                        : (currentCombo != nil ? palette.foreground : palette.secondary.opacity(0.7))
                                )
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .frame(minWidth: 76)
                                .background(
                                    Capsule()
                                        .fill(isRecording ? AnyShapeStyle(palette.accentGradient) : AnyShapeStyle(palette.surfaceMuted))
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(isRecording ? palette.accent : palette.border, lineWidth: isRecording ? 1.2 : 0.8)
                                        )
                                )
                        }
                        .buttonStyle(.plain)

                        Button {
                            if isRecording {
                                recordingAction = nil
                            }
                            store.setShortcut(nil, for: action)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(currentCombo != nil ? palette.secondary : palette.secondary.opacity(0.25))
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(palette.surfaceMuted.opacity(currentCombo != nil ? 1 : 0.35)))
                        }
                        .buttonStyle(.plain)
                        .disabled(currentCombo == nil)
                        .help("убрать сочетание")
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(palette.inputBackground)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isRecording ? palette.accent.opacity(0.7) : palette.border, lineWidth: 0.85)
                            )
                    )
                }
            }
        }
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

    private var quickReactionPickerPopover: some View {
        let columns = Array(repeating: GridItem(.fixed(32), spacing: 4), count: 8)
        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("быстрая реакция")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.foreground)
                Spacer()
                Button {
                    store.resetChatQuickReactionEmoji()
                    showQuickReactionPicker = false
                } label: {
                    Text("сброс на ❤️")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondary)
                }
                .buttonStyle(.plain)
            }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(RoomStore.videoReactionPalette, id: \.self) { emoji in
                        let isSelected = store.chatQuickReactionEmoji == emoji
                        Button {
                            store.setChatQuickReactionEmoji(emoji)
                            showQuickReactionPicker = false
                        } label: {
                            Text(emoji)
                                .font(.system(size: 17))
                                .frame(width: 32, height: 32)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isSelected ? palette.accent.opacity(0.24) : Color.clear)
                                )
                                .subtleHoverBackground(cornerRadius: 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 170)

            HStack(spacing: 6) {
                TextField("свой эмодзи (⌃⌘Space)", text: $customQuickReactionInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.inputBackground)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(palette.border, lineWidth: 0.8)
                            )
                    )
                    .onSubmit {
                        applyCustomQuickReaction()
                    }

                Button {
                    applyCustomQuickReaction()
                } label: {
                    Text("поставить")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(palette.accentGradient))
                }
                .buttonStyle(.plain)
                .disabled(customQuickReactionInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .frame(width: 304)
        .foregroundStyle(palette.foreground)
        .preferredColorScheme(store.themeMode.colorScheme)
        .tint(palette.accent)
    }

    private func applyCustomQuickReaction() {
        let trimmed = customQuickReactionInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.setChatQuickReactionEmoji(trimmed)
        customQuickReactionInput = ""
        showQuickReactionPicker = false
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
