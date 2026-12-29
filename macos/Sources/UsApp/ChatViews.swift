import SwiftUI

private let quickReactions = ["❤️", "😂", "🔥", "👍", "😮", "😢"]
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

struct SideChatPanelView: View {
    private static let bottomAnchorID = "chat-bottom-anchor"

    @Bindable var store: RoomStore
    let isFullscreen: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var draftText: String = ""
    @State private var showEmojiPicker: Bool = false
    @State private var isNearBottom: Bool = true
    @State private var unreadWhileScrolledUp: Int = 0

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

    var body: some View {
        chatPanelContent
            .frame(width: isFullscreen ? 340 : 320)
            .frame(maxHeight: .infinity)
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
                    LazyVStack(alignment: .leading, spacing: 0) {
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
                                let grouped = isGroupedWithPrevious(at: idx)
                                ChatMessageBubbleRow(
                                    message: msg,
                                    isOwn: msg.user.id == store.userId,
                                    isGroupedWithPrevious: grouped,
                                    visualStyle: store.visualStyle,
                                    currentUserId: store.userId,
                                    palette: palette,
                                    onToggleReaction: { emoji in
                                        store.toggleReaction(messageId: msg.id, emoji: emoji)
                                    }
                                )
                                .padding(.top, idx == 0 ? 0 : (grouped ? 2 : 12))
                                .id(msg.id)
                            }
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(Self.bottomAnchorID)
                            .onAppear {
                                isNearBottom = true
                                unreadWhileScrolledUp = 0
                            }
                            .onDisappear {
                                isNearBottom = false
                            }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                }
                .defaultScrollAnchor(.bottom)
                .overlay(alignment: .bottom) {
                    if !isNearBottom && unreadWhileScrolledUp > 0 {
                        Button {
                            unreadWhileScrolledUp = 0
                            scrollToBottom(proxy: proxy, animated: true)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 10, weight: .bold))
                                Text("новые (\(unreadWhileScrolledUp))")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(AppPalette.accentGradient))
                            .shadow(color: Color.black.opacity(0.28), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 8)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .onAppear {
                    isNearBottom = true
                    unreadWhileScrolledUp = 0
                    scrollToBottom(proxy: proxy, animated: false)
                }
                .onChange(of: store.messages.last?.id) { _, _ in
                    let isOwnLast = store.messages.last?.user.id == store.userId
                    if isNearBottom || isOwnLast {
                        unreadWhileScrolledUp = 0
                        scrollToBottom(proxy: proxy, animated: true)
                    } else {
                        unreadWhileScrolledUp += 1
                    }
                }
                .onChange(of: store.isChatVisible) { _, visible in
                    if visible {
                        isNearBottom = true
                        unreadWhileScrolledUp = 0
                        scrollToBottom(proxy: proxy, animated: false)
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    showEmojiPicker.toggle()
                } label: {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 26, height: 26)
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

                TextField("написать сообщение...", text: $draftText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.foreground)
                    .onSubmit {
                        sendDraft()
                    }

                Button {
                    sendDraft()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(canSend ? palette.primaryButtonFg : palette.secondary)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle()
                                .fill(canSend ? palette.primaryButtonBg : palette.glassControlBg)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
            .padding(.leading, 8)
            .padding(.trailing, 5)
            .padding(.vertical, 5)
            .adaptiveGlassCapsule()
            .padding(12)
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
        if animated {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
        }
    }

    private func sendDraft() {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        store.sendChatMessage(text)
        draftText = ""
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
    let visualStyle: VisualStyle
    let currentUserId: String
    let palette: AppPalette
    let onToggleReaction: (String) -> Void

    @State private var isRowHovered = false
    @State private var isBarHovered = false

    private var showReactions: Bool {
        isRowHovered || isBarHovered
    }

    private var sortedReactions: [(emoji: String, users: [String])] {
        message.reactions
            .filter { !$0.value.isEmpty }
            .sorted { $0.key < $1.key }
            .map { (emoji: $0.key, users: $0.value) }
    }

    private var myReactionCount: Int {
        message.reactions.values.filter { $0.contains(currentUserId) }.count
    }

    private func canToggle(_ emoji: String) -> Bool {
        let alreadyReacted = message.reactions[emoji]?.contains(currentUserId) ?? false
        return alreadyReacted || myReactionCount < RoomStore.maxReactionsPerUser
    }

    private var bubbleShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: isGroupedWithPrevious && !isOwn ? 8 : 16,
            bottomLeadingRadius: isOwn ? 16 : 6,
            bottomTrailingRadius: isOwn ? 6 : 16,
            topTrailingRadius: isGroupedWithPrevious && isOwn ? 8 : 16,
            style: .continuous
        )
    }

    var body: some View {
        Group {
            if visualStyle == .editorial {
                editorialRow
            } else {
                liquidGlassRow
            }
        }
        .contentShape(Rectangle())
        .zIndex(showReactions ? 10 : 0)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isRowHovered = hovering
            }
        }
    }

    private var editorialRow: some View {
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

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(message.text)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.foreground.opacity(isOwn ? 0.88 : 0.96))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                Text(Self.timeFormatter.string(from: message.date))
                    .font(AppTypography.monoMicro)
                    .foregroundStyle(palette.tertiary)
                    .opacity(isRowHovered ? 1 : 0)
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
        .overlay(alignment: .topTrailing) {
            if showReactions {
                quickReactionBar
                    .fixedSize()
                    .offset(y: -22)
                    .onHover { hovering in
                        withAnimation(.easeInOut(duration: 0.14)) {
                            isBarHovered = hovering
                        }
                    }
            }
        }
    }

    private var liquidGlassRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isOwn {
                Spacer(minLength: 42)
                bubbleColumn
            } else {
                if isGroupedWithPrevious {
                    Color.clear.frame(width: 24, height: 1)
                } else {
                    AvatarView(avatar: message.user.avatar, name: message.user.name, size: 24)
                }
                bubbleColumn
                Spacer(minLength: 42)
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
                    .padding(.leading, 4)
            }

            HStack(alignment: .bottom, spacing: 6) {
                Text(message.text)
                    .font(.system(size: 13))
                    .foregroundStyle(isOwn ? Color.white : palette.foreground)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if isRowHovered {
                    Text(Self.timeFormatter.string(from: message.date))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(isOwn ? Color.white.opacity(0.75) : palette.tertiary)
                        .padding(.bottom, 1)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7.5)
            .background {
                if isOwn {
                    bubbleShape
                        .fill(palette.ownBubbleBg)
                        .overlay(
                            bubbleShape.strokeBorder(palette.specularBorder, lineWidth: 0.75)
                        )
                } else {
                    bubbleShape
                        .fill(palette.otherBubble.opacity(0.76))
                        .overlay(
                            bubbleShape.strokeBorder(palette.border, lineWidth: 0.7)
                        )
                }
            }

            reactionsRow
        }
        .overlay(alignment: isOwn ? .topTrailing : .topLeading) {
            if showReactions {
                quickReactionBar
                    .fixedSize()
                    .offset(y: isOwn ? -22 : -14)
                    .onHover { hovering in
                        withAnimation(.easeInOut(duration: 0.14)) {
                            isBarHovered = hovering
                        }
                    }
            }
        }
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
                                .font(.system(size: 11))
                            Text("\(item.users.count)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(reacted ? AppPalette.accent : palette.secondary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(reacted ? AppPalette.accent.opacity(0.18) : palette.surfaceMuted)
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(reacted ? AppPalette.accent.opacity(0.55) : palette.border, lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!reacted && myReactionCount >= RoomStore.maxReactionsPerUser)
                    .opacity(!reacted && myReactionCount >= RoomStore.maxReactionsPerUser ? 0.5 : 1.0)
                    .help(reacted ? "убрать реакцию" : (myReactionCount >= RoomStore.maxReactionsPerUser ? "максимум 3 реакции" : "поставить реакцию"))
                }
            }
            .padding(.top, 1)
        }
    }

    private var quickReactionBar: some View {
        HStack(spacing: 4) {
            ForEach(quickReactions, id: \.self) { emoji in
                let reacted = message.reactions[emoji]?.contains(currentUserId) ?? false
                let allowed = canToggle(emoji)
                Button {
                    onToggleReaction(emoji)
                } label: {
                    Text(emoji)
                        .font(.system(size: 12))
                        .frame(width: 22, height: 22)
                        .background(
                            Circle()
                                .fill(reacted ? AppPalette.accent.opacity(0.28) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!allowed)
                .opacity(allowed ? 1.0 : 0.32)
                .help(reacted ? "убрать реакцию" : (allowed ? "реакция" : "максимум 3 реакции"))
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .adaptiveGlassCapsule()
        .transition(.opacity.combined(with: .scale(scale: 0.92)))
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}
