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

enum ChatEmojiCategory: String, CaseIterable, Identifiable {
    case recent
    case smileys
    case gestures
    case hearts
    case objects

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .recent: return "clock"
        case .smileys: return "face.smiling"
        case .gestures: return "hand.thumbsup"
        case .hearts: return "heart"
        case .objects: return "sparkles"
        }
    }

    var title: String {
        switch self {
        case .recent: return "недавние"
        case .smileys: return "эмоции"
        case .gestures: return "жесты"
        case .hearts: return "сердца"
        case .objects: return "разное"
        }
    }

    @MainActor
    func emojis(recents: [String]) -> [String] {
        switch self {
        case .recent:
            return recents
        case .smileys:
            return [
                "😂", "🤣", "🥹", "😍", "🥰", "😘", "🤩",
                "🥳", "😎", "🤓", "😭", "😢", "😤", "😡",
                "🤬", "🤯", "😱", "😨", "😳", "🥺", "🤔",
                "🤨", "😐", "😴", "🥱", "🤮", "🤧", "🤒",
                "🤡", "👻", "💀", "👽", "🤖", "💩", "🙈"
            ]
        case .gestures:
            return [
                "👍", "👎", "🫶", "👏", "🙌", "🤝", "🙏",
                "✌️", "🤞", "🤟", "👌", "🤙", "💪", "👀",
                "🧠", "🫀", "💋", "🫡", "🫣", "🤫", "🫠"
            ]
        case .hearts:
            return [
                "❤️", "❤️‍🔥", "💘", "💝", "💖", "💗", "💓",
                "💞", "💔", "🖤", "🤍", "🩷", "🩵", "💜",
                "💙", "💚", "💛", "🧡", "🌹", "🌸", "💐"
            ]
        case .objects:
            return [
                "🔥", "✨", "⭐️", "🌟", "⚡️", "💥", "🎉",
                "🎊", "🎈", "🎁", "🏆", "🥇", "🎯", "🎬",
                "🍿", "🎧", "🎵", "🎮", "☕️", "🍕", "🍔",
                "🍣", "🍩", "🍷", "🍾", "🍻", "🌈", "☀️",
                "🌙", "❄️", "🐶", "🐱", "🐻", "💯", "✅", "❌"
            ]
        }
    }
}

@Observable
@MainActor
final class ChatContextMenuState {
    static let shared = ChatContextMenuState()
    var activeMessageId: String? = nil
}

@Observable
@MainActor
final class ComposerEmojiPanelState {
    static let shared = ComposerEmojiPanelState()
    var isPresented: Bool = false
}

@MainActor
final class ComposerEmojiPanelPresenter {
    static let shared = ComposerEmojiPanelPresenter()

    private var panel: ChatFloatingContextPanel?
    private weak var parentWindow: NSWindow?
    private weak var anchorView: NSView?
    private var animationState: ChatContextMenuAnimationState?
    private var dismissTask: Task<Void, Never>?
    private var localEventMonitor: Any?
    private var appResignObserver: NSObjectProtocol?
    private var windowMoveObserver: NSObjectProtocol?
    private var windowResizeObserver: NSObjectProtocol?

    var isPresented: Bool { panel != nil }

    private static let outerPadding: CGFloat = 12
    private static let contentWidth: CGFloat = 252
    private static let contentHeight: CGFloat = 224

    func toggle(anchorView: NSView, colorScheme: ColorScheme, onSelectEmoji: @escaping (String) -> Void) {
        if isPresented {
            dismiss(animated: true)
            return
        }
        show(anchorView: anchorView, colorScheme: colorScheme, onSelectEmoji: onSelectEmoji)
    }

    func show(anchorView: NSView, colorScheme: ColorScheme, onSelectEmoji: @escaping (String) -> Void) {
        guard let window = anchorView.window else { return }
        ChatContextMenuPresenter.shared.dismiss(animated: false)
        dismiss(animated: false)

        self.parentWindow = window
        self.anchorView = anchorView
        ComposerEmojiPanelState.shared.isPresented = true

        let animState = ChatContextMenuAnimationState()
        self.animationState = animState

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

        let rootView = ComposerEmojiPanelView(
            colorScheme: colorScheme,
            animationState: animState,
            outerPadding: Self.outerPadding,
            contentWidth: Self.contentWidth,
            contentHeight: Self.contentHeight,
            onSelectEmoji: { emoji in
                ChatRecentReactionsStore.shared.record(emoji)
                onSelectEmoji(emoji)
            }
        )

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
        self.panel = panel

        positionPanel(panel, relativeTo: anchorView, in: window)
        window.addChildWindow(panel, ordered: .above)
        panel.orderFront(nil)

        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                animState.isVisible = true
            }
        }

        installDismissMonitors(for: window, panel: panel)
    }

    func dismiss(animated: Bool = true) {
        dismissTask?.cancel()
        dismissTask = nil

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

        ComposerEmojiPanelState.shared.isPresented = false

        guard let activePanel = panel else {
            parentWindow = nil
            anchorView = nil
            animationState = nil
            return
        }

        let activeParent = parentWindow
        let activeState = animationState
        panel = nil
        parentWindow = nil
        anchorView = nil
        animationState = nil

        activePanel.ignoresMouseEvents = true

        if animated, let activeState {
            withAnimation(.easeOut(duration: 0.11)) {
                activeState.isVisible = false
            }
            dismissTask = Task {
                try? await Task.sleep(for: .milliseconds(120))
                await MainActor.run {
                    activeParent?.removeChildWindow(activePanel)
                    activePanel.orderOut(nil)
                }
            }
        } else {
            activeParent?.removeChildWindow(activePanel)
            activePanel.orderOut(nil)
        }
    }

    private func positionPanel(_ panel: NSPanel, relativeTo anchorView: NSView, in parentWindow: NSWindow) {
        let totalSize = NSSize(
            width: Self.contentWidth + Self.outerPadding * 2,
            height: Self.contentHeight + Self.outerPadding * 2
        )

        let rectInWindow = anchorView.convert(anchorView.bounds, to: nil)
        let anchorScreenRect = parentWindow.convertToScreen(rectInWindow)

        var bounds = parentWindow.frame.insetBy(dx: 8, dy: 8)
        if let visibleScreen = parentWindow.screen?.visibleFrame {
            let intersected = bounds.intersection(visibleScreen.insetBy(dx: 4, dy: 4))
            if !intersected.isNull, intersected.width >= totalSize.width, intersected.height >= totalSize.height {
                bounds = intersected
            }
        }

        var contentOriginX = anchorScreenRect.minX - 6
        var contentOriginY = anchorScreenRect.maxY + 10

        contentOriginX = min(max(contentOriginX, bounds.minX), max(bounds.minX, bounds.maxX - Self.contentWidth))
        contentOriginY = min(max(contentOriginY, bounds.minY), max(bounds.minY, bounds.maxY - Self.contentHeight))

        let frame = NSRect(
            x: contentOriginX - Self.outerPadding,
            y: contentOriginY - Self.outerPadding,
            width: totalSize.width,
            height: totalSize.height
        )
        panel.setFrame(frame, display: true)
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

            if event.window === panel {
                return event
            }

            // If click is inside the emoji toggle button, let its own action toggle us closed.
            if let anchorView = self.anchorView, let anchorWindow = anchorView.window, event.window === anchorWindow {
                let localPt = anchorView.convert(event.locationInWindow, from: nil)
                if anchorView.bounds.contains(localPt) {
                    return event
                }
            }

            self.dismiss()
            return event
        }

        appResignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss(animated: false) }
        }

        windowMoveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: parentWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss(animated: false) }
        }

        windowResizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: parentWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss(animated: false) }
        }
    }
}

private struct ComposerEmojiPanelView: View {
    let colorScheme: ColorScheme
    @Bindable var animationState: ChatContextMenuAnimationState
    let outerPadding: CGFloat
    let contentWidth: CGFloat
    let contentHeight: CGFloat
    let onSelectEmoji: (String) -> Void

    @State private var selectedCategory: ChatEmojiCategory = .recent
    @State private var recents: [String] = ChatRecentReactionsStore.shared.emojis
    @State private var hoveredEmoji: String? = nil

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    private var glassTint: Color {
        colorScheme == .dark
            ? Color(hex: 0x0E1016).opacity(0.24)
            : Color.white.opacity(0.26)
    }

    private var cardBorder: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.14)
            : Color.black.opacity(0.10)
    }

    private var cardDivider: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.10)
            : Color.black.opacity(0.08)
    }

    private var hoverFill: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.11)
            : Color.black.opacity(0.07)
    }

    var body: some View {
        let currentEmojis = selectedCategory.emojis(recents: recents)
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(ChatEmojiCategory.allCases) { category in
                    let isSelected = selectedCategory == category
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            selectedCategory = category
                        }
                    } label: {
                        Image(systemName: category.icon)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? palette.accent : palette.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 26)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? palette.accent.opacity(0.16) : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(category.title)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)

            Rectangle()
                .fill(cardDivider)
                .frame(height: 0.65)

            ScrollView(.vertical, showsIndicators: true) {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(currentEmojis, id: \.self) { emoji in
                        let key = "\(selectedCategory.rawValue)-\(emoji)"
                        let isHovered = hoveredEmoji == key
                        Button {
                            onSelectEmoji(emoji)
                            recents = ChatRecentReactionsStore.shared.emojis
                        } label: {
                            Text(emoji)
                                .font(.system(size: 19))
                                .frame(width: 30, height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isHovered ? hoverFill : Color.clear)
                                )
                                .scaleEffect(isHovered ? 1.14 : 1.0)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            withAnimation(.easeOut(duration: 0.10)) {
                                if hovering {
                                    hoveredEmoji = key
                                } else if hoveredEmoji == key {
                                    hoveredEmoji = nil
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
            }
        }
        .frame(width: contentWidth, height: contentHeight)
        .background {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            ZStack {
                NativeGlassBackground(colorScheme: colorScheme, cornerRadius: 14)
                shape.fill(glassTint)
            }
            .clipShape(shape)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.65)
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.14),
            radius: 14,
            x: 0,
            y: 6
        )
        .scaleEffect(animationState.isVisible ? 1.0 : 0.92, anchor: .bottomLeading)
        .opacity(animationState.isVisible ? 1.0 : 0.0)
        .padding(outerPadding)
        .environment(\.colorScheme, colorScheme)
    }
}

@MainActor
final class MessageBubbleAnchorBox {
    weak var view: NSView?
}

struct MessageBubbleAnchorView: NSViewRepresentable {
    let box: MessageBubbleAnchorBox

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = false
        box.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        box.view = nsView
    }
}

struct ChatContextMenuRequest {
    let message: ChatMessage
    let isOwn: Bool
    let isPinned: Bool
    let currentUserId: String
    let colorScheme: ColorScheme
    let onToggleReaction: (String) -> Void
    let onReply: () -> Void
    let onEdit: () -> Void
    let onPin: () -> Void
    let onDelete: (() -> Void)?
    let onCopy: () -> Void
}

@Observable
@MainActor
private final class ChatContextMenuAnimationState {
    var isVisible: Bool = false
    var isExpanded: Bool = false
    var placedAbove: Bool = false
    var isOwn: Bool = false
}

@MainActor
final class ChatContextMenuPresenter {
    static let shared = ChatContextMenuPresenter()

    private var panel: ChatFloatingContextPanel?
    private weak var parentWindow: NSWindow?
    private var animationState: ChatContextMenuAnimationState?
    private var dismissTask: Task<Void, Never>?
    private var anchorScreenRect: NSRect = .zero
    private var localEventMonitor: Any?
    private var appResignObserver: NSObjectProtocol?
    private var windowMoveObserver: NSObjectProtocol?
    private var windowResizeObserver: NSObjectProtocol?
    private var isOwnMessage: Bool = false

    var isPresented: Bool { panel != nil }

    private static let outerPadding: CGFloat = 14
    private static let compactContentWidth: CGFloat = 248
    private static let expandedContentWidth: CGFloat = 248
    private static let expandedContentHeight: CGFloat = 212

    func show(request: ChatContextMenuRequest, anchorRect: NSRect, in window: NSWindow) {
        ComposerEmojiPanelPresenter.shared.dismiss(animated: false)
        dismiss(animated: false)

        parentWindow = window
        anchorScreenRect = anchorRect
        isOwnMessage = request.isOwn
        ChatContextMenuState.shared.activeMessageId = request.message.id

        let animState = ChatContextMenuAnimationState()
        animState.isOwn = request.isOwn
        self.animationState = animState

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
            animationState: animState,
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
                self?.dismiss(animated: true)
            },
            onDismiss: { [weak self] in
                self?.dismiss(animated: true)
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

        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.80)) {
                animState.isVisible = true
            }
        }

        installDismissMonitors(for: window, panel: panel)
    }

    func dismiss(animated: Bool = true) {
        dismissTask?.cancel()
        dismissTask = nil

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

        guard let activePanel = panel else {
            parentWindow = nil
            animationState = nil
            ChatContextMenuState.shared.activeMessageId = nil
            return
        }

        let activeParent = parentWindow
        let activeState = animationState
        panel = nil
        parentWindow = nil
        animationState = nil
        ChatContextMenuState.shared.activeMessageId = nil

        activePanel.ignoresMouseEvents = true

        if animated, let activeState {
            withAnimation(.easeOut(duration: 0.11)) {
                activeState.isVisible = false
            }
            dismissTask = Task {
                try? await Task.sleep(for: .milliseconds(120))
                await MainActor.run {
                    activeParent?.removeChildWindow(activePanel)
                    activePanel.orderOut(nil)
                }
            }
        } else {
            activeParent?.removeChildWindow(activePanel)
            activePanel.orderOut(nil)
        }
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

        // Anchor menu to the bubble's NSRect: align trailing for own messages, leading for partner.
        let gap: CGFloat = 6
        var contentOriginX = isOwnMessage
            ? (anchorScreenRect.maxX - contentSize.width)
            : anchorScreenRect.minX

        // Prefer placing below the bubble; flip above if not enough room below.
        let belowY = anchorScreenRect.minY - contentSize.height - gap
        let aboveY = anchorScreenRect.maxY + gap
        var contentOriginY: CGFloat
        let placedAbove: Bool
        if belowY >= bounds.minY {
            contentOriginY = belowY
            placedAbove = false
        } else if aboveY + contentSize.height <= bounds.maxY {
            contentOriginY = aboveY
            placedAbove = true
        } else {
            contentOriginY = belowY
            placedAbove = false
        }
        animationState?.placedAbove = placedAbove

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
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1.0)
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
    @Bindable var animationState: ChatContextMenuAnimationState
    let recentEmojis: [String]
    let outerPadding: CGFloat
    let compactWidth: CGFloat
    let expandedWidth: CGFloat
    let expandedHeight: CGFloat
    let onToggleExpanded: (Bool) -> Void
    let onSelectReaction: (String) -> Void
    let onDismiss: () -> Void

    @State private var hoveredEmoji: String? = nil
    @State private var hoveredAction: String? = nil
    @State private var isExpandButtonHovered: Bool = false
    @State private var selectedCategory: ChatEmojiCategory = .recent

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

    private var glassTint: Color {
        request.colorScheme == .dark
            ? Color(hex: 0x0E1016).opacity(0.22)
            : Color.white.opacity(0.22)
    }

    private var cardBorder: Color {
        request.colorScheme == .dark
            ? Color.white.opacity(0.14)
            : Color.black.opacity(0.10)
    }

    private var cardDivider: Color {
        request.colorScheme == .dark
            ? Color.white.opacity(0.10)
            : Color.black.opacity(0.08)
    }

    private var hoverFill: Color {
        request.colorScheme == .dark
            ? Color.white.opacity(0.11)
            : Color.black.opacity(0.07)
    }

    private var shadowColor: Color {
        Color.black.opacity(request.colorScheme == .dark ? 0.36 : 0.14)
    }

    var body: some View {
        let scaleAnchor: UnitPoint = if animationState.placedAbove {
            animationState.isOwn ? .bottomTrailing : .bottomLeading
        } else {
            animationState.isOwn ? .topTrailing : .topLeading
        }
        Group {
            if animationState.isExpanded {
                expandedPickerCard
                    .frame(width: expandedWidth, height: expandedHeight)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: animationState.placedAbove ? .bottom : .top)))
            } else {
                compactMenuStack
                    .frame(width: compactWidth)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: animationState.placedAbove ? .bottom : .top)))
            }
        }
        .scaleEffect(animationState.isVisible ? 1.0 : 0.92, anchor: scaleAnchor)
        .opacity(animationState.isVisible ? 1.0 : 0.0)
        .animation(.spring(response: 0.26, dampingFraction: 0.84), value: animationState.isExpanded)
        .padding(outerPadding)
        .environment(\.colorScheme, request.colorScheme)
    }

    private var compactMenuStack: some View {
        VStack(alignment: .leading, spacing: 8) {
            quickReactionsStrip(expanded: false)
                .padding(.horizontal, 8)
                .frame(height: 44)
                .background {
                    ZStack {
                        NativeGlassBackground(
                            colorScheme: request.colorScheme,
                            cornerRadius: 22
                        )
                        Capsule().fill(glassTint)
                    }
                    .clipShape(Capsule())
                }
                .overlay(
                    Capsule()
                        .strokeBorder(cardBorder, lineWidth: 0.65)
                )
                .shadow(color: shadowColor, radius: 13, x: 0, y: 5)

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
                    id: "pin",
                    title: request.isPinned ? "открепить" : "закрепить",
                    systemImage: request.isPinned ? "pin.slash" : "pin"
                ) {
                    request.onPin()
                    onDismiss()
                }

                actionRow(
                    id: "copy",
                    title: "копировать",
                    systemImage: "doc.on.doc"
                ) {
                    request.onCopy()
                    onDismiss()
                }

                if request.isOwn, let onDelete = request.onDelete {
                    actionRow(
                        id: "delete",
                        title: "удалить",
                        systemImage: "trash",
                        isDestructive: true
                    ) {
                        onDelete()
                        onDismiss()
                    }
                }
            }
            .padding(6)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                ZStack {
                    NativeGlassBackground(
                        colorScheme: request.colorScheme,
                        cornerRadius: 14
                    )
                    shape.fill(glassTint)
                }
                .clipShape(shape)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(cardBorder, lineWidth: 0.65)
            )
            .shadow(color: shadowColor, radius: 14, x: 0, y: 6)
        }
    }

    private var expandedPickerCard: some View {
        let currentEmojis = selectedCategory.emojis(recents: recentEmojis)
        return VStack(spacing: 0) {
            quickReactionsStrip(expanded: true)
                .padding(.horizontal, 8)
                .frame(height: 38)

            Rectangle()
                .fill(cardDivider)
                .frame(height: 0.65)

            HStack(spacing: 2) {
                ForEach(ChatEmojiCategory.allCases) { category in
                    let isSelected = selectedCategory == category
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            selectedCategory = category
                        }
                    } label: {
                        Image(systemName: category.icon)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? palette.accent : palette.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? palette.accent.opacity(0.16) : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(category.title)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)

            Rectangle()
                .fill(cardDivider)
                .frame(height: 0.65)

            ScrollView(.vertical, showsIndicators: true) {
                emojiGrid(currentEmojis, idPrefix: selectedCategory.rawValue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
            }
        }
        .background {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            ZStack {
                NativeGlassBackground(
                    colorScheme: request.colorScheme,
                    cornerRadius: 16
                )
                shape.fill(glassTint)
            }
            .clipShape(shape)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.65)
        )
        .shadow(color: shadowColor, radius: 16, x: 0, y: 7)
    }

    private func quickReactionsStrip(expanded: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(chatContextQuickReactions, id: \.self) { emoji in
                emojiButton(emoji, cellKey: "quick-\(emoji)", fontSize: 18, size: 30)
            }

            Spacer(minLength: 2)

            Button {
                let next = !animationState.isExpanded
                withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                    animationState.isExpanded = next
                }
                onToggleExpanded(next)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .rotationEffect(.degrees(expanded ? 45 : 0))
                    .frame(width: 26, height: 26)
                    .background(
                        Circle()
                            .fill(isExpandButtonHovered ? hoverFill : palette.surfaceMuted)
                    )
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isExpandButtonHovered = hovering
                }
            }
            .help(expanded ? "свернуть" : "больше реакций")
        }
    }

    private func emojiGrid(_ emojis: [String], idPrefix: String) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(emojis, id: \.self) { emoji in
                emojiButton(emoji, cellKey: "\(idPrefix)-\(emoji)", fontSize: 18, size: 28)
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
                                ? palette.accent.opacity(0.24)
                                : (isHovered && allowed ? hoverFill : Color.clear)
                        )
                )
                .overlay(
                    Circle()
                        .strokeBorder(reacted ? palette.accent.opacity(0.65) : Color.clear, lineWidth: 1)
                )
                .scaleEffect(isHovered && allowed ? 1.18 : 1.0)
                .animation(.spring(response: 0.2, dampingFraction: 0.68), value: isHovered)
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
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredAction == id
        let fgColor: Color = isDestructive ? AppPalette.danger : palette.foreground
        let iconColor: Color = isDestructive
            ? AppPalette.danger
            : (isHovered ? palette.foreground : palette.secondary)
        return Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(iconColor)
                    .frame(width: 18, alignment: .center)
                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(fgColor)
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

private struct NativeGlassBackground: NSViewRepresentable {
    let colorScheme: ColorScheme
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.wantsLayer = true
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = true
        configure(view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        configure(nsView)
    }

    private func configure(_ view: NSVisualEffectView) {
        let opaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        view.material = colorScheme == .dark ? .hudWindow : .popover
        view.blendingMode = .behindWindow
        view.state = opaque ? .inactive : .active
        view.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        view.layer?.backgroundColor = opaque
            ? (colorScheme == .dark ? NSColor(calibratedWhite: 0.12, alpha: 1.0).cgColor : NSColor(calibratedWhite: 0.96, alpha: 1.0).cgColor)
            : nil
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
    }
}

extension View {
    func onMessageRightClick(
        bubbleAnchor: MessageBubbleAnchorBox? = nil,
        onForceTouch: (() -> Void)? = nil,
        onForceTouchProgress: ((CGFloat) -> Void)? = nil,
        onSwipeReplyChanged: ((CGFloat, CGFloat, Bool) -> Void)? = nil,
        onSwipeReplyEnded: ((Bool) -> Void)? = nil,
        _ handler: @escaping (NSRect, NSWindow) -> Void
    ) -> some View {
        overlay {
            MessageRightClickCatcher(
                bubbleAnchor: bubbleAnchor,
                onRightClick: handler,
                onForceTouch: onForceTouch,
                onForceTouchProgress: onForceTouchProgress,
                onSwipeReplyChanged: onSwipeReplyChanged,
                onSwipeReplyEnded: onSwipeReplyEnded
            )
        }
    }
}

private struct MessageRightClickCatcher: NSViewRepresentable {
    let bubbleAnchor: MessageBubbleAnchorBox?
    let onRightClick: (NSRect, NSWindow) -> Void
    let onForceTouch: (() -> Void)?
    let onForceTouchProgress: ((CGFloat) -> Void)?
    let onSwipeReplyChanged: ((CGFloat, CGFloat, Bool) -> Void)?
    let onSwipeReplyEnded: ((Bool) -> Void)?

    func makeNSView(context: Context) -> RightClickCatcherNSView {
        let view = RightClickCatcherNSView()
        applyCallbacks(to: view)
        return view
    }

    func updateNSView(_ nsView: RightClickCatcherNSView, context: Context) {
        applyCallbacks(to: nsView)
    }

    private func applyCallbacks(to view: RightClickCatcherNSView) {
        view.bubbleAnchor = bubbleAnchor
        view.onRightClick = onRightClick
        view.onForceTouch = onForceTouch
        view.onForceTouchProgress = onForceTouchProgress
        view.onSwipeReplyChanged = onSwipeReplyChanged
        view.onSwipeReplyEnded = onSwipeReplyEnded
    }
}

@MainActor
private final class MessageForceTouchCoordinator {
    static let shared = MessageForceTouchCoordinator()

    private final class WeakBox {
        weak var view: RightClickCatcherNSView?
        init(_ view: RightClickCatcherNSView) { self.view = view }
    }

    private enum SwipeAxis {
        case undecided
        case horizontal
        case vertical
    }

    private static let deepClickConfiguration = NSPressureConfiguration(pressureBehavior: .primaryDeepClick)
    private static let quickLookEventMask = NSEvent.EventTypeMask(rawValue: UInt64(1) << UInt64(NSEvent.EventType.quickLook.rawValue))

    private static let forceDragCancelDistance: CGFloat = 8
    private static let swipeAxisLockDistance: CGFloat = 4.0
    private static let swipeTriggerThreshold: CGFloat = 46
    private static let swipeCancelThreshold: CGFloat = 35
    private static let swipeLinearLimit: CGFloat = 38
    private static let swipeMaxVisualOffset: CGFloat = 64

    private var boxes: [ObjectIdentifier: WeakBox] = [:]
    private var localMonitor: Any?

    // Force Touch state
    private weak var activeForceView: RightClickCatcherNSView?
    private var isLeftMousePressed: Bool = false
    private var pressStartLocation: NSPoint = .zero
    private var cancelledForceByDrag: Bool = false
    private var triggeredInCurrentPress: Bool = false

    // Two-finger trackpad swipe-to-reply state
    private var swipeAxis: SwipeAxis = .undecided
    private weak var activeSwipeView: RightClickCatcherNSView?
    private var swipeAccumX: CGFloat = 0
    private var swipeAccumY: CGFloat = 0
    private var swipeRawX: CGFloat = 0
    private var swipeThresholdReached: Bool = false
    private var suppressMomentumAfterSwipe: Bool = false

    func register(_ view: RightClickCatcherNSView) {
        boxes[ObjectIdentifier(view)] = WeakBox(view)
        ensureMonitor()
    }

    func unregister(_ view: RightClickCatcherNSView) {
        boxes.removeValue(forKey: ObjectIdentifier(view))
        if activeForceView === view {
            resetForceTouchState()
        }
        if activeSwipeView === view {
            resetSwipeState(notifyCancel: false, suppressMomentum: false)
        }
        if boxes.isEmpty {
            removeMonitor()
        }
    }

    private func pruneDead() {
        boxes = boxes.filter { $0.value.view != nil }
    }

    private func ensureMonitor() {
        guard localMonitor == nil else { return }
        var mask: NSEvent.EventTypeMask = [.pressure, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .scrollWheel]
        mask.formUnion(Self.quickLookEventMask)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
    }

    private func removeMonitor() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        resetForceTouchState()
        resetSwipeState(notifyCancel: false, suppressMomentum: false)
    }

    private func resolveWindowAndLocation(for event: NSEvent) -> (NSWindow, NSPoint)? {
        if let window = event.window {
            return (window, event.locationInWindow)
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            return (window, window.convertPoint(fromScreen: NSEvent.mouseLocation))
        }
        return nil
    }

    private func resetForceTouchState() {
        activeForceView?.updateForceTouchProgress(0)
        activeForceView = nil
        isLeftMousePressed = false
        cancelledForceByDrag = false
        triggeredInCurrentPress = false
    }

    private func resetSwipeState(notifyCancel: Bool, suppressMomentum: Bool) {
        if notifyCancel, let view = activeSwipeView, swipeAxis == .horizontal {
            view.endSwipeReply(shouldTrigger: false)
        }
        swipeAxis = .undecided
        activeSwipeView = nil
        swipeAccumX = 0
        swipeAccumY = 0
        swipeRawX = 0
        swipeThresholdReached = false
        suppressMomentumAfterSwipe = suppressMomentum
    }

    private func rubberBandOffset(for rawLeftDistance: CGFloat) -> CGFloat {
        guard rawLeftDistance > 0 else { return 0 }
        if rawLeftDistance <= Self.swipeLinearLimit {
            return -rawLeftDistance
        }
        let excess = rawLeftDistance - Self.swipeLinearLimit
        let extraMax = Self.swipeMaxVisualOffset - Self.swipeLinearLimit
        return -(Self.swipeLinearLimit + extraMax * (1 - exp(-excess / 42)))
    }

    private func installDeepClickPressure(in window: NSWindow, at location: NSPoint, catcher: RightClickCatcherNSView) {
        catcher.installDeepClickPressureConfiguration()
        if let contentView = window.contentView {
            let pointInContent = contentView.convert(location, from: nil)
            var current = contentView.hitTest(pointInContent)
            while let view = current {
                if view.pressureConfiguration?.pressureBehavior != .primaryDeepClick {
                    view.pressureConfiguration = Self.deepClickConfiguration
                }
                if view is NSScrollView || view === contentView {
                    break
                }
                current = view.superview
            }
        }
        Self.deepClickConfiguration.set()
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .leftMouseDown:
            activeForceView?.updateForceTouchProgress(0)
            activeForceView = nil
            triggeredInCurrentPress = false
            cancelledForceByDrag = false
            isLeftMousePressed = true

            guard !event.modifierFlags.contains(.control),
                  !ChatContextMenuPresenter.shared.isPresented,
                  let (targetWindow, location) = resolveWindowAndLocation(for: event),
                  targetWindow.attachedSheet == nil,
                  let targetView = hitView(at: location, in: targetWindow, requiringForceTouch: true) else {
                return event
            }
            installDeepClickPressure(in: targetWindow, at: location, catcher: targetView)
            activeForceView = targetView
            pressStartLocation = location
            return event

        case .leftMouseDragged:
            if triggeredInCurrentPress {
                return nil
            }
            if activeForceView != nil,
               !cancelledForceByDrag,
               let (_, location) = resolveWindowAndLocation(for: event) {
                if hypot(location.x - pressStartLocation.x, location.y - pressStartLocation.y) > Self.forceDragCancelDistance {
                    cancelledForceByDrag = true
                    activeForceView?.updateForceTouchProgress(0)
                }
            }
            return event

        case .leftMouseUp:
            let shouldSwallowRelease = triggeredInCurrentPress
            resetForceTouchState()
            return shouldSwallowRelease ? nil : event

        case .pressure:
            if event.stage == 0 {
                resetForceTouchState()
                return event
            }
            guard !ChatContextMenuPresenter.shared.isPresented,
                  let (targetWindow, location) = resolveWindowAndLocation(for: event),
                  targetWindow.attachedSheet == nil,
                  let targetView = activeForceView ?? hitView(at: location, in: targetWindow, requiringForceTouch: true) else {
                return event
            }
            installDeepClickPressure(in: targetWindow, at: location, catcher: targetView)
            if activeForceView == nil {
                activeForceView = targetView
            }
            if event.stage == 1 {
                if !cancelledForceByDrag && !triggeredInCurrentPress {
                    let progress = min(max(CGFloat(event.stageTransition), 0), 1)
                    targetView.updateForceTouchProgress(progress)
                }
                return nil
            }
            guard event.stage >= 2 else {
                return nil
            }
            // Swallow stage >= 2 over any message row so macOS Look Up never pops up.
            if !cancelledForceByDrag && !triggeredInCurrentPress {
                triggeredInCurrentPress = true
                targetView.updateForceTouchProgress(0)
                targetView.triggerForceTouch()
            }
            return nil

        case .quickLook:
            guard let (targetWindow, location) = resolveWindowAndLocation(for: event),
                  targetWindow.attachedSheet == nil,
                  let targetView = activeForceView ?? hitView(at: location, in: targetWindow, requiringForceTouch: true) else {
                return event
            }
            if !ChatContextMenuPresenter.shared.isPresented,
               !cancelledForceByDrag,
               !triggeredInCurrentPress,
               isLeftMousePressed || (NSEvent.pressedMouseButtons & 1) != 0 {
                triggeredInCurrentPress = true
                targetView.updateForceTouchProgress(0)
                targetView.triggerForceTouch()
            }
            // Always swallow Quick Look over message rows.
            return nil

        case .scrollWheel:
            return handleScrollWheel(event)

        default:
            return event
        }
    }

    private func handleScrollWheel(_ event: NSEvent) -> NSEvent? {
        guard event.hasPreciseScrollingDeltas else {
            return event
        }
        guard !ChatContextMenuPresenter.shared.isPresented else {
            if swipeAxis == .horizontal {
                resetSwipeState(notifyCancel: true, suppressMomentum: false)
            }
            return event
        }

        if event.momentumPhase != [] {
            if suppressMomentumAfterSwipe {
                if event.momentumPhase == .ended || event.momentumPhase == .cancelled {
                    suppressMomentumAfterSwipe = false
                }
                return nil
            }
            return event
        }

        if event.phase == .mayBegin || event.phase == .began {
            resetSwipeState(notifyCancel: activeSwipeView != nil, suppressMomentum: false)
            if let (window, location) = resolveWindowAndLocation(for: event), window.attachedSheet == nil {
                activeSwipeView = hitView(at: location, in: window, requiringSwipe: true)
            }
            if event.phase == .mayBegin || (event.scrollingDeltaX == 0 && event.scrollingDeltaY == 0) {
                return event
            }
        }

        if event.phase == .ended || event.phase == .cancelled {
            if swipeAxis == .horizontal {
                let view = activeSwipeView
                let shouldTrigger = swipeThresholdReached && event.phase == .ended
                resetSwipeState(notifyCancel: false, suppressMomentum: true)
                view?.endSwipeReply(shouldTrigger: shouldTrigger)
                return nil
            }
            resetSwipeState(notifyCancel: false, suppressMomentum: false)
            return event
        }

        guard event.phase == .changed || event.phase == .began else {
            return event
        }

        if swipeAxis == .vertical {
            return event
        }

        let fingerDeltaX = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        let deltaY = event.scrollingDeltaY
        var justLockedHorizontal = false

        if swipeAxis == .undecided {
            if activeSwipeView == nil {
                if let (window, location) = resolveWindowAndLocation(for: event), window.attachedSheet == nil {
                    activeSwipeView = hitView(at: location, in: window, requiringSwipe: true)
                }
                if activeSwipeView == nil {
                    swipeAxis = .vertical
                    return event
                }
            }
            swipeAccumX += fingerDeltaX
            swipeAccumY += deltaY
            if hypot(swipeAccumX, swipeAccumY) < Self.swipeAxisLockDistance {
                return event
            }
            if abs(swipeAccumX) > abs(swipeAccumY) * 1.25 && swipeAccumX < 0 {
                swipeAxis = .horizontal
                swipeRawX = swipeAccumX
                justLockedHorizontal = true
            } else {
                swipeAxis = .vertical
                activeSwipeView = nil
                return event
            }
        }

        guard let view = activeSwipeView else {
            resetSwipeState(notifyCancel: false, suppressMomentum: false)
            return event
        }

        if !justLockedHorizontal {
            swipeRawX = min(0, swipeRawX + fingerDeltaX)
        }
        let visualOffset = rubberBandOffset(for: -swipeRawX)
        let progress = min(max(-visualOffset / Self.swipeTriggerThreshold, 0), 1)

        if !swipeThresholdReached && -visualOffset >= Self.swipeTriggerThreshold {
            swipeThresholdReached = true
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        } else if swipeThresholdReached && -visualOffset < Self.swipeCancelThreshold {
            swipeThresholdReached = false
        }

        view.updateSwipeReply(offsetX: visualOffset, progress: progress, thresholdReached: swipeThresholdReached)
        return nil
    }

    private func hitView(
        at locationInWindow: NSPoint,
        in window: NSWindow,
        requiringForceTouch: Bool = false,
        requiringSwipe: Bool = false
    ) -> RightClickCatcherNSView? {
        pruneDead()
        for box in boxes.values {
            guard let view = box.view,
                  view.window === window,
                  !view.isHiddenOrHasHiddenAncestor else {
                continue
            }
            if requiringForceTouch && view.onForceTouch == nil {
                continue
            }
            if requiringSwipe && view.onSwipeReplyChanged == nil {
                continue
            }
            let localPoint = view.convert(locationInWindow, from: nil)
            // On macOS 14+, NSView.clipsToBounds defaults to false, so view.visibleRect
            // expands to the enclosing scroll clip view instead of clamping to view.bounds.
            let visibleBounds = view.bounds.intersection(view.visibleRect)
            if !visibleBounds.isNull && !visibleBounds.isEmpty && visibleBounds.contains(localPoint) {
                return view
            }
        }
        return nil
    }
}

@MainActor
private final class RightClickCatcherNSView: NSView {
    private static let deepClickConfiguration = NSPressureConfiguration(pressureBehavior: .primaryDeepClick)

    var bubbleAnchor: MessageBubbleAnchorBox?
    var onRightClick: (NSRect, NSWindow) -> Void = { _, _ in }
    var onForceTouch: (() -> Void)?
    var onForceTouchProgress: ((CGFloat) -> Void)?
    var onSwipeReplyChanged: ((CGFloat, CGFloat, Bool) -> Void)?
    var onSwipeReplyEnded: ((Bool) -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        pressureConfiguration = Self.deepClickConfiguration
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        pressureConfiguration = Self.deepClickConfiguration
    }

    func installDeepClickPressureConfiguration() {
        pressureConfiguration = Self.deepClickConfiguration
        if let scrollView = enclosingScrollView {
            if scrollView.pressureConfiguration?.pressureBehavior != .primaryDeepClick {
                scrollView.pressureConfiguration = Self.deepClickConfiguration
            }
            if let docView = scrollView.documentView,
               docView.pressureConfiguration?.pressureBehavior != .primaryDeepClick {
                docView.pressureConfiguration = Self.deepClickConfiguration
            }
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if superview != nil {
            installDeepClickPressureConfiguration()
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            MessageForceTouchCoordinator.shared.unregister(self)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            installDeepClickPressureConfiguration()
            MessageForceTouchCoordinator.shared.register(self)
        }
    }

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

    override func quickLook(with event: NSEvent) {
        // Absorb Quick Look over chat rows.
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            trigger(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }

    func triggerForceTouch() {
        onForceTouch?()
    }

    func updateForceTouchProgress(_ progress: CGFloat) {
        onForceTouchProgress?(progress)
    }

    func updateSwipeReply(offsetX: CGFloat, progress: CGFloat, thresholdReached: Bool) {
        onSwipeReplyChanged?(offsetX, progress, thresholdReached)
    }

    func endSwipeReply(shouldTrigger: Bool) {
        onSwipeReplyEnded?(shouldTrigger)
    }

    private func trigger(with event: NSEvent) {
        guard let window else { return }
        let anchorRect: NSRect
        if let bubbleView = bubbleAnchor?.view, let bubbleWindow = bubbleView.window {
            let rectInWindow = bubbleView.convert(bubbleView.bounds, to: nil)
            anchorRect = bubbleWindow.convertToScreen(rectInWindow)
        } else {
            let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
            anchorRect = NSRect(origin: screenPoint, size: .zero)
        }
        onRightClick(anchorRect, window)
    }
}
