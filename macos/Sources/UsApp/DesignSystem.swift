import AppKit
import SwiftUI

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

struct AppPalette {
    let colorScheme: ColorScheme

    static let accent = Color(hex: 0x5C6BC0)
    static let accentTop = Color(hex: 0x5665B8)
    static let accentBottom = Color(hex: 0x4553A3)

    var isDark: Bool { colorScheme == .dark }

    var background: Color {
        isDark ? Color(hex: 0x141413) : Color(hex: 0xF3F4F6)
    }

    var foreground: Color {
        isDark ? Color(hex: 0xDADADA) : Color(hex: 0x1F2328)
    }

    var secondary: Color {
        foreground.opacity(isDark ? 0.56 : 0.58)
    }

    var surface: Color {
        isDark ? Color(hex: 0x1E1E1C) : Color(hex: 0xFFFFFF)
    }

    var surfaceMuted: Color {
        isDark ? Color(hex: 0x1A1A18) : Color(hex: 0xECEEF2)
    }

    var inputBackground: Color {
        isDark ? Color(hex: 0x1E1E1C).opacity(0.92) : Color.white.opacity(0.88)
    }

    var otherBubble: Color {
        isDark ? Color(hex: 0x19191B) : Color(hex: 0xE2E5EC)
    }

    var border: Color {
        isDark ? Color.white.opacity(0.11) : Color(hex: 0x1F2328).opacity(0.09)
    }

    var divider: Color {
        isDark ? Color.white.opacity(0.08) : Color(hex: 0x1F2328).opacity(0.08)
    }

    var shadow: Color {
        isDark ? Color.black.opacity(0.36) : Color.black.opacity(0.07)
    }

    var glassTint: Color {
        isDark ? Color(hex: 0x222220).opacity(0.35) : Color(hex: 0xF3F4F6).opacity(0.45)
    }

    var thoughtBubbleTint: Color {
        isDark ? Color(hex: 0x0C0C0E).opacity(0.80) : Color(hex: 0xD8DCE6).opacity(0.86)
    }

    var thoughtBubbleBorder: Color {
        isDark ? Color.white.opacity(0.18) : Color(hex: 0x1F2328).opacity(0.14)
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
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.tint(palette.glassTint), in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(palette.surface.opacity(prominent ? 0.82 : 0.68), in: shape)
                .overlay(
                    shape.strokeBorder(palette.border, lineWidth: 0.85)
                )
                .shadow(color: palette.shadow, radius: prominent ? 10 : 6, x: 0, y: 2)
        }
    }
}

struct ThoughtBubbleGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S

    func body(content: Content) -> some View {
        let palette = AppPalette(colorScheme: colorScheme)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.tint(palette.thoughtBubbleTint), in: shape)
                .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.18), radius: 14, x: 0, y: 6)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(palette.thoughtBubbleTint, in: shape)
                .overlay(
                    shape.strokeBorder(palette.thoughtBubbleBorder, lineWidth: 0.9)
                )
                .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.18), radius: 14, x: 0, y: 6)
        }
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

    func thoughtBubbleGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(ThoughtBubbleGlass(shape: shape))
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
    let onChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeNSView(context: Context) -> NSView {
        let view = ObserverView()
        view.onAttach = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onChange = onChange
    }

    @MainActor
    final class Coordinator {
        var onChange: (Bool) -> Void
        private weak var observedWindow: NSWindow?
        private var tokens: [NSObjectProtocol] = []

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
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
    }

    private final class ObserverView: NSView {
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

    var body: some View {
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
            Circle().stroke(Color.white.opacity(0.24), lineWidth: 0.85)
        )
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

    private static func decodeDataURL(_ raw: String) -> NSImage? {
        guard raw.hasPrefix("data:image/"),
              let comma = raw.firstIndex(of: ",") else {
            return nil
        }
        let b64 = String(raw[raw.index(after: comma)...])
        guard let data = Data(base64Encoded: b64) else { return nil }
        return NSImage(data: data)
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
