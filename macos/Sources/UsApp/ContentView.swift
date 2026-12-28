import AppKit
import SwiftUI

struct ContentView: View {
    @Bindable var store: RoomStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var showHistoryPopover: Bool = false
    @State private var isHUDVisible: Bool = true
    @State private var hudHideTask: Task<Void, Never>?
    @State private var isTopBarHovered: Bool = false
    @State private var isFullscreenHUDHovered: Bool = false
    @State private var isFullscreenExitHovered: Bool = false
    @FocusState private var isURLFieldFocused: Bool

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    private var shouldPinHUD: Bool {
        !store.hasActiveMedia
            || isTopBarHovered
            || isFullscreenHUDHovered
            || isFullscreenExitHovered
            || showHistoryPopover
            || isURLFieldFocused
            || store.showSettings
    }

    private var effectiveHUDVisible: Bool {
        shouldPinHUD || isHUDVisible
    }

    var body: some View {
        HStack(spacing: 0) {
            if store.isChatVisible && store.fullscreenChatSide == .leading {
                SideChatPanelView(store: store, isFullscreen: store.isWindowFullscreen)
                    .transition(.move(edge: .leading))

                Rectangle()
                    .fill(palette.divider)
                    .frame(width: 1)
            }

            ZStack {
                PlayerWebView(bridge: store.playerBridge, playerURL: store.playerURL)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.cinemaStage)

                if !store.hasActiveMedia {
                    EmptyCinemaView(store: store, palette: palette)
                        .transition(.opacity)
                }

                // Floating auto-hiding top HUD in windowed mode
                if !store.isWindowFullscreen {
                    VStack(spacing: 0) {
                        topBar
                            .background(
                                Group {
                                    if store.hasActiveMedia {
                                        LinearGradient(
                                            colors: [
                                                Color.black.opacity(0.68),
                                                Color.black.opacity(0.28),
                                                Color.clear
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                        .allowsHitTesting(false)
                                    } else {
                                        Color.clear
                                    }
                                }
                            )
                            .onHover { hovering in
                                isTopBarHovered = hovering
                                if hovering {
                                    registerHUDActivity()
                                } else {
                                    scheduleHUDHideIfNeeded()
                                }
                            }

                        Spacer(minLength: 0)
                    }
                    .opacity(effectiveHUDVisible ? 1 : 0)
                    .offset(y: effectiveHUDVisible ? 0 : -8)
                    .allowsHitTesting(effectiveHUDVisible)
                    .animation(.easeInOut(duration: 0.26), value: effectiveHUDVisible)
                }

                // Floating auto-hiding corner controls in fullscreen mode
                if store.isWindowFullscreen {
                    if !store.showFullscreenChatOverlay {
                        fullscreenCornerControls
                    } else {
                        fullscreenExitOnlyControl
                    }
                }

                // Non-intrusive cinema toast stack (sync events & quick confirmations)
                if !store.toasts.isEmpty {
                    CinemaToastOverlay(toasts: store.toasts)
                        .padding(.leading, 18)
                        .padding(.bottom, 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if store.isChatVisible && store.fullscreenChatSide == .trailing {
                Rectangle()
                    .fill(palette.divider)
                    .frame(width: 1)

                SideChatPanelView(store: store, isFullscreen: store.isWindowFullscreen)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: store.isChatVisible)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: store.fullscreenChatSide)
        .animation(.easeInOut(duration: 0.22), value: store.hasActiveMedia)
        .background(palette.background)
        .background(
            WindowFullscreenObserver { full in
                if store.isWindowFullscreen != full {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.isWindowFullscreen = full
                    }
                }
            }
        )
        .background(
            WindowPointerActivityMonitor {
                registerHUDActivity()
            }
        )
        .foregroundStyle(palette.foreground)
        .sheet(isPresented: $store.showSettings) {
            SettingsView(store: store)
                .preferredColorScheme(store.themeMode.colorScheme)
                .tint(AppPalette.accent)
        }
        .onAppear {
            store.start()
            scheduleHUDHideIfNeeded()
        }
        .onDisappear {
            hudHideTask?.cancel()
            store.stop()
        }
        .onChange(of: store.hasActiveMedia) { _, hasMedia in
            if hasMedia {
                registerHUDActivity()
            } else {
                hudHideTask?.cancel()
                withAnimation(.easeOut(duration: 0.2)) {
                    isHUDVisible = true
                }
            }
        }
        .onChange(of: showHistoryPopover) { _, _ in
            scheduleHUDHideIfNeeded()
        }
        .onChange(of: isURLFieldFocused) { _, focused in
            if focused {
                registerHUDActivity()
            } else {
                scheduleHUDHideIfNeeded()
            }
        }
        .onChange(of: store.showSettings) { _, _ in
            scheduleHUDHideIfNeeded()
        }
        .onChange(of: store.isWindowFullscreen) { _, _ in
            registerHUDActivity()
        }
    }

    private func registerHUDActivity() {
        hudHideTask?.cancel()
        if !isHUDVisible {
            withAnimation(.easeOut(duration: 0.18)) {
                isHUDVisible = true
            }
        }
        scheduleHUDHideIfNeeded()
    }

    private func scheduleHUDHideIfNeeded() {
        hudHideTask?.cancel()
        guard store.hasActiveMedia, !shouldPinHUD else { return }
        hudHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, store.hasActiveMedia, !shouldPinHUD else { return }
            withAnimation(.easeInOut(duration: 0.34)) {
                isHUDVisible = false
            }
        }
    }

    private var fullscreenCornerControls: some View {
        let isLeading = store.fullscreenChatSide == .leading
        let cornerAlignment: Alignment = isLeading ? .topLeading : .topTrailing
        let visible = effectiveHUDVisible || store.unreadCount > 0

        return HStack(spacing: 8) {
            if isLeading {
                fullscreenExitButton
                fullscreenChatToggleButton
                if let indicator = store.syncIndicator {
                    syncStatusPill(text: indicator.text, tone: indicator.tone, isActive: indicator.isActive)
                }
            } else {
                if let indicator = store.syncIndicator {
                    syncStatusPill(text: indicator.text, tone: indicator.tone, isActive: indicator.isActive)
                }
                fullscreenChatToggleButton
                fullscreenExitButton
            }
        }
        .padding(.top, 38)
        .padding(isLeading ? .leading : .trailing, 16)
        .opacity(visible ? 1.0 : 0.0)
        .offset(y: visible ? 0 : -6)
        .allowsHitTesting(visible)
        .animation(.easeInOut(duration: 0.26), value: visible)
        .onHover { hovering in
            isFullscreenHUDHovered = hovering
            if hovering {
                registerHUDActivity()
            } else {
                scheduleHUDHideIfNeeded()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: cornerAlignment)
    }

    private var fullscreenExitOnlyControl: some View {
        let chatOnLeading = store.fullscreenChatSide == .leading
        let cornerAlignment: Alignment = chatOnLeading ? .topTrailing : .topLeading
        let visible = effectiveHUDVisible

        return HStack(spacing: 8) {
            if let indicator = store.syncIndicator, !chatOnLeading {
                syncStatusPill(text: indicator.text, tone: indicator.tone, isActive: indicator.isActive)
            }
            fullscreenExitButton
            if let indicator = store.syncIndicator, chatOnLeading {
                syncStatusPill(text: indicator.text, tone: indicator.tone, isActive: indicator.isActive)
            }
        }
        .padding(.top, 38)
        .padding(chatOnLeading ? .trailing : .leading, 16)
        .opacity(visible ? 1.0 : 0.0)
        .offset(y: visible ? 0 : -6)
        .allowsHitTesting(visible)
        .animation(.easeInOut(duration: 0.26), value: visible)
        .onHover { hovering in
            isFullscreenExitHovered = hovering
            if hovering {
                registerHUDActivity()
            } else {
                scheduleHUDHideIfNeeded()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: cornerAlignment)
    }

    private var fullscreenChatToggleButton: some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                store.showFullscreenChatOverlay = true
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: store.fullscreenChatSide == .leading ? "sidebar.left" : "sidebar.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.foreground)

                Text("чат")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.foreground)

                if store.unreadCount > 0 {
                    Text("\(store.unreadCount)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(AppPalette.accentGradient))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .buttonStyle(.plain)
        .adaptiveGlassCapsule(prominent: true)
        .keyboardShortcut("k", modifiers: .command)
        .help("открыть чат (⌘K)")
    }

    private var fullscreenExitButton: some View {
        Button {
            NSApp.keyWindow?.toggleFullScreen(nil)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 11, weight: .semibold))
                Text("выйти")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(palette.foreground)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
        }
        .buttonStyle(.plain)
        .adaptiveGlassCapsule(prominent: true)
        .help("выйти из полноэкранного режима")
    }

    private var canSubmitURL: Bool {
        !store.urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var topBar: some View {
        let needsTrafficLightInset = !(store.isChatVisible && store.fullscreenChatSide == .leading)

        return ZStack {
            WindowDragArea()

            HStack(spacing: 8) {
                HeaderStarsDecor()

                // URL capsule with inline watch history trigger
                HStack(spacing: 8) {
                    Image(systemName: "play.circle.fill")
                        .foregroundStyle(canSubmitURL ? AppPalette.accent : palette.secondary)
                        .font(.system(size: 14))

                    TextField("ссылка на youtube, vk видео или .mp4/.m3u8...", text: $store.urlInput)
                        .textFieldStyle(.plain)
                        .font(AppTypography.body)
                        .foregroundStyle(palette.foreground)
                        .focused($isURLFieldFocused)
                        .onSubmit {
                            store.submitVideoURL()
                            isURLFieldFocused = false
                        }

                    if let err = store.urlError {
                        Text(err)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.red)
                            .lineLimit(1)
                    }

                    Button {
                        showHistoryPopover.toggle()
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(store.watchHistory.isEmpty ? palette.secondary.opacity(0.55) : palette.secondary)
                            .frame(width: 24, height: 24)
                            .subtleHoverBackground(cornerRadius: 12)
                    }
                    .buttonStyle(.plain)
                    .help("история просмотров")
                    .popover(isPresented: $showHistoryPopover, arrowEdge: .bottom) {
                        WatchHistoryPopoverView(
                            store: store,
                            isPresented: $showHistoryPopover,
                            palette: palette
                        )
                    }

                    Button {
                        store.submitVideoURL()
                    } label: {
                        Group {
                            if store.isResolvingURL {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(.white)
                            } else {
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 24, height: 24)
                        .background(
                            Circle()
                                .fill(canSubmitURL ? AnyShapeStyle(AppPalette.accentGradient) : AnyShapeStyle(palette.secondary.opacity(0.28)))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmitURL || store.isResolvingURL)
                    .help("открыть видео")
                }
                .padding(.leading, 12)
                .padding(.trailing, 5)
                .padding(.vertical, 4)
                .adaptiveGlassCapsule()

                // Compact sync status indicator (live drift / reconnect / synced)
                if let indicator = store.syncIndicator {
                    syncStatusPill(text: indicator.text, tone: indicator.tone, isActive: indicator.isActive)
                }

                // Connection status + avatars pill
                HStack(spacing: 7) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                        .shadow(color: statusColor.opacity(0.55), radius: 3)

                    if store.syncIndicator == nil {
                        Text(store.connectionState.label)
                            .font(AppTypography.caption)
                            .foregroundStyle(palette.secondary)
                    }

                    if !store.users.isEmpty {
                        HStack(spacing: -6) {
                            ForEach(store.users.prefix(4)) { u in
                                AvatarView(avatar: u.avatar, name: u.name, size: 22)
                                    .help(u.name)
                            }
                        }
                        .padding(.leading, store.syncIndicator == nil ? 2 : 0)
                    }

                    if case .error = store.connectionState {
                        Button {
                            store.connect()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AppPalette.accent)
                        }
                        .buttonStyle(.plain)
                        .help("переподключиться")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .adaptiveGlassCapsule(prominent: store.hasActiveMedia)

                // Chat toggle pill (unified side chat)
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        store.toggleChatVisible()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: store.fullscreenChatSide == .leading ? "sidebar.left" : "sidebar.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(store.isChatExpanded ? AppPalette.accent : palette.foreground.opacity(0.85))

                        Text("чат")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(store.isChatExpanded ? palette.foreground : palette.foreground.opacity(0.85))

                        if !store.isChatExpanded && store.unreadCount > 0 {
                            Text("\(store.unreadCount)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(AppPalette.accentGradient))
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(store.isChatExpanded ? palette.accentSoft : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule()
                .keyboardShortcut("k", modifiers: .command)
                .help(store.isChatExpanded ? "скрыть чат (⌘K)" : "открыть чат (⌘K)")

                // Fullscreen window button
                Button {
                    NSApp.keyWindow?.toggleFullScreen(nil)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.foreground.opacity(0.85))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule()
                .help("на весь экран")

                // Settings button (includes accounts & clear player)
                Button {
                    store.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.foreground.opacity(0.85))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule(prominent: store.hasActiveMedia)
                .help("настройки, аккаунты и плеер")
            }
            .padding(.leading, needsTrafficLightInset ? 76 : 14)
            .padding(.trailing, 14)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
        .frame(height: 54)
    }

    private func syncStatusPill(text: String, tone: CinemaToastTone, isActive: Bool) -> some View {
        let dotColor: Color = switch tone {
        case .success: AppPalette.success
        case .warning: AppPalette.warning
        case .accent: AppPalette.accent
        case .neutral: palette.secondary
        }

        return HStack(spacing: 6) {
            if isActive {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.72)
                    .tint(dotColor)
                    .frame(width: 11, height: 11)
            } else {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6.5, height: 6.5)
                    .shadow(color: dotColor.opacity(0.6), radius: 3)
            }

            Text(text)
                .font(AppTypography.caption)
                .foregroundStyle(palette.foreground.opacity(0.9))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .adaptiveGlassCapsule(prominent: true)
        .transition(.opacity.combined(with: .scale(scale: 0.94)))
    }

    private var statusColor: Color {
        switch store.connectionState {
        case .connected: return AppPalette.success
        case .connecting: return AppPalette.warning
        case .disconnected, .error: return AppPalette.danger
        }
    }
}

private struct EmptyCinemaView: View {
    @Bindable var store: RoomStore
    let palette: AppPalette
    @State private var didCopyInvite: Bool = false

    private var recentItems: [WatchHistoryItem] {
        Array(store.watchHistory.prefix(3))
    }

    private var canSubmit: Bool {
        !store.urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var connectionDotColor: Color {
        switch store.connectionState {
        case .connected: return AppPalette.success
        case .connecting: return AppPalette.warning
        case .disconnected, .error: return AppPalette.danger
        }
    }

    var body: some View {
        ZStack {
            palette.background

            // Subtle cinema ambient glow
            RadialGradient(
                colors: [
                    palette.ambientGlow,
                    AppPalette.accent.opacity(palette.isDark ? 0.045 : 0.03),
                    Color.clear
                ],
                center: .center,
                startRadius: 24,
                endRadius: 380
            )
            .allowsHitTesting(false)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 22) {
                    // Brand + live room status + 1-click invite copy
                    VStack(spacing: 12) {
                        Text("us")
                            .font(AppTypography.lobbyTitle)
                            .tracking(1.4)
                            .foregroundStyle(palette.foreground)

                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(connectionDotColor)
                                    .frame(width: 7, height: 7)
                                    .shadow(color: connectionDotColor.opacity(0.6), radius: 3)

                                Text(connectionSummary)
                                    .font(AppTypography.caption)
                                    .foregroundStyle(palette.secondary)

                                if case .error = store.connectionState {
                                    Button {
                                        store.connect()
                                    } label: {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(AppPalette.accent)
                                    }
                                    .buttonStyle(.plain)
                                    .help("переподключиться")
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .adaptiveGlassCapsule()

                            Button {
                                copyInvite()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: didCopyInvite ? "checkmark" : "link")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(didCopyInvite ? AppPalette.success : AppPalette.accent)
                                    Text(didCopyInvite ? "скопировано" : "инвайт")
                                        .font(AppTypography.caption)
                                        .foregroundStyle(palette.foreground.opacity(0.9))
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                            }
                            .buttonStyle(.plain)
                            .adaptiveGlassCapsule()
                            .help("скопировать адрес комнаты в 1 клик")
                        }

                        // Online participant pills
                        if !store.users.isEmpty {
                            HStack(spacing: 6) {
                                ForEach(store.users.prefix(5)) { user in
                                    HStack(spacing: 6) {
                                        AvatarView(avatar: user.avatar, name: user.name, size: 19)
                                        Text(user.name)
                                            .font(AppTypography.micro)
                                            .foregroundStyle(palette.foreground.opacity(0.88))
                                            .lineLimit(1)
                                    }
                                    .padding(.leading, 4)
                                    .padding(.trailing, 9)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        Capsule()
                                            .fill(palette.cardSurface.opacity(palette.isDark ? 0.78 : 0.90))
                                            .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.75))
                                    )
                                }

                                if store.users.count > 5 {
                                    Text("+\(store.users.count - 5)")
                                        .font(AppTypography.micro)
                                        .foregroundStyle(palette.secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(palette.hoverSurface))
                                }
                            }
                        }
                    }

                    // Prominent URL input + clipboard paste card
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: "play.rectangle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(canSubmit ? AppPalette.accent : palette.secondary)

                            TextField("вставь ссылку на youtube, vk видео или .mp4/.m3u8...", text: $store.urlInput)
                                .textFieldStyle(.plain)
                                .font(AppTypography.body)
                                .foregroundStyle(palette.foreground)
                                .onSubmit {
                                    store.submitVideoURL()
                                }

                            Button {
                                pasteFromClipboard()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "doc.on.clipboard")
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Text("из буфера")
                                        .font(AppTypography.control)
                                }
                                .foregroundStyle(palette.foreground.opacity(0.9))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(palette.hoverSurface)
                                        .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.75))
                                )
                            }
                            .buttonStyle(.plain)
                            .help("вставить ссылку из буфера и открыть")

                            Button {
                                store.submitVideoURL()
                            } label: {
                                Group {
                                    if store.isResolvingURL {
                                        ProgressView()
                                            .controlSize(.mini)
                                            .tint(.white)
                                    } else {
                                        Image(systemName: "arrow.right")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(width: 30, height: 30)
                                .background(
                                    Circle()
                                        .fill(canSubmit ? AnyShapeStyle(AppPalette.accentGradient) : AnyShapeStyle(palette.secondary.opacity(0.24)))
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(!canSubmit || store.isResolvingURL)
                            .help("открыть видео")
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 7)
                        .padding(.vertical, 7)
                        .adaptiveGlass(cornerRadius: 16, prominent: true)

                        if let err = store.urlError {
                            Text(err)
                                .font(AppTypography.caption)
                                .foregroundStyle(AppPalette.danger)
                        }
                    }
                    .frame(maxWidth: 460)

                    // Compact recent cards with visual progress bar
                    if !recentItems.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("недавние")
                                .font(AppTypography.sectionTitle)
                                .foregroundStyle(palette.secondary)
                                .padding(.horizontal, 4)

                            VStack(spacing: 7) {
                                ForEach(recentItems) { item in
                                    Button {
                                        store.resumeFromHistory(item)
                                    } label: {
                                        VStack(spacing: 8) {
                                            HStack(spacing: 10) {
                                                Image(systemName: "play.fill")
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundStyle(AppPalette.accent)
                                                    .frame(width: 26, height: 26)
                                                    .background(Circle().fill(palette.accentSoft))

                                                VStack(alignment: .leading, spacing: 2.5) {
                                                    Text(item.title.isEmpty ? item.media.fallbackTitle : item.title)
                                                        .font(AppTypography.controlSemibold)
                                                        .foregroundStyle(palette.foreground)
                                                        .lineLimit(1)

                                                    HStack(spacing: 6) {
                                                        Text(providerShortLabel(item.media.provider))
                                                            .font(AppTypography.micro)
                                                            .foregroundStyle(palette.secondary)

                                                        if item.lastPosition > 2 {
                                                            Text("·")
                                                                .foregroundStyle(palette.tertiary)
                                                            Text(formatShortTime(item.lastPosition))
                                                                .font(AppTypography.monoMicro)
                                                                .foregroundStyle(palette.secondary)
                                                        }
                                                    }
                                                }

                                                Spacer()

                                                if item.progressFraction > 0.02 {
                                                    Text("\(Int(item.progressFraction * 100))%")
                                                        .font(AppTypography.monoMicro)
                                                        .foregroundStyle(palette.secondary)
                                                }
                                            }

                                            // Visual progress bar
                                            GeometryReader { geo in
                                                ZStack(alignment: .leading) {
                                                    Capsule()
                                                        .fill(palette.hoverSurface)
                                                    Capsule()
                                                        .fill(AppPalette.accentGradient)
                                                        .frame(width: max(0, geo.size.width * min(1, max(0, item.progressFraction))))
                                                }
                                            }
                                            .frame(height: 3)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(palette.cardSurface.opacity(palette.isDark ? 0.80 : 0.92))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .strokeBorder(palette.border, lineWidth: 0.8)
                                                )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxWidth: 460)
                    }
                }
                .padding(.top, 78)
                .padding(.bottom, 32)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var connectionSummary: String {
        if case .connecting = store.connectionState, store.reconnectAttemptCount > 0 {
            return "переподключение #\(store.reconnectAttemptCount)…"
        }
        return store.connectionState.label
    }

    private func copyInvite() {
        store.copyRoomInvite()
        withAnimation(.easeInOut(duration: 0.18)) {
            didCopyInvite = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeInOut(duration: 0.2)) {
                didCopyInvite = false
            }
        }
    }

    private func pasteFromClipboard() {
        guard let raw = NSPasteboard.general.string(forType: .string) else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.urlInput = trimmed
        store.submitVideoURL()
    }

    private func providerShortLabel(_ provider: MediaProvider) -> String {
        switch provider {
        case .youtube: return "YouTube"
        case .vk: return "VK Видео"
        case .direct: return "Поток"
        }
    }

    private func formatShortTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}

private struct HeaderStarsDecor: View {
    var body: some View {
        ZStack {
            Image(systemName: "sparkle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppPalette.accent)
                .shadow(color: AppPalette.accent.opacity(0.55), radius: 3)
                .offset(x: -5, y: -3)

            Image(systemName: "star.fill")
                .font(.system(size: 6.5))
                .foregroundStyle(Color(hex: 0x7E8EE6).opacity(0.9))
                .offset(x: 6, y: -6)

            Image(systemName: "sparkle")
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(Color(hex: 0x6D7DD8).opacity(0.85))
                .offset(x: 5, y: 5)
        }
        .frame(width: 24, height: 24)
        .allowsHitTesting(false)
    }
}

private struct WatchHistoryPopoverView: View {
    @Bindable var store: RoomStore
    @Binding var isPresented: Bool
    let palette: AppPalette

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("история")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.foreground)

                if !store.watchHistory.isEmpty {
                    Text("\(store.watchHistory.count)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondary)
                }

                Spacer()

                if !store.watchHistory.isEmpty {
                    Button("очистить") {
                        store.clearWatchHistory()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Rectangle()
                .fill(palette.divider)
                .frame(height: 1)

            if store.watchHistory.isEmpty {
                Text("пока пусто — открой любое видео")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(store.watchHistory) { item in
                            historyRow(item)
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: 340)
            }
        }
        .frame(width: 340)
        .background(palette.background)
    }

    private func historyRow(_ item: WatchHistoryItem) -> some View {
        let isCurrent = store.currentMedia?.historyKey == item.id

        return HStack(spacing: 8) {
            Button {
                store.toggleHistoryWatched(id: item.id)
            } label: {
                Image(systemName: item.isWatched ? "checkmark.circle.fill" : (item.lastPosition > 1 ? "play.circle.fill" : "circle"))
                    .font(.system(size: 15))
                    .foregroundStyle(item.isWatched ? Color(hex: 0x34C759) : (item.lastPosition > 1 ? AppPalette.accent : palette.secondary.opacity(0.6)))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(item.isWatched ? "снять отметку просмотренного" : "отметить просмотренным")

            Button {
                store.resumeFromHistory(item)
                isPresented = false
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(item.title)
                            .font(.system(size: 12.5, weight: isCurrent ? .semibold : .medium))
                            .foregroundStyle(palette.foreground)
                            .lineLimit(1)

                        if isCurrent {
                            Text("сейчас")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(AppPalette.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(AppPalette.accent.opacity(0.16)))
                        }
                    }

                    HStack(spacing: 6) {
                        Text(providerLabel(item.media.provider))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.secondary)

                        Text(statusText(for: item))
                            .font(.system(size: 10.5))
                            .foregroundStyle(item.isWatched ? Color(hex: 0x34C759) : palette.secondary)
                            .lineLimit(1)
                    }

                    if !item.isWatched && item.progressFraction > 0.01 {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(palette.surfaceMuted)
                                Capsule()
                                    .fill(AppPalette.accent)
                                    .frame(width: max(4, geo.size.width * item.progressFraction))
                            }
                        }
                        .frame(height: 3)
                        .padding(.top, 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                store.removeHistoryItem(id: item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.secondary.opacity(0.65))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("удалить из истории")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isCurrent ? AppPalette.accent.opacity(0.10) : palette.surfaceMuted.opacity(0.55))
        )
    }

    private func providerLabel(_ provider: MediaProvider) -> String {
        switch provider {
        case .youtube: return "YT"
        case .vk: return "VK"
        case .direct: return "VIDEO"
        }
    }

    private func statusText(for item: WatchHistoryItem) -> String {
        if item.isWatched {
            return item.duration > 1 ? "просмотрено · \(formatTime(item.duration))" : "просмотрено"
        }
        if item.lastPosition > 1 {
            if item.duration > 1 {
                return "на \(formatTime(item.lastPosition)) из \(formatTime(item.duration))"
            }
            return "на \(formatTime(item.lastPosition))"
        }
        return "не начато"
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}
