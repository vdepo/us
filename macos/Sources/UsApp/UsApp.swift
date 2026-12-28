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
    }
}
