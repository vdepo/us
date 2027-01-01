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

enum ThemeMode: String, CaseIterable, Identifiable, Sendable {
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

enum AppIconPreset: String, CaseIterable, Identifiable, Sendable {
    case classic
    case glass
    case accent

    var id: String { rawValue }

    var label: String {
        switch self {
        case .classic: return "классика"
        case .glass: return "glass"
        case .accent: return "акцент"
        }
    }
}

enum AppIconAppearance: String, CaseIterable, Identifiable, Sendable {
    case matchTheme
    case light
    case dark
    case system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .matchTheme: return "по теме"
        case .light: return "светлая"
        case .dark: return "тёмная"
        case .system: return "система"
        }
    }
}

@MainActor
final class AppIconManager {
    static let shared = AppIconManager()

    static let presetStorageKey = "us.appIconPreset"
    static let appearanceStorageKey = "us.appIconAppearance"

    private var currentPreset: AppIconPreset = .classic
    private var currentAppearance: AppIconAppearance = .matchTheme
    private var currentThemeMode: ThemeMode = .dark
    private var currentAccentTheme: AccentTheme = .blue
    private var systemThemeObserver: NSObjectProtocol?
    private var imageCache: [String: NSImage] = [:]
    private var lastAppliedKey: String?

    private init() {}

    func isSystemDark() -> Bool {
        if let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") {
            return style.lowercased() == "dark"
        }
        return NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    func resolveIsDark(appearance: AppIconAppearance, themeMode: ThemeMode) -> Bool {
        switch appearance {
        case .light: return false
        case .dark: return true
        case .system: return isSystemDark()
        case .matchTheme:
            switch themeMode {
            case .dark: return true
            case .light: return false
            case .system: return isSystemDark()
            }
        }
    }

    func previewImage(
        preset: AppIconPreset,
        appearance: AppIconAppearance,
        themeMode: ThemeMode,
        accentTheme: AccentTheme
    ) -> NSImage? {
        let isDark = resolveIsDark(appearance: appearance, themeMode: themeMode)
        return image(for: preset, isDark: isDark, accentTheme: accentTheme)
    }

    static var isLiquidGlassOS: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
    }

    private static var shapeSuffix: String {
        isLiquidGlassOS ? "26" : "15"
    }

    func image(for preset: AppIconPreset, isDark: Bool, accentTheme: AccentTheme = .blue) -> NSImage? {
        let suffix = Self.shapeSuffix
        let key: String
        switch preset {
        case .classic:
            key = "classic-\(suffix)"
        case .glass:
            key = "glass-\(isDark ? "dark" : "light")-\(suffix)"
        case .accent:
            key = "accent-\(isDark ? "dark" : "light")-\(suffix)-\(accentTheme.rawValue)"
        }
        if let cached = imageCache[key] {
            return cached
        }

        let loaded: NSImage?
        switch preset {
        case .classic:
            loaded = loadIconFile(named: "classic-\(suffix).png") ?? loadIconFile(named: "classic.png") ?? loadClassicICNS()
        case .glass:
            loaded = loadIconFile(named: "glass-\(isDark ? "dark" : "light")-\(suffix).png")
        case .accent:
            if let base = loadIconFile(named: "accent-\(isDark ? "dark" : "light")-\(suffix).png") {
                if accentTheme == .blue {
                    loaded = base
                } else {
                    loaded = tintAccentDot(on: base, accentTheme: accentTheme, isDark: isDark)
                }
            } else {
                loaded = nil
            }
        }

        if let loaded {
            imageCache[key] = loaded
        }
        return loaded
    }

    func applySaved() {
        let d = UserDefaults.standard
        let preset = d.string(forKey: Self.presetStorageKey).flatMap(AppIconPreset.init(rawValue:)) ?? .classic
        let appearance = d.string(forKey: Self.appearanceStorageKey).flatMap(AppIconAppearance.init(rawValue:)) ?? .matchTheme
        let themeMode = d.string(forKey: AppThemeState.themeModeStorageKey).flatMap(ThemeMode.init(rawValue:)) ?? .dark
        let accentTheme = d.string(forKey: AppThemeState.accentStorageKey).flatMap(AccentTheme.init(rawValue:)) ?? .blue
        apply(preset: preset, appearance: appearance, themeMode: themeMode, accentTheme: accentTheme, persistToBundle: true)
    }

    func apply(
        preset: AppIconPreset,
        appearance: AppIconAppearance,
        themeMode: ThemeMode,
        accentTheme: AccentTheme,
        persistToBundle: Bool = true
    ) {
        currentPreset = preset
        currentAppearance = appearance
        currentThemeMode = themeMode
        currentAccentTheme = accentTheme
        ensureSystemThemeObserver()

        let isDark = resolveIsDark(appearance: appearance, themeMode: themeMode)
        let applyKey = "\(preset.rawValue)-\(isDark ? "d" : "l")-\(preset == .accent ? accentTheme.rawValue : "base")"
        if lastAppliedKey == applyKey && !persistToBundle {
            return
        }
        lastAppliedKey = applyKey

        let isPackagedApp = Bundle.main.bundlePath.hasSuffix(".app")
        let shouldPersist = persistToBundle && isPackagedApp && !RoomStore.isSnapshotMock

        if preset == .classic {
            if isPackagedApp {
                NSApp?.applicationIconImage = nil
            } else {
                NSApp?.applicationIconImage = image(for: .classic, isDark: isDark)
            }
            if shouldPersist {
                NSWorkspace.shared.setIcon(nil, forFile: Bundle.main.bundlePath, options: [])
            }
            return
        }

        guard let iconImage = image(for: preset, isDark: isDark, accentTheme: accentTheme) else {
            return
        }
        NSApp?.applicationIconImage = iconImage
        if shouldPersist {
            NSWorkspace.shared.setIcon(iconImage, forFile: Bundle.main.bundlePath, options: [])
        }
    }

    private func ensureSystemThemeObserver() {
        guard systemThemeObserver == nil else { return }
        systemThemeObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let tracksSystem = self.currentAppearance == .system ||
                    (self.currentAppearance == .matchTheme && self.currentThemeMode == .system)
                guard tracksSystem, self.currentPreset != .classic else { return }
                self.apply(
                    preset: self.currentPreset,
                    appearance: self.currentAppearance,
                    themeMode: self.currentThemeMode,
                    accentTheme: self.currentAccentTheme,
                    persistToBundle: true
                )
            }
        }
    }

    private func iconsDirectoryCandidates() -> [URL] {
        var dirs: [URL] = []
        if let resURL = Bundle.main.resourceURL {
            dirs.append(resURL.appendingPathComponent("Icons", isDirectory: true))
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        dirs.append(cwd.appendingPathComponent("Resources/Icons", isDirectory: true))
        dirs.append(cwd.appendingPathComponent("macos/Resources/Icons", isDirectory: true))

        var cursor = Bundle.main.bundleURL
        for _ in 0..<6 {
            cursor.deleteLastPathComponent()
            dirs.append(cursor.appendingPathComponent("Resources/Icons", isDirectory: true))
            dirs.append(cursor.appendingPathComponent("macos/Resources/Icons", isDirectory: true))
        }
        return dirs
    }

    private func loadIconFile(named filename: String) -> NSImage? {
        let fm = FileManager.default
        for dir in iconsDirectoryCandidates() {
            let url = dir.appendingPathComponent(filename)
            if fm.fileExists(atPath: url.path), let img = NSImage(contentsOf: url) {
                return img
            }
        }
        return nil
    }

    private func loadClassicICNS() -> NSImage? {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        let fm = FileManager.default
        for dir in iconsDirectoryCandidates() {
            let url = dir.deletingLastPathComponent().appendingPathComponent("AppIcon.icns")
            if fm.fileExists(atPath: url.path), let img = NSImage(contentsOf: url) {
                return img
            }
        }
        return nil
    }

    private func tintAccentDot(on base: NSImage, accentTheme: AccentTheme, isDark: Bool) -> NSImage {
        let size = NSSize(width: 1024, height: 1024)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 1024,
            pixelsHigh: 1024,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep, let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            return base
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high

        base.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1.0)

        // Matches SVG accent dot coordinates on 824x824 squircle grid (both macOS 15 and macOS 26/27)
        let cx: CGFloat = 768
        let cy: CGFloat = 1024 - 256
        let r: CGFloat = 42.5
        let dotRect = NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)

        // Cover default blue glow/dot with local background color, then paint tinted dot
        let bgHex: UInt32 = isDark ? 0x0F1013 : 0xF5F7FB
        let coverRect = dotRect.insetBy(dx: -16, dy: -16)
        Self.nsColor(hex: bgHex).setFill()
        NSBezierPath(ovalIn: coverRect).fill()

        let hex = accentTheme.accentHex(isDark: isDark)
        let dotColor = Self.nsColor(hex: hex)

        ctx.cgContext.saveGState()
        ctx.cgContext.setShadow(
            offset: CGSize(width: 0, height: -5),
            blur: 14,
            color: dotColor.withAlphaComponent(0.42).cgColor
        )
        dotColor.setFill()
        NSBezierPath(ovalIn: dotRect).fill()
        ctx.cgContext.restoreGState()

        if let sheen = NSGradient(colors: [
            NSColor.white.withAlphaComponent(0.42),
            NSColor.white.withAlphaComponent(0.06),
            NSColor.black.withAlphaComponent(0.14),
        ]) {
            ctx.cgContext.saveGState()
            NSBezierPath(ovalIn: dotRect).addClip()
            sheen.draw(
                fromCenter: NSPoint(x: cx - r * 0.3, y: cy + r * 0.35),
                radius: 0,
                toCenter: NSPoint(x: cx, y: cy),
                radius: r * 1.15,
                options: []
            )
            ctx.cgContext.restoreGState()
        }

        NSGraphicsContext.restoreGraphicsState()
        let result = NSImage(size: size)
        result.addRepresentation(rep)
        return result
    }

    private static func nsColor(hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

enum AccentTheme: String, CaseIterable, Identifiable, Sendable {
    case blue
    case monochrome
    case green
    case purple
    case orange
    case pink
    case teal

    var id: String { rawValue }

    var label: String {
        switch self {
        case .blue: return "синий"
        case .monochrome: return "монохром"
        case .green: return "зелёный"
        case .purple: return "фиолетовый"
        case .orange: return "оранжевый"
        case .pink: return "розовый"
        case .teal: return "бирюзовый"
        }
    }

    func accentHex(isDark: Bool) -> UInt32 {
        switch self {
        case .blue: return isDark ? 0x5EA8FF : 0x2481CC
        case .monochrome: return isDark ? 0xDCE0E8 : 0x262A33
        case .green: return isDark ? 0x4CD97B : 0x1F9450
        case .purple: return isDark ? 0xA98CFF : 0x7652D9
        case .orange: return isDark ? 0xF08B67 : 0xD4623B
        case .pink: return isDark ? 0xF472B6 : 0xCC3B81
        case .teal: return isDark ? 0x45D0D8 : 0x138A94
        }
    }

    func accentForeground(isDark: Bool) -> Color {
        if self == .monochrome && isDark {
            return Color(hex: 0x111318)
        }
        return .white
    }

    func accentFillTopHex(isDark: Bool) -> UInt32 {
        switch self {
        case .blue: return isDark ? 0x4A96F8 : 0x3A95E5
        case .monochrome: return isDark ? 0x626877 : 0x383D4A
        case .green: return isDark ? 0x39B965 : 0x2EA860
        case .purple: return isDark ? 0x8F6DF8 : 0x8B68EB
        case .orange: return isDark ? 0xE67E59 : 0xE2724B
        case .pink: return isDark ? 0xE35D9F : 0xDF5296
        case .teal: return isDark ? 0x2FB5BF : 0x209FA9
        }
    }

    func accentFillBottomHex(isDark: Bool) -> UInt32 {
        switch self {
        case .blue: return isDark ? 0x2F7BE0 : 0x2377C4
        case .monochrome: return isDark ? 0x4B515E : 0x222630
        case .green: return isDark ? 0x28984F : 0x1F8A4B
        case .purple: return isDark ? 0x714EE0 : 0x6B48C9
        case .orange: return isDark ? 0xC96240 : 0xC45631
        case .pink: return isDark ? 0xC64384 : 0xBE3678
        case .teal: return isDark ? 0x1F95A0 : 0x12818B
        }
    }

    func ownBubbleTopHex(isDark: Bool) -> UInt32 {
        switch self {
        case .blue: return isDark ? 0x2B5784 : 0x3888E0
        case .monochrome: return isDark ? 0x3A3F4B : 0x2C303B
        case .green: return isDark ? 0x235B3D : 0x279B56
        case .purple: return isDark ? 0x4B3678 : 0x825EE5
        case .orange: return isDark ? 0x6E3D2E : 0xD86840
        case .pink: return isDark ? 0x6C2D4F : 0xDC4E92
        case .teal: return isDark ? 0x1E545C : 0x1B939E
        }
    }

    func ownBubbleBottomHex(isDark: Bool) -> UInt32 {
        switch self {
        case .blue: return isDark ? 0x23476E : 0x2B74CC
        case .monochrome: return isDark ? 0x2E323C : 0x1E2129
        case .green: return isDark ? 0x1C4B32 : 0x1E8547
        case .purple: return isDark ? 0x3C2B62 : 0x6B48C9
        case .orange: return isDark ? 0x5B3124 : 0xBE522C
        case .pink: return isDark ? 0x592440 : 0xC0397A
        case .teal: return isDark ? 0x17444B : 0x127E88
        }
    }

    func ownBubbleReadReceiptColor(isDark: Bool) -> Color {
        guard isDark else { return Color.white.opacity(0.98) }
        switch self {
        case .blue: return Color(hex: 0x9BD6FF)
        case .monochrome: return Color.white.opacity(0.96)
        case .green: return Color(hex: 0x98F0B4)
        case .purple: return Color(hex: 0xD5C5FF)
        case .orange: return Color(hex: 0xFFC5AE)
        case .pink: return Color(hex: 0xFFB8DB)
        case .teal: return Color(hex: 0x9AECEF)
        }
    }

    func ownBubbleBorderColor(isDark: Bool) -> Color {
        if isDark {
            return Color.white.opacity(self == .monochrome ? 0.14 : 0.10)
        }
        return Color(hex: ownBubbleBottomHex(isDark: false)).opacity(0.28)
    }

    func ownBubbleShadowColor(isDark: Bool) -> Color {
        guard !isDark else { return .clear }
        return Color(hex: ownBubbleBottomHex(isDark: false)).opacity(self == .monochrome ? 0.18 : 0.15)
    }

    func accent(isDark: Bool) -> Color {
        Color(hex: accentHex(isDark: isDark))
    }

    func accentFillTop(isDark: Bool) -> Color {
        Color(hex: accentFillTopHex(isDark: isDark))
    }

    func accentFillBottom(isDark: Bool) -> Color {
        Color(hex: accentFillBottomHex(isDark: isDark))
    }

    func swatchGradient(isDark: Bool) -> LinearGradient {
        if self == .monochrome {
            return LinearGradient(
                stops: [
                    .init(color: Color(hex: 0xEAECEF), location: 0.0),
                    .init(color: Color(hex: 0xEAECEF), location: 0.49),
                    .init(color: Color(hex: 0x262A33), location: 0.51),
                    .init(color: Color(hex: 0x262A33), location: 1.0),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [accentFillTop(isDark: isDark), accentFillBottom(isDark: isDark)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    func liquidGradientColors(isDark: Bool) -> [Color] {
        [accent(isDark: isDark), accentFillBottom(isDark: isDark)]
    }

    private static func nsColor(hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    private static func resolveIsDark(mode: ThemeMode, appearance: NSAppearance) -> Bool {
        switch mode {
        case .dark: return true
        case .light: return false
        case .system: return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
    }

    func dynamicAccentColor(mode: ThemeMode) -> Color {
        let theme = self
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = Self.resolveIsDark(mode: mode, appearance: appearance)
            return Self.nsColor(hex: theme.accentHex(isDark: isDark))
        })
    }

    func dynamicAccentFillTop(mode: ThemeMode) -> Color {
        let theme = self
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = Self.resolveIsDark(mode: mode, appearance: appearance)
            return Self.nsColor(hex: theme.accentFillTopHex(isDark: isDark))
        })
    }

    func dynamicAccentFillBottom(mode: ThemeMode) -> Color {
        let theme = self
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = Self.resolveIsDark(mode: mode, appearance: appearance)
            return Self.nsColor(hex: theme.accentFillBottomHex(isDark: isDark))
        })
    }
}

@MainActor
@Observable
final class AppThemeState {
    static let shared = AppThemeState()
    static let accentStorageKey = "us.accentTheme"
    static let themeModeStorageKey = "us.themeMode"

    var accentTheme: AccentTheme
    var themeMode: ThemeMode

    private init() {
        let defaults = UserDefaults.standard
        self.accentTheme = defaults.string(forKey: Self.accentStorageKey)
            .flatMap(AccentTheme.init(rawValue:)) ?? .blue
        self.themeMode = defaults.string(forKey: Self.themeModeStorageKey)
            .flatMap(ThemeMode.init(rawValue:)) ?? .dark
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
    let accentTheme: AccentTheme
    let increasedContrast: Bool

    @MainActor
    init(
        colorScheme: ColorScheme,
        accentTheme: AccentTheme? = nil,
        contrast: ColorSchemeContrast = .standard
    ) {
        self.colorScheme = colorScheme
        self.accentTheme = accentTheme ?? AppThemeState.shared.accentTheme
        self.increasedContrast = contrast == .increased
    }

    @MainActor
    static var accent: Color {
        let state = AppThemeState.shared
        return state.accentTheme.dynamicAccentColor(mode: state.themeMode)
    }

    @MainActor
    static var accentTop: Color {
        let state = AppThemeState.shared
        return state.accentTheme.dynamicAccentFillTop(mode: state.themeMode)
    }

    @MainActor
    static var accentBottom: Color {
        let state = AppThemeState.shared
        return state.accentTheme.dynamicAccentFillBottom(mode: state.themeMode)
    }

    static let success = Color(hex: 0x30D158)
    static let warning = Color(hex: 0xE8A85A)
    static let danger = Color(hex: 0xFF453A)

    var isDark: Bool { colorScheme == .dark }

    var accent: Color {
        accentTheme.accent(isDark: isDark)
    }

    var accentForeground: Color {
        accentTheme.accentForeground(isDark: isDark)
    }

    var accentTop: Color {
        accentTheme.accentFillTop(isDark: isDark)
    }

    var accentBottom: Color {
        accentTheme.accentFillBottom(isDark: isDark)
    }

    var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accentTop, accentBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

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
        foreground.opacity(increasedContrast ? (isDark ? 0.80 : 0.78) : 0.54)
    }

    var tertiary: Color {
        foreground.opacity(
            increasedContrast
                ? (isDark ? 0.64 : 0.62)
                : (isDark ? 0.34 : 0.40)
        )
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
        accent.opacity(isDark ? 0.20 : 0.12)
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
        Color(hex: accentTheme.ownBubbleBottomHex(isDark: isDark))
    }

    var ownBubbleGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(hex: accentTheme.ownBubbleTopHex(isDark: isDark)),
                Color(hex: accentTheme.ownBubbleBottomHex(isDark: isDark))
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var ownBubbleFg: Color {
        Color.white.opacity(0.98)
    }

    var ownBubbleBorder: Color {
        accentTheme.ownBubbleBorderColor(isDark: isDark)
    }

    var ownBubbleShadow: Color {
        accentTheme.ownBubbleShadowColor(isDark: isDark)
    }

    func ownBubbleReadReceipt(isRead: Bool) -> Color {
        isRead ? accentTheme.ownBubbleReadReceiptColor(isDark: isDark) : Color.white.opacity(0.64)
    }

    var liquidAccentGradient: LinearGradient {
        LinearGradient(
            colors: accentTheme.liquidGradientColors(isDark: isDark),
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
        isDark ? Color(hex: 0x20232B) : Color.white
    }

    var otherBubbleBorder: Color {
        isDark ? Color.white.opacity(0.075) : Color(hex: 0x14161B).opacity(0.075)
    }

    var datePillFg: Color {
        isDark ? Color.white.opacity(0.82) : foreground.opacity(0.75)
    }

    var datePillBg: Color {
        isDark ? Color(hex: 0x1A1D24).opacity(0.86) : Color(hex: 0xEFF1F5).opacity(0.92)
    }

    var scrollToBottomBg: Color {
        isDark ? Color(hex: 0x1D212A).opacity(0.94) : Color.white.opacity(0.96)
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

    var prominentGlassTint: Color {
        isDark ? Color(hex: 0x18181B).opacity(0.68) : Color(hex: 0xFFFFFF).opacity(0.72)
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

    @MainActor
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    let shape: S
    var prominent: Bool = false

    func body(content: Content) -> some View {
        let palette = AppPalette(colorScheme: colorScheme, contrast: colorSchemeContrast)
        if reduceTransparency || colorSchemeContrast == .increased {
            content
                .background(palette.surface, in: shape)
                .overlay(
                    shape.strokeBorder(palette.border, lineWidth: colorSchemeContrast == .increased ? 1.25 : 0.85)
                )
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                content
                    .glassEffect(.regular.tint(prominent ? palette.prominentGlassTint : palette.glassTint), in: shape)
            } else {
                content
                    .background(.ultraThinMaterial, in: shape)
                    .background(palette.surface.opacity(prominent ? 0.82 : 0.68), in: shape)
                    .overlay(
                        shape.strokeBorder(palette.specularBorder, lineWidth: 0.85)
                    )
                    .shadow(color: palette.isDark ? .clear : palette.shadow, radius: prominent ? 10 : 5, x: 0, y: 2)
            }
            #else
            content
                .background(.ultraThinMaterial, in: shape)
                .background(palette.surface.opacity(prominent ? 0.82 : 0.68), in: shape)
                .overlay(
                    shape.strokeBorder(palette.specularBorder, lineWidth: 0.85)
                )
                .shadow(color: palette.isDark ? .clear : palette.shadow, radius: prominent ? 10 : 5, x: 0, y: 2)
            #endif
        }
    }
}

struct CinemaToastGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    let shape: S

    func body(content: Content) -> some View {
        let palette = AppPalette(colorScheme: colorScheme, contrast: colorSchemeContrast)
        if reduceTransparency || colorSchemeContrast == .increased {
            content
                .background(palette.surface, in: shape)
                .overlay(
                    shape.strokeBorder(palette.toastBorder, lineWidth: colorSchemeContrast == .increased ? 1.25 : 0.85)
                )
                .shadow(color: Color.black.opacity(palette.isDark ? 0.48 : 0.16), radius: 14, x: 0, y: 6)
        } else {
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
            guard !reduceMotion else { return }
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
    var onTap: (() -> Void)? = nil

    @State private var isHovered = false
    @State private var wavePulse = false

    private var tintBg: Color {
        if isDark {
            return isPartner ? Color(hex: 0x2A232B) : Color(hex: 0x262520)
        }
        return isPartner ? Color(hex: 0xFFE8EC) : Color(hex: 0xFFF6D6)
    }

    var body: some View {
        let badge = HStack(spacing: 6) {
            AvatarView(avatar: user.avatar, name: user.name, size: 20, showPulse: false)
            Text(user.name)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isDark ? Color.white.opacity(0.92) : Color(hex: 0x1A1A1A))
                .lineLimit(1)
            if isPartner {
                if wavePulse {
                    Text("👋")
                        .font(.system(size: 11))
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Circle()
                        .fill(AppPalette.success)
                        .frame(width: 6, height: 6)
                }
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
        .rotationEffect(.degrees(wavePulse ? (angle > 0 ? 7 : -7) : (isHovered ? 0 : angle)))
        .scaleEffect(wavePulse ? 1.12 : (isHovered ? 1.05 : 1.0))
        .offset(y: isHovered ? -2 : 0)
        .animation(.spring(response: 0.26, dampingFraction: 0.68), value: wavePulse)
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isHovered)
        .onHover { isHovered = $0 }

        if let onTap {
            Button {
                onTap()
                wavePulse = true
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(650))
                    wavePulse = false
                }
            } label: {
                badge
            }
            .buttonStyle(.plain)
            .help(isPartner ? "помахать \(user.name) 👋" : user.name)
        } else {
            badge
        }
    }
}

struct TypingDotsMiniView: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var active = false

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .fill(color)
                    .frame(width: 3.5, height: 3.5)
                    .opacity(reduceMotion ? 0.85 : (active ? 1.0 : 0.3))
                    .offset(y: reduceMotion ? 0 : (active ? -1.5 : 1.0))
                    .animation(
                        reduceMotion ? nil : .easeInOut(duration: 0.5)
                            .repeatForever(autoreverses: true)
                            .delay(Double(idx) * 0.14),
                        value: active
                    )
            }
        }
        .onAppear {
            if !reduceMotion {
                active = true
            }
        }
    }
}

struct MediaThumbnailView: View {
    let media: MediaSource
    let width: CGFloat
    let height: CGFloat
    let palette: AppPalette
    var progress: Double? = nil
    var cornerRadius: CGFloat = 7

    private var youtubeThumbURL: URL? {
        guard media.provider == .youtube, !media.videoId.isEmpty else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(media.videoId)/mqdefault.jpg")
    }

    private var providerIcon: String {
        switch media.provider {
        case .youtube: return "play.rectangle.fill"
        case .vk: return "video.fill"
        case .direct: return "film.fill"
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if let url = youtubeThumbURL {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        default:
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .frame(width: width, height: height)
            .clipped()

            if let progress, progress > 0.01 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.black.opacity(0.45))
                        Rectangle()
                            .fill(AppPalette.accent)
                            .frame(width: max(3, geo.size.width * min(max(progress, 0), 1)))
                    }
                }
                .frame(height: 2.5)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(palette.border.opacity(0.7), lineWidth: 0.6)
        )
    }

    private var placeholder: some View {
        LinearGradient(
            colors: [
                palette.surfaceMuted,
                palette.accentSoft.opacity(0.7)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(
            Image(systemName: providerIcon)
                .font(.system(size: min(14, height * 0.42), weight: .semibold))
                .foregroundStyle(palette.secondary.opacity(0.75))
        )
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
    var colorScheme: ColorScheme = .dark
    let onChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeNSView(context: Context) -> NSView {
        let view = ObserverView()
        view.onAttach = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window, colorScheme: colorScheme)
            coordinator?.applyMiniMode(isMiniMode)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.applyMiniMode(isMiniMode)
        context.coordinator.updateWindowBackground(colorScheme: colorScheme)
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

        func attach(to window: NSWindow?, colorScheme: ColorScheme) {
            guard observedWindow !== window else {
                updateWindowBackground(colorScheme: colorScheme)
                return
            }
            let nc = NotificationCenter.default
            for token in tokens {
                nc.removeObserver(token)
            }
            tokens.removeAll()
            observedWindow = window
            guard let window else { return }

            configureCinemaWindow(window, colorScheme: colorScheme)
            AppDelegate.shared?.registerMainWindow(window)
            let isFullScreen = window.styleMask.contains(.fullScreen)
            updateToolbarVisibility(for: window, isFullScreen: isFullScreen)
            onChange(isFullScreen)

            tokens.append(nc.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let window = self.observedWindow else { return }
                    self.updateToolbarVisibility(for: window, isFullScreen: true)
                    self.onChange(true)
                }
            })
            tokens.append(nc.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let window = self.observedWindow else { return }
                    self.updateToolbarVisibility(for: window, isFullScreen: true)
                    self.onChange(true)
                }
            })
            tokens.append(nc.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let window = self.observedWindow else { return }
                    self.updateToolbarVisibility(for: window, isFullScreen: false)
                    self.onChange(false)
                }
            })
            tokens.append(nc.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let window = self.observedWindow else { return }
                    self.updateToolbarVisibility(for: window, isFullScreen: false)
                    self.onChange(false)
                }
            })
        }

        private func updateToolbarVisibility(for window: NSWindow, isFullScreen: Bool) {
            if #available(macOS 26.0, *) {
                let shouldShow = !isFullScreen && !currentMiniMode
                if window.toolbar?.isVisible != shouldShow {
                    window.toolbar?.isVisible = shouldShow
                }
            }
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
                updateToolbarVisibility(for: window, isFullScreen: false)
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
                updateToolbarVisibility(for: window, isFullScreen: window.styleMask.contains(.fullScreen))
                window.minSize = NSSize(width: 760, height: 520)

                if let normalFrame = savedNormalFrame {
                    window.setFrame(normalFrame, display: true, animate: true)
                }
            }
        }

        func updateWindowBackground(colorScheme: ColorScheme) {
            guard let window = observedWindow else { return }
            window.backgroundColor = Self.windowBackgroundColor(for: colorScheme)
        }

        private static func windowBackgroundColor(for colorScheme: ColorScheme) -> NSColor {
            if colorScheme == .light {
                return NSColor(srgbRed: 0xF5 / 255.0, green: 0xF6 / 255.0, blue: 0xF9 / 255.0, alpha: 1.0)
            }
            return NSColor(srgbRed: 0x11 / 255.0, green: 0x12 / 255.0, blue: 0x16 / 255.0, alpha: 1.0)
        }

        private func configureCinemaWindow(_ window: NSWindow, colorScheme: ColorScheme) {
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarSeparatorStyle = .none
            if #available(macOS 26.0, *) {
                if window.toolbar == nil {
                    let toolbar = NSToolbar(identifier: "us.main.toolbar")
                    toolbar.allowsUserCustomization = false
                    window.toolbar = toolbar
                }
                window.toolbarStyle = .unified
            }
            window.isOpaque = true
            window.backgroundColor = Self.windowBackgroundColor(for: colorScheme)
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
        private var swallowedKeyCodes: Set<UInt16> = []

        init(onActivity: @escaping () -> Void, onKeyDown: ((NSEvent) -> Bool)?) {
            self.onActivity = onActivity
            self.onKeyDown = onKeyDown
        }

        func attach(to window: NSWindow?) {
            guard observedWindow !== window else { return }
            detach()
            observedWindow = window
            guard window != nil else { return }

            monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown, .keyUp]) { [weak self] event in
                guard let self, let targetWindow = self.observedWindow else { return event }
                if event.type == .keyDown {
                    let isTargetOrChild = (event.window === targetWindow) || (event.window?.parent === targetWindow)
                    if isTargetOrChild, self.onKeyDown?(event) == true {
                        self.swallowedKeyCodes.insert(event.keyCode)
                        return nil
                    }
                    return event
                }
                if event.type == .keyUp {
                    if self.swallowedKeyCodes.remove(event.keyCode) != nil {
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
            swallowedKeyCodes.removeAll()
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

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseActive = false

    private var accent: Color {
        AppPalette(colorScheme: colorScheme).accent
    }

    var body: some View {
        ZStack {
            if showPulse && !reduceMotion {
                Circle()
                    .stroke(accent.opacity(pulseActive ? 0.0 : 0.65), lineWidth: 1.5)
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
                    showPulse ? accent.opacity(0.85) : Color.white.opacity(0.22),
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
