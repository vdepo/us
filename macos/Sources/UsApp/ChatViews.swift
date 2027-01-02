import AppKit
import QuartzCore
import SwiftUI

private let quickEmojis = ["🍿", "❤️", "😂", "🔥", "👍", "😮", "😢", "🎉", "👀", "🥰", "😭", "✨"]

struct CinemaToastOverlay: View {
    let toasts: [CinemaToast]
    var onOpenChat: (() -> Void)? = nil
    var onQuickReact: ((String, String) -> Void)? = nil
    var onQuickReply: ((String) -> Void)? = nil
    var onHoverChange: ((UUID, Bool) -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme, contrast: colorSchemeContrast)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(toasts) { toast in
                CinemaToastRow(
                    toast: toast,
                    palette: palette,
                    onOpenChat: toast.opensChatOnTap ? onOpenChat : nil,
                    onQuickReact: onQuickReact,
                    onQuickReply: onQuickReply,
                    onHoverChange: { hovering in
                        onHoverChange?(toast.id, hovering)
                    }
                )
                .allowsHitTesting(toast.opensChatOnTap)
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
    var onOpenChat: (() -> Void)? = nil
    var onQuickReact: ((String, String) -> Void)? = nil
    var onQuickReply: ((String) -> Void)? = nil
    var onHoverChange: ((Bool) -> Void)? = nil

    @State private var isHovered: Bool = false
    @State private var sentEmoji: String? = nil

    private let quickToastEmojis = ["❤️", "😂", "🔥"]

    private var toneColor: Color {
        switch toast.tone {
        case .neutral: return palette.secondary
        case .accent: return palette.accent
        case .success: return AppPalette.success
        case .warning: return AppPalette.warning
        }
    }

    private var supportsQuickActions: Bool {
        toast.opensChatOnTap && toast.messageId != nil && (onQuickReact != nil || onQuickReply != nil)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                onOpenChat?()
            } label: {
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
                                .frame(maxWidth: toast.opensChatOnTap ? 220 : nil, alignment: .leading)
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
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(onOpenChat == nil)
            .help(onOpenChat != nil ? "открыть чат" : "")

            if supportsQuickActions, isHovered, let msgId = toast.messageId {
                HStack(spacing: 3) {
                    Rectangle()
                        .fill(palette.divider)
                        .frame(width: 1, height: 14)
                        .padding(.horizontal, 2)

                    if let onQuickReact {
                        ForEach(quickToastEmojis, id: \.self) { emoji in
                            Button {
                                sentEmoji = emoji
                                onQuickReact(msgId, emoji)
                            } label: {
                                Text(emoji)
                                    .font(.system(size: 12))
                                    .frame(width: 22, height: 22)
                                    .background(
                                        Circle()
                                            .fill(sentEmoji == emoji ? palette.accentSoft : Color.clear)
                                    )
                                    .subtleHoverBackground(cornerRadius: 11)
                            }
                            .buttonStyle(.plain)
                            .help("реакция \(emoji)")
                        }
                    }

                    if let onQuickReply {
                        Button {
                            onQuickReply(msgId)
                        } label: {
                            Image(systemName: "arrowshape.turn.up.left.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .frame(width: 22, height: 22)
                                .subtleHoverBackground(cornerRadius: 11)
                        }
                        .buttonStyle(.plain)
                        .help("ответить в чат")
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, (supportsQuickActions && isHovered) ? 8 : 12)
        .padding(.vertical, 7)
        .cinemaToastGlass(in: Capsule())
        .animation(.spring(response: 0.22, dampingFraction: 0.82), value: isHovered)
        .onHover { hovering in
            guard toast.opensChatOnTap else { return }
            isHovered = hovering
            onHoverChange?(hovering)
        }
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
    var items: [(index: Int, renderId: String, message: ChatMessage, groupedPrev: Bool, groupedNext: Bool)]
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
    var lastScrollMetrics: ChatScrollMetrics = ChatScrollMetrics(offsetY: 0, contentHeight: 0, visibleHeight: 0, distanceFromBottom: 0)
    var suppressBottomCheckUntil: CFAbsoluteTime = 0
}

private struct ComposerBannerState: Equatable {
    let id: String
    let icon: String
    let title: String
    let preview: String
}

@MainActor
private final class ChatScrollViewBox {
    weak var scrollView: NSScrollView?

    var currentContentHeight: CGFloat {
        scrollView?.documentView?.frame.height ?? 0
    }

    @discardableResult
    func scrollToBottom(animated: Bool, duration: TimeInterval = 0.22) -> Bool {
        guard let scrollView, let docView = scrollView.documentView else { return false }
        let clipView = scrollView.contentView
        docView.layoutSubtreeIfNeeded()
        clipView.layoutSubtreeIfNeeded()

        let contentH = docView.frame.height
        let clipH = clipView.bounds.height
        let insets = clipView.contentInsets
        let targetY: CGFloat
        if docView.isFlipped {
            let minY = -insets.top
            targetY = max(minY, contentH - clipH + insets.bottom)
        } else {
            targetY = -insets.bottom
        }

        let targetPoint = NSPoint(x: clipView.bounds.origin.x, y: targetY)
        if abs(targetY - clipView.bounds.origin.y) < 0.5 {
            return true
        }

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = duration
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.20, 0.90, 0.25, 1.0)
                ctx.allowsImplicitAnimation = true
                clipView.animator().setBoundsOrigin(targetPoint)
            } completionHandler: { [weak scrollView] in
                Task { @MainActor in
                    guard let scrollView else { return }
                    scrollView.reflectScrolledClipView(scrollView.contentView)
                }
            }
        } else {
            clipView.setBoundsOrigin(targetPoint)
            scrollView.reflectScrolledClipView(clipView)
        }
        return true
    }

    func scrollToBottomAfterAppend(
        previousHeight: CGFloat,
        animated: Bool,
        duration: TimeInterval = 0.22,
        attempt: Int = 0,
        onStart: @escaping @MainActor (_ didNativeScroll: Bool) -> Void
    ) {
        if let scrollView, let docView = scrollView.documentView {
            docView.layoutSubtreeIfNeeded()
            let newH = docView.frame.height
            if previousHeight > 0, newH <= previousHeight + 0.5, attempt < 3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(8)) { [weak self] in
                    guard let self else {
                        onStart(false)
                        return
                    }
                    self.scrollToBottomAfterAppend(
                        previousHeight: previousHeight,
                        animated: animated,
                        duration: duration,
                        attempt: attempt + 1,
                        onStart: onStart
                    )
                }
                return
            }
        }
        let didScroll = scrollToBottom(animated: animated, duration: duration)
        onStart(didScroll)
    }
}

private struct OptionalBlurModifier: ViewModifier {
    let radius: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if radius > 0 {
            content.blur(radius: radius)
        } else {
            content
        }
    }
}

private struct OptionalShadowModifier: ViewModifier {
    let isActive: Bool
    let color: Color
    let radius: CGFloat
    let y: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if isActive {
            content.shadow(color: color, radius: radius, y: y)
        } else {
            content
        }
    }
}

private struct ChatTimecodeButton: View {
    let store: RoomStore
    let palette: AppPalette
    let onInsert: (String) -> Void

    @State private var isHovering = false

    var body: some View {
        let tc = store.formattedCurrentTimecode()
        Button {
            onInsert(tc)
        } label: {
            Image(systemName: "clock")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(isHovering ? palette.foreground : palette.secondary)
                .frame(width: 26, height: 26)
                .background(
                    Circle()
                        .fill(isHovering ? palette.surfaceMuted : Color.clear)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .help("вставить таймкод \(tc) (⌘T)")
        .accessibilityLabel("вставить текущий таймкод \(tc)")
    }
}

private struct ChatComposerInputBar: View {
    @Bindable var store: RoomStore
    let palette: AppPalette
    let colorScheme: ColorScheme
    let emojiButtonAnchor: MessageBubbleAnchorBox
    var isDraftFocused: FocusState<Bool>.Binding
    let onSend: () -> Void
    let onStartEditingLastOwn: () -> Void
    let onCancelComposerMode: () -> Void

    private var canSend: Bool {
        !store.chatDraftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var emojiShortcodeMatches: [(code: String, emoji: String)] {
        guard let token = activeEmojiShortcodeToken else { return [] }
        return ChatEmojiShortcodes.matches(for: token)
    }

    private var activeEmojiShortcodeToken: String? {
        let text = store.chatDraftText
        guard let colonIdx = text.lastIndex(of: ":") else { return nil }
        if colonIdx > text.startIndex {
            let prev = text[text.index(before: colonIdx)]
            if !prev.isWhitespace && !prev.isNewline { return nil }
        }
        let suffix = String(text[text.index(after: colonIdx)...])
        guard suffix.count >= 2, suffix.count <= 16,
              suffix.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else {
            return nil
        }
        return suffix.lowercased()
    }

    private func applyEmojiShortcode(_ emoji: String) {
        guard let colonIdx = store.chatDraftText.lastIndex(of: ":") else { return }
        store.chatDraftText.replaceSubrange(colonIdx..<store.chatDraftText.endIndex, with: emoji + " ")
    }

    var body: some View {
        VStack(spacing: 0) {
            if !emojiShortcodeMatches.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(emojiShortcodeMatches, id: \.code) { item in
                            Button {
                                applyEmojiShortcode(item.emoji)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(item.emoji)
                                        .font(.system(size: 14))
                                    Text(":\(item.code):")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(palette.secondary)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(palette.surfaceMuted)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            HStack(alignment: .bottom, spacing: 6) {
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
                .accessibilityLabel("выбрать эмодзи")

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
                    .focused(isDraftFocused)
                    .onChange(of: store.chatDraftText) { _, newValue in
                        if newValue.unicodeScalars.count > RoomStore.maxChatMessageRunes {
                            store.chatDraftText = RoomStore.truncateToMaxRunes(newValue)
                            return
                        }
                        if store.chatEditingMessage == nil {
                            let active = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            store.notifyLocalTyping(active: active)
                        }
                    }
                    .onSubmit {
                        onSend()
                    }
                    .onKeyPress(.upArrow, phases: .down) { _ in
                        guard store.chatDraftText.isEmpty, store.chatEditingMessage == nil else {
                            return .ignored
                        }
                        onStartEditingLastOwn()
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        guard store.hasActiveChatComposerMode else {
                            return .ignored
                        }
                        onCancelComposerMode()
                        return .handled
                    }

                if store.chatDraftText.unicodeScalars.count >= 850 {
                    Text("\(store.chatDraftText.unicodeScalars.count)/\(RoomStore.maxChatMessageRunes)")
                        .font(AppTypography.monoMicro)
                        .foregroundStyle(
                            store.chatDraftText.unicodeScalars.count >= RoomStore.maxChatMessageRunes
                                ? AppPalette.warning
                                : palette.secondary
                        )
                        .fixedSize()
                        .padding(.bottom, 5)
                }

                if store.hasActiveMedia {
                    ChatTimecodeButton(store: store, palette: palette) { tc in
                        if store.chatDraftText.isEmpty || store.chatDraftText.last?.isWhitespace == true {
                            store.chatDraftText += tc + " "
                        } else {
                            store.chatDraftText += " " + tc + " "
                        }
                        isDraftFocused.wrappedValue = true
                    }
                }

                Button {
                    onSend()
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
                .accessibilityLabel(store.chatEditingMessage != nil ? "сохранить правку" : "отправить сообщение")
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
                                isDraftFocused.wrappedValue ? palette.accent.opacity(0.42) : palette.composerBorder,
                                lineWidth: 0.8
                            )
                    )
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .padding(.top, store.hasActiveChatComposerMode ? 6 : 8)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(palette.divider.opacity(palette.isDark ? 0.65 : 0.8))
                .frame(height: 0.5)
        }
        .animation(.easeOut(duration: 0.14), value: emojiShortcodeMatches.count)
    }
}

private final class ChatScrollFinderNSView: NSView {
    weak var box: ChatScrollViewBox?

    private func captureScrollView() {
        if let sv = enclosingScrollView {
            box?.scrollView = sv
            return
        }
        var v: NSView? = superview
        while let cur = v {
            if let sv = cur as? NSScrollView {
                box?.scrollView = sv
                return
            }
            v = cur.superview
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        captureScrollView()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        captureScrollView()
    }
}

private struct ChatScrollViewFinder: NSViewRepresentable {
    let box: ChatScrollViewBox

    func makeNSView(context: Context) -> ChatScrollFinderNSView {
        let view = ChatScrollFinderNSView(frame: .zero)
        view.box = box
        return view
    }

    func updateNSView(_ nsView: ChatScrollFinderNSView, context: Context) {
        nsView.box = box
        if let sv = nsView.enclosingScrollView {
            box.scrollView = sv
        }
    }
}

struct SideChatPanelView: View {
    private static let bottomAnchorID = "chat-bottom-anchor"
    private static let composerBannerAnimation: Animation = .spring(response: 0.28, dampingFraction: 0.86)
    private static let messageAppearDuration: TimeInterval = 0.22
    private static let messageAppearAnimation: Animation = .timingCurve(0.20, 0.90, 0.25, 1.0, duration: messageAppearDuration)

    @Bindable var store: RoomStore
    let isFullscreen: Bool
    var panelWidth: CGFloat? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var highlightedMessageId: String? = nil
    @State private var highlightClearTask: Task<Void, Never>? = nil
    @State private var sendError: String? = nil
    @State private var emojiButtonAnchor = MessageBubbleAnchorBox()
    @State private var scrollViewBox = ChatScrollViewBox()
    @State private var isNearBottom: Bool = ChatScrollMemory.shared.wasAtBottom
    @State private var unreadWhileScrolledUp: Int = 0
    @State private var lastHandledFocusRequestID: Int = 0
    @State private var lastObservedMessageCount: Int = 0
    @State private var lastObservedLastRenderId: String? = nil
    @State private var pendingAppearIDs: Set<String> = []
    @State private var scrollPosition: ScrollPosition = ScrollPosition(edge: .bottom)
    @State private var isRestoringScroll: Bool = false
    @State private var isSearchPresented: Bool = false
    @State private var searchQuery: String = ""
    @State private var searchMatchIndex: Int = 0
    @FocusState private var isDraftFocused: Bool
    @FocusState private var isSearchFocused: Bool

    private var searchMatchingMessageIDs: [String] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return store.messages.compactMap { msg in
            msg.text.localizedCaseInsensitiveContains(q) ? msg.id : nil
        }
    }

    private var typingStatusLabel: String? {
        let typers = store.typingUsers
        guard !typers.isEmpty else { return nil }
        if typers.count == 1 {
            return otherUsers.count == 1 ? "печатает..." : "\(typers[0].name) печатает..."
        }
        return "\(typers.count) печатают..."
    }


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

    private func singlePartnerStatus(for partner: UserProfile) -> (text: String, isAccent: Bool) {
        if let typing = typingStatusLabel {
            return (typing, true)
        }
        if let chatOpen = partner.chatOpen {
            return (chatOpen ? "в сети · чат открыт" : "в сети · чат закрыт", false)
        }
        return ("в сети", false)
    }

    private var multiPartnerStatus: (text: String, isAccent: Bool) {
        if let typing = typingStatusLabel {
            return (typing, true)
        }
        let openCount = otherUsers.filter { $0.chatOpen == true }.count
        if openCount > 0 {
            return ("\(otherUsers.count) в сети · чат открыт (\(openCount))", false)
        }
        return ("\(otherUsers.count) в сети", false)
    }

    private func headerStatusRow(text: String, isAccent: Bool, isTyping: Bool) -> some View {
        HStack(spacing: 5) {
            if isTyping {
                TypingDotsMiniView(color: palette.accent)
            }
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isAccent ? palette.accent : palette.secondary)
                .lineLimit(1)
                .contentTransition(.opacity)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: text)
    }

    private var chatTypingBubbleRow: some View {
        let typers = store.typingUsers
        return HStack(alignment: .bottom, spacing: 6) {
            if let first = typers.first {
                AvatarView(avatar: first.avatar, name: first.name, size: 18)
            }
            HStack(spacing: 6) {
                TypingDotsMiniView(color: palette.secondary)
                if typers.count > 1 {
                    Text("\(typers.count) печатают")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(palette.surfaceMuted)
                    .overlay(
                        Capsule()
                            .strokeBorder(palette.border.opacity(0.75), lineWidth: 0.6)
                    )
            )
            Spacer(minLength: 0)
        }
        .padding(.top, 6)
        .padding(.horizontal, 2)
    }

    private var chatToggleHelp: String {
        if let key = store.shortcut(for: .toggleChat)?.displayString {
            return "скрыть чат (\(key))"
        }
        return "скрыть чат"
    }

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme, contrast: colorSchemeContrast)
    }

    private var isLiquidGlass: Bool {
        store.visualStyle == .liquidGlass
    }

    private var otherUsers: [UserProfile] {
        store.users.filter { $0.id != store.userId }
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
        let msgs = store.messages
        guard !msgs.isEmpty else { return [] }
        let days = msgs.map { cal.startOfDay(for: $0.date) }
        let isBigEmoji = msgs.map { ChatMessageTextHelper.bigEmojiCount(for: $0) != nil }
        var sections: [ChatDaySection] = []
        for idx in msgs.indices {
            let msg = msgs[idx]
            let day = days[idx]
            let groupedPrev: Bool = idx > 0
                && days[idx - 1] == day
                && !isBigEmoji[idx - 1] && !isBigEmoji[idx]
                && msgs[idx - 1].user.id == msg.user.id
                && msg.date.timeIntervalSince(msgs[idx - 1].date) <= 300
            let groupedNext: Bool = idx + 1 < msgs.count
                && days[idx + 1] == day
                && !isBigEmoji[idx] && !isBigEmoji[idx + 1]
                && msg.user.id == msgs[idx + 1].user.id
                && msgs[idx + 1].date.timeIntervalSince(msg.date) <= 300
            let renderId = store.stableRenderId(for: msg)
            let entry = (index: idx, renderId: renderId, message: msg, groupedPrev: groupedPrev, groupedNext: groupedNext)
            if sections.last?.day == day {
                sections[sections.count - 1].items.append(entry)
            } else {
                sections.append(ChatDaySection(day: day, items: [entry]))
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
                .fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .opacity(isMenuActive ? 0.42 : 1.0)
        .modifier(OptionalBlurModifier(radius: isMenuActive ? 1.5 : 0))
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
                store.notifyLocalTyping(active: false, immediate: true)
            }
            .onChange(of: isDraftFocused) { _, focused in
                if !focused {
                    store.notifyLocalTyping(active: false, immediate: true)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
                store.notifyLocalTyping(active: false, immediate: true)
            }
            .onChange(of: store.chatFocusRequestID) { _, _ in
                handlePendingChatFocus()
            }
            .onReceive(NotificationCenter.default.publisher(for: .usOpenChatSearch)) { _ in
                withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86)) {
                    isSearchPresented = true
                    isSearchFocused = true
                }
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
                    let status = singlePartnerStatus(for: partner)
                    AvatarView(avatar: partner.avatar, name: partner.name, size: 22, showPulse: true)
                    VStack(alignment: .leading, spacing: 0.5) {
                        Text(partner.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.foreground)
                            .lineLimit(1)
                        headerStatusRow(text: status.text, isAccent: status.isAccent, isTyping: typingStatusLabel != nil)
                    }
                } else if otherUsers.count > 1 {
                    let status = multiPartnerStatus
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
                        headerStatusRow(text: status.text, isAccent: status.isAccent, isTyping: typingStatusLabel != nil)
                    }
                } else if let offlinePartner = store.lastKnownPartner {
                    AvatarView(avatar: offlinePartner.avatar, name: offlinePartner.name, size: 22, showPulse: false)
                        .opacity(0.6)
                    VStack(alignment: .leading, spacing: 0.5) {
                        Text(offlinePartner.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.foreground)
                            .lineLimit(1)
                        Text("не в сети")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accent)

                    VStack(alignment: .leading, spacing: 0.5) {
                        Text("чат")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.foreground)
                            .lineLimit(1)
                        Text("не в сети")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86)) {
                        isSearchPresented.toggle()
                        if isSearchPresented {
                            isSearchFocused = true
                        } else {
                            searchQuery = ""
                            searchMatchIndex = 0
                        }
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isSearchPresented ? palette.accent : palette.secondary)
                        .frame(width: 28, height: 28)
                        .subtleHoverBackground(cornerRadius: 7)
                }
                .buttonStyle(.plain)
                .help("поиск по чату (⌘F)")
                .accessibilityLabel("поиск по чату")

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
                .accessibilityLabel(store.fullscreenChatSide == .leading ? "перенести чат вправо" : "перенести чат влево")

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
                .accessibilityLabel("скрыть чат")
            }
            .padding(.horizontal, 12)
            .padding(.top, (!isLiquidGlass && !isFullscreen) ? 38 : 12)
            .padding(.bottom, 10)

            Rectangle()
                .fill(palette.divider)
                .frame(height: 1)

            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    if isSearchPresented {
                        chatSearchBar(proxy: proxy)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if let pinned = store.pinnedMessage {
                        pinnedMessageBar(pinned, proxy: proxy)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isSearchPresented)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: store.pinnedMessageId)

                let focusedMenuMessageId = ChatContextMenuState.shared.activeMessageId
                ScrollView {
                    LazyVStack(alignment: .center, spacing: 0) {
                        if store.messages.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "bubble.left.and.bubble.right")
                                    .font(.system(size: 22, weight: .light))
                                    .foregroundStyle(palette.secondary.opacity(0.65))
                                Text("пока тихо — напиши что-нибудь")
                                    .font(AppTypography.control)
                                    .foregroundStyle(palette.secondary)
                                Button {
                                    isDraftFocused = true
                                } label: {
                                    Label("написать сообщение", systemImage: "square.and.pencil")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(palette.foreground)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule()
                                                .fill(palette.surfaceMuted)
                                                .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.75))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 48)
                        } else {
                            ForEach(daySections) { section in
                                Section {
                                    ForEach(section.items, id: \.renderId) { item in
                                        let idx = item.index
                                        let msg = item.message
                                        let renderId = item.renderId
                                        let isFirstInSection = idx == section.items.first?.index
                                        let groupedPrev = item.groupedPrev
                                        let groupedNext = item.groupedNext
                                        let isOwn = msg.user.id == store.userId
                                        let isMenuFocused = focusedMenuMessageId == msg.id
                                        let isMenuDimmed = focusedMenuMessageId != nil && !isMenuFocused
                                        let isPendingAppear = pendingAppearIDs.contains(renderId)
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
                                            isPinned: store.pinnedMessageId == msg.id,
                                            hasActiveMedia: store.hasActiveMedia,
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
                                            onPin: {
                                                let nextPin = (store.pinnedMessageId == msg.id) ? nil : msg.id
                                                store.pinChatMessage(messageId: nextPin)
                                            },
                                            onDelete: isOwn ? {
                                                store.deleteChatMessage(messageId: msg.id)
                                            } : nil,
                                            onJumpToReply: { targetId in
                                                jumpToMessage(id: targetId, proxy: proxy)
                                            },
                                            onSeekTimecode: { seconds in
                                                store.seekToTimecode(seconds: seconds)
                                            },
                                            onOpenMediaURL: { rawURL in
                                                _ = store.loadOrEnqueueDroppedURL(rawURL, enqueueIfPlaying: true)
                                            }
                                        )
                                        .opacity(isMenuDimmed ? 0.42 : 1.0)
                                        .modifier(OptionalBlurModifier(radius: isMenuDimmed ? 1.8 : 0))
                                        .zIndex(isMenuFocused ? 5 : 0)
                                        .animation(.easeOut(duration: 0.16), value: focusedMenuMessageId)
                                        .padding(.top, isFirstInSection ? 4 : (groupedPrev ? 1.5 : 8))
                                        .opacity(isPendingAppear ? 0.0 : 1.0)
                                        .offset(y: isPendingAppear ? 12 : 0)
                                        .scaleEffect(
                                            isPendingAppear ? 0.96 : 1.0,
                                            anchor: isOwn ? .bottomTrailing : .bottomLeading
                                        )
                                        .id(renderId)
                                    }
                                } header: {
                                    dateHeaderPill(for: section.day)
                                }
                            }
                        }

                        VStack(spacing: 0) {
                            if !store.typingUsers.isEmpty {
                                chatTypingBubbleRow
                                    .transition(
                                        reduceMotion
                                            ? .opacity
                                            : .opacity.combined(with: .offset(y: 6)).combined(with: .scale(scale: 0.96, anchor: .bottomLeading))
                                    )
                            }
                        }
                        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.12), value: !store.typingUsers.isEmpty)
                        .id("chat-typing-indicator")

                        Color.clear
                            .frame(height: 1)
                            .background(ChatScrollViewFinder(box: scrollViewBox))
                            .id(Self.bottomAnchorID)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                }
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
                    let memory = ChatScrollMemory.shared
                    memory.lastScrollMetrics = metrics
                    guard !isRestoringScroll, store.isChatVisible, metrics.visibleHeight > 0 else { return }
                    let now = CFAbsoluteTimeGetCurrent()
                    if now < memory.suppressBottomCheckUntil {
                        return
                    }
                    let atBottom = metrics.isAtBottom
                    let becameBottom = atBottom && !isNearBottom
                    if isNearBottom != atBottom {
                        isNearBottom = atBottom
                    }
                    memory.wasAtBottom = atBottom
                    memory.savedOffsetY = atBottom ? nil : max(0, metrics.offsetY)
                    if atBottom {
                        let hadUnread = unreadWhileScrolledUp != 0
                        if hadUnread {
                            unreadWhileScrolledUp = 0
                        }
                        if becameBottom || hadUnread {
                            markVisibleMessagesRead()
                        }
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
                        .accessibilityLabel("к последним сообщениям")
                        .help("к последним сообщениям")
                        .transition(.opacity.combined(with: .scale(scale: 0.82)).combined(with: .offset(y: 8)))
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.84), value: isNearBottom)
                .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: unreadWhileScrolledUp)
                .onAppear {
                    lastObservedMessageCount = store.messages.count
                    lastObservedLastRenderId = store.messages.last.map { store.stableRenderId(for: $0) }
                    store.onBeforeAppendIncomingMessage = { incoming in
                        prepareIncomingMessageAnimation(incoming)
                    }
                    restoreScrollPosition(proxy: proxy)
                }
                .onDisappear {
                    store.onBeforeAppendIncomingMessage = nil
                }
                .onChange(of: store.messages.last.map { store.stableRenderId(for: $0) }) { oldRenderId, newRenderId in
                    let lastMsg = store.messages.last
                    let isBulkLoad = (oldRenderId == nil && store.messages.count > 1)
                        || (store.messages.count - lastObservedMessageCount > 1)
                        || (lastMsg?.id != store.lastLiveMessageId)
                    let prevRenderId = lastObservedLastRenderId
                    lastObservedMessageCount = store.messages.count
                    lastObservedLastRenderId = newRenderId
                    guard let newRenderId, let lastMsg else { return }
                    if newRenderId == prevRenderId { return }
                    if isBulkLoad {
                        if isNearBottom {
                            unreadWhileScrolledUp = 0
                            scrollToBottom(proxy: proxy, animated: false)
                            DispatchQueue.main.async {
                                scrollToBottom(proxy: proxy, animated: false)
                                proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
                            }
                            markVisibleMessagesRead()
                        }
                        return
                    }
                    let isOwnLast = lastMsg.user.id == store.userId
                    if isNearBottom || isOwnLast {
                        unreadWhileScrolledUp = 0
                        markVisibleMessagesRead()
                    } else {
                        unreadWhileScrolledUp += 1
                    }
                }
                .onChange(of: store.typingUserIds) { _, newIds in
                    if !newIds.isEmpty, isNearBottom {
                        scrollToBottom(proxy: proxy, animated: !reduceMotion)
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

            ChatComposerInputBar(
                store: store,
                palette: palette,
                colorScheme: colorScheme,
                emojiButtonAnchor: emojiButtonAnchor,
                isDraftFocused: $isDraftFocused,
                onSend: { sendDraft() },
                onStartEditingLastOwn: {
                    if let lastOwn = store.messages.last(where: { $0.user.id == store.userId }) {
                        startEditing(lastOwn)
                    }
                },
                onCancelComposerMode: { cancelComposerMode() }
            )
            .zIndex(1)
            .animation(Self.composerBannerAnimation, value: activeComposerBanner != nil)
            .onChange(of: store.connectionState) { _, state in
                if state == .connected {
                    sendError = nil
                    markVisibleMessagesRead()
                }
            }
        }
        .clipped()
    }

    private func chatSearchBar(proxy: ScrollViewProxy) -> some View {
        let matches = searchMatchingMessageIDs
        let clampedIndex = matches.isEmpty ? 0 : min(max(searchMatchIndex, 0), matches.count - 1)
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.secondary)

                TextField("поиск по чату...", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.foreground)
                    .focused($isSearchFocused)
                    .onChange(of: searchQuery) { _, _ in
                        let ids = searchMatchingMessageIDs
                        searchMatchIndex = max(0, ids.count - 1)
                        if let target = ids.last {
                            jumpToMessage(id: target, proxy: proxy)
                        }
                    }
                    .onSubmit {
                        navigateSearch(delta: -1, proxy: proxy)
                    }
                    .onKeyPress(.escape) {
                        withAnimation(.easeOut(duration: 0.16)) {
                            isSearchPresented = false
                            searchQuery = ""
                            searchMatchIndex = 0
                        }
                        return .handled
                    }

                if !searchQuery.isEmpty {
                    Text(matches.isEmpty ? "0" : "\(clampedIndex + 1)/\(matches.count)")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(palette.secondary)

                    Button {
                        navigateSearch(delta: -1, proxy: proxy)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(matches.isEmpty ? palette.secondary.opacity(0.4) : palette.secondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(matches.isEmpty)
                    .accessibilityLabel("предыдущее совпадение")

                    Button {
                        navigateSearch(delta: 1, proxy: proxy)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(matches.isEmpty ? palette.secondary.opacity(0.4) : palette.secondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(matches.isEmpty)
                    .accessibilityLabel("следующее совпадение")
                }

                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isSearchPresented = false
                        searchQuery = ""
                        searchMatchIndex = 0
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("закрыть поиск")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(palette.surfaceMuted.opacity(0.55))

            Rectangle()
                .fill(palette.divider)
                .frame(height: 1)
        }
    }

    private func navigateSearch(delta: Int, proxy: ScrollViewProxy) {
        let matches = searchMatchingMessageIDs
        guard !matches.isEmpty else { return }
        let next = (searchMatchIndex + delta + matches.count) % matches.count
        searchMatchIndex = next
        jumpToMessage(id: matches[next], proxy: proxy)
    }

    private func pinnedMessageBar(_ pinned: ChatMessage, proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(palette.accent)
                    .frame(width: 2.5, height: 24)

                Button {
                    jumpToMessage(id: pinned.id, proxy: proxy)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("закреплено · \(pinned.user.id == store.userId ? "ты" : pinned.user.name)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .lineLimit(1)
                        Text(ChatMessageTextHelper.plainTextWithoutSpoilers(pinned.text))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.foreground.opacity(0.82))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("перейти к закреплённому сообщению")

                Button {
                    store.pinChatMessage(messageId: nil)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("открепить")
                .accessibilityLabel("открепить сообщение")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(palette.surface.opacity(0.65))

            Rectangle()
                .fill(palette.divider)
                .frame(height: 1)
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
        )
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private func prepareIncomingMessageAnimation(_ incoming: ChatMessage) {
        guard isNearBottom else { return }
        ChatScrollMemory.shared.suppressBottomCheckUntil = CFAbsoluteTimeGetCurrent() + 0.35
        let shouldAnimate = store.chatMessageAnimationsEnabled && !reduceMotion
        let prevHeight = scrollViewBox.currentContentHeight
        let renderId = store.stableRenderId(for: incoming)
        if shouldAnimate {
            pendingAppearIDs.insert(renderId)
        }
        DispatchQueue.main.async {
            scrollViewBox.scrollToBottomAfterAppend(
                previousHeight: prevHeight,
                animated: shouldAnimate,
                duration: Self.messageAppearDuration
            ) { didNativeScroll in
                if shouldAnimate {
                    withAnimation(Self.messageAppearAnimation) {
                        if !didNativeScroll {
                            scrollPosition.scrollTo(edge: .bottom)
                        }
                        pendingAppearIDs.remove(renderId)
                    }
                } else if !didNativeScroll {
                    scrollPosition.scrollTo(edge: .bottom)
                }
            }
        }
    }

    private func restoreScrollPosition(proxy: ScrollViewProxy) {
        let memory = ChatScrollMemory.shared
        isRestoringScroll = true
        pendingAppearIDs.removeAll()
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
        if animated && !reduceMotion {
            if !scrollViewBox.scrollToBottom(animated: true, duration: 0.24) {
                withAnimation(Self.messageAppearAnimation) {
                    scrollPosition.scrollTo(edge: .bottom)
                }
            }
        } else if !scrollViewBox.scrollToBottom(animated: false) {
            scrollPosition.scrollTo(edge: .bottom)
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
        store.notifyLocalTyping(active: false, immediate: true)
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
        let targetRenderId = store.stableRenderId(forMessageId: id)
        withAnimation(.easeInOut(duration: 0.30)) {
            proxy.scrollTo(targetRenderId, anchor: .center)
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
        let shouldAnimate = store.chatMessageAnimationsEnabled && !reduceMotion
        let prevHeight = scrollViewBox.currentContentHeight
        let replyId = store.chatReplyingTo?.id

        var sentOK = false
        var addedRenderId: String? = nil

        ChatScrollMemory.shared.suppressBottomCheckUntil = CFAbsoluteTimeGetCurrent() + 0.35
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            sentOK = store.sendChatMessage(text, replyToId: replyId)
            guard sentOK else { return }
            store.chatReplyingTo = nil
            sendError = nil
            store.chatDraftText = ""
            isNearBottom = true
            unreadWhileScrolledUp = 0
            ChatScrollMemory.shared.wasAtBottom = true
            ChatScrollMemory.shared.savedOffsetY = nil

            if shouldAnimate, let newMsg = store.messages.last {
                let renderId = store.stableRenderId(for: newMsg)
                addedRenderId = renderId
                pendingAppearIDs.insert(renderId)
            }
        }

        guard sentOK else {
            sendError = "нет связи — сообщение не отправлено"
            return
        }

        let renderId = addedRenderId
        DispatchQueue.main.async {
            scrollViewBox.scrollToBottomAfterAppend(
                previousHeight: prevHeight,
                animated: shouldAnimate,
                duration: Self.messageAppearDuration
            ) { didNativeScroll in
                if shouldAnimate {
                    withAnimation(Self.messageAppearAnimation) {
                        if !didNativeScroll {
                            scrollPosition.scrollTo(edge: .bottom)
                        }
                        if let renderId {
                            pendingAppearIDs.remove(renderId)
                        }
                    }
                } else if !didNativeScroll {
                    scrollPosition.scrollTo(edge: .bottom)
                }
            }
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
    let isPinned: Bool
    let hasActiveMedia: Bool
    let isHighlighted: Bool
    let isContextMenuFocused: Bool
    let palette: AppPalette
    let onToggleReaction: (String) -> Void
    let onReply: () -> Void
    let onEdit: () -> Void
    let onPin: () -> Void
    let onDelete: (() -> Void)?
    let onJumpToReply: (String) -> Void
    let onSeekTimecode: (Double) -> Void
    let onOpenMediaURL: (String) -> Void

    @State private var bubbleAnchorBox = MessageBubbleAnchorBox()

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
            .modifier(
                OptionalShadowModifier(
                    isActive: isContextMenuFocused,
                    color: Color.black.opacity(palette.isDark ? 0.34 : 0.14),
                    radius: 12,
                    y: 4
                )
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
                    isPinned: isPinned,
                    currentUserId: currentUserId,
                    colorScheme: colorScheme,
                    onToggleReaction: onToggleReaction,
                    onReply: onReply,
                    onEdit: onEdit,
                    onPin: onPin,
                    onDelete: onDelete,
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

    private var hoverQuickActionsPill: some View {
        HStack(spacing: 2) {
            Button {
                if canToggle(quickReactionEmoji) {
                    onToggleReaction(quickReactionEmoji)
                }
            } label: {
                Text(quickReactionEmoji)
                    .font(.system(size: 12))
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("быстрая реакция")
            .accessibilityLabel("быстрая реакция")

            Button {
                onReply()
            } label: {
                Image(systemName: "arrowshape.turn.up.left")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("ответить")
            .accessibilityLabel("ответить на сообщение")

            if isOwn {
                Button {
                    onEdit()
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("редактировать")
                .accessibilityLabel("редактировать сообщение")
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(palette.surface.opacity(0.94))
                .overlay(
                    Capsule()
                        .strokeBorder(palette.border, lineWidth: 0.7)
                )
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.25 : 0.08), radius: 5, y: 2)
    }

    private var plainRow: some View {
        HStack(alignment: .top, spacing: 9) {
            if isGroupedWithPrevious {
                Color.clear
                    .frame(width: 26, height: 1)
            } else {
                AvatarView(avatar: message.user.avatar, name: message.user.name, size: 26)
                    .padding(.top, 1)
            }

            VStack(alignment: .leading, spacing: 2.5) {
                if !isGroupedWithPrevious {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(isOwn ? "ты" : message.user.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isOwn ? palette.accent : palette.foreground)
                        if !isOwn {
                            Circle()
                                .fill(AppPalette.success.opacity(0.85))
                                .frame(width: 5, height: 5)
                        }
                    }
                }

                if let count = bigEmojiCount {
                    bigEmojiView(count: count, alignment: .leading)
                        .padding(.vertical, 2)
                } else {
                    VStack(alignment: .leading, spacing: 3.5) {
                        if let reply = message.replyTo {
                            replyQuoteView(reply, insideOwnBubble: false, expandWidth: false)
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            ChatMessageContentText(
                                text: message.text,
                                foreground: palette.foreground,
                                insideOwnBubble: false,
                                hasActiveMedia: hasActiveMedia,
                                palette: palette,
                                onSeekTimecode: onSeekTimecode,
                                onOpenMediaURL: onOpenMediaURL
                            )

                            Spacer(minLength: 6)

                            metaRow(insideOwnBubble: false)
                        }
                    }
                }

                if !sortedReactions.isEmpty {
                    reactionsRow
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, isGroupedWithPrevious ? 2.5 : 4)
        .background(MessageBubbleAnchorView(box: bubbleAnchorBox))
        .overlay(alignment: .bottomTrailing) {
            reactionBurstOverlay
        }
        .padding(.horizontal, -8)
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
                        hasActiveMedia: hasActiveMedia,
                        palette: palette,
                        onSeekTimecode: onSeekTimecode,
                        onOpenMediaURL: onOpenMediaURL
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
                        } else {
                            bubbleShape
                                .fill(otherBubbleFill)
                                .overlay(
                                    bubbleShape.strokeBorder(otherBubbleStroke, lineWidth: 0.6)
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
                    .font(.system(size: 10).italic())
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
        return HStack(spacing: -5) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
            if isReadByOthers {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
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
    let hasActiveMedia: Bool
    let palette: AppPalette
    let onSeekTimecode: (Double) -> Void
    let onOpenMediaURL: (String) -> Void

    @State private var revealedIDs: Set<Int> = []

    private var linkTint: Color {
        insideOwnBubble ? Color.white : palette.accent
    }

    private func richText(_ raw: String) -> Text {
        let attributed = ChatRichTextBuilder.attributedString(
            from: raw,
            linkColor: linkTint,
            enableTimecodes: hasActiveMedia
        )
        return Text(attributed)
            .font(.system(size: 13))
            .foregroundStyle(foreground)
    }

    var body: some View {
        Group {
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
                                richText(seg.text)
                                    .lineSpacing(1.5)
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                richText(text)
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .textSelection(.enabled)
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "us-seek", let sec = Double(url.host ?? "") {
                onSeekTimecode(sec)
                return .handled
            }
            if url.scheme == "us-media",
               let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let raw = comps.queryItems?.first(where: { $0.name == "u" })?.value {
                onOpenMediaURL(raw)
                return .handled
            }
            return .systemAction
        })
    }
}

private enum ChatEmojiShortcodes {
    static let all: [(code: String, emoji: String)] = [
        ("fire", "🔥"), ("heart", "❤️"), ("love", "😍"), ("laugh", "😂"),
        ("cry", "😭"), ("sad", "😢"), ("ok", "👌"), ("clap", "👏"),
        ("popcorn", "🍿"), ("100", "💯"), ("eyes", "👀"), ("party", "🎉"),
        ("thinking", "🤔"), ("skull", "💀"), ("thumbsup", "👍"), ("star", "⭐"),
        ("moon", "🌙"), ("cat", "🐱"), ("wow", "😮"), ("wink", "😉"),
        ("shrug", "🤷"), ("pray", "🙏"), ("rocket", "🚀"), ("sparkles", "✨"),
    ]

    static func matches(for query: String) -> [(code: String, emoji: String)] {
        let q = query.lowercased()
        return all.filter { $0.code.hasPrefix(q) || $0.code.contains(q) }.prefix(6).map { $0 }
    }
}

@MainActor
private enum ChatRichTextBuilder {
    private struct CacheKey: Hashable {
        let raw: String
        let linkColor: Color
        let enableTimecodes: Bool
    }

    private static var cache: [CacheKey: AttributedString] = [:]
    private static let maxCacheEntries = 256

    private static let urlRegex = try? NSRegularExpression(
        pattern: #"https?://[^\s<>()\[\]]+"#,
        options: [.caseInsensitive]
    )
    private static let timecodeRegex = try? NSRegularExpression(
        pattern: #"(?<![\w:])(?:(\d{1,2}):)?([0-5]?\d):([0-5]\d)(?![\w:])"#
    )

    static func attributedString(
        from raw: String,
        linkColor: Color,
        enableTimecodes: Bool
    ) -> AttributedString {
        let key = CacheKey(raw: raw, linkColor: linkColor, enableTimecodes: enableTimecodes)
        if let cached = cache[key] {
            return cached
        }

        var result: AttributedString
        if let parsed = try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            result = parsed
        } else {
            result = AttributedString(raw)
        }

        let plain = String(result.characters)
        let nsRange = NSRange(plain.startIndex..<plain.endIndex, in: plain)

        if let urlRegex {
            for match in urlRegex.matches(in: plain, range: nsRange) {
                guard let range = Range(match.range, in: plain) else { continue }
                var trimmedEnd = range.upperBound
                while trimmedEnd > range.lowerBound {
                    let prev = plain.index(before: trimmedEnd)
                    if ".,!?;:".contains(plain[prev]) {
                        trimmedEnd = prev
                    } else {
                        break
                    }
                }
                let urlStr = String(plain[range.lowerBound..<trimmedEnd])
                guard !urlStr.isEmpty else { continue }
                let trimmedNSRange = NSRange(range.lowerBound..<trimmedEnd, in: plain)
                guard let attrRange = Range(trimmedNSRange, in: result) else { continue }
                if MediaURLParser.parse(urlStr) != nil {
                    var comps = URLComponents()
                    comps.scheme = "us-media"
                    comps.host = "open"
                    comps.queryItems = [URLQueryItem(name: "u", value: urlStr)]
                    if let target = comps.url {
                        result[attrRange].link = target
                        result[attrRange].foregroundColor = linkColor
                        result[attrRange].underlineStyle = .single
                    }
                } else if let target = URL(string: urlStr) {
                    result[attrRange].link = target
                    result[attrRange].foregroundColor = linkColor
                    result[attrRange].underlineStyle = .single
                }
            }
        }

        if enableTimecodes, let timecodeRegex {
            for match in timecodeRegex.matches(in: plain, range: nsRange) {
                guard let attrRange = Range(match.range, in: result),
                      result[attrRange].link == nil else { continue }
                let hours: Int
                if match.range(at: 1).location != NSNotFound,
                   let r1 = Range(match.range(at: 1), in: plain) {
                    hours = Int(plain[r1]) ?? 0
                } else {
                    hours = 0
                }
                guard let r2 = Range(match.range(at: 2), in: plain),
                      let r3 = Range(match.range(at: 3), in: plain),
                      let mins = Int(plain[r2]),
                      let secs = Int(plain[r3]) else { continue }
                let totalSeconds = hours * 3600 + mins * 60 + secs
                if let target = URL(string: "us-seek://\(totalSeconds)") {
                    result[attrRange].link = target
                    result[attrRange].foregroundColor = linkColor
                    result[attrRange].underlineStyle = .single
                }
            }
        }

        if cache.count >= maxCacheEntries {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = result
        return result
    }
}

private struct SpoilerSpanView: View {
    let text: String
    let foreground: Color
    let insideOwnBubble: Bool
    let palette: AppPalette
    let isRevealed: Bool
    let onReveal: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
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
