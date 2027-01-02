import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var store: RoomStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showHistoryPopover: Bool = false
    @State private var showQueuePopover: Bool = false
    @State private var showReactionsEditorPopover: Bool = false
    @State private var isHUDVisible: Bool = true
    @State private var hudHideTask: Task<Void, Never>?
    @State private var lastHUDActivityDate: Date = .distantPast
    @State private var isTopBarHovered: Bool = false
    @State private var isFullscreenHUDHovered: Bool = false
    @State private var isFullscreenExitHovered: Bool = false
    @State private var isReactionBarHovered: Bool = false
    @State private var isMiniTopHovered: Bool = false
    @State private var isMiniReactionsHovered: Bool = false
    @State private var isResizingChat: Bool = false
    @State private var playerCanvasSize: CGSize = .zero
    @State private var windowWidth: CGFloat = 0
    @State private var isDropTargeted: Bool = false
    @State private var dismissedUpNextId: String? = nil
    @FocusState private var isURLFieldFocused: Bool

    private var maxChatWidthForWindow: CGFloat {
        RoomStore.maxChatWidth(forWindowWidth: windowWidth)
    }

    private var effectiveChatPanelWidth: CGFloat {
        min(store.chatPanelWidth, maxChatWidthForWindow)
    }

    private var availableStageWidth: CGFloat {
        guard windowWidth > 0 else { return playerCanvasSize.width }
        let chatW = (!store.isMiniMode && store.isChatVisible) ? effectiveChatPanelWidth + 1 : 0
        return max(0, windowWidth - chatW)
    }

    private var isCompactTopBar: Bool {
        availableStageWidth > 0 && availableStageWidth < 740
    }

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme, contrast: colorSchemeContrast)
    }

    private var overlayPalette: AppPalette {
        store.hasActiveMedia
            ? AppPalette(colorScheme: .dark, contrast: colorSchemeContrast)
            : palette
    }

    private var fullscreenOverlayPalette: AppPalette {
        AppPalette(colorScheme: .dark, contrast: colorSchemeContrast)
    }

    private var overlaySafeInsets: EdgeInsets {
        if store.isMiniMode {
            return EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10)
        }
        let chatOnLeading = store.isChatVisible && store.fullscreenChatSide == .leading
        let chatOnTrailing = store.isChatVisible && store.fullscreenChatSide == .trailing
        if store.isWindowFullscreen {
            return EdgeInsets(
                top: 26,
                leading: chatOnLeading ? 16 : 14,
                bottom: 64,
                trailing: chatOnTrailing ? 16 : 14
            )
        }
        return EdgeInsets(
            top: 62,
            leading: chatOnLeading ? 14 : 12,
            bottom: 64,
            trailing: chatOnTrailing ? 14 : 12
        )
    }

    private var reactionBarPopoverEdge: Edge {
        let isControlsLeading = store.fullscreenChatSide == .leading
        let defaultNX: Double = isControlsLeading ? 1.0 : 0.0
        let defaultNY: Double = store.reactionBarVertical ? 0.5 : 0.0
        let nx = min(max(store.reactionBarPosition?.x ?? defaultNX, 0), 1)
        let ny = min(max(store.reactionBarPosition?.y ?? defaultNY, 0), 1)

        let size = playerCanvasSize
        let insets = overlaySafeInsets
        let halfW: CGFloat = store.reactionBarVertical ? 22 : 115
        let halfH: CGFloat = store.reactionBarVertical ? 120 : 22

        if size.width > 100, size.height > 100 {
            let rawMinX = insets.leading + halfW
            let rawMaxX = size.width - insets.trailing - halfW
            let minX = rawMinX <= rawMaxX ? rawMinX : size.width * 0.5
            let maxX = rawMinX <= rawMaxX ? rawMaxX : size.width * 0.5

            let rawMinY = insets.top + halfH
            let rawMaxY = size.height - insets.bottom - halfH
            let minY = rawMinY <= rawMaxY ? rawMinY : size.height * 0.5
            let maxY = rawMinY <= rawMaxY ? rawMaxY : size.height * 0.5

            let cx = minX + CGFloat(nx) * (maxX - minX)
            let cy = minY + CGFloat(ny) * (maxY - minY)

            let spaceRight = size.width - (cx + halfW)
            let spaceLeft = cx - halfW
            let spaceBottom = size.height - (cy + halfH)
            let spaceTop = cy - halfH

            let neededWidth: CGFloat = 324
            let neededHeight: CGFloat = 360

            if store.reactionBarVertical {
                if max(spaceRight, spaceLeft) >= neededWidth {
                    return spaceRight >= spaceLeft ? .trailing : .leading
                }
                if max(spaceBottom, spaceTop) >= neededHeight {
                    return spaceBottom >= spaceTop ? .bottom : .top
                }
            } else {
                if max(spaceBottom, spaceTop) >= neededHeight {
                    return spaceBottom >= spaceTop ? .bottom : .top
                }
                if max(spaceRight, spaceLeft) >= neededWidth {
                    return spaceRight >= spaceLeft ? .trailing : .leading
                }
            }

            let candidates: [(Edge, CGFloat)] = [
                (.trailing, spaceRight),
                (.leading, spaceLeft),
                (.bottom, spaceBottom),
                (.top, spaceTop)
            ]
            return candidates.max(by: { $0.1 < $1.1 })?.0 ?? .trailing
        }

        if store.reactionBarVertical {
            return nx <= 0.5 ? .trailing : .leading
        } else {
            return ny <= 0.5 ? .bottom : .top
        }
    }

    private var shouldPinHUD: Bool {
        !store.hasActiveMedia
            || isTopBarHovered
            || isFullscreenHUDHovered
            || isFullscreenExitHovered
            || isReactionBarHovered
            || isMiniTopHovered
            || isMiniReactionsHovered
            || showHistoryPopover
            || showQueuePopover
            || showReactionsEditorPopover
            || isURLFieldFocused
            || store.showSettings
            || store.isLayoutEditMode
            || RoomStore.isSnapshotMock
    }

    private var effectiveHUDVisible: Bool {
        shouldPinHUD || isHUDVisible
    }

    var body: some View {
        HStack(spacing: 0) {
            if !store.isMiniMode && store.isChatVisible && store.fullscreenChatSide == .leading {
                SideChatPanelView(
                    store: store,
                    isFullscreen: store.isWindowFullscreen,
                    panelWidth: effectiveChatPanelWidth
                )
                    .transition(.move(edge: .leading))

                ChatResizeDivider(
                    store: store,
                    palette: palette,
                    isResizing: $isResizingChat,
                    maxWidth: maxChatWidthForWindow
                )
            }

            ZStack {
                if RoomStore.isSnapshotMock && store.hasActiveMedia {
                    snapshotMockPlayerStage
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    PlayerWebView(bridge: store.playerBridge, playerURL: store.playerURL)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(palette.cinemaStage)
                        .allowsHitTesting(!isResizingChat)
                }

                if isResizingChat {
                    Color.clear
                        .contentShape(Rectangle())
                }

                if !store.hasActiveMedia {
                    EmptyCinemaView(
                        store: store,
                        palette: palette,
                        isURLFieldFocused: $isURLFieldFocused
                    )
                    .transition(.opacity)
                }

                // Floating ephemeral video reactions overlay + sync combo badge (click-through)
                if !store.videoReactions.isEmpty || store.reactionCombo != nil {
                    VideoReactionOverlay(
                        reactions: store.videoReactions,
                        combo: store.reactionCombo
                    )
                    .allowsHitTesting(false)
                }

                // Cinematic center HUD for remote play/pause/seek events
                if let hud = store.centerHUD, store.hasActiveMedia, !store.isMiniMode {
                    CenterHUDPillView(notice: hud, palette: overlayPalette)
                        .environment(\.colorScheme, .dark)
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                        .zIndex(5)
                }

                // Floating "Up Next" card when queue has upcoming video
                if store.hasActiveMedia,
                   !store.isMiniMode,
                   !store.isLayoutEditMode,
                   effectiveHUDVisible,
                   let nextItem = store.queue.first,
                   dismissedUpNextId != nextItem.id {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            UpNextBannerView(
                                item: nextItem,
                                remainingCount: store.queue.count,
                                palette: overlayPalette,
                                onPlayNow: {
                                    store.playNextInQueue(autoTriggered: false, itemId: nextItem.id)
                                },
                                onDismiss: {
                                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                                        dismissedUpNextId = nextItem.id
                                    }
                                }
                            )
                            .environment(\.colorScheme, .dark)
                            .padding(.trailing, 16)
                            .padding(.bottom, 64)
                        }
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.84), value: nextItem.id)
                }

                // Dim backdrop while editing overlay pill positions (blocks clicks into PlayerWebView)
                if store.isLayoutEditMode && !store.isMiniMode {
                    Color.black.opacity(0.32)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .allowsHitTesting(true)
                }

                // Floating auto-hiding corner controls in fullscreen mode (or layout edit preview)
                if !store.isMiniMode && (store.isWindowFullscreen || store.isLayoutEditMode) {
                    if !store.showFullscreenChatOverlay || store.isLayoutEditMode {
                        let isLeading = store.fullscreenChatSide == .leading
                        DraggableOverlayAnchor(
                            normalizedPosition: $store.fullscreenControlsPosition,
                            isEditing: store.isLayoutEditMode,
                            label: "управление",
                            defaultAlignment: isLeading ? .topLeading : .topTrailing,
                            safeInsets: overlaySafeInsets,
                            edgeMargin: CGSize(width: 110, height: 22)
                        ) {
                            fullscreenCornerControls
                                .environment(\.colorScheme, .dark)
                        }
                    } else {
                        fullscreenExitOnlyControl
                            .environment(\.colorScheme, .dark)
                    }
                }

                // Compact hover overlay in floating always-on-top mini mode
                if store.isMiniMode {
                    miniModeOverlay
                }

                // Quick video reaction bar (opposite edge from fullscreen controls by default; movable in layout edit mode)
                if !store.isMiniMode && ((store.hasActiveMedia && store.showVideoReactionsBar) || store.isLayoutEditMode) {
                    let isControlsLeading = store.fullscreenChatSide == .leading
                    let defaultReactionAlignment: Alignment = store.reactionBarVertical
                        ? (isControlsLeading ? .trailing : .leading)
                        : (isControlsLeading ? .topTrailing : .topLeading)
                    DraggableOverlayAnchor(
                        normalizedPosition: $store.reactionBarPosition,
                        isEditing: store.isLayoutEditMode,
                        label: "реакции",
                        defaultAlignment: defaultReactionAlignment,
                        safeInsets: overlaySafeInsets,
                        edgeMargin: CGSize(
                            width: store.reactionBarVertical ? 22 : 115,
                            height: store.reactionBarVertical ? 120 : 22
                        )
                    ) {
                        videoReactionBar
                            .environment(\.colorScheme, .dark)
                    }
                }

                // Non-intrusive cinema toast stack (sync events & quick confirmations)
                if !store.toasts.isEmpty || (store.isLayoutEditMode && !store.isMiniMode) {
                    let displayToasts = store.toasts.isEmpty
                        ? [CinemaToast(title: "синхронизировано", detail: "уведомления плеера", icon: "sparkles", tone: .success)]
                        : store.toasts
                    DraggableOverlayAnchor(
                        normalizedPosition: $store.toastPosition,
                        isEditing: store.isLayoutEditMode && !store.isMiniMode,
                        label: "уведомления",
                        defaultAlignment: .bottomLeading,
                        safeInsets: overlaySafeInsets,
                        edgeMargin: CGSize(width: 110, height: 28)
                    ) {
                        CinemaToastOverlay(
                            toasts: displayToasts,
                            onOpenChat: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                                    store.openChatFromNotification()
                                }
                            },
                            onQuickReact: { messageId, emoji in
                                store.toggleReaction(messageId: messageId, emoji: emoji)
                            },
                            onQuickReply: { messageId in
                                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                                    store.openChatReplyingTo(messageId: messageId)
                                }
                            },
                            onHoverChange: { toastId, hovering in
                                store.setToastHovered(toastId, hovered: hovering)
                            }
                        )
                        .environment(\.colorScheme, store.hasActiveMedia ? .dark : colorScheme)
                    }
                }

                // Top banner while positioning HUD pills
                if store.isLayoutEditMode && !store.isMiniMode {
                    LayoutEditBanner(store: store)
                        .environment(\.colorScheme, store.hasActiveMedia ? .dark : colorScheme)
                        .padding(.horizontal, 12)
                        .padding(.top, store.isWindowFullscreen ? 18 : 60)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay(alignment: .top) {
                // Floating auto-hiding top HUD in windowed mode (overlay prevents topBar from widening stage)
                if !store.isWindowFullscreen && !store.isMiniMode {
                    VStack(spacing: 0) {
                        topBar
                            .environment(\.colorScheme, store.hasActiveMedia ? .dark : colorScheme)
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

                        if let err = store.urlError {
                            Text(err)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(AppPalette.danger.opacity(0.9))
                                )
                                .shadow(color: Color.black.opacity(0.24), radius: 8, y: 3)
                                .padding(.top, 4)
                                .padding(.horizontal, 16)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .opacity(effectiveHUDVisible ? 1 : 0)
                    .offset(y: effectiveHUDVisible ? 0 : -8)
                    .allowsHitTesting(effectiveHUDVisible)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: effectiveHUDVisible)
                }
            }
            .clipped()
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                if abs(newSize.width - playerCanvasSize.width) > 0.5 || abs(newSize.height - playerCanvasSize.height) > 0.5 {
                    playerCanvasSize = newSize
                }
            }

            if !store.isMiniMode && store.isChatVisible && store.fullscreenChatSide == .trailing {
                ChatResizeDivider(
                    store: store,
                    palette: palette,
                    isResizing: $isResizingChat,
                    maxWidth: maxChatWidthForWindow
                )

                SideChatPanelView(
                    store: store,
                    isFullscreen: store.isWindowFullscreen,
                    panelWidth: effectiveChatPanelWidth
                )
                    .transition(.move(edge: .trailing))
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(newWidth - windowWidth) > 0.5 {
                windowWidth = newWidth
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86), value: store.isChatVisible)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86), value: store.fullscreenChatSide)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: store.hasActiveMedia)
        .modifier(NativeToolbarTopSafeAreaModifier())
        .background(palette.background)
        .background(
            WindowFullscreenObserver(isMiniMode: store.isMiniMode, colorScheme: colorScheme) { full in
                if store.isWindowFullscreen != full {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        store.isWindowFullscreen = full
                    }
                }
            }
        )
        .background(
            WindowPointerActivityMonitor(
                onActivity: {
                    registerHUDActivity()
                },
                onKeyDown: { event in
                    handleKeyDown(event)
                }
            )
        )
        .foregroundStyle(palette.foreground)
        .overlay {
            if isDropTargeted {
                ZStack {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                    VStack(spacing: 8) {
                        Image(systemName: store.hasActiveMedia ? "text.badge.plus" : "play.circle.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        Text(store.hasActiveMedia ? "отпусти чтобы добавить в очередь" : "отпусти чтобы включить видео")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.foreground)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(palette.surface.opacity(0.95))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(palette.accent.opacity(0.75), lineWidth: 1.5)
                            )
                    )
                    .shadow(color: Color.black.opacity(0.3), radius: 16, y: 6)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .onDrop(of: [.url, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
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
            NSCursor.setHiddenUntilMouseMoves(false)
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
        .onChange(of: showHistoryPopover) { _, isOpen in
            if isOpen {
                store.flushPendingWatchHistory(forcePersist: false)
            }
            scheduleHUDHideIfNeeded()
        }
        .onChange(of: showQueuePopover) { _, _ in
            scheduleHUDHideIfNeeded()
        }
        .onChange(of: showReactionsEditorPopover) { _, _ in
            scheduleHUDHideIfNeeded()
        }
        .onChange(of: store.isLayoutEditMode) { _, editing in
            if editing {
                showReactionsEditorPopover = false
                registerHUDActivity()
            } else {
                scheduleHUDHideIfNeeded()
            }
        }
        .onChange(of: isURLFieldFocused) { _, focused in
            if focused {
                registerHUDActivity()
            } else {
                scheduleHUDHideIfNeeded()
            }
        }
        .onChange(of: store.showSettings) { _, open in
            if open {
                NSCursor.setHiddenUntilMouseMoves(false)
            }
            scheduleHUDHideIfNeeded()
        }
        .onChange(of: store.isWindowFullscreen) { _, isFull in
            if isFull && store.isMediaPlaying {
                scheduleHUDHideIfNeeded()
            } else {
                NSCursor.setHiddenUntilMouseMoves(false)
                registerHUDActivity()
            }
        }
        .onChange(of: store.isMediaPlaying) { _, playing in
            if playing {
                scheduleHUDHideIfNeeded()
            } else {
                NSCursor.setHiddenUntilMouseMoves(false)
            }
        }
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let urlString = url?.absoluteString else { return }
                    Task { @MainActor in
                        _ = store.loadOrEnqueueDroppedURL(urlString, enqueueIfPlaying: true)
                    }
                }
                return true
            }
            if provider.canLoadObject(ofClass: NSString.self) {
                _ = provider.loadObject(ofClass: NSString.self) { obj, _ in
                    guard let text = obj as? String else { return }
                    Task { @MainActor in
                        _ = store.loadOrEnqueueDroppedURL(text, enqueueIfPlaying: true)
                    }
                }
                return true
            }
        }
        return false
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        // Never intercept while Settings sheet (including shortcut recorder) is open
        guard !store.showSettings else { return false }

        if store.isLayoutEditMode {
            if event.keyCode == 53 {
                withAnimation(.easeOut(duration: 0.18)) {
                    store.isLayoutEditMode = false
                }
                return true
            }
            return false
        }

        let hasNoModifiers = event.modifierFlags.intersection(KeyCombo.relevantModifiers).isEmpty
        if event.keyCode == 53 && hasNoModifiers {
            if !store.isMiniMode && store.isChatVisible && store.hasActiveChatComposerMode {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    store.cancelChatComposerMode()
                }
                return true
            }
            var didResign = false
            if isURLFieldFocused {
                isURLFieldFocused = false
                didResign = true
            }
            if let keyWindow = NSApp.keyWindow,
               let responder = keyWindow.firstResponder,
               (responder is NSText || responder is NSTextField) {
                keyWindow.makeFirstResponder(nil)
                didResign = true
            }
            if store.playerBridge.isWebInputFocused {
                store.playerBridge.resetWebInputFocus()
            }
            if didResign {
                return true
            }
        }

        if store.playerBridge.isWebInputFocused && !store.playerBridge.isWebViewFirstResponder {
            store.playerBridge.resetWebInputFocus()
        }

        let isTextFocused: Bool = {
            if showHistoryPopover || showQueuePopover || showReactionsEditorPopover || isURLFieldFocused {
                return true
            }
            if let responder = NSApp.keyWindow?.firstResponder,
               (responder is NSText || responder is NSTextField) {
                return true
            }
            return store.playerBridge.isWebInputFocused && store.playerBridge.isWebViewFirstResponder
        }()

        for action in AppShortcutAction.allCases {
            guard let combo = store.shortcut(for: action), combo.matches(event) else { continue }
            if !combo.bypassesTextFocus && isTextFocused {
                return false
            }
            if event.isARepeat && action != .seekBack && action != .seekForward {
                return true
            }
            return performShortcut(action)
        }

        return false
    }

    private func performShortcut(_ action: AppShortcutAction) -> Bool {
        switch action {
        case .focusURL:
            if store.isMiniMode {
                store.toggleMiniMode()
            }
            registerHUDActivity()
            isURLFieldFocused = true
            return true
        case .toggleChat:
            if !store.isMiniMode {
                let willOpen = !store.isChatVisible
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    store.toggleChatVisible()
                }
                if willOpen {
                    store.requestChatInputFocus()
                }
            }
            return true
        case .toggleReactions:
            withAnimation(.easeInOut(duration: 0.18)) {
                store.toggleVideoReactionsBar()
            }
            if store.showVideoReactionsBar {
                registerHUDActivity()
            }
            return true
        case .toggleMiniMode:
            store.toggleMiniMode()
            return true
        case .playPause:
            guard store.hasActiveMedia else { return false }
            let willPlay = !store.isMediaPlaying
            store.togglePlayPauseFromHotkey()
            if willPlay {
                hudHideTask?.cancel()
                if !shouldPinHUD {
                    withAnimation(.easeInOut(duration: 0.24)) {
                        isHUDVisible = false
                    }
                    hideCursorOverPlayerIfEligible(requirePlaying: false)
                }
            } else {
                NSCursor.setHiddenUntilMouseMoves(false)
                registerHUDActivity()
            }
            return true
        case .seekBack:
            guard store.hasActiveMedia else { return false }
            store.seekByFromHotkey(delta: -5)
            return true
        case .seekForward:
            guard store.hasActiveMedia else { return false }
            store.seekByFromHotkey(delta: 5)
            return true
        case .toggleMute:
            guard store.hasActiveMedia else { return false }
            store.toggleMuteFromHotkey()
            return true
        case .toggleFullscreen:
            if store.isMiniMode {
                store.toggleMiniMode()
            } else {
                NSApp.keyWindow?.toggleFullScreen(nil)
            }
            return true
        }
    }

    private var videoReactionBar: some View {
        Group {
            if store.reactionBarVertical {
                VStack(spacing: 3) {
                    videoReactionButtons
                    Divider()
                        .frame(width: 18)
                        .overlay(palette.foreground.opacity(0.18))
                        .padding(.vertical, 1)
                    reactionEditorButton
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 6)
            } else {
                HStack(spacing: 4) {
                    videoReactionButtons
                    Divider()
                        .frame(height: 18)
                        .overlay(palette.foreground.opacity(0.18))
                        .padding(.horizontal, 1)
                    reactionEditorButton
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
        .adaptiveGlassCapsule(prominent: true)
        .shadow(color: Color.black.opacity(palette.isDark ? 0.28 : 0.14), radius: 10, y: 4)
        .opacity(effectiveHUDVisible ? 1 : 0)
        .offset(y: effectiveHUDVisible ? 0 : -6)
        .allowsHitTesting(effectiveHUDVisible)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: effectiveHUDVisible)
        .onHover { hovering in
            isReactionBarHovered = hovering
            if hovering {
                registerHUDActivity()
            } else {
                scheduleHUDHideIfNeeded()
            }
        }
        .popover(isPresented: $showReactionsEditorPopover, arrowEdge: reactionBarPopoverEdge) {
            ReactionBarEditorPopover(store: store)
                .preferredColorScheme(store.themeMode.colorScheme)
                .tint(AppPalette.accent)
        }
    }

    @ViewBuilder
    private var videoReactionButtons: some View {
        ForEach(Array(store.customVideoReactions.enumerated()), id: \.offset) { _, emoji in
            Button {
                store.sendVideoReaction(emoji)
                registerHUDActivity()
            } label: {
                Text(emoji)
                    .font(.system(size: 16))
                    .frame(width: 28, height: 28)
                    .subtleHoverBackground(cornerRadius: 14)
            }
            .buttonStyle(.plain)
            .help("реакция \(emoji)")
        }
    }

    private var reactionEditorButton: some View {
        Button {
            showReactionsEditorPopover.toggle()
            registerHUDActivity()
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(overlayPalette.foreground.opacity(0.85))
                .frame(width: 28, height: 28)
                .subtleHoverBackground(cornerRadius: 14)
        }
        .buttonStyle(.plain)
        .help("настроить 6 реакций")
        .accessibilityLabel("настроить реакции")
    }

    private var miniModeOverlay: some View {
        let playPauseHint: String = {
            if let key = store.shortcut(for: .playPause)?.displayString {
                return "пауза / воспроизвести (\(key))"
            }
            return "пауза / воспроизвести"
        }()
        let muteHint: String = {
            if let key = store.shortcut(for: .toggleMute)?.displayString {
                return store.isPlayerMuted ? "включить звук (\(key))" : "выключить звук (\(key))"
            }
            return store.isPlayerMuted ? "включить звук" : "выключить звук"
        }()

        return VStack(spacing: 0) {
            ZStack {
                WindowDragArea()

                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                        .shadow(color: statusColor.opacity(0.6), radius: 2)

                    MiniSyncLabelView(store: store)

                    Spacer(minLength: 4)

                    if store.unreadCount > 0 {
                        Button {
                            store.toggleMiniMode()
                            store.setChatVisible(true)
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "bubble.left.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("\(min(store.unreadCount, 99))")
                                    .font(.system(size: 10.5, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(AppPalette.accentGradient))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("непрочитанные в чате: \(store.unreadCount)")
                        .help("непрочитанные в чате — развернуть")
                    }

                    Button {
                        store.toggleMuteFromHotkey()
                        registerHUDActivity()
                    } label: {
                        Image(systemName: store.isPlayerMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(store.isPlayerMuted ? AppPalette.warning : .white.opacity(0.92))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(store.isPlayerMuted ? "включить звук" : "выключить звук")
                    .help(muteHint)

                    Button {
                        store.togglePlayPauseFromHotkey()
                        registerHUDActivity()
                    } label: {
                        Image(systemName: "playpause.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("воспроизведение или пауза")
                    .help(playPauseHint)

                    Button {
                        store.toggleMiniMode()
                    } label: {
                        Image(systemName: "pip.exit")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("развернуть окно")
                    .help("развернуть окно")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
            .frame(height: 36)
            .background(
                LinearGradient(
                    colors: [Color.black.opacity(0.72), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            )
            .opacity(effectiveHUDVisible ? 1 : 0)
            .allowsHitTesting(effectiveHUDVisible)
            .animation(.easeInOut(duration: 0.22), value: effectiveHUDVisible)
            .onHover { hovering in
                isMiniTopHovered = hovering
                if hovering {
                    registerHUDActivity()
                } else {
                    scheduleHUDHideIfNeeded()
                }
            }

            Spacer(minLength: 0)

            if store.hasActiveMedia && store.showVideoReactionsBar {
                HStack(spacing: 3) {
                    ForEach(Array(store.customVideoReactions.prefix(5).enumerated()), id: \.offset) { _, emoji in
                        Button {
                            store.sendVideoReaction(emoji)
                            registerHUDActivity()
                        } label: {
                            Text(emoji)
                                .font(.system(size: 13))
                                .frame(width: 22, height: 22)
                                .subtleHoverBackground(cornerRadius: 11)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .adaptiveGlassCapsule(prominent: true)
                .padding(.trailing, 8)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .opacity(effectiveHUDVisible ? 1 : 0)
                .allowsHitTesting(effectiveHUDVisible)
                .animation(.easeInOut(duration: 0.22), value: effectiveHUDVisible)
                .onHover { hovering in
                    isMiniReactionsHovered = hovering
                    if hovering {
                        registerHUDActivity()
                    } else {
                        scheduleHUDHideIfNeeded()
                    }
                }
            }
        }
    }

    private func registerHUDActivity() {
        NSCursor.setHiddenUntilMouseMoves(false)
        let now = Date()
        if !isHUDVisible {
            lastHUDActivityDate = now
            withAnimation(.easeOut(duration: 0.18)) {
                isHUDVisible = true
            }
            scheduleHUDHideIfNeeded()
            return
        }
        guard now.timeIntervalSince(lastHUDActivityDate) >= 0.6 else { return }
        lastHUDActivityDate = now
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
            hideCursorOverPlayerIfEligible()
        }
    }

    private func hideCursorOverPlayerIfEligible(requirePlaying: Bool = true) {
        guard store.hasActiveMedia,
              !shouldPinHUD,
              !store.isMiniMode,
              (!requirePlaying || store.isMediaPlaying),
              isPointerInsidePlayerArea() else {
            return
        }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    private func isPointerInsidePlayerArea() -> Bool {
        guard NSApp.isActive,
              let window = NSApp.keyWindow,
              window.isVisible else {
            return false
        }
        let mouse = NSEvent.mouseLocation
        let frame = window.frame
        guard frame.contains(mouse) else { return false }
        if !store.isMiniMode && store.isChatVisible {
            let chatWidth = store.chatPanelWidth
            if store.fullscreenChatSide == .leading {
                return mouse.x >= frame.minX + chatWidth
            } else {
                return mouse.x <= frame.maxX - chatWidth
            }
        }
        return true
    }

    private var fullscreenCornerControls: some View {
        let isLeading = store.fullscreenChatSide == .leading
        let visible = effectiveHUDVisible || store.unreadCount > 0

        return HStack(spacing: 8) {
            if isLeading {
                fullscreenExitButton
                fullscreenChatToggleButton
                SyncStatusPillView(store: store, palette: fullscreenOverlayPalette, isVisible: visible)
            } else {
                SyncStatusPillView(store: store, palette: fullscreenOverlayPalette, isVisible: visible)
                fullscreenChatToggleButton
                fullscreenExitButton
            }
        }
        .opacity(visible ? 1.0 : 0.0)
        .offset(y: visible ? 0 : -6)
        .allowsHitTesting(visible)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: visible)
        .onHover { hovering in
            isFullscreenHUDHovered = hovering
            if hovering {
                registerHUDActivity()
            } else {
                scheduleHUDHideIfNeeded()
            }
        }
    }

    private var fullscreenExitOnlyControl: some View {
        let chatOnLeading = store.fullscreenChatSide == .leading
        let cornerAlignment: Alignment = chatOnLeading ? .topTrailing : .topLeading
        let visible = effectiveHUDVisible

        return HStack(spacing: 8) {
            if !chatOnLeading {
                SyncStatusPillView(store: store, palette: fullscreenOverlayPalette, isVisible: visible)
            }
            fullscreenExitButton
            if chatOnLeading {
                SyncStatusPillView(store: store, palette: fullscreenOverlayPalette, isVisible: visible)
            }
        }
        .padding(.top, 38)
        .padding(chatOnLeading ? .trailing : .leading, 16)
        .opacity(visible ? 1.0 : 0.0)
        .offset(y: visible ? 0 : -6)
        .allowsHitTesting(visible)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: visible)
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
        let pillPalette = fullscreenOverlayPalette
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                store.showFullscreenChatOverlay = true
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: store.fullscreenChatSide == .leading ? "sidebar.left" : "sidebar.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pillPalette.foreground)

                Text("чат")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pillPalette.foreground)

                if !store.typingUsers.isEmpty {
                    TypingDotsMiniView(color: AppPalette.accent)
                } else if store.unreadCount > 0 {
                    Text("\(store.unreadCount)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(AppPalette.accentGradient))
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 28)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(FullscreenPillChrome())
        .help({
            if let key = store.shortcut(for: .toggleChat)?.displayString {
                return "открыть чат (\(key))"
            }
            return "открыть чат"
        }())
    }

    private var fullscreenExitButton: some View {
        let pillPalette = fullscreenOverlayPalette
        return Button {
            NSApp.keyWindow?.toggleFullScreen(nil)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 11, weight: .semibold))
                Text("выйти")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(pillPalette.foreground)
            .padding(.horizontal, 11)
            .frame(minHeight: 28)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(FullscreenPillChrome())
        .help("выйти из полноэкранного режима")
    }

    private var canSubmitURL: Bool {
        !store.urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var topBar: some View {
        let needsTrafficLightInset = !(store.isChatVisible && store.fullscreenChatSide == .leading)
        let compact = isCompactTopBar
        let barPalette = overlayPalette
        let buttonSize: CGFloat = compact ? 28 : 32

        return ZStack {
            WindowDragArea()

            HStack(spacing: compact ? 5 : 8) {
                if store.hasActiveMedia {
                    // URL capsule with inline watch history & queue triggers
                    HStack(spacing: compact ? 4 : 7) {
                        Image(systemName: "play.circle.fill")
                            .foregroundStyle(canSubmitURL ? AppPalette.accent : barPalette.secondary)
                            .font(.system(size: compact ? 13 : 14))

                        TextField(
                            compact ? "ссылка..." : "ссылка на youtube, vk видео или .mp4/.m3u8...",
                            text: $store.urlInput
                        )
                            .textFieldStyle(.plain)
                            .font(AppTypography.body)
                            .foregroundStyle(barPalette.foreground)
                            .frame(minWidth: 36, maxWidth: .infinity)
                            .focused($isURLFieldFocused)
                            .onSubmit {
                                store.submitVideoURL()
                                isURLFieldFocused = false
                                NSApp.keyWindow?.makeFirstResponder(nil)
                            }

                        WatchHistoryButtonView(
                            store: store,
                            showHistoryPopover: $showHistoryPopover,
                            palette: barPalette,
                            popoverPalette: palette
                        )

                        QueueButtonView(
                            store: store,
                            showQueuePopover: $showQueuePopover,
                            palette: barPalette,
                            popoverPalette: palette
                        )

                        if !compact || canSubmitURL {
                            Button {
                                store.addURLToQueue()
                                isURLFieldFocused = false
                                NSApp.keyWindow?.makeFirstResponder(nil)
                            } label: {
                                Image(systemName: "text.badge.plus")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(canSubmitURL ? AppPalette.accent : barPalette.secondary.opacity(0.45))
                                    .frame(width: 24, height: 24)
                                    .subtleHoverBackground(cornerRadius: 12)
                            }
                            .buttonStyle(.plain)
                            .disabled(!canSubmitURL || store.isResolvingURL)
                            .help("добавить в очередь")
                            .accessibilityLabel("добавить ссылку в очередь")
                        }

                        Button {
                            store.submitVideoURL()
                            isURLFieldFocused = false
                            NSApp.keyWindow?.makeFirstResponder(nil)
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
                                    .fill(canSubmitURL ? AnyShapeStyle(AppPalette.accentGradient) : AnyShapeStyle(barPalette.secondary.opacity(0.28)))
                            )
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSubmitURL || store.isResolvingURL)
                        .help("открыть видео")
                        .accessibilityLabel("открыть видео")
                    }
                    .padding(.leading, compact ? 8 : 12)
                    .padding(.trailing, compact ? 4 : 5)
                    .padding(.vertical, 4)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .layoutPriority(1)
                    .adaptiveGlassCapsule()

                    // Combined sync status + avatars pill (single capsule, no duplicate partner avatar)
                    combinedSyncAndUsersPill(palette: barPalette, compact: compact)
                } else {
                    Spacer(minLength: 0)
                }

                // Chat toggle pill (unified side chat)
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                        store.toggleChatVisible()
                    }
                } label: {
                    HStack(spacing: compact ? 4 : 6) {
                        Image(systemName: store.fullscreenChatSide == .leading ? "sidebar.left" : "sidebar.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(store.isChatExpanded ? AppPalette.accent : barPalette.foreground.opacity(0.85))

                        if !compact {
                            Text("чат")
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(store.isChatExpanded ? barPalette.foreground : barPalette.foreground.opacity(0.85))
                        }

                        if !store.isChatExpanded && !store.typingUsers.isEmpty {
                            TypingDotsMiniView(color: AppPalette.accent)
                                .padding(.leading, 2)
                        } else if !store.isChatExpanded && store.unreadCount > 0 {
                            Text("\(store.unreadCount)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(AppPalette.accentGradient))
                        }
                    }
                    .padding(.horizontal, compact ? 8 : 11)
                    .padding(.vertical, compact ? 5 : 6)
                    .background(
                        Capsule()
                            .fill(store.isChatExpanded ? barPalette.accentSoft : Color.clear)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule(prominent: store.hasActiveMedia)
                .accessibilityLabel(store.isChatExpanded ? "скрыть чат" : "открыть чат")
                .help({
                    let base = store.isChatExpanded ? "скрыть чат" : "открыть чат"
                    if let key = store.shortcut(for: .toggleChat)?.displayString {
                        return "\(base) (\(key))"
                    }
                    return base
                }())

                // Floating mini-window button (always-on-top)
                Button {
                    store.toggleMiniMode()
                } label: {
                    Image(systemName: "pip.enter")
                        .font(.system(size: compact ? 11 : 12, weight: .medium))
                        .foregroundStyle(barPalette.foreground.opacity(0.85))
                        .frame(width: buttonSize, height: buttonSize)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule(prominent: store.hasActiveMedia)
                .accessibilityLabel("мини-окно")
                .help("компактное мини-окно поверх всех окон")

                // Fullscreen window button
                Button {
                    NSApp.keyWindow?.toggleFullScreen(nil)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: compact ? 11 : 12, weight: .medium))
                        .foregroundStyle(barPalette.foreground.opacity(0.85))
                        .frame(width: buttonSize, height: buttonSize)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule(prominent: store.hasActiveMedia)
                .accessibilityLabel("на весь экран")
                .help("на весь экран")

                // Settings button (includes accounts & clear player)
                Button {
                    store.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: compact ? 12 : 13, weight: .medium))
                        .foregroundStyle(barPalette.foreground.opacity(0.85))
                        .frame(width: buttonSize, height: buttonSize)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule(prominent: store.hasActiveMedia)
                .accessibilityLabel("настройки")
                .help("настройки, аккаунты и плеер")
            }
            .padding(.leading, needsTrafficLightInset ? trafficLightLeadingInset : 14)
            .padding(.trailing, compact ? 10 : 14)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
        .frame(minWidth: 0, maxWidth: availableStageWidth > 0 ? availableStageWidth : .infinity)
        .frame(height: 54)
        .clipped()
    }

    @ViewBuilder
    private func combinedSyncAndUsersPill(palette barPalette: AppPalette, compact: Bool) -> some View {
        let indicator = store.syncIndicator
        let dotColor: Color = {
            if let indicator {
                switch indicator.tone {
                case .success: return AppPalette.success
                case .warning: return AppPalette.warning
                case .accent: return AppPalette.accent
                case .neutral: return barPalette.secondary
                }
            }
            return statusColor
        }()
        let driftHelp: String = {
            let raw = store.latestRawDriftSeconds
            let sign = raw >= 0 ? "+" : "-"
            let formatted = String(format: "%@%.2fс", sign, abs(raw))
            return "отклонение \(formatted) · нажми для синхронизации"
        }()

        HStack(spacing: compact ? 5 : 7) {
            Button {
                store.forceResyncNow()
            } label: {
                HStack(spacing: compact ? 0 : 6) {
                    if let indicator, indicator.isActive, effectiveHUDVisible {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.72)
                            .tint(dotColor)
                            .frame(width: 11, height: 11)
                    } else {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 7, height: 7)
                            .shadow(color: dotColor.opacity(0.6), radius: 3)
                    }

                    if !compact {
                        Text(indicator?.text ?? store.connectionState.label)
                            .font(AppTypography.monoMicro)
                            .foregroundStyle(barPalette.foreground.opacity(0.92))
                            .lineLimit(1)
                    }
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("синхронизировать воспроизведение")
            .help(indicator != nil ? driftHelp : store.connectionState.label)

            if !store.users.isEmpty {
                HStack(spacing: -6) {
                    ForEach(store.users.prefix(compact ? 2 : 4)) { u in
                        AvatarView(avatar: u.avatar, name: u.name, size: compact ? 18 : 20, showPulse: u.id != store.userId)
                            .help(u.name)
                    }
                }
            }

            if store.connectionState != .connected {
                Button {
                    store.connect()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppPalette.accent)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("переподключиться")
                .help("переподключиться")
            }
        }
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, 4)
        .adaptiveGlassCapsule(prominent: true)
    }

    private var trafficLightLeadingInset: CGFloat {
        if #available(macOS 26.0, *) {
            return 92
        }
        return 76
    }

    private var snapshotMockPlayerStage: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(hex: 0x0E121B),
                    Color(hex: 0x171E2E),
                    Color(hex: 0x0B0D14)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 12) {
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 46, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.35))
                Text("Космическая одиссея · S01E08")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.82))
                Text("23:40 / 48:00 · синхронизировано")
                    .font(AppTypography.monoMicro)
                    .foregroundStyle(Color.white.opacity(0.5))
            }
        }
    }

    private var statusColor: Color {
        switch store.connectionState {
        case .connected: return AppPalette.success
        case .connecting: return AppPalette.warning
        case .disconnected, .error: return AppPalette.danger
        }
    }
}

private struct NativeToolbarTopSafeAreaModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.ignoresSafeArea(.container, edges: .top)
        } else {
            content
        }
    }
}

private struct SyncStatusPillView: View {
    let store: RoomStore
    let palette: AppPalette
    let isVisible: Bool
    var compact: Bool = false

    var body: some View {
        if let indicator = store.syncIndicator {
            let dotColor: Color = switch indicator.tone {
            case .success: AppPalette.success
            case .warning: AppPalette.warning
            case .accent: AppPalette.accent
            case .neutral: palette.secondary
            }
            let driftHelp: String = {
                let raw = store.latestRawDriftSeconds
                let sign = raw >= 0 ? "+" : "-"
                let formatted = String(format: "%@%.2fс", sign, abs(raw))
                return "отклонение \(formatted) · нажми для синхронизации"
            }()

            Button {
                store.forceResyncNow()
            } label: {
                HStack(spacing: compact ? 0 : 7) {
                    if indicator.isActive && isVisible {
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

                    if !compact {
                        Text(indicator.text)
                            .font(AppTypography.monoMicro)
                            .foregroundStyle(palette.foreground.opacity(0.95))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, compact ? 9 : 11)
                .frame(minHeight: 28)
                .contentShape(Capsule())
                .modifier(FullscreenPillChrome())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("синхронизировать воспроизведение")
            .help(driftHelp)
            .transition(.opacity.combined(with: .scale(scale: 0.94)))
        }
    }
}

private struct FullscreenPillChrome: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .opacity(isEnabled ? 1.0 : 0.56)
            .overlay(
                Capsule()
                    .fill(Color.white.opacity(isHovered && isEnabled ? 0.12 : 0.0))
                    .allowsHitTesting(false)
            )
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(isHovered && isEnabled ? 0.24 : 0.0), lineWidth: 0.85)
                    .allowsHitTesting(false)
            )
            .adaptiveGlassCapsule(prominent: true)
            .environment(\.colorScheme, .dark)
            .onHover { hovering in
                if reduceMotion {
                    isHovered = hovering
                } else {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        isHovered = hovering
                    }
                }
            }
    }
}

private struct MiniSyncLabelView: View {
    let store: RoomStore

    var body: some View {
        if let indicator = store.syncIndicator {
            Button {
                store.forceResyncNow()
            } label: {
                Text(indicator.text)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .help("нажми для синхронизации")
        }
    }
}

private struct WatchHistoryButtonView: View {
    @Bindable var store: RoomStore
    @Binding var showHistoryPopover: Bool
    let palette: AppPalette
    var popoverPalette: AppPalette? = nil

    var body: some View {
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
        .accessibilityLabel("история просмотров")
        .help("история просмотров")
        .popover(isPresented: $showHistoryPopover, arrowEdge: .bottom) {
            WatchHistoryPopoverView(
                store: store,
                isPresented: $showHistoryPopover,
                palette: popoverPalette ?? palette
            )
            .preferredColorScheme(store.themeMode.colorScheme)
            .tint(AppPalette.accent)
        }
    }
}

private struct QueueButtonView: View {
    @Bindable var store: RoomStore
    @Binding var showQueuePopover: Bool
    let palette: AppPalette
    var popoverPalette: AppPalette? = nil

    var body: some View {
        Button {
            showQueuePopover.toggle()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "list.bullet")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(store.queue.isEmpty ? palette.secondary.opacity(0.55) : AppPalette.accent)
                    .frame(width: 24, height: 24)
                    .subtleHoverBackground(cornerRadius: 12)

                if !store.queue.isEmpty {
                    Text("\(min(store.queue.count, 99))")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(palette.accentForeground)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 0.5)
                        .background(Capsule().fill(AppPalette.accent))
                        .offset(x: 4, y: -2)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.queue.isEmpty ? "очередь видео" : "очередь видео, \(store.queue.count)")
        .help("очередь видео (\(store.queue.count))")
        .popover(isPresented: $showQueuePopover, arrowEdge: .bottom) {
            QueuePopoverView(
                store: store,
                isPresented: $showQueuePopover,
                palette: popoverPalette ?? palette
            )
            .preferredColorScheme(store.themeMode.colorScheme)
            .tint(AppPalette.accent)
        }
    }
}

private struct EmptyCinemaView: View {
    @Bindable var store: RoomStore
    let palette: AppPalette
    var isURLFieldFocused: FocusState<Bool>.Binding
    @State private var didCopyInvite: Bool = false
    @State private var clipboardVideoURL: String? = nil

    private var recentItems: [WatchHistoryItem] {
        Array(store.watchHistory.prefix(4))
    }

    private var canSubmit: Bool {
        !store.urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isLiquidGlass: Bool {
        store.visualStyle == .liquidGlass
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

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 24) {
                    // Hero with Liquid Art iridescent aura + tactile die-cut partner stickers
                    ZStack {
                        if isLiquidGlass {
                            LiquidArtAuraView(isDark: palette.isDark)
                                .offset(y: 12)
                        }

                        VStack(spacing: 12) {
                            // Tactile die-cut sticker badges for online participants
                            if !store.users.isEmpty {
                                HStack(spacing: 10) {
                                    ForEach(Array(store.users.prefix(4).enumerated()), id: \.element.id) { idx, user in
                                        let isPartner = user.id != store.userId
                                        PartnerStickerBadge(
                                            user: user,
                                            isPartner: isPartner,
                                            angle: idx.isMultiple(of: 2) ? -4.0 : 3.5,
                                            isDark: palette.isDark,
                                            onTap: isPartner ? {
                                                store.sendVideoReaction("👋")
                                            } : nil
                                        )
                                    }
                                }
                                .padding(.bottom, 2)
                            }

                            Text("us")
                                .font(.system(size: 54, weight: .regular, design: .serif))
                                .italic()
                                .foregroundStyle(palette.foreground)
                                .lineLimit(1)

                            Text("Смотрим вместе")
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .tracking(-0.3)
                                .foregroundStyle(palette.foreground)

                            // Status + 1-click invite pill
                            HStack(spacing: 8) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(connectionDotColor)
                                        .frame(width: 6.5, height: 6.5)
                                        .shadow(color: connectionDotColor.opacity(0.6), radius: 3)

                                    Text(connectionSummary)
                                        .font(AppTypography.caption)
                                        .foregroundStyle(palette.secondary)

                                    if store.connectionState != .connected {
                                        Button {
                                            store.connect()
                                        } label: {
                                            Image(systemName: "arrow.clockwise")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(palette.foreground)
                                                .frame(width: 24, height: 24)
                                                .contentShape(Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("переподключиться")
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
                                            .foregroundStyle(didCopyInvite ? AppPalette.success : palette.secondary)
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
                            .padding(.top, 2)
                        }
                    }

                    // Airy URL pill + compact clipboard strip
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Text("⌘")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.tertiary)

                            TextField("вставить ссылку на youtube, vk видео или .mp4/.m3u8...", text: $store.urlInput)
                                .textFieldStyle(.plain)
                                .font(AppTypography.body)
                                .foregroundStyle(palette.foreground)
                                .focused(isURLFieldFocused)
                                .onSubmit {
                                    store.submitVideoURL()
                                }

                            Button {
                                store.submitVideoURL()
                            } label: {
                                Group {
                                    if store.isResolvingURL {
                                        ProgressView()
                                            .controlSize(.mini)
                                            .tint(palette.primaryButtonFg)
                                    } else {
                                        Text("открыть →")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(canSubmit ? palette.primaryButtonFg : palette.secondary)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(canSubmit ? palette.primaryButtonBg : palette.glassControlBg)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(!canSubmit || store.isResolvingURL)
                            .help("открыть видео")
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 6)
                        .padding(.vertical, 6)
                        .modifier(LobbySurfaceModifier(isLiquidGlass: isLiquidGlass, cornerRadius: 16, palette: palette))

                        if let err = store.urlError {
                            Text(err)
                                .font(AppTypography.caption)
                                .foregroundStyle(AppPalette.danger)
                        }

                        // Compact smart clipboard strip ("буфер · url · открыть вместе ↵")
                        if let clipURL = clipboardVideoURL {
                            HStack(spacing: 10) {
                                clipboardThumbnail(for: clipURL)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("буфер")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(palette.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(
                                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                    .fill(palette.glassCardBg)
                                            )
                                        Text(clipboardDisplayHost(clipURL))
                                            .font(AppTypography.controlSemibold)
                                            .foregroundStyle(palette.foreground)
                                    }
                                    Text(clipURL)
                                        .font(AppTypography.monoMicro)
                                        .foregroundStyle(palette.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }

                                Spacer(minLength: 8)

                                Button {
                                    store.urlInput = clipURL
                                    store.submitVideoURL()
                                } label: {
                                    Text("открыть вместе ↵")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.primaryButtonFg)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(palette.primaryButtonBg)
                                        )
                                }
                                .buttonStyle(.plain)
                                .disabled(store.isResolvingURL)
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(palette.surfaceMuted)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(palette.border, lineWidth: 0.75)
                                    )
                            )
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .frame(maxWidth: 560)

                    // Upcoming queue preview directly in lobby when queue is non-empty
                    if !store.queue.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("В ОЧЕРЕДИ")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .tracking(0.8)
                                    .foregroundStyle(palette.secondary)

                                Text("\(store.queue.count)")
                                    .font(AppTypography.monoMicro)
                                    .foregroundStyle(AppPalette.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(palette.accentSoft))

                                Spacer()

                                Button {
                                    store.playNextInQueue(autoTriggered: false)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 10, weight: .bold))
                                        Text("смотреть очередь")
                                            .font(.system(size: 11, weight: .semibold))
                                    }
                                    .foregroundStyle(palette.primaryButtonFg)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4.5)
                                    .background(Capsule().fill(palette.primaryButtonBg))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 2)

                            VStack(spacing: 6) {
                                ForEach(Array(store.queue.prefix(3).enumerated()), id: \.element.id) { idx, item in
                                    Button {
                                        store.playNextInQueue(autoTriggered: false, itemId: item.id)
                                    } label: {
                                        HStack(spacing: 10) {
                                            MediaThumbnailView(
                                                media: item.mediaSource,
                                                width: 56,
                                                height: 32,
                                                palette: palette,
                                                cornerRadius: 6
                                            )
                                            .overlay(alignment: .topLeading) {
                                                Text("\(idx + 1)")
                                                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                                                    .foregroundStyle(.white)
                                                    .padding(.horizontal, 4.5)
                                                    .padding(.vertical, 1)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                            .fill(Color.black.opacity(0.65))
                                                    )
                                                    .padding(2)
                                            }

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(item.displayTitle)
                                                    .font(.system(size: 12.5, weight: .medium))
                                                    .foregroundStyle(palette.foreground)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                                Text("добавил \(item.addedBy.name)")
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(palette.secondary)
                                                    .lineLimit(1)
                                            }

                                            Spacer(minLength: 0)

                                            Image(systemName: "play.circle.fill")
                                                .font(.system(size: 15))
                                                .foregroundStyle(AppPalette.accent.opacity(0.85))
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(palette.surfaceMuted.opacity(0.75))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .strokeBorder(palette.border.opacity(0.6), lineWidth: 0.6)
                                                )
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxWidth: 580)
                    }

                    // Wide 16:9 "Продолжить просмотр" poster grid with 01/02/03 indices
                    if !recentItems.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("ПРОДОЛЖИТЬ ПРОСМОТР")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .tracking(0.8)
                                    .foregroundStyle(palette.secondary)
                                Spacer()
                                Text("\(recentItems.count)")
                                    .font(AppTypography.monoMicro)
                                    .foregroundStyle(palette.tertiary)
                            }
                            .padding(.horizontal, 2)

                            LazyVGrid(
                                columns: [
                                    GridItem(.flexible(), spacing: 14),
                                    GridItem(.flexible(), spacing: 14)
                                ],
                                spacing: 14
                            ) {
                                ForEach(recentItems) { item in
                                    Button {
                                        store.resumeFromHistory(item)
                                    } label: {
                                        recentPosterCard(item)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxWidth: 580)
                    }

                    // Floating bottom mini-dock (Nano Banana 3 style)
                    HStack(spacing: 4) {
                        Button {
                            if let raw = NSPasteboard.general.string(forType: .string)?
                                .trimmingCharacters(in: .whitespacesAndNewlines),
                               !raw.isEmpty {
                                store.urlInput = raw
                                store.submitVideoURL()
                            }
                        } label: {
                            Label("из буфера", systemImage: "doc.on.clipboard")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.foreground.opacity(0.88))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .subtleHoverBackground(cornerRadius: 10)
                        }
                        .buttonStyle(.plain)

                        Button {
                            copyInvite()
                        } label: {
                            Label(didCopyInvite ? "скопировано" : "инвайт", systemImage: didCopyInvite ? "checkmark" : "link")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(didCopyInvite ? AppPalette.success : palette.foreground.opacity(0.88))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .subtleHoverBackground(cornerRadius: 10)
                        }
                        .buttonStyle(.plain)

                        Rectangle()
                            .fill(palette.divider)
                            .frame(width: 1, height: 14)
                            .padding(.horizontal, 4)

                        Button {
                            store.showSettings = true
                        } label: {
                            Label("настройки", systemImage: "gearshape")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.secondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .subtleHoverBackground(cornerRadius: 10)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(5)
                    .modifier(LobbySurfaceModifier(isLiquidGlass: isLiquidGlass, cornerRadius: 16, palette: palette))
                    .padding(.top, 4)
                }
                .padding(.top, 64)
                .padding(.bottom, 36)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            refreshClipboardCandidate()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshClipboardCandidate()
        }
    }

    @ViewBuilder
    private func recentPosterCard(_ item: WatchHistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // 16:9 poster with cobalt/tangerine progress bar
            ZStack(alignment: .bottom) {
                Color.clear
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay {
                        if let thumbURL = youtubeThumbnailURL(for: item.media) {
                            AsyncImage(url: thumbURL) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFill()
                                default:
                                    posterPlaceholder(for: item.media.provider)
                                }
                            }
                        } else {
                            posterPlaceholder(for: item.media.provider)
                        }
                    }
                    .overlay {
                        LinearGradient(
                            colors: [Color.clear, Color.black.opacity(0.50)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                    }
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.94))
                            .frame(width: 34, height: 34)
                            .background(
                                Circle()
                                    .fill(Color.white.opacity(0.22))
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.38), lineWidth: 0.8))
                            )
                    }
                    .clipped()

                // Cobalt-to-tangerine Liquid Art progress bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.white.opacity(0.22))
                        Rectangle()
                            .fill(palette.liquidAccentGradient)
                            .frame(width: max(0, geo.size.width * min(1, max(0, item.progressFraction))))
                    }
                }
                .frame(height: 3.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title.isEmpty ? item.media.fallbackTitle : item.title)
                    .font(AppTypography.controlSemibold)
                    .foregroundStyle(palette.foreground)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 5) {
                    if item.lastPosition > 2 {
                        let timeText = item.duration > 1
                            ? "\(formatShortTime(item.lastPosition)) / \(formatShortTime(item.duration))"
                            : formatShortTime(item.lastPosition)
                        Text(timeText)
                            .font(AppTypography.monoMicro)
                            .foregroundStyle(palette.secondary)
                    } else {
                        Text(providerShortLabel(item.media.provider))
                            .font(AppTypography.micro)
                            .foregroundStyle(palette.secondary)
                    }

                    Spacer()

                    if item.progressFraction > 0.02 {
                        Text("\(Int(item.progressFraction * 100))%")
                            .font(AppTypography.monoMicro)
                            .foregroundStyle(palette.tertiary)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(9)
        .modifier(LobbySurfaceModifier(isLiquidGlass: isLiquidGlass, cornerRadius: 14, palette: palette))
    }

    private func posterPlaceholder(for provider: MediaProvider) -> some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(hex: 0x1A1A1E),
                    Color(hex: 0x111114)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Text(providerShortLabel(provider))
                .font(AppTypography.micro)
                .foregroundStyle(Color.white.opacity(0.32))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(8)
        }
    }

    @ViewBuilder
    private func clipboardThumbnail(for rawURL: String) -> some View {
        ZStack {
            if let ytID = extractYouTubeID(from: rawURL),
               let thumb = URL(string: "https://i.ytimg.com/vi/\(ytID)/hqdefault.jpg") {
                AsyncImage(url: thumb) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        Color(hex: 0x1D1D22)
                    }
                }
            } else {
                Color(hex: 0x1D1D22)
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(AppPalette.accent)
            }
        }
        .frame(width: 72, height: 42)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 0.75)
        )
    }

    private func youtubeThumbnailURL(for media: MediaSource) -> URL? {
        guard media.provider == .youtube, !media.videoId.isEmpty else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(media.videoId)/hqdefault.jpg")
    }

    private func extractYouTubeID(from raw: String) -> String? {
        guard let url = URL(string: raw), let host = url.host?.lowercased() else { return nil }
        if host.contains("youtu.be") {
            let id = url.pathComponents.dropFirst().first ?? ""
            return id.count >= 8 ? id : nil
        }
        if host.contains("youtube.com") {
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let v = comps.queryItems?.first(where: { $0.name == "v" })?.value,
               v.count >= 8 {
                return v
            }
            let parts = url.pathComponents
            if let idx = parts.firstIndex(where: { $0 == "shorts" || $0 == "embed" || $0 == "live" }),
               idx + 1 < parts.count {
                let id = parts[idx + 1]
                return id.count >= 8 ? id : nil
            }
        }
        return nil
    }

    private func clipboardDisplayHost(_ raw: String) -> String {
        guard let url = URL(string: raw), let host = url.host?.lowercased() else { return "видео из буфера" }
        if host.contains("youtube") || host.contains("youtu.be") { return "YouTube" }
        if host.contains("vk.com") || host.contains("vkvideo") { return "VK Видео" }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    private func refreshClipboardCandidate() {
        guard let raw = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty,
            let url = URL(string: raw),
            let scheme = url.scheme?.lowercased(),
            (scheme == "http" || scheme == "https"),
            let host = url.host?.lowercased() else {
            clipboardVideoURL = nil
            return
        }
        let pathLower = url.path.lowercased()
        let isLikelyVideo = host.contains("youtube.com")
            || host.contains("youtu.be")
            || host.contains("vk.com")
            || host.contains("vkvideo.ru")
            || host.contains("twitch.tv")
            || host.contains("rutube.ru")
            || pathLower.hasSuffix(".mp4")
            || pathLower.hasSuffix(".m3u8")
            || pathLower.hasSuffix(".webm")
        clipboardVideoURL = isLikelyVideo ? raw : nil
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

private struct LobbySurfaceModifier: ViewModifier {
    let isLiquidGlass: Bool
    let cornerRadius: CGFloat
    let palette: AppPalette

    func body(content: Content) -> some View {
        if isLiquidGlass {
            content
                .adaptiveGlass(cornerRadius: cornerRadius, prominent: true)
        } else {
            content
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(palette.cardSurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(palette.border, lineWidth: 0.85)
                        )
                )
        }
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
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isWatched ? "снять отметку просмотренного" : "отметить просмотренным")
            .help(item.isWatched ? "снять отметку просмотренного" : "отметить просмотренным")

            Button {
                store.resumeFromHistory(item)
                isPresented = false
            } label: {
                HStack(spacing: 9) {
                    MediaThumbnailView(
                        media: item.media,
                        width: 56,
                        height: 32,
                        palette: palette,
                        progress: item.isWatched ? 1.0 : (item.progressFraction > 0.01 ? item.progressFraction : nil),
                        cornerRadius: 6
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(item.title)
                                .font(.system(size: 12.5, weight: isCurrent ? .semibold : .medium))
                                .foregroundStyle(palette.foreground)
                                .lineLimit(1)
                                .truncationMode(.middle)

                            if isCurrent {
                                Text("сейчас")
                                    .font(.system(size: 10, weight: .semibold))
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
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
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

private struct QueuePopoverView: View {
    @Bindable var store: RoomStore
    @Binding var isPresented: Bool
    let palette: AppPalette
    @State private var dropTargetItemId: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppPalette.accent)
                    Text("очередь")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.foreground)
                    Text("\(store.queue.count)/\(RoomStore.maxQueueItems)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondary)
                }

                Spacer()

                HStack(spacing: 4) {
                    Button {
                        if let clip = NSPasteboard.general.string(forType: .string) {
                            let added = store.addURLsToQueueBatch(clip)
                            if added == 0 {
                                store.pushToast(
                                    title: "в буфере нет ссылок",
                                    detail: "нужны ссылки youtube, vk или .mp4/.m3u8",
                                    icon: "doc.on.clipboard",
                                    tone: .warning,
                                    duration: 2.2
                                )
                            }
                        }
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.secondary)
                            .frame(width: 24, height: 24)
                            .subtleHoverBackground(cornerRadius: 6)
                    }
                    .buttonStyle(.plain)
                    .help("вставить список ссылок из буфера")

                    if !store.queue.isEmpty {
                        Button {
                            let text = store.exportQueueURLsText()
                            guard !text.isEmpty else { return }
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                            store.pushToast(
                                title: "очередь скопирована",
                                detail: "\(store.queue.count) шт.",
                                icon: "doc.on.doc",
                                tone: .success,
                                duration: 2.0
                            )
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.secondary)
                                .frame(width: 24, height: 24)
                                .subtleHoverBackground(cornerRadius: 6)
                        }
                        .buttonStyle(.plain)
                        .help("скопировать очередь текстом")

                        Button {
                            store.playNextInQueue(autoTriggered: false)
                            isPresented = false
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "forward.end.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("следующее")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(AppPalette.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(palette.accentSoft))
                        }
                        .buttonStyle(.plain)
                        .help("включить следующее видео из очереди")
                    }
                }
            }

            if store.queue.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "text.badge.plus")
                        .font(.system(size: 22))
                        .foregroundStyle(palette.secondary.opacity(0.55))
                    Text("очередь пуста")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondary)
                    Text("вставь ссылку сверху и нажми «в очередь»")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondary.opacity(0.75))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(store.queue.enumerated()), id: \.element.id) { index, item in
                            queueRow(item, index: index)
                        }
                    }
                }
                .frame(maxHeight: 340)
            }
        }
        .padding(14)
        .frame(width: 340)
    }

    private func queueRow(_ item: QueueItem, index: Int) -> some View {
        let provider = MediaProvider(rawOrDefault: item.provider)
        let isDropTarget = dropTargetItemId == item.id
        return HStack(spacing: 8) {
            if store.queue.count > 1 {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.secondary.opacity(0.6))
                    .frame(width: 14, height: 22)
                    .help("перетащи, чтобы изменить порядок")
            }

            Button {
                store.playNextInQueue(autoTriggered: false, itemId: item.id)
                isPresented = false
            } label: {
                HStack(spacing: 9) {
                    MediaThumbnailView(
                        media: item.mediaSource,
                        width: 56,
                        height: 32,
                        palette: palette,
                        cornerRadius: 6
                    )
                    .overlay(alignment: .topLeading) {
                        Text("\(index + 1)")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(index == 0 ? AppPalette.accent : Color.black.opacity(0.68))
                            )
                            .padding(2)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.displayTitle)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.foreground)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        HStack(spacing: 6) {
                            Text(providerLabel(provider))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(AppPalette.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(palette.accentSoft))

                            Text(item.addedBy.name)
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("включить сейчас")

            Button {
                store.removeQueueItem(id: item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.secondary.opacity(0.8))
                    .frame(width: 22, height: 22)
                    .subtleHoverBackground(cornerRadius: 6)
            }
            .buttonStyle(.plain)
            .help("убрать из очереди")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(index == 0 ? AppPalette.accent.opacity(0.08) : palette.surfaceMuted.opacity(0.55))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isDropTarget ? AppPalette.accent : Color.clear, lineWidth: 1.25)
                )
        )
        .draggable(item.id)
        .dropDestination(for: String.self) { items, _ in
            dropTargetItemId = nil
            guard let draggedId = items.first, draggedId != item.id else { return false }
            store.moveQueueItem(id: draggedId, toIndex: index)
            return true
        } isTargeted: { targeted in
            if targeted {
                dropTargetItemId = item.id
            } else if dropTargetItemId == item.id {
                dropTargetItemId = nil
            }
        }
    }

    private func providerLabel(_ provider: MediaProvider) -> String {
        switch provider {
        case .youtube: return "YT"
        case .vk: return "VK"
        case .direct: return "VIDEO"
        }
    }
}

private struct VideoReactionOverlay: View {
    let reactions: [FloatingVideoReaction]
    var combo: ReactionComboBadge? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(reactions) { item in
                    FloatingReactionParticleView(
                        item: item,
                        containerSize: geo.size
                    )
                }

                if let combo {
                    VStack {
                        Spacer()
                        HStack(spacing: 7) {
                            Text(combo.emoji)
                                .font(.system(size: 24))
                            Text("×\(combo.count)")
                                .font(.system(size: 18, weight: .heavy, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                            if combo.isTogether {
                                Text("вместе!")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(Capsule().fill(AppPalette.accentGradient))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.62))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            combo.isTogether ? AppPalette.accent.opacity(0.85) : Color.white.opacity(0.24),
                                            lineWidth: combo.isTogether ? 1.5 : 1
                                        )
                                )
                        )
                        .shadow(
                            color: (combo.isTogether ? AppPalette.accent : Color.black).opacity(0.45),
                            radius: combo.isTogether ? 18 : 10,
                            y: 4
                        )
                        .id(combo.id)
                        .transition(.scale(scale: 0.72).combined(with: .opacity))
                        .padding(.bottom, max(76, geo.size.height * 0.16))
                    }
                    .animation(.spring(response: 0.28, dampingFraction: 0.66), value: combo.id)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipped()
    }
}

private struct FloatingReactionParticleView: View {
    let item: FloatingVideoReaction
    let containerSize: CGSize
    @State private var poppedIn = false
    @State private var rising = false
    @State private var swaying = false
    @State private var fadingOut = false

    var body: some View {
        let baseX = containerSize.width * item.xFraction
        let startY = max(54, containerSize.height - 48)
        let travelY = min(300, max(140, containerSize.height * 0.46))

        VStack(spacing: 2) {
            Text(item.emoji)
                .font(.system(size: 34))
                .shadow(color: Color.black.opacity(0.45), radius: 7, y: 2)

            if !item.senderName.isEmpty {
                Text(item.senderName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.black.opacity(0.52)))
                    .lineLimit(1)
            }
        }
        .scaleEffect(poppedIn ? item.scale : 0.35)
        .rotationEffect(.degrees(swaying ? item.rotationDegrees : -item.rotationDegrees * 0.5))
        .opacity(fadingOut ? 0.0 : (poppedIn ? 0.98 : 0.0))
        .position(
            x: baseX + (rising ? item.driftX : 0) + (swaying ? item.swayAmplitude : -item.swayAmplitude * 0.4),
            y: startY - (rising ? travelY : 0)
        )
        .onAppear {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.58)) {
                poppedIn = true
            }
            withAnimation(.easeOut(duration: 2.45)) {
                rising = true
            }
            withAnimation(.easeInOut(duration: 0.85).repeatCount(3, autoreverses: true)) {
                swaying = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1650))
                withAnimation(.easeIn(duration: 0.75)) {
                    fadingOut = true
                }
            }
        }
    }
}

private struct CenterHUDPillView: View {
    let notice: CenterHUDNotice
    let palette: AppPalette

    private var toneColor: Color {
        switch notice.tone {
        case .neutral: return palette.foreground
        case .accent: return AppPalette.accent
        case .success: return AppPalette.success
        case .warning: return AppPalette.warning
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            if let avatar = notice.avatar, let actorName = notice.actorName {
                AvatarView(avatar: avatar, name: actorName, size: 28)
            }

            Image(systemName: notice.icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(toneColor)

            VStack(alignment: .leading, spacing: 1) {
                Text(notice.title)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.foreground)
                    .lineLimit(1)

                if let detail = notice.detail, !detail.isEmpty {
                    Text(detail)
                        .font(AppTypography.monoMicro)
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .cinemaToastGlass(in: Capsule())
    }
}

private struct UpNextBannerView: View {
    let item: QueueItem
    let remainingCount: Int
    let palette: AppPalette
    let onPlayNow: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            MediaThumbnailView(
                media: item.mediaSource,
                width: 60,
                height: 34,
                palette: palette,
                cornerRadius: 7
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("ДАЛЕЕ В ОЧЕРЕДИ")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(AppPalette.accent)
                    if remainingCount > 1 {
                        Text("+\(remainingCount - 1)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(palette.secondary)
                    }
                }
                Text(item.displayTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.foreground)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 160, alignment: .leading)
            }

            Button {
                onPlayNow()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text("сейчас")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(AppPalette.accentGradient))
            }
            .buttonStyle(.plain)
            .help("включить следующее видео из очереди")

            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 26, height: 26)
                    .subtleHoverBackground(cornerRadius: 13)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("скрыть подсказку")
            .help("скрыть подсказку")
        }
        .padding(.leading, 9)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .cinemaToastGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
