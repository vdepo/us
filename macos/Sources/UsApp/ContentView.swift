import AppKit
import SwiftUI

struct ContentView: View {
    @Bindable var store: RoomStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var showClearConfirm: Bool = false
    @State private var showAccountsSheet: Bool = false
    @State private var isFullscreenHUDHovered: Bool = false

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !store.isWindowFullscreen {
                topBar

                Rectangle()
                    .fill(palette.divider)
                    .frame(height: 1)
            }

            HStack(spacing: 0) {
                if store.isWindowFullscreen && store.showFullscreenChatOverlay && store.fullscreenChatSide == .leading {
                    FullscreenChatOverlayView(store: store)
                        .transition(.move(edge: .leading))

                    Rectangle()
                        .fill(palette.divider)
                        .frame(width: 1)
                }

                ZStack {
                    PlayerWebView(bridge: store.playerBridge, playerURL: store.playerURL)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black)

                    // Compact corner HUD in fullscreen when sidebar is collapsed
                    if store.isWindowFullscreen && !store.showFullscreenChatOverlay {
                        fullscreenCornerControls
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if store.isWindowFullscreen && store.showFullscreenChatOverlay && store.fullscreenChatSide == .trailing {
                    Rectangle()
                        .fill(palette.divider)
                        .frame(width: 1)

                    FullscreenChatOverlayView(store: store)
                        .transition(.move(edge: .trailing))
                }
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: store.showFullscreenChatOverlay)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: store.fullscreenChatSide)

            if !store.isWindowFullscreen {
                Rectangle()
                    .fill(palette.divider)
                    .frame(height: 1)

                ChatDrawerView(store: store)
            }
        }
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
        .foregroundStyle(palette.foreground)
        .confirmationDialog(
            "очистить плеер?",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("очистить для всех", role: .destructive) {
                store.clearVideo()
            }
            Button("отмена", role: .cancel) {}
        } message: {
            Text("текущее видео будет убрано у всех участников комнаты")
        }
        .sheet(isPresented: $store.showSettings) {
            SettingsView(store: store)
                .preferredColorScheme(store.themeMode.colorScheme)
                .tint(AppPalette.accent)
        }
        .sheet(isPresented: $showAccountsSheet) {
            AccountsManagerSheet {
                store.reloadPlayerForAccounts()
            }
            .preferredColorScheme(store.themeMode.colorScheme)
            .tint(AppPalette.accent)
        }
        .onReceive(NotificationCenter.default.publisher(for: .usOpenChatFromNotification)) { _ in
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                store.openChatFromNotification()
            }
        }
        .onAppear {
            store.start()
        }
        .onDisappear {
            store.stop()
        }
    }

    private var fullscreenCornerControls: some View {
        let isLeading = store.fullscreenChatSide == .leading
        let cornerAlignment: Alignment = isLeading ? .topLeading : .topTrailing

        return HStack(spacing: 8) {
            if isLeading {
                fullscreenExitButton
                fullscreenChatToggleButton
            } else {
                fullscreenChatToggleButton
                fullscreenExitButton
            }
        }
        .padding(.top, 14)
        .padding(isLeading ? .leading : .trailing, 14)
        .opacity(isFullscreenHUDHovered || store.unreadCount > 0 ? 1.0 : 0.45)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.18)) {
                isFullscreenHUDHovered = hovering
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
            Image(systemName: "arrow.down.right.and.arrow.up.left")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.foreground)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
        .adaptiveGlassCapsule(prominent: true)
        .help("развернуть обратно")
    }

    private var canSubmitURL: Bool {
        !store.urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var topBar: some View {
        ZStack {
            WindowDragArea()

            HStack(spacing: 9) {
                // Blue stars decor on the top-left next to URL bar
                HeaderStarsDecor()

                // URL capsule
                HStack(spacing: 8) {
                    Image(systemName: "play.circle.fill")
                        .foregroundStyle(canSubmitURL ? AppPalette.accent : palette.secondary)
                        .font(.system(size: 14))

                    TextField("ссылка на youtube, vk видео или .mp4/.m3u8...", text: $store.urlInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.foreground)
                        .onSubmit {
                            store.submitVideoURL()
                        }

                    if let err = store.urlError {
                        Text(err)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.red)
                            .lineLimit(1)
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
                .padding(.leading, 11)
                .padding(.trailing, 5)
                .padding(.vertical, 4)
                .adaptiveGlassCapsule()

                // Clear player button
                Button {
                    showClearConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(!store.hasActiveMedia ? palette.secondary.opacity(0.45) : palette.foreground.opacity(0.85))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule()
                .disabled(!store.hasActiveMedia)
                .help("очистить плеер")

                // Connection status + avatars pill
                HStack(spacing: 7) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                        .shadow(color: statusColor.opacity(0.55), radius: 3)

                    Text(store.connectionState.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondary)

                    if store.hasActiveMedia {
                        Image(systemName: store.isVideoHooked ? "bolt.horizontal.fill" : "bolt.horizontal")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(store.isVideoHooked ? Color(hex: 0x34C759) : Color(hex: 0xFF9F0A))
                            .help(store.isVideoHooked ? "синхронизация плеера активна" : "ожидание плеера на странице...")
                    }

                    if !store.users.isEmpty {
                        HStack(spacing: -6) {
                            ForEach(store.users.prefix(4)) { u in
                                AvatarView(avatar: u.avatar, name: u.name, size: 22)
                                    .help(u.name)
                            }
                        }
                        .padding(.leading, 2)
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
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .adaptiveGlassCapsule()

                // Accounts login button (VK & YouTube)
                Button {
                    showAccountsSheet = true
                } label: {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.foreground.opacity(0.85))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule()
                .help("аккаунты (vk видео и youtube)")

                // Fullscreen window button (Discord-style)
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
                .help("на весь экран (чат останется поверх)")

                // Settings button
                Button {
                    store.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.foreground.opacity(0.85))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule()
                .help("настройки")
            }
            .padding(.leading, 76)
            .padding(.trailing, 12)
        }
        .frame(height: 48)
        .background(palette.background)
    }

    private var statusColor: Color {
        switch store.connectionState {
        case .connected: return Color(hex: 0x34C759)
        case .connecting: return Color(hex: 0xFF9F0A)
        case .disconnected, .error: return Color(hex: 0xFF453A)
        }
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
