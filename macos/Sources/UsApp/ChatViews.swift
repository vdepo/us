import AppKit
import SwiftUI

private let quickEmojis = ["🍿", "❤️", "😂", "🔥", "👍", "😮", "😢", "🎉", "👀", "🥰", "😭", "✨"]

struct CinemaToastOverlay: View {
    let toasts: [CinemaToast]
    @Environment(\.colorScheme) private var colorScheme

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(toasts) { toast in
                CinemaToastRow(toast: toast, palette: palette)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.92, anchor: .bottomLeading)
                            .combined(with: .move(edge: .bottom))
                            .combined(with: .opacity),
                        removal: .scale(scale: 0.96, anchor: .bottomLeading)
                            .combined(with: .opacity)
                    ))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: toasts.map(\.id))
        .allowsHitTesting(false)
    }
}

private struct CinemaToastRow: View {
    let toast: CinemaToast
    let palette: AppPalette

    private var toneColor: Color {
        switch toast.tone {
        case .neutral: return palette.secondary
        case .accent: return AppPalette.accent
        case .success: return AppPalette.success
        case .warning: return AppPalette.warning
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            if let avatar = toast.avatar, let actorName = toast.actorName {
                AvatarView(avatar: avatar, name: actorName, size: 22)
            } else if let icon = toast.icon {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(toneColor)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(toneColor.opacity(0.16)))
            }

            HStack(spacing: 6) {
                if toast.avatar != nil, let icon = toast.icon {
                    Image(systemName: icon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(toneColor)
                }

                Text(toast.title)
                    .font(AppTypography.controlSemibold)
                    .foregroundStyle(palette.foreground)
                    .lineLimit(1)

                if let detail = toast.detail, !detail.isEmpty {
                    Text(detail)
                        .font(AppTypography.monoMicro)
                        .foregroundStyle(palette.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(palette.hoverSurface))
                }
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.vertical, 7)
        .cinemaToastGlass(in: Capsule())
    }
}

private struct ChatScrollMetrics: Equatable {
    let offsetY: CGFloat
    let contentHeight: CGFloat
    let visibleHeight: CGFloat
    let distanceFromBottom: CGFloat

    var isAtBottom: Bool {
        distanceFromBottom <= 18
    }
}

@MainActor
private final class ChatScrollMemory {
    static let shared = ChatScrollMemory()

    var wasAtBottom: Bool = true
    var savedOffsetY: CGFloat? = nil
}

struct SideChatPanelView: View {
    private static let bottomAnchorID = "chat-bottom-anchor"

    @Bindable var store: RoomStore
    let isFullscreen: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var draftText: String = ""
    @State private var replyingTo: ChatMessage? = nil
    @State private var editingMessage: ChatMessage? = nil
    @State private var highlightedMessageId: String? = nil
    @State private var highlightClearTask: Task<Void, Never>? = nil
    @State private var sendError: String? = nil
    @State private var showEmojiPicker: Bool = false
    @State private var isNearBottom: Bool = ChatScrollMemory.shared.wasAtBottom
    @State private var unreadWhileScrolledUp: Int = 0
    @State private var lastHandledFocusRequestID: Int = 0
    @State private var scrollPosition: ScrollPosition = ScrollPosition(edge: .bottom)
    @State private var isRestoringScroll: Bool = false
    @FocusState private var isDraftFocused: Bool

    private var chatToggleHelp: String {
        if let key = store.shortcut(for: .toggleChat)?.displayString {
            return "скрыть чат (\(key))"
        }
        return "скрыть чат"
    }

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    private var isLiquidGlass: Bool {
        store.visualStyle == .liquidGlass
    }

    private var partner: UserProfile? {
        store.users.first(where: { $0.id != store.userId })
    }

    private var canSend: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func isGroupedWithPrevious(at index: Int) -> Bool {
        guard index > 0 else { return false }
        let prev = store.messages[index - 1]
        let curr = store.messages[index]
        return prev.user.id == curr.user.id && curr.date.timeIntervalSince(prev.date) <= 180
    }

    private func isGroupedWithNext(at index: Int) -> Bool {
        guard index + 1 < store.messages.count else { return false }
        let curr = store.messages[index]
        let next = store.messages[index + 1]
        return curr.user.id == next.user.id && next.date.timeIntervalSince(curr.date) <= 180
    }

    var body: some View {
        chatPanelContent
            .frame(width: store.chatPanelWidth)
            .frame(maxHeight: .infinity)
            .onAppear {
                handlePendingChatFocus()
            }
            .onChange(of: store.chatFocusRequestID) { _, _ in
                handlePendingChatFocus()
            }
            .modifier(ChatPanelContainerModifier(isLiquidGlass: isLiquidGlass, palette: palette))
    }

    private var chatPanelContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let partner {
                    AvatarView(avatar: partner.avatar, name: partner.name, size: 22, showPulse: true)
                    VStack(alignment: .leading, spacing: 0.5) {
                        Text(partner.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.foreground)
                            .lineLimit(1)
                        Text("в комнате")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.secondary)
                    }
                } else {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppPalette.accent)

                    Text("чат")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.foreground)
                }

                Spacer()

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        store.fullscreenChatSide = store.fullscreenChatSide.toggled
                    }
                } label: {
                    Image(systemName: store.fullscreenChatSide == .leading ? "rectangle.righthalf.inset.filled" : "rectangle.lefthalf.inset.filled")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 28, height: 28)
                        .subtleHoverBackground(cornerRadius: 7)
                }
                .buttonStyle(.plain)
                .help(store.fullscreenChatSide == .leading ? "перенести чат вправо" : "перенести чат влево")

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        store.setChatVisible(false)
                    }
                } label: {
                    Image(systemName: store.fullscreenChatSide == .leading ? "sidebar.left" : "sidebar.right")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 28, height: 28)
                        .subtleHoverBackground(cornerRadius: 7)
                }
                .buttonStyle(.plain)
                .help(chatToggleHelp)
            }
            .padding(.horizontal, 12)
            .padding(.top, (!isLiquidGlass && (isFullscreen || store.fullscreenChatSide == .leading)) ? 38 : 12)
            .padding(.bottom, 10)

            Rectangle()
                .fill(palette.divider)
                .frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if store.messages.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "bubble.left.and.bubble.right")
                                    .font(.system(size: 22, weight: .light))
                                    .foregroundStyle(palette.secondary.opacity(0.55))
                                Text("пока тихо — напиши что-нибудь")
                                    .font(AppTypography.control)
                                    .foregroundStyle(palette.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 48)
                        } else {
                            ForEach(Array(store.messages.enumerated()), id: \.element.id) { idx, msg in
                                let groupedPrev = isGroupedWithPrevious(at: idx)
                                let groupedNext = isGroupedWithNext(at: idx)
                                ChatMessageBubbleRow(
                                    message: msg,
                                    isOwn: msg.user.id == store.userId,
                                    isGroupedWithPrevious: groupedPrev,
                                    isGroupedWithNext: groupedNext,
                                    messageStyle: store.chatMessageStyle,
                                    visualStyle: store.visualStyle,
                                    currentUserId: store.userId,
                                    quickReactionEmoji: store.chatQuickReactionEmoji,
                                    isHighlighted: highlightedMessageId == msg.id,
                                    palette: palette,
                                    onToggleReaction: { emoji in
                                        store.toggleReaction(messageId: msg.id, emoji: emoji)
                                    },
                                    onReply: {
                                        startReply(to: msg)
                                    },
                                    onEdit: {
                                        startEditing(msg)
                                    },
                                    onJumpToReply: { targetId in
                                        jumpToMessage(id: targetId, proxy: proxy)
                                    }
                                )
                                .padding(.top, idx == 0 ? 0 : (groupedPrev ? 1.5 : 9))
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .offset(y: 6)),
                                    removal: .opacity
                                ))
                                .id(msg.id)
                            }
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(Self.bottomAnchorID)
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 14)
                    .padding(.bottom, 8)
                    .animation(.spring(response: 0.28, dampingFraction: 0.86), value: store.messages.count)
                }
                .defaultScrollAnchor(.bottom)
                .scrollPosition($scrollPosition)
                .onScrollGeometryChange(for: ChatScrollMetrics.self) { geo in
                    let offsetY = geo.contentOffset.y + geo.contentInsets.top
                    let visibleBottom = geo.contentOffset.y + geo.visibleRect.height
                    let distance = max(0, geo.contentSize.height - visibleBottom)
                    return ChatScrollMetrics(
                        offsetY: offsetY,
                        contentHeight: geo.contentSize.height,
                        visibleHeight: geo.visibleRect.height,
                        distanceFromBottom: distance
                    )
                } action: { _, metrics in
                    guard !isRestoringScroll, store.isChatVisible, metrics.visibleHeight > 0 else { return }
                    let atBottom = metrics.isAtBottom
                    if isNearBottom != atBottom {
                        isNearBottom = atBottom
                    }
                    ChatScrollMemory.shared.wasAtBottom = atBottom
                    ChatScrollMemory.shared.savedOffsetY = atBottom ? nil : max(0, metrics.offsetY)
                    if atBottom {
                        if unreadWhileScrolledUp != 0 {
                            unreadWhileScrolledUp = 0
                        }
                        markVisibleMessagesRead()
                    }
                }
                .overlay(alignment: .bottom) {
                    if !isNearBottom && unreadWhileScrolledUp > 0 {
                        Button {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                                unreadWhileScrolledUp = 0
                            }
                            scrollToBottom(proxy: proxy, animated: true)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 10, weight: .bold))
                                Text("новые (\(unreadWhileScrolledUp))")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                            .background(Capsule().fill(AppPalette.accentGradient))
                            .shadow(color: Color.black.opacity(0.28), radius: 8, y: 3)
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 8)
                        .transition(.opacity.combined(with: .scale(scale: 0.88)).combined(with: .move(edge: .bottom)))
                    }
                }
                .animation(.spring(response: 0.26, dampingFraction: 0.84), value: !isNearBottom && unreadWhileScrolledUp > 0)
                .onAppear {
                    restoreScrollPosition(proxy: proxy)
                }
                .onChange(of: store.messages.last?.id) { _, _ in
                    let isOwnLast = store.messages.last?.user.id == store.userId
                    if isNearBottom || isOwnLast {
                        unreadWhileScrolledUp = 0
                        scrollToBottom(proxy: proxy, animated: true)
                        markVisibleMessagesRead()
                    } else {
                        unreadWhileScrolledUp += 1
                    }
                }
                .onChange(of: store.isChatVisible) { _, visible in
                    if visible {
                        restoreScrollPosition(proxy: proxy)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    markVisibleMessagesRead()
                }
            }

            if let statusMessage = sendError ?? (store.connectionState != .connected ? "нет связи (\(store.connectionState.label))" : nil) {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                    Text(statusMessage)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(.orange)
                .padding(.horizontal, 14)
                .padding(.top, 6)
            }

            if let editing = editingMessage {
                composerBanner(
                    icon: "pencil",
                    title: "редактирование",
                    preview: editing.text
                )
            } else if let reply = replyingTo {
                composerBanner(
                    icon: "arrowshape.turn.up.left.fill",
                    title: "ответ · \(reply.user.id == store.userId ? "ты" : reply.user.name)",
                    preview: reply.text
                )
            }

            HStack(spacing: 8) {
                Button {
                    showEmojiPicker.toggle()
                } label: {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showEmojiPicker, arrowEdge: .top) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(32)), count: 6), spacing: 6) {
                        ForEach(quickEmojis, id: \.self) { emoji in
                            Button {
                                draftText += emoji
                                showEmojiPicker = false
                            } label: {
                                Text(emoji)
                                    .font(.system(size: 18))
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                    .background(palette.background)
                }

                TextField(editingMessage != nil ? "изменить сообщение..." : "написать сообщение...", text: $draftText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.foreground)
                    .focused($isDraftFocused)
                    .onSubmit {
                        sendDraft()
                    }
                    .onKeyPress(.upArrow) {
                        guard draftText.isEmpty, editingMessage == nil else {
                            return .ignored
                        }
                        if let lastOwn = store.messages.last(where: { $0.user.id == store.userId }) {
                            startEditing(lastOwn)
                            return .handled
                        }
                        return .ignored
                    }
                    .onKeyPress(.escape) {
                        guard editingMessage != nil || replyingTo != nil else {
                            return .ignored
                        }
                        cancelComposerMode()
                        return .handled
                    }

                Button {
                    sendDraft()
                } label: {
                    Image(systemName: editingMessage != nil ? "checkmark" : "arrow.up")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(canSend ? Color.white : palette.secondary.opacity(0.65))
                        .frame(width: 26, height: 26)
                        .background {
                            if canSend {
                                Circle()
                                    .fill(AppPalette.accentGradient)
                            } else {
                                Circle()
                                    .fill(palette.surfaceMuted)
                            }
                        }
                        .shadow(color: canSend ? AppPalette.accent.opacity(0.32) : .clear, radius: 5, y: 2)
                        .scaleEffect(canSend ? 1.0 : 0.92)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: canSend)
                .animation(.spring(response: 0.22, dampingFraction: 0.82), value: editingMessage != nil)
            }
            .padding(.leading, 8)
            .padding(.trailing, 5)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(palette.composerBackground)
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                isDraftFocused ? AppPalette.accent.opacity(0.42) : palette.composerBorder,
                                lineWidth: 0.8
                            )
                    )
            )
            .shadow(color: Color.black.opacity(palette.isDark ? 0.28 : 0.06), radius: 8, y: 2)
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .padding(.top, (editingMessage != nil || replyingTo != nil) ? 6 : 10)
            .animation(.spring(response: 0.26, dampingFraction: 0.86), value: editingMessage != nil || replyingTo != nil)
            .onChange(of: store.connectionState) { _, state in
                if state == .connected {
                    sendError = nil
                    markVisibleMessagesRead()
                }
            }
        }
    }

    private func composerBanner(icon: String, title: String, preview: String) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(AppPalette.accent)
                .frame(width: 2.5, height: 28)

            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(AppPalette.accent)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(AppPalette.accent)
                    .lineLimit(1)
                Text(preview)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                cancelComposerMode()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(palette.surfaceMuted.opacity(0.6)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("отменить (Esc)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(palette.surfaceMuted)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 0.7)
                )
        )
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .transition(.opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.98, anchor: .bottom)))
    }

    private func restoreScrollPosition(proxy: ScrollViewProxy) {
        let memory = ChatScrollMemory.shared
        isRestoringScroll = true
        if memory.wasAtBottom || memory.savedOffsetY == nil {
            isNearBottom = true
            unreadWhileScrolledUp = 0
            scrollPosition.scrollTo(edge: .bottom)
            DispatchQueue.main.async {
                scrollPosition.scrollTo(edge: .bottom)
                proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
                isRestoringScroll = false
                markVisibleMessagesRead()
            }
        } else if let savedY = memory.savedOffsetY {
            isNearBottom = false
            scrollPosition.scrollTo(y: savedY)
            DispatchQueue.main.async {
                scrollPosition.scrollTo(y: savedY)
                isRestoringScroll = false
            }
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
        ChatScrollMemory.shared.wasAtBottom = true
        ChatScrollMemory.shared.savedOffsetY = nil
        if animated {
            withAnimation(.easeOut(duration: 0.24)) {
                proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
            }
        } else {
            scrollPosition.scrollTo(edge: .bottom)
            proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
        }
    }

    private func markVisibleMessagesRead() {
        guard store.isChatVisible, isNearBottom, NSApp.isActive else { return }
        if let lastId = store.messages.last?.id {
            store.markChatRead(upTo: lastId)
        }
    }

    private func startReply(to message: ChatMessage) {
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            editingMessage = nil
            replyingTo = message
        }
        focusDraft()
    }

    private func startEditing(_ message: ChatMessage) {
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            replyingTo = nil
            editingMessage = message
            draftText = message.text
        }
        focusDraft()
    }

    private func cancelComposerMode() {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            if editingMessage != nil {
                editingMessage = nil
                draftText = ""
            } else if replyingTo != nil {
                replyingTo = nil
            }
            sendError = nil
        }
        focusDraft()
    }

    private func focusDraft() {
        DispatchQueue.main.async {
            isDraftFocused = true
        }
    }

    private func jumpToMessage(id: String, proxy: ScrollViewProxy) {
        guard store.messages.contains(where: { $0.id == id }) else { return }
        withAnimation(.easeInOut(duration: 0.26)) {
            proxy.scrollTo(id, anchor: .center)
        }
        withAnimation(.easeOut(duration: 0.18)) {
            highlightedMessageId = id
        }
        highlightClearTask?.cancel()
        highlightClearTask = Task {
            try? await Task.sleep(for: .milliseconds(1150))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.35)) {
                    if highlightedMessageId == id {
                        highlightedMessageId = nil
                    }
                }
            }
        }
    }

    private func sendDraft() {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let editing = editingMessage {
            if text == editing.text {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                    editingMessage = nil
                    sendError = nil
                    draftText = ""
                }
                focusDraft()
                return
            }
            guard store.editChatMessage(messageId: editing.id, text: text) else {
                sendError = "нет связи — изменение не сохранено"
                return
            }
            withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                editingMessage = nil
                sendError = nil
                draftText = ""
            }
            focusDraft()
            return
        }
        guard store.sendChatMessage(text, replyToId: replyingTo?.id) else {
            sendError = "нет связи — сообщение не отправлено"
            return
        }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            replyingTo = nil
            sendError = nil
            draftText = ""
        }
        focusDraft()
    }

    private func handlePendingChatFocus() {
        guard store.chatFocusRequestID != lastHandledFocusRequestID else { return }
        lastHandledFocusRequestID = store.chatFocusRequestID
        focusDraft()
    }
}

struct ChatResizeDivider: View {
    @Bindable var store: RoomStore
    let palette: AppPalette
    @Binding var isResizing: Bool
    @State private var isHovered: Bool = false

    private var isEditorial: Bool {
        store.visualStyle == .editorial
    }

    private var hitWidth: CGFloat {
        isEditorial ? 12 : 16
    }

    private var hitOffsetX: CGFloat {
        guard !isEditorial else { return 0 }
        return store.fullscreenChatSide == .trailing ? 6 : -6
    }

    var body: some View {
        ZStack {
            if isEditorial {
                Rectangle()
                    .fill(palette.divider)
                    .frame(width: 1)
            }
            if isHovered || isResizing {
                Rectangle()
                    .fill(AppPalette.accent.opacity(isResizing ? 0.8 : 0.45))
                    .frame(width: 2)
                    .padding(.vertical, 12)
                    .offset(x: hitOffsetX)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: isEditorial ? 1 : 0)
        .frame(maxHeight: .infinity)
        .overlay {
            ChatResizeMouseArea(
                isTrailing: store.fullscreenChatSide == .trailing,
                currentWidth: { store.chatPanelWidth },
                onHoverChange: { hovering in
                    isHovered = hovering
                },
                onDragStart: {
                    isResizing = true
                },
                onWidthChange: { newWidth in
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        store.chatPanelWidth = newWidth
                    }
                },
                onDragEnd: {
                    isResizing = false
                    store.saveChatPanelWidth()
                }
            )
            .frame(width: hitWidth)
            .frame(maxHeight: .infinity)
            .offset(x: hitOffsetX)
        }
        .zIndex(20)
    }
}

private struct ChatResizeMouseArea: NSViewRepresentable {
    let isTrailing: Bool
    let currentWidth: () -> CGFloat
    let onHoverChange: (Bool) -> Void
    let onDragStart: () -> Void
    let onWidthChange: (CGFloat) -> Void
    let onDragEnd: () -> Void

    func makeNSView(context: Context) -> ChatResizeHandleNSView {
        let view = ChatResizeHandleNSView()
        applyCallbacks(to: view)
        return view
    }

    func updateNSView(_ nsView: ChatResizeHandleNSView, context: Context) {
        applyCallbacks(to: nsView)
    }

    static func dismantleNSView(_ nsView: ChatResizeHandleNSView, coordinator: ()) {
        nsView.cleanup()
    }

    private func applyCallbacks(to view: ChatResizeHandleNSView) {
        view.isTrailing = isTrailing
        view.currentWidth = currentWidth
        view.onHoverChange = onHoverChange
        view.onDragStart = onDragStart
        view.onWidthChange = onWidthChange
        view.onDragEnd = onDragEnd
    }
}

@MainActor
private final class ChatResizeHandleNSView: NSView {
    var isTrailing: Bool = true
    var currentWidth: () -> CGFloat = { RoomStore.defaultChatWidth }
    var onHoverChange: (Bool) -> Void = { _ in }
    var onDragStart: () -> Void = {}
    var onWidthChange: (CGFloat) -> Void = { _ in }
    var onDragEnd: () -> Void = {}

    private var trackingArea: NSTrackingArea?
    private var isDragging: Bool = false
    private var isCursorPushed: Bool = false
    private var dragStartScreenX: CGFloat = 0
    private var dragStartWidth: CGFloat = RoomStore.defaultChatWidth
    private var lastAppliedWidth: CGFloat = -1

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange(true)
    }

    override func mouseExited(with event: NSEvent) {
        if !isDragging {
            onHoverChange(false)
        }
    }

    override func mouseDown(with event: NSEvent) {
        isDragging = true
        dragStartScreenX = NSEvent.mouseLocation.x
        dragStartWidth = currentWidth()
        lastAppliedWidth = dragStartWidth
        if !isCursorPushed {
            NSCursor.resizeLeftRight.push()
            isCursorPushed = true
        }
        onHoverChange(true)
        onDragStart()
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        NSCursor.resizeLeftRight.set()
        let dx = NSEvent.mouseLocation.x - dragStartScreenX
        let delta = isTrailing ? -dx : dx
        let clamped = min(max(dragStartWidth + delta, RoomStore.minChatWidth), RoomStore.maxChatWidth)
        if abs(clamped - lastAppliedWidth) >= 0.5 {
            lastAppliedWidth = clamped
            onWidthChange(clamped)
        }
    }

    override func mouseUp(with event: NSEvent) {
        finishDrag(stillHovered: bounds.contains(convert(event.locationInWindow, from: nil)))
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            cleanup()
        }
    }

    func cleanup() {
        finishDrag(stillHovered: false)
    }

    private func finishDrag(stillHovered: Bool) {
        if isCursorPushed {
            NSCursor.pop()
            isCursorPushed = false
        }
        let wasDragging = isDragging
        isDragging = false
        onHoverChange(stillHovered)
        if wasDragging {
            onDragEnd()
        }
    }
}

private struct ChatPanelContainerModifier: ViewModifier {
    let isLiquidGlass: Bool
    let palette: AppPalette

    func body(content: Content) -> some View {
        if isLiquidGlass {
            content
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .adaptiveGlass(cornerRadius: 18, prominent: true)
                .padding(.vertical, 10)
                .padding(.horizontal, 10)
        } else {
            content
                .background(palette.panelBackground)
        }
    }
}

private struct ChatMessageBubbleRow: View {
    let message: ChatMessage
    let isOwn: Bool
    let isGroupedWithPrevious: Bool
    let isGroupedWithNext: Bool
    let messageStyle: ChatMessageStyle
    let visualStyle: VisualStyle
    let currentUserId: String
    let quickReactionEmoji: String
    let isHighlighted: Bool
    let palette: AppPalette
    let onToggleReaction: (String) -> Void
    let onReply: () -> Void
    let onEdit: () -> Void
    let onJumpToReply: (String) -> Void

    @State private var isRowHovered = false
    @State private var isReplyHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var sortedReactions: [(emoji: String, users: [String])] {
        message.reactions
            .filter { !$0.value.isEmpty }
            .sorted { $0.key < $1.key }
            .map { (emoji: $0.key, users: $0.value) }
    }

    private var reactionsAnimationKey: String {
        sortedReactions.map { "\($0.emoji):\($0.users.count)" }.joined(separator: "|")
    }

    private var myReactionCount: Int {
        message.reactions.values.filter { $0.contains(currentUserId) }.count
    }

    private func canToggle(_ emoji: String) -> Bool {
        let alreadyReacted = message.reactions[emoji]?.contains(currentUserId) ?? false
        return alreadyReacted || myReactionCount < RoomStore.maxReactionsPerUser
    }

    private var isReadByOthers: Bool {
        message.isReadByOthers(currentUserId: currentUserId)
    }

    private var bubbleShape: UnevenRoundedRectangle {
        let outer: CGFloat = 16
        let stacked: CGFloat = 5
        let tail: CGFloat = 5
        if isOwn {
            return UnevenRoundedRectangle(
                topLeadingRadius: outer,
                bottomLeadingRadius: outer,
                bottomTrailingRadius: isGroupedWithNext ? stacked : tail,
                topTrailingRadius: isGroupedWithPrevious ? stacked : outer,
                style: .continuous
            )
        } else {
            return UnevenRoundedRectangle(
                topLeadingRadius: isGroupedWithPrevious ? stacked : outer,
                bottomLeadingRadius: isGroupedWithNext ? stacked : tail,
                bottomTrailingRadius: outer,
                topTrailingRadius: outer,
                style: .continuous
            )
        }
    }

    private func handleForceTouchReaction() {
        let emoji = quickReactionEmoji
        guard canToggle(emoji) else { return }
        let alreadyReacted = message.reactions[emoji]?.contains(currentUserId) ?? false
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        if !alreadyReacted {
            ChatRecentReactionsStore.shared.record(emoji)
        }
        onToggleReaction(emoji)
    }

    var body: some View {
        Group {
            if messageStyle == .plain {
                plainRow
            } else {
                bubbleRow
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1.5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHighlighted ? AppPalette.accent.opacity(0.22) : Color.clear)
        )
        .padding(.horizontal, -4)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isRowHovered = hovering
            }
        }
        .onMessageRightClick(onForceTouch: {
            handleForceTouchReaction()
        }) { screenPoint, window in
            ChatContextMenuPresenter.shared.show(
                request: ChatContextMenuRequest(
                    message: message,
                    isOwn: isOwn,
                    currentUserId: currentUserId,
                    colorScheme: colorScheme,
                    onToggleReaction: onToggleReaction,
                    onReply: onReply,
                    onEdit: onEdit,
                    onCopy: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(message.text, forType: .string)
                    }
                ),
                at: screenPoint,
                in: window
            )
        }
    }

    private var plainRow: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !isGroupedWithPrevious {
                HStack(spacing: 6) {
                    Text(isOwn ? "ты" : message.user.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isOwn ? AppPalette.accent : palette.foreground.opacity(0.92))
                    if !isOwn {
                        Circle()
                            .fill(AppPalette.success.opacity(0.85))
                            .frame(width: 5, height: 5)
                    }
                }
                .padding(.bottom, 1)
            }

            VStack(alignment: .leading, spacing: 4) {
                if let reply = message.replyTo {
                    replyQuoteView(reply, insideOwnBubble: false)
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(message.text)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.foreground.opacity(isOwn ? 0.88 : 0.96))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    metaRow(insideOwnBubble: false)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isRowHovered ? palette.hoverSurface : Color.clear)
            )
            .padding(.horizontal, -8)

            reactionsRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bubbleRow: some View {
        HStack(alignment: .bottom, spacing: 7) {
            if isOwn {
                Spacer(minLength: 36)
                bubbleColumn
            } else {
                if isGroupedWithNext {
                    Color.clear.frame(width: 24, height: 1)
                } else {
                    AvatarView(avatar: message.user.avatar, name: message.user.name, size: 24)
                }
                bubbleColumn
                Spacer(minLength: 36)
            }
        }
        .frame(maxWidth: .infinity, alignment: isOwn ? .trailing : .leading)
    }

    private var bubbleColumn: some View {
        VStack(alignment: isOwn ? .trailing : .leading, spacing: 3) {
            if !isOwn && !isGroupedWithPrevious {
                Text(message.user.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .padding(.leading, 6)
                    .padding(.bottom, 1)
            }

            VStack(alignment: .leading, spacing: 5) {
                if let reply = message.replyTo {
                    replyQuoteView(reply, insideOwnBubble: isOwn)
                }

                HStack(alignment: .bottom, spacing: 7) {
                    Text(message.text)
                        .font(.system(size: 13))
                        .lineSpacing(1.5)
                        .foregroundStyle(isOwn ? Color.white.opacity(0.97) : palette.foreground)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    metaRow(insideOwnBubble: isOwn)
                        .padding(.bottom, 0.5)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background {
                if isOwn {
                    bubbleShape
                        .fill(palette.ownBubbleGradient)
                        .overlay(
                            bubbleShape.strokeBorder(palette.ownBubbleBorder, lineWidth: 0.65)
                        )
                } else {
                    bubbleShape
                        .fill(palette.otherBubble)
                        .overlay(
                            bubbleShape.strokeBorder(palette.otherBubbleBorder, lineWidth: 0.65)
                        )
                }
            }
            .animation(.easeInOut(duration: 0.18), value: message.text)

            reactionsRow
        }
    }

    private func replyQuoteView(_ reply: ChatReplyPreview, insideOwnBubble: Bool) -> some View {
        Button {
            onJumpToReply(reply.id)
        } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(insideOwnBubble ? Color.white.opacity(0.88) : AppPalette.accent)
                    .frame(width: 2.5)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(reply.author)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(insideOwnBubble ? Color.white.opacity(0.96) : AppPalette.accent)
                        .lineLimit(1)
                    Text(reply.text)
                        .font(.system(size: 11.5))
                        .foregroundStyle(
                            insideOwnBubble
                                ? Color.white.opacity(0.82)
                                : palette.foreground.opacity(0.72)
                        )
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        insideOwnBubble
                            ? Color.white.opacity(isReplyHovered ? 0.21 : 0.13)
                            : AppPalette.accent.opacity(isReplyHovered ? 0.18 : 0.11)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isReplyHovered = hovering
            }
        }
        .help("перейти к сообщению")
    }

    private func metaRow(insideOwnBubble: Bool) -> some View {
        HStack(spacing: 3) {
            if message.isEdited {
                Text("изм.")
                    .font(.system(size: 9.5).italic())
                    .foregroundStyle(
                        insideOwnBubble
                            ? Color.white.opacity(0.70)
                            : palette.secondary.opacity(0.82)
                    )
                    .transition(.opacity)
            }
            Text(Self.timeFormatter.string(from: message.date))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(
                    insideOwnBubble
                        ? Color.white.opacity(0.76)
                        : palette.secondary.opacity(0.85)
                )
            if isOwn {
                readReceiptIcon(insideOwnBubble: insideOwnBubble)
            }
        }
        .fixedSize()
        .animation(.easeInOut(duration: 0.18), value: message.isEdited)
    }

    private func readReceiptIcon(insideOwnBubble: Bool) -> some View {
        let color: Color = if insideOwnBubble {
            if isReadByOthers {
                palette.isDark ? Color(hex: 0x9AD8FF) : Color.white.opacity(0.98)
            } else {
                Color.white.opacity(0.64)
            }
        } else {
            isReadByOthers ? AppPalette.accent : palette.secondary.opacity(0.75)
        }
        return HStack(spacing: -4.5) {
            Image(systemName: "checkmark")
                .font(.system(size: 8.5, weight: .bold))
            if isReadByOthers {
                Image(systemName: "checkmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
        }
        .foregroundStyle(color)
        .animation(.spring(response: 0.24, dampingFraction: 0.8), value: isReadByOthers)
        .help(isReadByOthers ? "прочитано" : "доставлено")
    }

    @ViewBuilder
    private var reactionsRow: some View {
        if !sortedReactions.isEmpty {
            HStack(spacing: 4) {
                ForEach(sortedReactions, id: \.emoji) { item in
                    let reacted = item.users.contains(currentUserId)
                    Button {
                        onToggleReaction(item.emoji)
                    } label: {
                        HStack(spacing: 3) {
                            Text(item.emoji)
                                .font(.system(size: 12))
                            Text("\(item.users.count)")
                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(reacted ? AppPalette.accent : palette.secondary)
                                .contentTransition(.numericText())
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(reacted ? AppPalette.accent.opacity(0.2) : palette.surfaceMuted)
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(reacted ? AppPalette.accent.opacity(0.55) : palette.border, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!reacted && myReactionCount >= RoomStore.maxReactionsPerUser)
                    .opacity(!reacted && myReactionCount >= RoomStore.maxReactionsPerUser ? 0.48 : 1.0)
                    .transition(.scale(scale: 0.72).combined(with: .opacity))
                    .help(reacted ? "убрать реакцию" : (myReactionCount >= RoomStore.maxReactionsPerUser ? "максимум \(RoomStore.maxReactionsPerUser) реакции" : "поставить реакцию"))
                }
            }
            .padding(.top, 2)
            .animation(.spring(response: 0.28, dampingFraction: 0.74), value: reactionsAnimationKey)
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}
