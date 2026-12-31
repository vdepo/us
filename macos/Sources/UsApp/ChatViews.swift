import AppKit
import SwiftUI

private let quickEmojis = ["🍿", "❤️", "😂", "🔥", "👍", "😮", "😢", "🎉", "👀", "🥰", "😭", "✨"]

struct CinemaToastOverlay: View {
    let toasts: [CinemaToast]
    var onOpenChat: (() -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(toasts) { toast in
                Group {
                    if toast.opensChatOnTap, let onOpenChat {
                        Button {
                            onOpenChat()
                        } label: {
                            CinemaToastRow(toast: toast, palette: palette)
                        }
                        .buttonStyle(.plain)
                        .help("открыть чат")
                        .allowsHitTesting(true)
                    } else {
                        CinemaToastRow(toast: toast, palette: palette)
                            .allowsHitTesting(false)
                    }
                }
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
    }
}

private struct CinemaToastRow: View {
    let toast: CinemaToast
    let palette: AppPalette

    private var toneColor: Color {
        switch toast.tone {
        case .neutral: return palette.secondary
        case .accent: return palette.accent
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
                        .font(toast.opensChatOnTap ? AppTypography.caption : AppTypography.monoMicro)
                        .foregroundStyle(toast.opensChatOnTap ? palette.foreground.opacity(0.86) : palette.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: toast.opensChatOnTap ? 240 : nil, alignment: .leading)
                        .padding(.horizontal, toast.opensChatOnTap ? 0 : 6)
                        .padding(.vertical, toast.opensChatOnTap ? 0 : 2)
                        .background {
                            if !toast.opensChatOnTap {
                                Capsule().fill(palette.hoverSurface)
                            }
                        }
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
        distanceFromBottom <= 60
    }
}

private struct ChatDaySection: Identifiable {
    let day: Date
    var items: [(index: Int, message: ChatMessage)]
    var id: Date { day }
}

private enum ChatMessageTextHelper {
    struct TextSegment: Identifiable, Equatable {
        let id: Int
        let text: String
        let isSpoiler: Bool
    }

    /// Returns 1...3 if the message consists purely of 1..3 emoji graphemes (and has no replyTo or spoiler syntax).
    static func bigEmojiCount(for message: ChatMessage) -> Int? {
        guard message.replyTo == nil, !message.text.contains("||") else { return nil }
        return emojiOnlyCount(for: message.text)
    }

    /// Fast-path spoiler parser: returns nil with 0 allocations if text contains no valid `||...||` pair.
    static func parseSpoilers(in text: String) -> [TextSegment]? {
        guard text.contains("||") else { return nil }
        var segments: [TextSegment] = []
        var cursor = text.startIndex
        var nextId = 0
        var hasSpoiler = false

        while cursor < text.endIndex {
            guard let openRange = text.range(of: "||", range: cursor..<text.endIndex) else {
                let tail = String(text[cursor..<text.endIndex])
                if !tail.isEmpty {
                    segments.append(TextSegment(id: nextId, text: tail, isSpoiler: false))
                }
                break
            }
            guard let closeRange = text.range(of: "||", range: openRange.upperBound..<text.endIndex) else {
                let tail = String(text[cursor..<text.endIndex])
                if !tail.isEmpty {
                    segments.append(TextSegment(id: nextId, text: tail, isSpoiler: false))
                }
                break
            }
            let inner = String(text[openRange.upperBound..<closeRange.lowerBound])
            if inner.isEmpty {
                let literal = String(text[cursor..<closeRange.upperBound])
                if !literal.isEmpty {
                    segments.append(TextSegment(id: nextId, text: literal, isSpoiler: false))
                    nextId += 1
                }
                cursor = closeRange.upperBound
                continue
            }
            if cursor < openRange.lowerBound {
                let before = String(text[cursor..<openRange.lowerBound])
                segments.append(TextSegment(id: nextId, text: before, isSpoiler: false))
                nextId += 1
            }
            segments.append(TextSegment(id: nextId, text: inner, isSpoiler: true))
            nextId += 1
            hasSpoiler = true
            cursor = closeRange.upperBound
        }

        return hasSpoiler ? segments : nil
    }

    static func plainTextWithoutSpoilers(_ text: String) -> String {
        guard let segments = parseSpoilers(in: text) else { return text }
        return segments.map(\.text).joined()
    }

    static func emojiOnlyCount(for text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var count = 0
        for ch in trimmed {
            if ch.isWhitespace { continue }
            guard isEmojiGrapheme(ch) else { return nil }
            count += 1
            if count > 3 { return nil }
        }
        return count > 0 ? count : nil
    }

    private static func isEmojiGrapheme(_ ch: Character) -> Bool {
        let scalars = ch.unicodeScalars
        guard !scalars.isEmpty else { return false }
        var hasEmoji = false
        for s in scalars {
            if s.value == 0x200D || s.value == 0xFE0F || s.value == 0x20E3 {
                continue
            }
            if s.properties.isEmojiPresentation || (s.properties.isEmoji && scalars.count > 1) {
                hasEmoji = true
            } else if s.properties.isEmoji && s.value >= 0x2300 {
                hasEmoji = true
            } else if s.properties.isEmojiModifier {
                continue
            } else {
                return false
            }
        }
        return hasEmoji
    }
}

private struct ChatBubbleShape: InsettableShape {
    let isOwn: Bool
    let isGroupedWithPrevious: Bool
    let isGroupedWithNext: Bool
    var insetAmount: CGFloat = 0

    static let tailWidth: CGFloat = 5.5

    func inset(by amount: CGFloat) -> ChatBubbleShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > Self.tailWidth + 6, r.height > 6 else {
            return Path(roundedRect: r, cornerRadius: 8)
        }

        let tailW = Self.tailWidth
        let minX = r.minX
        let maxX = r.maxX - tailW
        let minY = r.minY
        let maxY = r.maxY
        let bodyW = maxX - minX
        let bodyH = maxY - minY

        let mainR = min(15, bodyW * 0.5, bodyH * 0.5)
        let auxR = min(5, bodyW * 0.5, bodyH * 0.5)

        let tl = mainR
        let bl = mainR
        let tr = isGroupedWithPrevious ? auxR : mainR
        let hasTail = !isGroupedWithNext
        let br = hasTail ? 0 : auxR

        var p = Path()
        p.move(to: CGPoint(x: minX + tl, y: minY))
        p.addLine(to: CGPoint(x: maxX - tr, y: minY))
        p.addQuadCurve(to: CGPoint(x: maxX, y: minY + tr), control: CGPoint(x: maxX, y: minY))

        if hasTail {
            let tailStartY = max(minY + tr, maxY - 10)
            p.addLine(to: CGPoint(x: maxX, y: tailStartY))
            p.addCurve(
                to: CGPoint(x: r.maxX - 0.5, y: maxY - 0.8),
                control1: CGPoint(x: maxX, y: maxY - 3.6),
                control2: CGPoint(x: maxX + tailW * 0.55, y: maxY - 1.4)
            )
            p.addQuadCurve(
                to: CGPoint(x: r.maxX - 1.0, y: maxY),
                control: CGPoint(x: r.maxX, y: maxY)
            )
            let baseJoinX = max(minX + bl, maxX - 7)
            p.addCurve(
                to: CGPoint(x: baseJoinX, y: maxY),
                control1: CGPoint(x: maxX + tailW * 0.15, y: maxY),
                control2: CGPoint(x: maxX - 2.2, y: maxY)
            )
        } else {
            p.addLine(to: CGPoint(x: maxX, y: maxY - br))
            p.addQuadCurve(to: CGPoint(x: maxX - br, y: maxY), control: CGPoint(x: maxX, y: maxY))
        }

        p.addLine(to: CGPoint(x: minX + bl, y: maxY))
        p.addQuadCurve(to: CGPoint(x: minX, y: maxY - bl), control: CGPoint(x: minX, y: maxY))
        p.addLine(to: CGPoint(x: minX, y: minY + tl))
        p.addQuadCurve(to: CGPoint(x: minX + tl, y: minY), control: CGPoint(x: minX, y: minY))
        p.closeSubpath()

        if !isOwn {
            let flip = CGAffineTransform(translationX: r.minX + r.maxX, y: 0).scaledBy(x: -1, y: 1)
            return p.applying(flip)
        }
        return p
    }
}

/// Telegram-style bubble interior layout:
/// - Optional reply quote at the top stretched cleanly to the bubble's natural content width.
/// - Single-line text shares the row with trailing metadata; multi-line text uses full width
///   with metadata tucked flush bottom-right below it.
private struct ChatBubbleBodyLayout: Layout {
    let hasReply: Bool
    let quoteSpacing: CGFloat = 5
    let inlineMetaSpacing: CGFloat = 8
    let stackedMetaSpacing: CGFloat = 2

    struct Cache {
        var replyHeight: CGFloat = 0
        var textSize: CGSize = .zero
        var metaSize: CGSize = .zero
        var isMetaInline: Bool = true
        var contentWidth: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let maxW: CGFloat = if let w = proposal.width, w.isFinite, w > 0 { w } else { 260 }
        let replyView: LayoutSubview? = hasReply && subviews.count >= 3 ? subviews[0] : nil
        let textView: LayoutSubview? = hasReply
            ? (subviews.count >= 3 ? subviews[1] : subviews.first)
            : subviews.first
        let metaView: LayoutSubview? = subviews.count >= (hasReply ? 3 : 2) ? subviews.last : nil

        let metaSize = metaView?.sizeThatFits(.unspecified) ?? .zero

        var naturalReplyW: CGFloat = 0
        var replyH: CGFloat = 0
        if let replyView {
            let idealReply = replyView.sizeThatFits(.unspecified)
            naturalReplyW = min(idealReply.width, maxW)
            let measured = replyView.sizeThatFits(ProposedViewSize(width: naturalReplyW, height: nil))
            replyH = measured.height
        }

        let textIdeal = textView?.sizeThatFits(.unspecified) ?? .zero
        let isSingleLine = textIdeal.height <= 22
        let fitsInline = isSingleLine && (textIdeal.width + inlineMetaSpacing + metaSize.width <= maxW)

        let textSize: CGSize
        let bodyW: CGFloat
        let bodyH: CGFloat

        if fitsInline {
            textSize = textIdeal
            bodyW = textIdeal.width + inlineMetaSpacing + metaSize.width
            bodyH = max(textIdeal.height, metaSize.height)
        } else {
            let wrapped = textView?.sizeThatFits(ProposedViewSize(width: maxW, height: nil)) ?? .zero
            textSize = wrapped
            bodyW = max(wrapped.width, metaSize.width)
            bodyH = wrapped.height + stackedMetaSpacing + metaSize.height
        }

        let finalW = min(maxW, max(naturalReplyW, bodyW))
        let totalH = (replyView != nil ? replyH + quoteSpacing : 0) + bodyH

        cache = Cache(
            replyHeight: replyH,
            textSize: textSize,
            metaSize: metaSize,
            isMetaInline: fitsInline,
            contentWidth: finalW
        )
        return CGSize(width: finalW, height: totalH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let replyView: LayoutSubview? = hasReply && subviews.count >= 3 ? subviews[0] : nil
        let textView: LayoutSubview? = hasReply
            ? (subviews.count >= 3 ? subviews[1] : subviews.first)
            : subviews.first
        let metaView: LayoutSubview? = subviews.count >= (hasReply ? 3 : 2) ? subviews.last : nil

        var y = bounds.minY
        if let replyView {
            let replyMeasured = replyView.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            replyView.place(
                at: CGPoint(x: bounds.minX, y: y),
                proposal: ProposedViewSize(width: bounds.width, height: replyMeasured.height)
            )
            y += replyMeasured.height + quoteSpacing
        }

        if cache.isMetaInline {
            let rowH = max(cache.textSize.height, cache.metaSize.height)
            if let textView {
                textView.place(
                    at: CGPoint(x: bounds.minX, y: y + (rowH - cache.textSize.height) * 0.5),
                    proposal: ProposedViewSize(width: cache.textSize.width, height: cache.textSize.height)
                )
            }
            if let metaView {
                metaView.place(
                    at: CGPoint(x: bounds.maxX - cache.metaSize.width, y: y + rowH - cache.metaSize.height - 0.5),
                    proposal: ProposedViewSize(width: cache.metaSize.width, height: cache.metaSize.height)
                )
            }
        } else {
            if let textView {
                textView.place(
                    at: CGPoint(x: bounds.minX, y: y),
                    proposal: ProposedViewSize(width: bounds.width, height: cache.textSize.height)
                )
            }
            y += cache.textSize.height + stackedMetaSpacing
            if let metaView {
                metaView.place(
                    at: CGPoint(x: bounds.maxX - cache.metaSize.width, y: y),
                    proposal: ProposedViewSize(width: cache.metaSize.width, height: cache.metaSize.height)
                )
            }
        }
    }
}

@MainActor
private final class ChatScrollMemory {
    static let shared = ChatScrollMemory()

    var wasAtBottom: Bool = true
    var savedOffsetY: CGFloat? = nil
}

private struct ComposerBannerState: Equatable {
    let id: String
    let icon: String
    let title: String
    let preview: String
}

struct SideChatPanelView: View {
    private static let bottomAnchorID = "chat-bottom-anchor"
    private static let composerBannerAnimation: Animation = .spring(response: 0.28, dampingFraction: 0.86)
    private static let messageAppearAnimation: Animation = .spring(response: 0.30, dampingFraction: 0.86)

    @Bindable var store: RoomStore
    let isFullscreen: Bool
    var panelWidth: CGFloat? = nil
    @Environment(\.colorScheme) private var colorScheme
    @State private var highlightedMessageId: String? = nil
    @State private var highlightClearTask: Task<Void, Never>? = nil
    @State private var sendError: String? = nil
    @State private var emojiButtonAnchor = MessageBubbleAnchorBox()
    @State private var isNearBottom: Bool = ChatScrollMemory.shared.wasAtBottom
    @State private var unreadWhileScrolledUp: Int = 0
    @State private var lastHandledFocusRequestID: Int = 0
    @State private var lastObservedMessageCount: Int = 0
    @State private var scrollPosition: ScrollPosition = ScrollPosition(edge: .bottom)
    @State private var isRestoringScroll: Bool = false
    @FocusState private var isDraftFocused: Bool

    private var activeComposerBanner: ComposerBannerState? {
        if let editing = store.chatEditingMessage {
            return ComposerBannerState(
                id: "edit:\(editing.id)",
                icon: "pencil",
                title: "редактирование",
                preview: editing.text
            )
        }
        if let reply = store.chatReplyingTo {
            return ComposerBannerState(
                id: "reply:\(reply.id)",
                icon: "arrowshape.turn.up.left.fill",
                title: "ответ · \(reply.user.id == store.userId ? "ты" : reply.user.name)",
                preview: ChatMessageTextHelper.plainTextWithoutSpoilers(reply.text)
            )
        }
        return nil
    }

    private var shouldAnimateMessageInsertion: Bool {
        abs(store.messages.count - lastObservedMessageCount) <= 1
    }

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

    private var otherUsers: [UserProfile] {
        store.users.filter { $0.id != store.userId }
    }

    private var canSend: Bool {
        !store.chatDraftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var shouldShowIncomingSenderName: Bool {
        let otherMessageSenders = Set(store.messages.lazy.filter { $0.user.id != store.userId }.map(\.user.id))
        let otherOnlineUsers = Set(store.users.lazy.filter { $0.id != store.userId }.map(\.id))
        return otherMessageSenders.union(otherOnlineUsers).count > 1
    }

    private func isGroupedWithPrevious(at index: Int) -> Bool {
        guard index > 0 else { return false }
        let prev = store.messages[index - 1]
        let curr = store.messages[index]
        guard Calendar.current.isDate(prev.date, inSameDayAs: curr.date) else { return false }
        guard ChatMessageTextHelper.bigEmojiCount(for: prev) == nil,
              ChatMessageTextHelper.bigEmojiCount(for: curr) == nil else { return false }
        return prev.user.id == curr.user.id && curr.date.timeIntervalSince(prev.date) <= 300
    }

    private func isGroupedWithNext(at index: Int) -> Bool {
        guard index + 1 < store.messages.count else { return false }
        let curr = store.messages[index]
        let next = store.messages[index + 1]
        guard Calendar.current.isDate(curr.date, inSameDayAs: next.date) else { return false }
        guard ChatMessageTextHelper.bigEmojiCount(for: curr) == nil,
              ChatMessageTextHelper.bigEmojiCount(for: next) == nil else { return false }
        return curr.user.id == next.user.id && next.date.timeIntervalSince(curr.date) <= 300
    }

    private var daySections: [ChatDaySection] {
        let cal = Calendar.current
        var sections: [ChatDaySection] = []
        for (idx, msg) in store.messages.enumerated() {
            let day = cal.startOfDay(for: msg.date)
            if sections.last?.day == day {
                sections[sections.count - 1].items.append((index: idx, message: msg))
            } else {
                sections.append(ChatDaySection(day: day, items: [(index: idx, message: msg)]))
            }
        }
        return sections
    }

    private static let dayMonthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMMM"
        return f
    }()

    private static let dayMonthYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMMM yyyy"
        return f
    }()

    private func dateSectionLabel(for day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "сегодня" }
        if cal.isDateInYesterday(day) { return "вчера" }
        if cal.component(.year, from: day) == cal.component(.year, from: Date()) {
            return Self.dayMonthFormatter.string(from: day).lowercased()
        }
        return Self.dayMonthYearFormatter.string(from: day).lowercased()
    }

    private func dateHeaderPill(for day: Date) -> some View {
        let isMenuActive = ChatContextMenuState.shared.activeMessageId != nil
        return HStack(spacing: 0) {
            Spacer(minLength: 0)
            Text(dateSectionLabel(for: day))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(palette.datePillFg)
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(
                    Capsule()
                        .fill(palette.datePillBg)
                        .overlay(
                            Capsule()
                                .strokeBorder(palette.border.opacity(0.9), lineWidth: 0.6)
                        )
                )
                .shadow(color: Color.black.opacity(palette.isDark ? 0.24 : 0.06), radius: 4, y: 1.5)
                .fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .opacity(isMenuActive ? 0.42 : 1.0)
        .blur(radius: isMenuActive ? 1.5 : 0)
        .animation(.easeOut(duration: 0.16), value: isMenuActive)
        .allowsHitTesting(false)
        .zIndex(10)
    }

    var body: some View {
        chatPanelContent
            .tint(palette.accent)
            .frame(width: panelWidth ?? store.chatPanelWidth)
            .frame(maxHeight: .infinity)
            .onAppear {
                handlePendingChatFocus()
            }
            .onDisappear {
                ComposerEmojiPanelPresenter.shared.dismiss(animated: false)
            }
            .onChange(of: store.chatFocusRequestID) { _, _ in
                handlePendingChatFocus()
            }
            .modifier(
                ChatPanelContainerModifier(
                    isLiquidGlass: isLiquidGlass,
                    needsTrafficLightClearance: !isFullscreen,
                    palette: palette
                )
            )
    }

    private var chatPanelContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if otherUsers.count == 1, let partner = otherUsers.first {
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
                } else if otherUsers.count > 1 {
                    HStack(spacing: -7) {
                        ForEach(otherUsers.prefix(3)) { user in
                            AvatarView(avatar: user.avatar, name: user.name, size: 22)
                        }
                    }
                    VStack(alignment: .leading, spacing: 0.5) {
                        let shownNames = otherUsers.prefix(2).map(\.name).joined(separator: ", ")
                        let extra = otherUsers.count > 2 ? " +\(otherUsers.count - 2)" : ""
                        Text("\(shownNames)\(extra)")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.foreground)
                            .lineLimit(1)
                        Text("\(store.users.count) в комнате")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.secondary)
                    }
                } else {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accent)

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
            .padding(.top, (!isLiquidGlass && !isFullscreen) ? 38 : 12)
            .padding(.bottom, 10)

            Rectangle()
                .fill(palette.divider)
                .frame(height: 1)

            ScrollViewReader { proxy in
                let focusedMenuMessageId = ChatContextMenuState.shared.activeMessageId
                ScrollView {
                    LazyVStack(alignment: .center, spacing: 0, pinnedViews: [.sectionHeaders]) {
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
                            ForEach(daySections) { section in
                                Section {
                                    ForEach(section.items, id: \.message.id) { item in
                                        let idx = item.index
                                        let msg = item.message
                                        let isFirstInSection = idx == section.items.first?.index
                                        let groupedPrev = isGroupedWithPrevious(at: idx)
                                        let groupedNext = isGroupedWithNext(at: idx)
                                        let isOwn = msg.user.id == store.userId
                                        let isMenuFocused = focusedMenuMessageId == msg.id
                                        let isMenuDimmed = focusedMenuMessageId != nil && !isMenuFocused
                                        ChatMessageBubbleRow(
                                            message: msg,
                                            isOwn: isOwn,
                                            isGroupedWithPrevious: groupedPrev,
                                            isGroupedWithNext: groupedNext,
                                            showIncomingSenderName: shouldShowIncomingSenderName,
                                            messageStyle: store.chatMessageStyle,
                                            visualStyle: store.visualStyle,
                                            currentUserId: store.userId,
                                            quickReactionEmoji: store.chatQuickReactionEmoji,
                                            isHighlighted: highlightedMessageId == msg.id,
                                            isContextMenuFocused: isMenuFocused,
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
                                        .opacity(isMenuDimmed ? 0.42 : 1.0)
                                        .blur(radius: isMenuDimmed ? 1.8 : 0)
                                        .zIndex(isMenuFocused ? 5 : 0)
                                        .animation(.easeOut(duration: 0.16), value: focusedMenuMessageId)
                                        .padding(.top, isFirstInSection ? 4 : (groupedPrev ? 1.5 : 8))
                                        .transition(.asymmetric(
                                            insertion: .opacity
                                                .combined(with: .offset(y: 12))
                                                .combined(with: .scale(scale: 0.94, anchor: isOwn ? .bottomTrailing : .bottomLeading)),
                                            removal: .opacity
                                        ))
                                        .id(msg.id)
                                    }
                                } header: {
                                    dateHeaderPill(for: section.day)
                                }
                            }
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(Self.bottomAnchorID)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                    .animation(shouldAnimateMessageInsertion ? Self.messageAppearAnimation : nil, value: store.messages.last?.id)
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
                .overlay(alignment: .bottomTrailing) {
                    if !isNearBottom {
                        Button {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                                unreadWhileScrolledUp = 0
                            }
                            scrollToBottom(proxy: proxy, animated: true)
                        } label: {
                            ZStack(alignment: .top) {
                                Circle()
                                    .fill(palette.scrollToBottomBg)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(palette.border, lineWidth: 0.8)
                                    )
                                    .frame(width: 36, height: 36)
                                    .shadow(color: Color.black.opacity(palette.isDark ? 0.34 : 0.14), radius: 8, y: 3)
                                    .overlay {
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(palette.foreground.opacity(0.85))
                                            .offset(y: 1)
                                    }

                                if unreadWhileScrolledUp > 0 {
                                    Text(unreadWhileScrolledUp > 99 ? "99+" : "\(unreadWhileScrolledUp)")
                                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5.5)
                                        .frame(minWidth: 18, minHeight: 18)
                                        .background(Capsule().fill(palette.accentGradient))
                                        .shadow(color: palette.accent.opacity(0.35), radius: 4, y: 1.5)
                                        .offset(y: -10)
                                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                                }
                            }
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 14)
                        .padding(.bottom, 12)
                        .help("к последним сообщениям")
                        .transition(.opacity.combined(with: .scale(scale: 0.82)).combined(with: .offset(y: 8)))
                    }
                }
                .animation(.spring(response: 0.26, dampingFraction: 0.84), value: isNearBottom)
                .animation(.spring(response: 0.24, dampingFraction: 0.78), value: unreadWhileScrolledUp)
                .onAppear {
                    lastObservedMessageCount = store.messages.count
                    restoreScrollPosition(proxy: proxy)
                }
                .onChange(of: store.messages.last?.id) { oldId, newId in
                    let isBulkLoad = (oldId == nil && store.messages.count > 1)
                        || (store.messages.count - lastObservedMessageCount > 1)
                    lastObservedMessageCount = store.messages.count
                    guard newId != nil else { return }
                    if isBulkLoad {
                        if isNearBottom {
                            unreadWhileScrolledUp = 0
                            scrollToBottom(proxy: proxy, animated: false)
                            markVisibleMessagesRead()
                        }
                        return
                    }
                    let isOwnLast = store.messages.last?.user.id == store.userId
                    if isNearBottom || isOwnLast {
                        unreadWhileScrolledUp = 0
                        scrollToBottom(proxy: proxy, animated: true)
                        markVisibleMessagesRead()
                    } else {
                        unreadWhileScrolledUp += 1
                    }
                }
                .onChange(of: activeComposerBanner != nil) { _, _ in
                    if isNearBottom {
                        scrollToBottom(proxy: proxy, animated: true)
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
                .scrollClipDisabled(false)
            }
            .clipped()

            if let statusMessage = sendError ?? (store.connectionState != .connected ? "нет связи (\(store.connectionState.label))" : nil) {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                    Text(statusMessage)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(AppPalette.warning)
                .padding(.horizontal, 14)
                .padding(.top, 6)
            }

            VStack(spacing: 0) {
                if let banner = activeComposerBanner {
                    composerBanner(banner)
                        .transition(
                            .asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .move(edge: .bottom).combined(with: .opacity)
                            )
                        )
                }
            }
            .frame(maxWidth: .infinity)
            .clipped()
            .zIndex(0)
            .animation(Self.composerBannerAnimation, value: activeComposerBanner != nil)

            HStack(alignment: .bottom, spacing: 8) {
                Button {
                    if let anchorView = emojiButtonAnchor.view {
                        ComposerEmojiPanelPresenter.shared.toggle(
                            anchorView: anchorView,
                            colorScheme: colorScheme
                        ) { emoji in
                            store.chatDraftText += emoji
                        }
                    }
                } label: {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 15))
                        .foregroundStyle(ComposerEmojiPanelState.shared.isPresented ? palette.accent : palette.secondary)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle()
                                .fill(ComposerEmojiPanelState.shared.isPresented ? palette.accent.opacity(0.14) : Color.clear)
                        )
                        .background(MessageBubbleAnchorView(box: emojiButtonAnchor))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("эмодзи")

                TextField(
                    store.chatEditingMessage != nil ? "изменить сообщение..." : "написать сообщение...",
                    text: $store.chatDraftText,
                    axis: .vertical
                )
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.foreground)
                    .lineLimit(1...5)
                    .padding(.vertical, 4)
                    .focused($isDraftFocused)
                    .onSubmit {
                        sendDraft()
                    }
                    .onKeyPress(.upArrow, phases: .down) { _ in
                        guard store.chatDraftText.isEmpty, store.chatEditingMessage == nil else {
                            return .ignored
                        }
                        if let lastOwn = store.messages.last(where: { $0.user.id == store.userId }) {
                            startEditing(lastOwn)
                            return .handled
                        }
                        return .ignored
                    }
                    .onKeyPress(.escape) {
                        guard store.hasActiveChatComposerMode else {
                            return .ignored
                        }
                        cancelComposerMode()
                        return .handled
                    }

                Button {
                    sendDraft()
                } label: {
                    Image(systemName: store.chatEditingMessage != nil ? "checkmark" : "arrow.up")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(canSend ? Color.white : palette.secondary.opacity(0.65))
                        .frame(width: 26, height: 26)
                        .background {
                            if canSend {
                                Circle()
                                    .fill(palette.accentGradient)
                            } else {
                                Circle()
                                    .fill(palette.surfaceMuted)
                            }
                        }
                        .shadow(color: canSend ? palette.accent.opacity(0.32) : .clear, radius: 5, y: 2)
                        .scaleEffect(canSend ? 1.0 : 0.92)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: canSend)
                .animation(.spring(response: 0.22, dampingFraction: 0.82), value: store.chatEditingMessage != nil)
            }
            .padding(.leading, 8)
            .padding(.trailing, 5)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.composerBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                isDraftFocused ? palette.accent.opacity(0.42) : palette.composerBorder,
                                lineWidth: 0.8
                            )
                    )
            )
            .shadow(color: Color.black.opacity(palette.isDark ? 0.28 : 0.06), radius: 8, y: 2)
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .padding(.top, activeComposerBanner != nil ? 6 : 10)
            .zIndex(1)
            .animation(Self.composerBannerAnimation, value: activeComposerBanner != nil)
            .onChange(of: store.connectionState) { _, state in
                if state == .connected {
                    sendError = nil
                    markVisibleMessagesRead()
                }
            }
        }
    }

    private func composerBanner(_ banner: ComposerBannerState) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(palette.accent)
                .frame(width: 2.5, height: 28)

            Image(systemName: banner.icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.accent)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(banner.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)
                Text(banner.preview)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            }
            .id(banner.id)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.16), value: banner.id)

            Spacer(minLength: 4)

            Button {
                cancelComposerMode()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(palette.surfaceMuted.opacity(0.6)))
                    .subtleHoverBackground(cornerRadius: 11)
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
            withAnimation(Self.messageAppearAnimation) {
                scrollPosition.scrollTo(edge: .bottom)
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
        withAnimation(Self.composerBannerAnimation) {
            store.chatEditingMessage = nil
            store.chatReplyingTo = message
        }
        focusDraft()
    }

    private func startEditing(_ message: ChatMessage) {
        withAnimation(Self.composerBannerAnimation) {
            store.chatReplyingTo = nil
            store.chatEditingMessage = message
            store.chatDraftText = message.text
        }
        focusDraft(moveCursorToEnd: true)
    }

    private func cancelComposerMode() {
        withAnimation(Self.composerBannerAnimation) {
            store.cancelChatComposerMode()
            sendError = nil
        }
        focusDraft()
    }

    private func focusDraft(moveCursorToEnd: Bool = false) {
        DispatchQueue.main.async {
            isDraftFocused = true
            if moveCursorToEnd {
                DispatchQueue.main.async {
                    if let textView = NSApp.keyWindow?.firstResponder as? NSTextView {
                        let length = (textView.string as NSString).length
                        textView.setSelectedRange(NSRange(location: length, length: 0))
                    }
                }
            }
        }
    }

    private func jumpToMessage(id: String, proxy: ScrollViewProxy) {
        guard store.messages.contains(where: { $0.id == id }) else { return }
        withAnimation(.easeInOut(duration: 0.30)) {
            proxy.scrollTo(id, anchor: .center)
        }
        withAnimation(.easeOut(duration: 0.20)) {
            highlightedMessageId = id
        }
        highlightClearTask?.cancel()
        highlightClearTask = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.32)) {
                    if highlightedMessageId == id {
                        highlightedMessageId = nil
                    }
                }
            }
        }
    }

    private func sendDraft() {
        let text = store.chatDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let editing = store.chatEditingMessage {
            if text == editing.text {
                withAnimation(Self.composerBannerAnimation) {
                    store.chatEditingMessage = nil
                    sendError = nil
                    store.chatDraftText = ""
                }
                focusDraft()
                return
            }
            guard store.editChatMessage(messageId: editing.id, text: text) else {
                sendError = "нет связи — изменение не сохранено"
                return
            }
            withAnimation(Self.composerBannerAnimation) {
                store.chatEditingMessage = nil
                sendError = nil
                store.chatDraftText = ""
            }
            focusDraft()
            return
        }
        guard store.sendChatMessage(text, replyToId: store.chatReplyingTo?.id) else {
            sendError = "нет связи — сообщение не отправлено"
            return
        }
        withAnimation(Self.composerBannerAnimation) {
            store.chatReplyingTo = nil
            sendError = nil
            store.chatDraftText = ""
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
    var maxWidth: CGFloat = RoomStore.maxChatWidth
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
                    .fill(palette.accent.opacity(isResizing ? 0.8 : 0.45))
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
                maxWidth: maxWidth,
                currentWidth: { min(store.chatPanelWidth, maxWidth) },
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
    let maxWidth: CGFloat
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
        view.maxWidth = maxWidth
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
    var maxWidth: CGFloat = RoomStore.maxChatWidth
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
        let effectiveMax = max(RoomStore.minChatWidth, min(RoomStore.maxChatWidth, maxWidth))
        let clamped = min(max(dragStartWidth + delta, RoomStore.minChatWidth), effectiveMax)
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
    let needsTrafficLightClearance: Bool
    let palette: AppPalette

    func body(content: Content) -> some View {
        if isLiquidGlass {
            content
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .adaptiveGlass(cornerRadius: 18, prominent: true)
                .padding(.top, needsTrafficLightClearance ? 40 : 10)
                .padding(.bottom, 10)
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
    let showIncomingSenderName: Bool
    let messageStyle: ChatMessageStyle
    let visualStyle: VisualStyle
    let currentUserId: String
    let quickReactionEmoji: String
    let isHighlighted: Bool
    let isContextMenuFocused: Bool
    let palette: AppPalette
    let onToggleReaction: (String) -> Void
    let onReply: () -> Void
    let onEdit: () -> Void
    let onJumpToReply: (String) -> Void

    @State private var bubbleAnchorBox = MessageBubbleAnchorBox()

    @State private var isRowHovered = false
    @State private var isReplyHovered = false
    @State private var swipeOffsetX: CGFloat = 0
    @State private var swipeProgress: CGFloat = 0
    @State private var swipeThresholdReached: Bool = false
    @State private var forcePressProgress: CGFloat = 0
    @State private var reactionBurstEmoji: String = ""
    @State private var reactionBurstID: Int = 0
    @State private var showReactionBurst: Bool = false
    @State private var reactionBurstTask: Task<Void, Never>? = nil
    @State private var reactionBubbleBounce: Bool = false
    @State private var singleEmojiAppeared: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var bigEmojiCount: Int? {
        ChatMessageTextHelper.bigEmojiCount(for: message)
    }

    private var sortedReactions: [(emoji: String, users: [String])] {
        message.reactions
            .filter { !$0.value.isEmpty }
            .sorted { $0.key < $1.key }
            .map { (emoji: $0.key, users: $0.value) }
    }

    private var myReactions: Set<String> {
        Set(message.reactions.compactMap { emoji, users in
            users.contains(currentUserId) ? emoji : nil
        })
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

    private var bubbleShape: ChatBubbleShape {
        ChatBubbleShape(
            isOwn: isOwn,
            isGroupedWithPrevious: isGroupedWithPrevious,
            isGroupedWithNext: isGroupedWithNext
        )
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

    private func triggerReactionFeedback(emoji: String?, added: Bool) {
        reactionBurstTask?.cancel()
        withAnimation(.spring(response: 0.22, dampingFraction: 0.58)) {
            reactionBubbleBounce = true
            if added, let emoji {
                reactionBurstEmoji = emoji
                reactionBurstID += 1
                showReactionBurst = true
            }
        }
        reactionBurstTask = Task {
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.66)) {
                    reactionBubbleBounce = false
                }
            }
            if added {
                try? await Task.sleep(for: .milliseconds(260))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.18)) {
                        showReactionBurst = false
                    }
                }
            }
        }
    }

    private var ownBubbleFill: LinearGradient {
        palette.ownBubbleGradient
    }

    private var ownBubbleStroke: Color {
        palette.ownBubbleBorder
    }

    private var otherBubbleFill: Color {
        palette.otherBubble
    }

    private var otherBubbleStroke: Color {
        palette.otherBubbleBorder
    }

    private var reactionBurstOverlay: some View {
        Group {
            if showReactionBurst {
                Text(reactionBurstEmoji)
                    .font(.system(size: 18))
                    .padding(4)
                    .background(Circle().fill(palette.surface.opacity(0.95)))
                    .overlay(Circle().strokeBorder(palette.border, lineWidth: 0.6))
                    .shadow(color: Color.black.opacity(palette.isDark ? 0.28 : 0.14), radius: 6, y: 2)
                    .offset(x: isOwn ? -6 : 6, y: -6)
                    .id(reactionBurstID)
                    .transition(
                        .scale(scale: 0.45)
                            .combined(with: .opacity)
                            .combined(with: .offset(y: -8))
                    )
                    .allowsHitTesting(false)
            }
        }
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            ZStack {
                Circle()
                    .fill(
                        swipeThresholdReached
                            ? AnyShapeStyle(palette.accentGradient)
                            : AnyShapeStyle(palette.isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.09))
                    )
                Image(systemName: "arrowshape.turn.up.left.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(swipeThresholdReached ? Color.white : palette.foreground.opacity(0.85))
            }
            .frame(width: 28, height: 28)
            .scaleEffect(
                swipeThresholdReached
                    ? 1.12
                    : (0.45 + 0.55 * swipeProgress)
            )
            .opacity(swipeProgress > 0.01 ? Double(min(1, swipeProgress * 1.15)) : 0)
            .offset(x: 12 * (1 - swipeProgress))
            .padding(.trailing, 4)
            .animation(.spring(response: 0.24, dampingFraction: 0.52), value: swipeThresholdReached)
            .allowsHitTesting(false)

            Group {
                if messageStyle == .plain {
                    plainRow
                        .offset(x: swipeOffsetX)
                } else {
                    bubbleRow
                }
            }
            .scaleEffect(
                isContextMenuFocused
                    ? 1.015
                    : (reactionBubbleBounce ? 1.03 : (1.0 - 0.025 * forcePressProgress)),
                anchor: isOwn ? .trailing : .leading
            )
            .shadow(
                color: isContextMenuFocused ? Color.black.opacity(palette.isDark ? 0.34 : 0.14) : .clear,
                radius: isContextMenuFocused ? 12 : 0,
                y: isContextMenuFocused ? 4 : 0
            )
            .animation(.interactiveSpring(response: 0.16, dampingFraction: 0.82), value: forcePressProgress)
            .animation(.spring(response: 0.26, dampingFraction: 0.62), value: reactionBubbleBounce)
            .animation(.spring(response: 0.22, dampingFraction: 0.80), value: isContextMenuFocused)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
        .padding(.vertical, 0.5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    isHighlighted
                        ? palette.accent.opacity(palette.isDark ? 0.28 : 0.18)
                        : Color.clear
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            isHighlighted ? palette.accent.opacity(palette.isDark ? 0.45 : 0.35) : Color.clear,
                            lineWidth: 1
                        )
                )
        )
        .padding(.horizontal, -4)
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.28), value: isHighlighted)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isGroupedWithNext)
        .onChange(of: myReactions) { oldValue, newValue in
            let added = newValue.subtracting(oldValue)
            if let emoji = added.first {
                triggerReactionFeedback(emoji: emoji, added: true)
            } else if !oldValue.subtracting(newValue).isEmpty {
                triggerReactionFeedback(emoji: nil, added: false)
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isRowHovered = hovering
            }
        }
        .onDisappear {
            reactionBurstTask?.cancel()
            reactionBurstTask = nil
        }
        .onMessageRightClick(
            bubbleAnchor: bubbleAnchorBox,
            onForceTouch: {
                handleForceTouchReaction()
            },
            onForceTouchProgress: { progress in
                forcePressProgress = progress
            },
            onSwipeReplyChanged: { offsetX, progress, reached in
                swipeOffsetX = offsetX
                swipeProgress = progress
                swipeThresholdReached = reached
            },
            onSwipeReplyEnded: { shouldTrigger in
                withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                    swipeOffsetX = 0
                    swipeProgress = 0
                    swipeThresholdReached = false
                }
                if shouldTrigger {
                    onReply()
                }
            }
        ) { anchorRect, window in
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
                        NSPasteboard.general.setString(
                            ChatMessageTextHelper.plainTextWithoutSpoilers(message.text),
                            forType: .string
                        )
                    }
                ),
                anchorRect: anchorRect,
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
                        .foregroundStyle(isOwn ? palette.accent : palette.foreground.opacity(0.92))
                    if !isOwn {
                        Circle()
                            .fill(AppPalette.success.opacity(0.85))
                            .frame(width: 5, height: 5)
                    }
                }
                .padding(.bottom, 1)
            }

            if let count = bigEmojiCount {
                bigEmojiView(count: count, alignment: .leading)
                    .padding(.vertical, 2)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    if let reply = message.replyTo {
                        replyQuoteView(reply, insideOwnBubble: false, expandWidth: false)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        ChatMessageContentText(
                            text: message.text,
                            foreground: palette.foreground.opacity(isOwn ? 0.88 : 0.96),
                            insideOwnBubble: false,
                            palette: palette
                        )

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
                .background(MessageBubbleAnchorView(box: bubbleAnchorBox))
                .overlay(alignment: .bottomTrailing) {
                    reactionBurstOverlay
                }
                .padding(.horizontal, -8)
            }

            reactionsRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bubbleRow: some View {
        VStack(alignment: isOwn ? .trailing : .leading, spacing: 2) {
            HStack(alignment: .bottom, spacing: 2) {
                if isOwn {
                    Spacer(minLength: 42)
                    bubbleColumn
                        .offset(x: swipeOffsetX)
                } else {
                    if isGroupedWithNext {
                        Color.clear.frame(width: 24, height: 1)
                    } else {
                        AvatarView(avatar: message.user.avatar, name: message.user.name, size: 24)
                    }
                    bubbleColumn
                        .offset(x: swipeOffsetX)
                    Spacer(minLength: 42)
                }
            }

            if !sortedReactions.isEmpty {
                reactionsRow
                    .padding(.leading, isOwn ? 0 : 24 + 2 + ChatBubbleShape.tailWidth)
                    .padding(.trailing, isOwn ? ChatBubbleShape.tailWidth : 0)
                    .offset(x: swipeOffsetX)
            }
        }
        .frame(maxWidth: .infinity, alignment: isOwn ? .trailing : .leading)
    }

    private var bubbleColumn: some View {
        VStack(alignment: isOwn ? .trailing : .leading, spacing: 2) {
            if !isOwn && showIncomingSenderName && !isGroupedWithPrevious {
                Text(message.user.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .padding(.leading, 10 + ChatBubbleShape.tailWidth)
                    .padding(.bottom, 1)
            }

            if let count = bigEmojiCount {
                bigEmojiView(count: count, alignment: isOwn ? .trailing : .leading)
                    .overlay(alignment: isOwn ? .bottomLeading : .bottomTrailing) {
                        reactionBurstOverlay
                    }
            } else {
                ChatBubbleBodyLayout(hasReply: message.replyTo != nil) {
                    if let reply = message.replyTo {
                        replyQuoteView(reply, insideOwnBubble: isOwn, expandWidth: true)
                    }

                    ChatMessageContentText(
                        text: message.text,
                        foreground: isOwn ? palette.ownBubbleFg : palette.foreground,
                        insideOwnBubble: isOwn,
                        palette: palette
                    )

                    metaRow(insideOwnBubble: isOwn)
                }
                .padding(.leading, isOwn ? 10.5 : 10.5 + ChatBubbleShape.tailWidth)
                .padding(.trailing, isOwn ? 10.5 + ChatBubbleShape.tailWidth : 10.5)
                .padding(.vertical, 6.5)
                .background {
                    ZStack {
                        if isOwn {
                            bubbleShape
                                .fill(ownBubbleFill)
                                .overlay(
                                    bubbleShape.strokeBorder(ownBubbleStroke, lineWidth: 0.6)
                                )
                                .shadow(
                                    color: palette.ownBubbleShadow,
                                    radius: 3,
                                    y: 1
                                )
                        } else {
                            bubbleShape
                                .fill(otherBubbleFill)
                                .overlay(
                                    bubbleShape.strokeBorder(otherBubbleStroke, lineWidth: 0.6)
                                )
                                .shadow(
                                    color: palette.isDark ? .clear : Color.black.opacity(0.045),
                                    radius: 2.5,
                                    y: 1
                                )
                        }
                        MessageBubbleAnchorView(box: bubbleAnchorBox)
                    }
                }
                .overlay(alignment: isOwn ? .bottomLeading : .bottomTrailing) {
                    reactionBurstOverlay
                }
                .animation(.easeInOut(duration: 0.18), value: message.text)
            }
        }
    }

    private func bigEmojiView(count: Int, alignment: HorizontalAlignment) -> some View {
        let trimmed = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let fontSize: CGFloat = count == 1 ? 48 : 32
        return VStack(alignment: alignment, spacing: 3) {
            Text(trimmed)
                .font(.system(size: fontSize))
                .tracking(count > 1 ? 3 : 0)
                .scaleEffect(count == 1 ? (singleEmojiAppeared ? 1.0 : 0.88) : 1.0)
                .onAppear {
                    if count == 1 && !singleEmojiAppeared {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.66)) {
                            singleEmojiAppeared = true
                        }
                    }
                }

            metaRow(insideOwnBubble: false)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(
                    Capsule()
                        .fill(palette.isDark ? Color(hex: 0x1A1D24).opacity(0.72) : Color.black.opacity(0.08))
                )
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(MessageBubbleAnchorView(box: bubbleAnchorBox))
    }

    private func replyQuoteView(_ reply: ChatReplyPreview, insideOwnBubble: Bool, expandWidth: Bool) -> some View {
        let cleanReplyText = ChatMessageTextHelper.plainTextWithoutSpoilers(reply.text)
        return Button {
            onJumpToReply(reply.id)
        } label: {
            VStack(alignment: .leading, spacing: 1.5) {
                Text(reply.author)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(insideOwnBubble ? Color.white.opacity(0.96) : palette.accent)
                    .lineLimit(1)
                Text(cleanReplyText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(
                        insideOwnBubble
                            ? Color.white.opacity(0.84)
                            : palette.foreground.opacity(0.74)
                    )
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: expandWidth ? .infinity : nil, alignment: .leading)
            .padding(.leading, 9)
            .padding(.trailing, 8)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        insideOwnBubble
                            ? Color.white.opacity(isReplyHovered ? 0.22 : 0.14)
                            : palette.accent.opacity(isReplyHovered ? 0.16 : 0.09)
                    )
            )
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(insideOwnBubble ? Color.white.opacity(0.90) : palette.accent)
                    .frame(width: 2.5)
                    .padding(.vertical, 3)
                    .padding(.leading, 3)
            }
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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
                Text("ред.")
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
            palette.ownBubbleReadReceipt(isRead: isReadByOthers)
        } else {
            isReadByOthers ? palette.accent : palette.secondary.opacity(0.75)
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
                                .foregroundStyle(reacted ? palette.accent : palette.secondary)
                                .contentTransition(.numericText())
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(reacted ? palette.accent.opacity(0.2) : palette.surfaceMuted)
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(reacted ? palette.accent.opacity(0.55) : palette.border, lineWidth: 0.75)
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

private struct ChatMessageContentText: View {
    let text: String
    let foreground: Color
    let insideOwnBubble: Bool
    let palette: AppPalette

    @State private var revealedIDs: Set<Int> = []

    var body: some View {
        if let segments = ChatMessageTextHelper.parseSpoilers(in: text) {
            if segments.count == 1, let only = segments.first {
                SpoilerSpanView(
                    text: only.text,
                    foreground: foreground,
                    insideOwnBubble: insideOwnBubble,
                    palette: palette,
                    isRevealed: revealedIDs.contains(only.id)
                ) {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                        _ = revealedIDs.insert(only.id)
                    }
                }
            } else {
                InlineSpoilerFlowLayout(spacing: 0, lineSpacing: 2) {
                    ForEach(segments) { seg in
                        if seg.isSpoiler {
                            SpoilerSpanView(
                                text: seg.text,
                                foreground: foreground,
                                insideOwnBubble: insideOwnBubble,
                                palette: palette,
                                isRevealed: revealedIDs.contains(seg.id)
                            ) {
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                                    _ = revealedIDs.insert(seg.id)
                                }
                            }
                        } else {
                            Text(seg.text)
                                .font(.system(size: 13))
                                .lineSpacing(1.5)
                                .foregroundStyle(foreground)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(text)
                .font(.system(size: 13))
                .lineSpacing(1.5)
                .foregroundStyle(foreground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SpoilerSpanView: View {
    let text: String
    let foreground: Color
    let insideOwnBubble: Bool
    let palette: AppPalette
    let isRevealed: Bool
    let onReveal: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shimmerPhase: Bool = false

    var body: some View {
        ZStack {
            Text(text)
                .font(.system(size: 13))
                .lineSpacing(1.5)
                .foregroundStyle(foreground)
                .blur(radius: isRevealed ? 0 : 5.5)
                .opacity(isRevealed ? 1.0 : 0.62)
                .fixedSize(horizontal: false, vertical: true)

            if !isRevealed {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(
                        insideOwnBubble
                            ? Color.white.opacity(0.20)
                            : (palette.isDark ? Color.white.opacity(0.13) : Color.black.opacity(0.10))
                    )
                    .overlay {
                        Canvas { ctx, size in
                            let step: CGFloat = 7
                            let dotColor = insideOwnBubble
                                ? Color.white.opacity(0.70)
                                : (palette.isDark ? Color.white.opacity(0.55) : Color.black.opacity(0.42))
                            var y: CGFloat = 3
                            var row = 0
                            while y < size.height - 2 {
                                var x: CGFloat = (row % 2 == 0) ? 3 : 6.5
                                while x < size.width - 2 {
                                    let r: CGFloat = ((Int(x + y) % 3) == 0) ? 1.5 : 1.0
                                    ctx.fill(
                                        Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)),
                                        with: .color(dotColor)
                                    )
                                    x += step
                                }
                                y += step
                                row += 1
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .opacity(reduceMotion ? 0.85 : (shimmerPhase ? 0.96 : 0.60))
                    .transition(.scale(scale: 1.14).combined(with: .opacity))
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                            shimmerPhase = true
                        }
                    }
            }
        }
        .padding(.horizontal, isRevealed ? 0 : 2)
        .contentShape(Rectangle())
        .onTapGesture {
            if !isRevealed {
                onReveal()
            }
        }
        .help(isRevealed ? "" : "нажми, чтобы раскрыть спойлер")
    }
}

private struct InlineSpoilerFlowLayout: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if x > 0 && x + size.width > maxWidth {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            totalWidth = max(totalWidth, x - spacing)
        }
        return CGSize(width: min(totalWidth, maxWidth), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += lineHeight + lineSpacing
                x = bounds.minX
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height)
            )
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
