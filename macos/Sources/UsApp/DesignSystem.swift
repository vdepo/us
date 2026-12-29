import AppKit
import SwiftUI

enum VisualStyle: String, CaseIterable, Identifiable {
    case liquidGlass
    case editorial

    var id: String { rawValue }

    var label: String {
        switch self {
        case .liquidGlass: return "liquid glass"
        case .editorial: return "editorial"
        }
    }
}

enum ThemeMode: String, CaseIterable, Identifiable {
    case dark
    case light
    case system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dark: return "тёмная"
        case .light: return "светлая"
        case .system: return "системная"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

enum AppTypography {
    static let lobbyTitle = Font.system(size: 32, weight: .semibold, design: .rounded)
    static let sheetTitle = Font.system(size: 18, weight: .semibold, design: .rounded)
    static let sectionTitle = Font.system(size: 11.5, weight: .semibold)
    static let body = Font.system(size: 13, weight: .regular)
    static let bodyMedium = Font.system(size: 13, weight: .medium)
    static let control = Font.system(size: 12, weight: .medium)
    static let controlSemibold = Font.system(size: 12, weight: .semibold)
    static let caption = Font.system(size: 11.5, weight: .medium)
    static let micro = Font.system(size: 10.5, weight: .medium)
    static let monoMicro = Font.system(size: 10.5, weight: .medium, design: .monospaced)
}

struct AppPalette {
    let colorScheme: ColorScheme

    static let accent = Color(hex: 0xE07A5F)
    static let accentTop = Color(hex: 0xE88B72)
    static let accentBottom = Color(hex: 0xC9644B)

    static let success = Color(hex: 0x30D158)
    static let warning = Color(hex: 0xE8A85A)
    static let danger = Color(hex: 0xFF453A)

    var isDark: Bool { colorScheme == .dark }

    var background: Color {
        isDark ? Color(hex: 0x111216) : Color(hex: 0xF5F6F9)
    }

    var cinemaStage: Color {
        isDark ? Color(hex: 0x0B0C0F) : Color(hex: 0x0E0F13)
    }

    var foreground: Color {
        isDark ? Color(hex: 0xF4F5F7) : Color(hex: 0x14161B)
    }

    var secondary: Color {
        foreground.opacity(isDark ? 0.54 : 0.54)
    }

    var tertiary: Color {
        foreground.opacity(isDark ? 0.34 : 0.40)
    }

    var surface: Color {
        isDark ? Color(hex: 0x181A20) : Color(hex: 0xFFFFFF)
    }

    var surfaceMuted: Color {
        isDark ? Color.white.opacity(0.06) : Color(hex: 0x14161B).opacity(0.05)
    }

    var panelBackground: Color {
        isDark ? Color(hex: 0x14161C) : Color(hex: 0xF0F2F6)
    }

    var cardSurface: Color {
        isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.84)
    }

    var hoverSurface: Color {
        isDark ? Color.white.opacity(0.075) : Color(hex: 0x14161B).opacity(0.055)
    }

    var accentSoft: Color {
        Color(hex: isDark ? 0x5C8DFF : 0x326BFF).opacity(isDark ? 0.20 : 0.12)
    }

    var primaryButtonBg: Color {
        isDark ? Color(hex: 0xF5F5F7) : Color(hex: 0x14161B)
    }

    var primaryButtonFg: Color {
        isDark ? Color(hex: 0x111216) : Color.white
    }

    var activeSegmentBg: Color {
        isDark ? Color.white.opacity(0.15) : Color.white.opacity(0.96)
    }

    var glassCardBg: Color {
        isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.82)
    }

    var glassControlBg: Color {
        isDark ? Color.white.opacity(0.085) : Color(hex: 0x14161B).opacity(0.055)
    }

    var ownBubbleBg: Color {
        isDark ? Color(hex: 0x2B5278) : Color(hex: 0x16181F)
    }

    var ownBubbleGradient: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [Color(hex: 0x2F5882), Color(hex: 0x274A6E)]
                : [Color(hex: 0x21242D), Color(hex: 0x14161B)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var ownBubbleFg: Color {
        Color.white
    }

    var ownBubbleBorder: Color {
        isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
    }

    var liquidAccentGradient: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [Color(hex: 0x5C8DFF), Color(hex: 0xFF8E5B)]
                : [Color(hex: 0x326BFF), Color(hex: 0xFF7D42)],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    var ambientGlow: Color {
        Color.white.opacity(isDark ? 0.06 : 0.04)
    }

    var inputBackground: Color {
        isDark ? Color.white.opacity(0.06) : Color.white.opacity(0.88)
    }

    var composerBackground: Color {
        isDark ? Color(hex: 0x181A22).opacity(0.94) : Color.white.opacity(0.94)
    }

    var composerBorder: Color {
        isDark ? Color.white.opacity(0.12) : Color(hex: 0x14161B).opacity(0.10)
    }

    var otherBubble: Color {
        isDark ? Color(hex: 0x1F2128) : Color(hex: 0x14161B).opacity(0.068)
    }

    var otherBubbleBorder: Color {
        isDark ? Color.white.opacity(0.075) : Color(hex: 0x14161B).opacity(0.085)
    }

    var border: Color {
        isDark ? Color.white.opacity(0.10) : Color(hex: 0x14161B).opacity(0.085)
    }

    var specularBorder: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(isDark ? 0.20 : 0.72),
                Color.white.opacity(isDark ? 0.07 : 0.16),
                Color.white.opacity(isDark ? 0.03 : 0.06)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var divider: Color {
        isDark ? Color.white.opacity(0.07) : Color(hex: 0x1C1F24).opacity(0.08)
    }

    var shadow: Color {
        isDark ? Color.black.opacity(0.45) : Color.black.opacity(0.08)
    }

    var glassTint: Color {
        isDark ? Color(hex: 0x18181B).opacity(0.46) : Color(hex: 0xF3F4F6).opacity(0.50)
    }

    var hudPillBackground: Color {
        isDark ? Color(hex: 0x141417).opacity(0.78) : Color.white.opacity(0.84)
    }

    var toastTint: Color {
        isDark ? Color(hex: 0x121215).opacity(0.86) : Color(hex: 0xF8F9FB).opacity(0.90)
    }

    var toastBorder: Color {
        isDark ? Color.white.opacity(0.14) : Color(hex: 0x1C1F24).opacity(0.12)
    }

    static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accentTop, accentBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

struct AdaptiveGlassSurface<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S
    var prominent: Bool = false

    func body(content: Content) -> some View {
        let palette = AppPalette(colorScheme: colorScheme)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.tint(palette.glassTint), in: shape)
                .overlay(
                    shape.strokeBorder(palette.specularBorder, lineWidth: 0.75)
                )
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(palette.surface.opacity(prominent ? 0.82 : 0.68), in: shape)
                .overlay(
                    shape.strokeBorder(palette.specularBorder, lineWidth: 0.85)
                )
                .shadow(color: palette.shadow, radius: prominent ? 12 : 6, x: 0, y: 3)
        }
        #else
        content
            .background(.ultraThinMaterial, in: shape)
            .background(palette.surface.opacity(prominent ? 0.82 : 0.68), in: shape)
            .overlay(
                shape.strokeBorder(palette.specularBorder, lineWidth: 0.85)
            )
            .shadow(color: palette.shadow, radius: prominent ? 12 : 6, x: 0, y: 3)
        #endif
    }
}

struct CinemaToastGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S

    func body(content: Content) -> some View {
        let palette = AppPalette(colorScheme: colorScheme)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.tint(palette.toastTint), in: shape)
                .shadow(color: Color.black.opacity(palette.isDark ? 0.48 : 0.16), radius: 14, x: 0, y: 6)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(palette.toastTint, in: shape)
                .overlay(
                    shape.strokeBorder(palette.toastBorder, lineWidth: 0.85)
                )
                .shadow(color: Color.black.opacity(palette.isDark ? 0.48 : 0.16), radius: 14, x: 0, y: 6)
        }
        #else
        content
            .background(.ultraThinMaterial, in: shape)
            .background(palette.toastTint, in: shape)
            .overlay(
                shape.strokeBorder(palette.toastBorder, lineWidth: 0.85)
            )
            .shadow(color: Color.black.opacity(palette.isDark ? 0.48 : 0.16), radius: 14, x: 0, y: 6)
        #endif
    }
}

extension View {
    func adaptiveGlass(cornerRadius: CGFloat = 12, prominent: Bool = false) -> some View {
        modifier(AdaptiveGlassSurface(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            prominent: prominent
        ))
    }

    func adaptiveGlassCapsule(prominent: Bool = false) -> some View {
        modifier(AdaptiveGlassSurface(shape: Capsule(), prominent: prominent))
    }

    func cinemaToastGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(CinemaToastGlass(shape: shape))
    }

    func subtleHoverBackground(cornerRadius: CGFloat = 8) -> some View {
        modifier(SubtleHoverBackground(cornerRadius: cornerRadius))
    }
}

struct LiquidArtAuraView: View {
    let isDark: Bool
    @State private var drift = false

    var body: some View {
        ZStack {
            // Cobalt liquid lobe
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hex: 0x3872FF).opacity(isDark ? 0.42 : 0.72),
                            Color(hex: 0x3872FF).opacity(isDark ? 0.12 : 0.22),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 8,
                        endRadius: 110
                    )
                )
                .frame(width: 210, height: 150)
                .offset(x: drift ? -24 : -42, y: drift ? -12 : 4)

            // Tangerine liquid lobe
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hex: 0xFF7E42).opacity(isDark ? 0.36 : 0.68),
                            Color(hex: 0xFFA866).opacity(isDark ? 0.10 : 0.22),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 8,
                        endRadius: 105
                    )
                )
                .frame(width: 200, height: 145)
                .offset(x: drift ? 38 : 22, y: drift ? 8 : -8)

            // Soft white optical core
            Circle()
                .fill(Color.white.opacity(isDark ? 0.08 : 0.55))
                .frame(width: 96, height: 96)
        }
        .blur(radius: 28)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 7.5).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }
}

struct PartnerStickerBadge: View {
    let user: UserProfile
    let isPartner: Bool
    let angle: Double
    let isDark: Bool

    @State private var isHovered = false

    private var tintBg: Color {
        if isDark {
            return isPartner ? Color(hex: 0x2A232B) : Color(hex: 0x262520)
        }
        return isPartner ? Color(hex: 0xFFE8EC) : Color(hex: 0xFFF6D6)
    }

    var body: some View {
        HStack(spacing: 6) {
            AvatarView(avatar: user.avatar, name: user.name, size: 20, showPulse: false)
            Text(user.name)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isDark ? Color.white.opacity(0.92) : Color(hex: 0x1A1A1A))
                .lineLimit(1)
            if isPartner {
                Circle()
                    .fill(AppPalette.success)
                    .frame(width: 6, height: 6)
            }
        }
        .padding(.leading, 5)
        .padding(.trailing, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(tintBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(isDark ? 0.24 : 0.96), lineWidth: isDark ? 1.5 : 2.5)
                )
        )
        .shadow(color: Color.black.opacity(isDark ? 0.34 : 0.12), radius: isHovered ? 12 : 7, x: 0, y: isHovered ? 6 : 3)
        .rotationEffect(.degrees(isHovered ? 0 : angle))
        .scaleEffect(isHovered ? 1.05 : 1.0)
        .offset(y: isHovered ? -2 : 0)
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

struct SubtleHoverBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let palette = AppPalette(colorScheme: colorScheme)
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(isHovered ? palette.hoverSurface : Color.clear)
            )
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.14)) {
                    isHovered = hovering
                }
            }
    }
}

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
    }
}

struct WindowFullscreenObserver: NSViewRepresentable {
    var isMiniMode: Bool = false
    let onChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeNSView(context: Context) -> NSView {
        let view = ObserverView()
        view.onAttach = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
            coordinator?.applyMiniMode(isMiniMode)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.applyMiniMode(isMiniMode)
    }

    @MainActor
    final class Coordinator {
        var onChange: (Bool) -> Void
        private weak var observedWindow: NSWindow?
        private nonisolated(unsafe) var tokens: [NSObjectProtocol] = []
        private var currentMiniMode: Bool = false
        private var savedNormalFrame: NSRect?
        private var savedMiniFrame: NSRect?

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
        }

        deinit {
            let nc = NotificationCenter.default
            for token in tokens {
                nc.removeObserver(token)
            }
        }

        func attach(to window: NSWindow?) {
            guard observedWindow !== window else { return }
            let nc = NotificationCenter.default
            for token in tokens {
                nc.removeObserver(token)
            }
            tokens.removeAll()
            observedWindow = window
            guard let window else { return }

            configureCinemaWindow(window)
            AppDelegate.shared?.registerMainWindow(window)
            onChange(window.styleMask.contains(.fullScreen))

            tokens.append(nc.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.onChange(true) }
            })
            tokens.append(nc.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.onChange(true) }
            })
            tokens.append(nc.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.onChange(false) }
            })
            tokens.append(nc.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.onChange(false) }
            })
        }

        func applyMiniMode(_ mini: Bool) {
            guard let window = observedWindow, currentMiniMode != mini else { return }
            if mini && window.styleMask.contains(.fullScreen) { return }
            currentMiniMode = mini

            if mini {
                savedNormalFrame = window.frame
                window.level = .floating
                window.collectionBehavior.insert(.canJoinAllSpaces)
                window.standardWindowButton(.closeButton)?.isHidden = true
                window.standardWindowButton(.miniaturizeButton)?.isHidden = true
                window.standardWindowButton(.zoomButton)?.isHidden = true
                window.minSize = NSSize(width: 320, height: 180)

                let targetFrame: NSRect
                if let saved = savedMiniFrame {
                    targetFrame = saved
                } else if let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
                    let w: CGFloat = 420
                    let h: CGFloat = 236
                    targetFrame = NSRect(
                        x: visible.maxX - w - 22,
                        y: visible.minY + 22,
                        width: w,
                        height: h
                    )
                } else {
                    targetFrame = NSRect(x: window.frame.minX, y: window.frame.minY, width: 420, height: 236)
                }
                window.setFrame(targetFrame, display: true, animate: true)
            } else {
                savedMiniFrame = window.frame
                window.level = .normal
                window.collectionBehavior.remove(.canJoinAllSpaces)
                window.standardWindowButton(.closeButton)?.isHidden = false
                window.standardWindowButton(.miniaturizeButton)?.isHidden = false
                window.standardWindowButton(.zoomButton)?.isHidden = false
                window.minSize = NSSize(width: 760, height: 520)

                if let normalFrame = savedNormalFrame {
                    window.setFrame(normalFrame, display: true, animate: true)
                }
            }
        }

        private func configureCinemaWindow(_ window: NSWindow) {
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.isOpaque = true
            window.backgroundColor = NSColor(srgbRed: 0x0B / 255.0, green: 0x0B / 255.0, blue: 0x0E / 255.0, alpha: 1.0)
        }
    }

    private final class ObserverView: NSView {
        var onAttach: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onAttach?(window)
        }
    }
}

struct WindowPointerActivityMonitor: NSViewRepresentable {
    let onActivity: () -> Void
    var onKeyDown: ((NSEvent) -> Bool)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(onActivity: onActivity, onKeyDown: onKeyDown)
    }

    func makeNSView(context: Context) -> NSView {
        let view = TrackerView()
        view.onAttach = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onActivity = onActivity
        context.coordinator.onKeyDown = onKeyDown
        if let window = nsView.window {
            context.coordinator.attach(to: window)
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    final class Coordinator {
        var onActivity: () -> Void
        var onKeyDown: ((NSEvent) -> Bool)?
        private weak var observedWindow: NSWindow?
        private nonisolated(unsafe) var monitor: Any?
        private var lastFireTime: TimeInterval = 0

        init(onActivity: @escaping () -> Void, onKeyDown: ((NSEvent) -> Bool)?) {
            self.onActivity = onActivity
            self.onKeyDown = onKeyDown
        }

        func attach(to window: NSWindow?) {
            guard observedWindow !== window else { return }
            detach()
            observedWindow = window
            guard window != nil else { return }

            monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
                guard let self, let targetWindow = self.observedWindow else { return event }
                if event.type == .keyDown {
                    let isTargetOrChild = (event.window === targetWindow) || (event.window?.parent === targetWindow)
                    if isTargetOrChild, self.onKeyDown?(event) == true {
                        return nil
                    }
                    return event
                }
                if event.type == .leftMouseDown, event.window === targetWindow {
                    if let responder = targetWindow.firstResponder as? NSView,
                       (responder is NSText || responder is NSTextField) {
                        let hit = targetWindow.contentView?.hitTest(event.locationInWindow)
                        let clickedInsideText = hit != nil && (
                            hit === responder
                            || hit!.isDescendant(of: responder)
                            || hit is NSText
                            || hit is NSTextField
                        )
                        if !clickedInsideText {
                            targetWindow.makeFirstResponder(nil)
                        }
                    }
                }
                if event.window === targetWindow || event.window == nil {
                    let now = ProcessInfo.processInfo.systemUptime
                    if now - self.lastFireTime >= 0.12 {
                        self.lastFireTime = now
                        self.onActivity()
                    }
                }
                return event
            }
        }

        func detach() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            observedWindow = nil
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }

    private final class TrackerView: NSView {
        var onAttach: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onAttach?(window)
        }
    }
}

enum AvatarStyleHelper {
    static let colorPresets: [String] = [
        "#5C6BC0",
        "#7E57C2",
        "#EC407A",
        "#EF5350",
        "#FFA726",
        "#26A69A",
        "#42A5F5",
        "#37474F"
    ]

    static func parse(_ raw: String) -> (symbol: String, hexColor: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("data:image/") {
            return ("", nil)
        }
        if let bar = trimmed.firstIndex(of: "|") {
            let sym = String(trimmed[..<bar]).trimmingCharacters(in: .whitespacesAndNewlines)
            let hex = String(trimmed[trimmed.index(after: bar)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if color(fromHex: hex) != nil {
                return (sym, hex.uppercased())
            }
            return (sym, nil)
        }
        return (trimmed, nil)
    }

    static func encode(symbol: String, hexColor: String?) -> String {
        let trimmed = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("data:image/") {
            return trimmed
        }
        if let hex = hexColor?.trimmingCharacters(in: .whitespacesAndNewlines),
           color(fromHex: hex) != nil {
            return "\(trimmed)|\(hex.uppercased())"
        }
        return trimmed
    }

    static func color(fromHex raw: String) -> Color? {
        var hex = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let val = UInt32(hex, radix: 16) else { return nil }
        return Color(hex: val)
    }

    static func hexString(from color: Color) -> String? {
        guard let nsColor = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let r = Int(round(nsColor.redComponent * 255))
        let g = Int(round(nsColor.greenComponent * 255))
        let b = Int(round(nsColor.blueComponent * 255))
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
}

struct AvatarView: View {
    let avatar: String
    let name: String
    var size: CGFloat = 28
    var showPulse: Bool = false

    @State private var pulseActive = false

    var body: some View {
        ZStack {
            if showPulse {
                Circle()
                    .stroke(AppPalette.accent.opacity(pulseActive ? 0.0 : 0.65), lineWidth: 1.5)
                    .frame(width: size + 6, height: size + 6)
                    .scaleEffect(pulseActive ? 1.24 : 0.96)
                    .animation(.easeOut(duration: 1.8).repeatForever(autoreverses: false), value: pulseActive)
                    .onAppear { pulseActive = true }
            }

            Group {
                if let img = Self.decodeDataURL(avatar) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        Circle()
                            .fill(backgroundColor.gradient)
                        Text(displaySymbol)
                            .font(.system(size: size * 0.50, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(
                Circle().stroke(
                    showPulse ? AppPalette.accent.opacity(0.85) : Color.white.opacity(0.22),
                    lineWidth: showPulse ? 1.25 : 0.85
                )
            )
        }
    }

    private var backgroundColor: Color {
        let parsed = AvatarStyleHelper.parse(avatar)
        if let hex = parsed.hexColor, let custom = AvatarStyleHelper.color(fromHex: hex) {
            return custom
        }
        return Self.colorForName(name)
    }

    private var displaySymbol: String {
        let parsed = AvatarStyleHelper.parse(avatar)
        if !parsed.symbol.isEmpty {
            return String(parsed.symbol.prefix(2))
        }
        let first = name.trimmingCharacters(in: .whitespacesAndNewlines).first
        return first.map { String($0).uppercased() } ?? "?"
    }

    private static let decodedImageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 64
        return cache
    }()

    private static func decodeDataURL(_ raw: String) -> NSImage? {
        guard raw.hasPrefix("data:image/"),
              let comma = raw.firstIndex(of: ",") else {
            return nil
        }
        let key = raw as NSString
        if let cached = decodedImageCache.object(forKey: key) {
            return cached
        }
        let b64 = String(raw[raw.index(after: comma)...])
        guard let data = Data(base64Encoded: b64),
              let image = NSImage(data: data) else {
            return nil
        }
        decodedImageCache.setObject(image, forKey: key)
        return image
    }

    private static func colorForName(_ name: String) -> Color {
        let palette: [Color] = [
            Color(hex: 0x5C6BC0),
            Color(hex: 0x7E57C2),
            Color(hex: 0xEC407A),
            Color(hex: 0x26A69A),
            Color(hex: 0x42A5F5),
            Color(hex: 0xFFA726)
        ]
        let hash = name.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        return palette[abs(hash) % palette.count]
    }
}

enum AvatarImageHelper {
    static func encodeImageToDataURL(url: URL, maxDimension: CGFloat = 96) -> String? {
        guard let image = NSImage(contentsOf: url) else { return nil }
        let targetSize = NSSize(width: maxDimension, height: maxDimension)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(targetSize.width),
            pixelsHigh: Int(targetSize.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let srcSize = image.size
        let scale = max(targetSize.width / max(srcSize.width, 1), targetSize.height / max(srcSize.height, 1))
        let drawW = srcSize.width * scale
        let drawH = srcSize.height * scale
        let drawRect = NSRect(
            x: (targetSize.width - drawW) / 2,
            y: (targetSize.height - drawH) / 2,
            width: drawW,
            height: drawH
        )
        image.draw(in: drawRect, from: .zero, operation: .copy, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.72]) else {
            return nil
        }
        return "data:image/jpeg;base64,\(jpeg.base64EncodedString())"
    }
}
