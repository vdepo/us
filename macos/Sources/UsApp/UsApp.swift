import AppKit
import Combine
import Sparkle
import SwiftUI
import UserNotifications

@MainActor
@Observable
final class AppUpdater {
    private static let autoUpdateKey = "us.autoUpdateEnabled"

    let isPackagedApp: Bool
    private(set) var canCheckForUpdates: Bool = false
    var automaticallyChecksForUpdates: Bool {
        didSet {
            UserDefaults.standard.set(automaticallyChecksForUpdates, forKey: Self.autoUpdateKey)
            controller.updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
            controller.updater.automaticallyDownloadsUpdates = automaticallyChecksForUpdates
            if automaticallyChecksForUpdates && isPackagedApp && canCheckForUpdates {
                controller.updater.checkForUpdatesInBackground()
            }
        }
    }
    private let controller: SPUStandardUpdaterController
    private var cancellable: AnyCancellable?

    init() {
        let packaged = Bundle.main.bundlePath.hasSuffix(".app")
        self.isPackagedApp = packaged
        let savedAuto = UserDefaults.standard.object(forKey: Self.autoUpdateKey) as? Bool ?? true
        let ctrl = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        ctrl.updater.automaticallyChecksForUpdates = savedAuto
        ctrl.updater.automaticallyDownloadsUpdates = savedAuto
        if packaged {
            ctrl.startUpdater()
        }
        self.controller = ctrl
        self.automaticallyChecksForUpdates = savedAuto
        self.canCheckForUpdates = ctrl.updater.canCheckForUpdates
        self.cancellable = ctrl.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.canCheckForUpdates = value
            }
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}

@MainActor
final class ChatNotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ChatNotificationManager()

    private let isPackagedApp: Bool = Bundle.main.bundlePath.hasSuffix(".app")
    private var hasRequestedAuthorization: Bool = false
    private var onOpenChatFromNotification: (() -> Void)?

    func configure(onOpenChat: @escaping () -> Void) {
        onOpenChatFromNotification = onOpenChat
        guard isPackagedApp else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        requestAuthorizationIfNeeded()
    }

    func requestAuthorizationIfNeeded() {
        guard isPackagedApp, !hasRequestedAuthorization else { return }
        hasRequestedAuthorization = true
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
        }
    }

    func postChatMessage(id: String, senderName: String, text: String) {
        guard isPackagedApp else { return }
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = senderName.isEmpty ? "новое сообщение" : senderName
        content.body = text
        content.threadIdentifier = "us-room-chat"
        content.sound = nil

        let request = UNNotificationRequest(
            identifier: "chat-\(id)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    func clearDeliveredChatNotifications() {
        guard isPackagedApp else { return }
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        await MainActor.run {
            AppDelegate.shared?.showMainWindow()
            self.onOpenChatFromNotification?()
            self.clearDeliveredChatNotifications()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?
    weak var mainWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func registerMainWindow(_ window: NSWindow) {
        mainWindow = window
        if let closeButton = window.standardWindowButton(.closeButton) {
            closeButton.target = self
            closeButton.action = #selector(hideMainWindow(_:))
        }
    }

    @objc func hideMainWindow(_ sender: Any?) {
        if let window = mainWindow ?? NSApp.keyWindow {
            window.orderOut(nil)
        }
    }

    func showMainWindow() {
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let window = mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
    }

    func quitApp() {
        NSApp.terminate(nil)
    }
}

@main
struct UsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var store = RoomStore()
    @State private var updater = AppUpdater()

    var body: some Scene {
        Window("us", id: "main") {
            ContentView(store: store)
                .environment(updater)
                .onAppear {
                    let targetStore = store
                    ChatNotificationManager.shared.configure { [weak targetStore] in
                        targetStore?.openChatFromNotification()
                    }
                }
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
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("Проверить обновления…") {
                    updater.checkForUpdates()
                }
                .disabled(!updater.canCheckForUpdates)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Настройки…") {
                    store.showSettings = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(after: .toolbar) {
                Divider()
                Toggle("Панель реакций", isOn: $store.showVideoReactionsBar)
                Button(store.isLayoutEditMode ? "Завершить настройку панелей" : "Настроить расположение панелей…") {
                    if store.isMiniMode {
                        store.toggleMiniMode()
                    }
                    store.isLayoutEditMode.toggle()
                }
            }
        }

        MenuBarExtra("us", systemImage: "play.tv.fill") {
            Button("Открыть us") {
                appDelegate.showMainWindow()
            }
            Text("статус: \(store.connectionState.label)")
            Divider()
            Button("Выйти") {
                appDelegate.quitApp()
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}
