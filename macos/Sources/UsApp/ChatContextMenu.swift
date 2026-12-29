import AppKit
import SwiftUI

@MainActor
final class ChatRecentReactionsStore {
    static let shared = ChatRecentReactionsStore()

    private let defaultsKey = "us.recentReactionEmojis"
    private let maxCount = 14
    private let defaultRecents = ["❤️", "😂", "🔥", "👍", "😍", "🤯", "😭"]

    var emojis: [String] {
        if let saved = UserDefaults.standard.stringArray(forKey: defaultsKey), !saved.isEmpty {
            return saved
        }
        return defaultRecents
    }

    func record(_ emoji: String) {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 32 else { return }
        var list = emojis.filter { $0 != trimmed }
        list.insert(trimmed, at: 0)
        if list.count > maxCount {
            list = Array(list.prefix(maxCount))
        }
        UserDefaults.standard.set(list, forKey: defaultsKey)
    }
}

private let chatContextQuickReactions: [String] = [
    "❤️", "😂", "🔥", "👍", "😮", "😢"
]

private let chatContextAllEmojis: [String] = [
    "❤️", "🔥", "👍", "👎", "😂", "🤣", "🥹",
    "😍", "🥰", "😘", "🤩", "🥳", "😎", "🤓",
    "😭", "😢", "😤", "😡", "🤬", "🤯", "😱",
    "😨", "😳", "🥺", "🤔", "🤨", "😐", "😴",
    "🥱", "🤮", "🤧", "🤒", "🤡", "👻", "💀",
    "👽", "🤖", "💩", "🙈", "🙉", "🙊", "🫶",
    "👏", "🙌", "🤝", "🙏", "✌️", "🤞", "🤟",
    "👌", "🤙", "💪", "👀", "🧠", "🫀", "💋",
    "💘", "💝", "💖", "💗", "💓", "💞", "💔",
    "❤️‍🔥", "🖤", "🤍", "✨", "⭐️", "🌟", "⚡️",
    "💥", "🎉", "🎊", "🎈", "🎁", "🏆", "🥇",
    "🎯", "🎬", "🍿", "🎧", "🎵", "🎮", "🎲",
    "☕️", "🍕", "🍔", "🍟", "🍣", "🍩", "🍷",
    "🍾", "🍻", "🌹", "🌸", "🌈", "☀️", "🌙",
    "❄️", "🌊", "🐶", "🐱", "🐻", "🦊", "🐼",
    "🦄", "🐝", "🦋", "🐙", "💯", "✅", "❌"
]

struct ChatContextMenuRequest {
    let message: ChatMessage
    let isOwn: Bool
    let currentUserId: String
    let colorScheme: ColorScheme
    let onToggleReaction: (String) -> Void
    let onReply: () -> Void
    let onEdit: () -> Void
    let onCopy: () -> Void
}

@MainActor
final class ChatContextMenuPresenter {
    static let shared = ChatContextMenuPresenter()

    private var panel: ChatFloatingContextPanel?
    private weak var parentWindow: NSWindow?
    private var anchorScreenPoint: NSPoint = .zero
    private var localEventMonitor: Any?
    private var appResignObserver: NSObjectProtocol?
    private var windowMoveObserver: NSObjectProtocol?
    private var windowResizeObserver: NSObjectProtocol?
    private var isOwnMessage: Bool = false

    private static let outerPadding: CGFloat = 14
    private static let compactContentWidth: CGFloat = 248
    private static let expandedContentWidth: CGFloat = 276
    private static let expandedContentHeight: CGFloat = 314

    func show(request: ChatContextMenuRequest, at screenPoint: NSPoint, in window: NSWindow) {
        dismiss()

        parentWindow = window
        anchorScreenPoint = screenPoint
        isOwnMessage = request.isOwn

        let panel = ChatFloatingContextPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = false
        panel.hidesOnDeactivate = false

        let rootView = ChatContextMenuPopupView(
            request: request,
            recentEmojis: ChatRecentReactionsStore.shared.emojis,
            outerPadding: Self.outerPadding,
            compactWidth: Self.compactContentWidth,
            expandedWidth: Self.expandedContentWidth,
            expandedHeight: Self.expandedContentHeight,
            onToggleExpanded: { [weak self] expanded in
                self?.updatePanelFrame(expanded: expanded, animated: true)
            },
            onSelectReaction: { [weak self] emoji in
                let alreadyReacted = request.message.reactions[emoji]?.contains(request.currentUserId) ?? false
                if !alreadyReacted {
                    ChatRecentReactionsStore.shared.record(emoji)
                }
                request.onToggleReaction(emoji)
                self?.dismiss()
            },
            onDismiss: { [weak self] in
                self?.dismiss()
            }
        )

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
        self.panel = panel

        updatePanelFrame(expanded: false, animated: false)
        window.addChildWindow(panel, ordered: .above)
        panel.orderFront(nil)

        installDismissMonitors(for: window, panel: panel)
    }

    func dismiss() {
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
        if let appResignObserver {
            NotificationCenter.default.removeObserver(appResignObserver)
            self.appResignObserver = nil
        }
        if let windowMoveObserver {
            NotificationCenter.default.removeObserver(windowMoveObserver)
            self.windowMoveObserver = nil
        }
        if let windowResizeObserver {
            NotificationCenter.default.removeObserver(windowResizeObserver)
            self.windowResizeObserver = nil
        }
        if let panel {
            parentWindow?.removeChildWindow(panel)
            panel.orderOut(nil)
            self.panel = nil
        }
        parentWindow = nil
    }

    private func compactHeight() -> CGFloat {
        let actionRowsCount: CGFloat = isOwnMessage ? 3 : 2
        let reactionPillHeight: CGFloat = 44
        let gap: CGFloat = 8
        let menuCardHeight: CGFloat = actionRowsCount * 34 + 12
        return reactionPillHeight + gap + menuCardHeight
    }

    private func updatePanelFrame(expanded: Bool, animated: Bool) {
        guard let panel, let parentWindow else { return }

        let contentSize = NSSize(
            width: expanded ? Self.expandedContentWidth : Self.compactContentWidth,
            height: expanded ? Self.expandedContentHeight : compactHeight()
        )
        let totalSize = NSSize(
            width: contentSize.width + Self.outerPadding * 2,
            height: contentSize.height + Self.outerPadding * 2
        )

        var bounds = parentWindow.frame.insetBy(dx: 8, dy: 8)
        if let visibleScreen = parentWindow.screen?.visibleFrame {
            let intersected = bounds.intersection(visibleScreen.insetBy(dx: 4, dy: 4))
            if !intersected.isNull, intersected.width >= totalSize.width, intersected.height >= totalSize.height {
                bounds = intersected
            }
        }

        // Preferred position: top-left near cursor, shifted slightly so the pill sits under/beside click.
        var contentOriginX = anchorScreenPoint.x - 16
        var contentOriginY = anchorScreenPoint.y - contentSize.height + 10

        let minContentX = bounds.minX
        let maxContentX = max(bounds.minX, bounds.maxX - contentSize.width)
        contentOriginX = min(max(contentOriginX, minContentX), maxContentX)

        let minContentY = bounds.minY
        let maxContentY = max(bounds.minY, bounds.maxY - contentSize.height)
        contentOriginY = min(max(contentOriginY, minContentY), maxContentY)

        let frame = NSRect(
            x: contentOriginX - Self.outerPadding,
            y: contentOriginY - Self.outerPadding,
            width: totalSize.width,
            height: totalSize.height
        )

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }

    private func installDismissMonitors(for parentWindow: NSWindow, panel: NSPanel) {
        localEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        ) { [weak self, weak panel] event in
            guard let self, let panel else { return event }

            if event.type == .keyDown {
                if event.keyCode == 53 { // Escape
                    self.dismiss()
                    return nil
                }
                return event
            }

            if event.window !== panel {
                self.dismiss()
            }
            return event
        }

        appResignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.dismiss()
            }
        }

        windowMoveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: parentWindow,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.dismiss()
            }
        }

        windowResizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: parentWindow,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.dismiss()
            }
        }
    }
}

private final class ChatFloatingContextPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct ChatContextMenuPopupView: View {
    let request: ChatContextMenuRequest
    let recentEmojis: [String]
    let outerPadding: CGFloat
    let compactWidth: CGFloat
    let expandedWidth: CGFloat
    let expandedHeight: CGFloat
    let onToggleExpanded: (Bool) -> Void
    let onSelectReaction: (String) -> Void
    let onDismiss: () -> Void

    @State private var isExpanded: Bool = false
    @State private var hoveredEmoji: String? = nil
    @State private var hoveredAction: String? = nil
    @State private var isExpandButtonHovered: Bool = false

    private var palette: AppPalette {
        AppPalette(colorScheme: request.colorScheme)
    }

    private var myReactionCount: Int {
        request.message.reactions.values.filter { $0.contains(request.currentUserId) }.count
    }

    private func isReacted(_ emoji: String) -> Bool {
        request.message.reactions[emoji]?.contains(request.currentUserId) ?? false
    }

    private func canToggle(_ emoji: String) -> Bool {
        isReacted(emoji) || myReactionCount < RoomStore.maxReactionsPerUser
    }

    private var cardBackground: Color {
        request.colorScheme == .dark
            ? Color(red: 0.13, green: 0.135, blue: 0.155).opacity(0.96)
            : Color(red: 0.985, green: 0.985, blue: 0.992).opacity(0.98)
    }

    private var cardBorder: Color {
        request.colorScheme == .dark
            ? Color.white.opacity(0.12)
            : Color.black.opacity(0.09)
    }

    private var hoverFill: Color {
        request.colorScheme == .dark
            ? Color.white.opacity(0.11)
            : Color.black.opacity(0.07)
    }

    var body: some View {
        Group {
            if isExpanded {
                expandedPickerCard
                    .frame(width: expandedWidth, height: expandedHeight)
            } else {
                compactMenuStack
                    .frame(width: compactWidth)
            }
        }
        .padding(outerPadding)
        .environment(\.colorScheme, request.colorScheme)
    }

    private var compactMenuStack: some View {
        VStack(alignment: .leading, spacing: 8) {
            quickReactionsStrip(expanded: false)
                .padding(.horizontal, 8)
                .frame(height: 44)
                .background(
                    Capsule()
                        .fill(cardBackground)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(cardBorder, lineWidth: 0.9)
                )
                .shadow(color: .black.opacity(request.colorScheme == .dark ? 0.42 : 0.16), radius: 12, x: 0, y: 5)

            VStack(spacing: 2) {
                actionRow(
                    id: "reply",
                    title: "ответить",
                    systemImage: "arrowshape.turn.up.left"
                ) {
                    request.onReply()
                    onDismiss()
                }

                if request.isOwn {
                    actionRow(
                        id: "edit",
                        title: "редактировать",
                        systemImage: "pencil"
                    ) {
                        request.onEdit()
                        onDismiss()
                    }
                }

                actionRow(
                    id: "copy",
                    title: "копировать",
                    systemImage: "doc.on.doc"
                ) {
                    request.onCopy()
                    onDismiss()
                }
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(cardBorder, lineWidth: 0.9)
            )
            .shadow(color: .black.opacity(request.colorScheme == .dark ? 0.42 : 0.16), radius: 12, x: 0, y: 6)
        }
    }

    private var expandedPickerCard: some View {
        VStack(spacing: 0) {
            quickReactionsStrip(expanded: true)
                .padding(.horizontal, 10)
                .frame(height: 44)

            Rectangle()
                .fill(cardBorder)
                .frame(height: 1)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 10) {
                    if !recentEmojis.isEmpty {
                        sectionHeader("недавние")
                        emojiGrid(recentEmojis, idPrefix: "recent")
                    }

                    sectionHeader("все эмодзи")
                    emojiGrid(chatContextAllEmojis, idPrefix: "all")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(request.colorScheme == .dark ? 0.46 : 0.18), radius: 14, x: 0, y: 7)
    }

    private func quickReactionsStrip(expanded: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(chatContextQuickReactions, id: \.self) { emoji in
                emojiButton(emoji, cellKey: "quick-\(emoji)", fontSize: 19, size: 32)
            }

            Spacer(minLength: 2)

            Button {
                let next = !isExpanded
                isExpanded = next
                onToggleExpanded(next)
            } label: {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 26, height: 26)
                    .background(
                        Circle()
                            .fill(isExpandButtonHovered ? hoverFill : palette.surfaceMuted)
                    )
            }
            .buttonStyle(.plain)
            .onHover { isExpandButtonHovered = $0 }
            .help(expanded ? "свернуть" : "больше реакций")
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.5)
            .foregroundStyle(palette.secondary)
            .padding(.horizontal, 4)
    }

    private func emojiGrid(_ emojis: [String], idPrefix: String) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(emojis, id: \.self) { emoji in
                emojiButton(emoji, cellKey: "\(idPrefix)-\(emoji)", fontSize: 20, size: 32)
            }
        }
    }

    private func emojiButton(_ emoji: String, cellKey: String, fontSize: CGFloat, size: CGFloat) -> some View {
        let reacted = isReacted(emoji)
        let allowed = canToggle(emoji)
        let isHovered = hoveredEmoji == cellKey

        return Button {
            onSelectReaction(emoji)
        } label: {
            Text(emoji)
                .font(.system(size: fontSize))
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(
                            reacted
                                ? AppPalette.accent.opacity(0.24)
                                : (isHovered && allowed ? hoverFill : Color.clear)
                        )
                )
                .overlay(
                    Circle()
                        .strokeBorder(reacted ? AppPalette.accent.opacity(0.65) : Color.clear, lineWidth: 1)
                )
                .scaleEffect(isHovered && allowed ? 1.14 : 1.0)
                .animation(.easeOut(duration: 0.1), value: isHovered)
        }
        .buttonStyle(.plain)
        .disabled(!allowed)
        .opacity(allowed ? 1.0 : 0.38)
        .onHover { hovering in
            if hovering {
                hoveredEmoji = cellKey
            } else if hoveredEmoji == cellKey {
                hoveredEmoji = nil
            }
        }
        .help(reacted ? "убрать реакцию" : (allowed ? "поставить реакцию" : "максимум \(RoomStore.maxReactionsPerUser) реакции"))
    }

    private func actionRow(
        id: String,
        title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredAction == id
        return Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isHovered ? palette.foreground : palette.secondary)
                    .frame(width: 18, alignment: .center)
                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(palette.foreground)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? hoverFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredAction = id
            } else if hoveredAction == id {
                hoveredAction = nil
            }
        }
    }
}

extension View {
    func onMessageRightClick(_ handler: @escaping (NSPoint, NSWindow) -> Void) -> some View {
        overlay {
            MessageRightClickCatcher(onRightClick: handler)
        }
    }
}

private struct MessageRightClickCatcher: NSViewRepresentable {
    let onRightClick: (NSPoint, NSWindow) -> Void

    func makeNSView(context: Context) -> RightClickCatcherNSView {
        let view = RightClickCatcherNSView()
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ nsView: RightClickCatcherNSView, context: Context) {
        nsView.onRightClick = onRightClick
    }
}

@MainActor
private final class RightClickCatcherNSView: NSView {
    var onRightClick: (NSPoint, NSWindow) -> Void = { _, _ in }

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let event = NSApp.currentEvent else { return nil }
        let isContextClick = event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        guard isContextClick else { return nil }
        return bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func rightMouseDown(with event: NSEvent) {
        trigger(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            trigger(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }

    private func trigger(with event: NSEvent) {
        guard let window else { return }
        let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
        onRightClick(screenPoint, window)
    }
}
