import AppKit
import SwiftUI

enum AppShortcutAction: String, CaseIterable, Codable, Identifiable {
    case playPause
    case seekBack
    case seekForward
    case toggleMute
    case toggleFullscreen
    case focusURL
    case toggleChat
    case toggleReactions
    case toggleMiniMode

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playPause: return "пауза / воспроизвести"
        case .seekBack: return "назад 5 сек"
        case .seekForward: return "вперёд 5 сек"
        case .toggleMute: return "вкл / выкл звук"
        case .toggleFullscreen: return "полный экран"
        case .focusURL: return "фокус на поле ссылки"
        case .toggleChat: return "показать / скрыть чат"
        case .toggleReactions: return "панель реакций"
        case .toggleMiniMode: return "мини-окно"
        }
    }

    var defaultCombo: KeyCombo? {
        switch self {
        case .playPause: return KeyCombo(keyCode: 49, modifiers: [])               // Space
        case .seekBack: return KeyCombo(keyCode: 123, modifiers: [])               // ←
        case .seekForward: return KeyCombo(keyCode: 124, modifiers: [])            // →
        case .toggleMute: return KeyCombo(keyCode: 46, modifiers: [])              // M
        case .toggleFullscreen: return KeyCombo(keyCode: 3, modifiers: [])         // F
        case .focusURL: return KeyCombo(keyCode: 37, modifiers: [.command])        // ⌘L
        case .toggleChat: return KeyCombo(keyCode: 40, modifiers: [.command])      // ⌘K
        case .toggleReactions: return KeyCombo(keyCode: 14, modifiers: [.command]) // ⌘E
        case .toggleMiniMode: return nil
        }
    }

    static var defaultMap: [AppShortcutAction: KeyCombo] {
        var result: [AppShortcutAction: KeyCombo] = [:]
        for action in allCases {
            if let combo = action.defaultCombo {
                result[action] = combo
            }
        }
        return result
    }
}

struct KeyCombo: Codable, Equatable, Hashable {
    var keyCode: UInt16
    var modifiersRaw: UInt

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiersRaw = modifiers.intersection(Self.relevantModifiers).rawValue
    }

    static let relevantModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift]

    var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiersRaw).intersection(Self.relevantModifiers)
    }

    /// Combos with Command, Control, or Option can fire even while focus is inside text fields.
    var bypassesTextFocus: Bool {
        !modifierFlags.intersection([.command, .control, .option]).isEmpty
    }

    func matches(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(Self.relevantModifiers)
        return event.keyCode == keyCode && flags == modifierFlags
    }

    var displayString: String {
        var parts = ""
        let flags = modifierFlags
        if flags.contains(.control) { parts += "⌃" }
        if flags.contains(.option) { parts += "⌥" }
        if flags.contains(.shift) { parts += "⇧" }
        if flags.contains(.command) { parts += "⌘" }
        parts += Self.keyLabel(for: keyCode)
        return parts
    }

    var swiftUIKeyboardShortcut: KeyboardShortcut? {
        guard let equiv = Self.keyEquivalent(for: keyCode) else { return nil }
        var mods: EventModifiers = []
        let flags = modifierFlags
        if flags.contains(.command) { mods.insert(.command) }
        if flags.contains(.control) { mods.insert(.control) }
        if flags.contains(.option) { mods.insert(.option) }
        if flags.contains(.shift) { mods.insert(.shift) }
        return KeyboardShortcut(equiv, modifiers: mods)
    }

    static func from(event: NSEvent) -> KeyCombo? {
        // Ignore pure modifier keys
        let modifierOnlyKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
        if modifierOnlyKeyCodes.contains(event.keyCode) {
            return nil
        }
        let flags = event.modifierFlags.intersection(relevantModifiers)
        return KeyCombo(keyCode: event.keyCode, modifiers: flags)
    }

    static func keyLabel(for keyCode: UInt16) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 36: return "↩"
        case 37: return "L"
        case 38: return "J"
        case 39: return "'"
        case 40: return "K"
        case 41: return ";"
        case 42: return "\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 48: return "⇥"
        case 49: return "Space"
        case 50: return "`"
        case 51: return "⌫"
        case 53: return "Esc"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 99: return "F3"
        case 100: return "F8"
        case 101: return "F9"
        case 103: return "F11"
        case 105: return "F13"
        case 109: return "F10"
        case 111: return "F12"
        case 115: return "↖"
        case 116: return "⇞"
        case 117: return "⌦"
        case 118: return "F4"
        case 119: return "↘"
        case 120: return "F2"
        case 121: return "⇟"
        case 122: return "F1"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default: return "#\(keyCode)"
        }
    }

    private static func keyEquivalent(for keyCode: UInt16) -> KeyEquivalent? {
        switch keyCode {
        case 0: return "a"
        case 1: return "s"
        case 2: return "d"
        case 3: return "f"
        case 4: return "h"
        case 5: return "g"
        case 6: return "z"
        case 7: return "x"
        case 8: return "c"
        case 9: return "v"
        case 11: return "b"
        case 12: return "q"
        case 13: return "w"
        case 14: return "e"
        case 15: return "r"
        case 16: return "y"
        case 17: return "t"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "o"
        case 32: return "u"
        case 33: return "["
        case 34: return "i"
        case 35: return "p"
        case 36: return .return
        case 37: return "l"
        case 38: return "j"
        case 39: return "'"
        case 40: return "k"
        case 41: return ";"
        case 42: return "\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "n"
        case 46: return "m"
        case 47: return "."
        case 48: return .tab
        case 49: return .space
        case 50: return "`"
        case 51: return .delete
        case 123: return .leftArrow
        case 124: return .rightArrow
        case 125: return .downArrow
        case 126: return .upArrow
        default: return nil
        }
    }
}

/// Captures a single keyDown event while active (used in SettingsView to record custom shortcuts).
struct ShortcutCaptureOverlay: NSViewRepresentable {
    var isRecording: Bool
    var onCapture: (KeyCombo) -> Void
    var onCancel: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.update(isRecording: isRecording, onCapture: onCapture, onCancel: onCancel)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.update(isRecording: isRecording, onCapture: onCapture, onCancel: onCancel)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.removeMonitor()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator {
        private var monitor: Any?
        private var onCapture: ((KeyCombo) -> Void)?
        private var onCancel: (() -> Void)?

        func update(isRecording: Bool, onCapture: @escaping (KeyCombo) -> Void, onCancel: @escaping () -> Void) {
            self.onCapture = onCapture
            self.onCancel = onCancel
            if isRecording {
                installMonitorIfNeeded()
            } else {
                removeMonitor()
            }
        }

        private func installMonitorIfNeeded() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                // Escape cancels recording
                if event.keyCode == 53 && event.modifierFlags.intersection(KeyCombo.relevantModifiers).isEmpty {
                    MainActor.assumeIsolated {
                        self.onCancel?()
                    }
                    return nil
                }
                guard let combo = KeyCombo.from(event: event) else {
                    return event
                }
                MainActor.assumeIsolated {
                    self.onCapture?(combo)
                }
                return nil
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}
