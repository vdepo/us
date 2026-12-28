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

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    private var canSend: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppPalette.accent)

                Text("чат")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.foreground)

                if !store.users.isEmpty {
                    Text("\(store.users.count)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(palette.hoverSurface))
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
                .keyboardShortcut("k", modifiers: .command)
                .help("скрыть чат (⌘K)")
            }
            .padding(.horizontal, 12)
            .padding(.top, (isFullscreen || store.fullscreenChatSide == .leading) ? 38 : 12)
            .padding(.bottom, 10)

            Rectangle()
                .fill(palette.divider)
                .frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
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
                            ForEach(store.messages) { msg in
                                ChatMessageBubbleRow(
                                    message: msg,
                                    isOwn: msg.user.id == store.userId,
                                    currentUserId: store.userId,
                                    palette: palette,
                                    onToggleReaction: { emoji in
                                        store.toggleReaction(messageId: msg.id, emoji: emoji)
                                    }
                                )
                                .id(msg.id)
                            }
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(Self.bottomAnchorID)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                }
                .defaultScrollAnchor(.bottom)
                .onAppear {
                    scrollToBottom(proxy: proxy, animated: false)
                }
                .onChange(of: store.messages.last?.id) { _, _ in
                    scrollToBottom(proxy: proxy, animated: true)
                }
                .onChange(of: store.messages.count) { _, _ in
                    scrollToBottom(proxy: proxy, animated: true)
                }
                .onChange(of: store.isChatVisible) { _, visible in
                    if visible {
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
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle()
                                .fill(canSend ? AnyShapeStyle(AppPalette.accentGradient) : AnyShapeStyle(palette.secondary.opacity(0.28)))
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
        .frame(width: isFullscreen ? 340 : 320)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .background(palette.panelBackground.opacity(palette.isDark ? 0.86 : 0.78))
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
        let perform = {
            if animated {
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
                }
            } else {
                proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
            }
        }
        perform()
        Task { @MainActor in
            await Task.yield()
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

private struct ChatMessageBubbleRow: View {
    let message: ChatMessage
    let isOwn: Bool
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
            topLeadingRadius: 18,
            bottomLeadingRadius: isOwn ? 18 : 6,
            bottomTrailingRadius: isOwn ? 6 : 18,
            topTrailingRadius: 18,
            style: .continuous
        )
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isOwn {
                Spacer(minLength: 48)
                bubbleColumn
            } else {
                AvatarView(avatar: message.user.avatar, name: message.user.name, size: 26)
                bubbleColumn
                Spacer(minLength: 48)
            }
        }
        .frame(maxWidth: .infinity, alignment: isOwn ? .trailing : .leading)
        .contentShape(Rectangle())
        .zIndex(showReactions ? 10 : 0)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isRowHovered = hovering
            }
        }
    }

    private var bubbleColumn: some View {
        VStack(alignment: isOwn ? .trailing : .leading, spacing: 3) {
            if !isOwn {
                HStack(spacing: 5) {
                    Text(message.user.name)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                    Text(Self.timeFormatter.string(from: message.date))
                        .font(.system(size: 10))
                        .foregroundStyle(palette.secondary.opacity(0.75))
                }
                .padding(.leading, 4)
            }

            HStack(alignment: .bottom, spacing: 6) {
                Text(message.text)
                    .font(.system(size: 13))
                    .foregroundStyle(isOwn ? Color.white : palette.foreground)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if isOwn {
                    Text(Self.timeFormatter.string(from: message.date))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.white.opacity(0.70))
                        .padding(.bottom, 1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                if isOwn {
                    bubbleShape.fill(AppPalette.accentGradient)
                } else {
                    bubbleShape
                        .fill(palette.otherBubble)
                        .overlay(
                            bubbleShape.strokeBorder(palette.border, lineWidth: 0.8)
                        )
                        .shadow(color: palette.shadow, radius: 4, x: 0, y: 1)
                }
            }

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
