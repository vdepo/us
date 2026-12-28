import SwiftUI

private let quickReactions = ["❤️", "😂", "🔥", "👍", "😮", "😢"]
private let quickEmojis = ["🍿", "❤️", "😂", "🔥", "👍", "😮", "😢", "🎉", "👀", "🥰", "😭", "✨"]

struct FloatingBubblesOverlay: View {
    let bubbles: [FloatingBubble]
    @Environment(\.colorScheme) private var colorScheme

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(bubbles) { bubble in
                ThoughtBubbleView(bubble: bubble, palette: palette)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.88, anchor: .bottomLeading)
                            .combined(with: .move(edge: .bottom))
                            .combined(with: .opacity),
                        removal: .scale(scale: 0.94, anchor: .bottomLeading)
                            .combined(with: .opacity)
                    ))
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.78), value: bubbles.map(\.id))
        .padding(.leading, 18)
        .padding(.bottom, 18)
        .allowsHitTesting(false)
    }
}

private struct ThoughtBubbleView: View {
    let bubble: FloatingBubble
    let palette: AppPalette

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            AvatarView(avatar: bubble.message.user.avatar, name: bubble.message.user.name, size: 28)
                .shadow(color: Color.black.opacity(0.32), radius: 6, x: 0, y: 2)

            // Thought-bubble trailing dots
            HStack(alignment: .bottom, spacing: 3) {
                Circle()
                    .fill(Color.clear)
                    .frame(width: 6, height: 6)
                    .thoughtBubbleGlass(in: Circle())
                    .offset(y: -3)

                Circle()
                    .fill(Color.clear)
                    .frame(width: 9, height: 9)
                    .thoughtBubbleGlass(in: Circle())
                    .offset(y: -9)
            }

            // Rounded frosted thought bubble
            VStack(alignment: .leading, spacing: 2) {
                Text(bubble.message.user.name)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.secondary)

                Text(bubble.message.text)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.foreground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 9)
            .thoughtBubbleGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .frame(maxWidth: 330, alignment: .leading)
        }
    }
}

struct ChatDrawerView: View {
    @Bindable var store: RoomStore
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
            // Collapse / expand bar
            Button {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                    store.isChatExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: store.isChatExpanded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(palette.secondary)

                    Text("чат")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.foreground)

                    if !store.isChatExpanded && store.unreadCount > 0 {
                        Text("\(store.unreadCount)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(AppPalette.accentGradient))
                    }

                    Spacer()

                    if !store.isChatExpanded, let last = store.messages.last {
                        Text("\(last.user.name): \(last.text)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: 360, alignment: .trailing)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if store.isChatExpanded {
                Rectangle()
                    .fill(palette.divider)
                    .frame(height: 1)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if store.messages.isEmpty {
                                Text("пока тихо — напиши что-нибудь")
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.secondary)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .padding(.vertical, 32)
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
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                    .frame(height: 192)
                    .onChange(of: store.messages.count) { _, _ in
                        if let lastId = store.messages.last?.id {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                }

                // Input capsule bar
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
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, 10)
            }
        }
        .background(palette.background)
    }

    private func sendDraft() {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        store.sendChatMessage(text)
        draftText = ""
    }
}

struct FullscreenChatOverlayView: View {
    @Bindable var store: RoomStore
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
            HStack(spacing: 6) {
                Text("чат")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.foreground)

                Spacer()

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        store.fullscreenChatSide = store.fullscreenChatSide.toggled
                    }
                } label: {
                    Image(systemName: store.fullscreenChatSide == .leading ? "rectangle.righthalf.inset.filled" : "rectangle.lefthalf.inset.filled")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help(store.fullscreenChatSide == .leading ? "перенести чат вправо" : "перенести чат влево")

                Button {
                    NSApp.keyWindow?.toggleFullScreen(nil)
                } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help("развернуть обратно")

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        store.showFullscreenChatOverlay = false
                    }
                } label: {
                    Image(systemName: store.fullscreenChatSide == .leading ? "sidebar.left" : "sidebar.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("k", modifiers: .command)
                .help("задвинуть чат (⌘K)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Rectangle()
                .fill(palette.divider)
                .frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if store.messages.isEmpty {
                            Text("пока тихо — напиши что-нибудь")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 32)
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
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .onChange(of: store.messages.count) { _, _ in
                    if let lastId = store.messages.last?.id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastId, anchor: .bottom)
                        }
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
            .padding(10)
        }
        .frame(width: 340)
        .frame(maxHeight: .infinity)
        .background(palette.background)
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

    @State private var isHovered = false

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
                if isHovered {
                    quickReactionBar
                }
                bubbleColumn
            } else {
                AvatarView(avatar: message.user.avatar, name: message.user.name, size: 26)
                bubbleColumn
                if isHovered {
                    quickReactionBar
                }
                Spacer(minLength: 48)
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isHovered = hovering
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
