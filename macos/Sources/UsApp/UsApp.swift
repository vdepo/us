import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct UsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var store = RoomStore()

    var body: some Scene {
        WindowGroup("us") {
            ContentView(store: store)
                .frame(
                    minWidth: store.isMiniMode ? 320 : 760,
                    minHeight: store.isMiniMode ? 180 : 520
                )
                .preferredColorScheme(store.themeMode.colorScheme)
                .tint(AppPalette.accent)
        }
        .defaultSize(width: 1120, height: 760)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Настройки…") {
                    store.showSettings = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(after: .toolbar) {
                Divider()
                Toggle("Панель реакций", isOn: $store.showVideoReactionsBar)
                    .modifier(OptionalKeyboardShortcut(combo: store.shortcut(for: .toggleReactions)))
                Button(store.isLayoutEditMode ? "Завершить настройку панелей" : "Настроить расположение панелей…") {
                    if store.isMiniMode {
                        store.toggleMiniMode()
                    }
                    store.isLayoutEditMode.toggle()
                }
            }
        }
    }
}

private struct OptionalKeyboardShortcut: ViewModifier {
    let combo: KeyCombo?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let combo, combo.bypassesTextFocus, let shortcut = combo.swiftUIKeyboardShortcut {
            content.keyboardShortcut(shortcut)
        } else {
            content
        }
    }
}
