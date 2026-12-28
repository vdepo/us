import AppKit
import Foundation
import Observation
import SwiftUI
import UserNotifications

enum FullscreenChatSide: String, CaseIterable {
    case leading
    case trailing

    var toggled: FullscreenChatSide {
        self == .leading ? .trailing : .leading
    }
}

extension Notification.Name {
    static let usOpenChatFromNotification = Notification.Name("us.openChatFromNotification")
}

@MainActor
@Observable
final class RoomStore {
    private enum Keys {
        static let serverAddress = "us.serverAddress"
        static let roomSecret = "us.roomSecret"
        static let userId = "us.userId"
        static let nickname = "us.nickname"
        static let avatar = "us.avatar"
        static let themeMode = "us.themeMode"
        static let fullscreenChatSide = "us.fullscreenChatSide"
    }

    var serverAddress: String
    var roomSecret: String
    var userId: String
    var nickname: String
    var avatar: String
    var themeMode: ThemeMode {
        didSet {
            UserDefaults.standard.set(themeMode.rawValue, forKey: Keys.themeMode)
        }
    }
    var fullscreenChatSide: FullscreenChatSide {
        didSet {
            UserDefaults.standard.set(fullscreenChatSide.rawValue, forKey: Keys.fullscreenChatSide)
        }
    }

    var connectionState: ConnectionState = .disconnected
    var users: [UserProfile] = []
    var messages: [ChatMessage] = []
    var floatingBubbles: [FloatingBubble] = []
    var currentProvider: MediaProvider = .youtube
    var currentVideoID: String = ""
    var currentEmbedURL: String = ""
    var currentSourceURL: String = ""
    var urlInput: String = ""
    var urlError: String?
    var isResolvingURL: Bool = false

    var hasActiveMedia: Bool {
        !currentVideoID.isEmpty || !currentEmbedURL.isEmpty
    }

    static let maxReactionsPerUser = 3

    var isChatExpanded: Bool = true {
        didSet {
            if isChatExpanded {
                unreadCount = 0
                floatingBubbles.removeAll()
            }
        }
    }
    var isWindowFullscreen: Bool = false {
        didSet {
            if isWindowFullscreen {
                isChatExpanded = false
                showFullscreenChatOverlay = false
            } else {
                showFullscreenChatOverlay = false
            }
        }
    }
    var showFullscreenChatOverlay: Bool = false {
        didSet {
            if showFullscreenChatOverlay {
                unreadCount = 0
                floatingBubbles.removeAll()
            }
        }
    }
    var unreadCount: Int = 0
    var showSettings: Bool = false
    var isVideoHooked: Bool = false

    let playerBridge = PlayerBridge()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    private var wsTask: URLSessionWebSocketTask?
    private var receiveLoopTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var reconnectAttempt: Int = 0
    private var shouldAutoReconnect = true

    var endpoint: ServerEndpoint? {
        ServerEndpoint.parse(address: serverAddress, secret: roomSecret)
    }

    var playerURL: URL? {
        endpoint?.playerURL
    }

    var currentUser: UserProfile {
        UserProfile(
            id: userId,
            name: nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "guest" : nickname.trimmingCharacters(in: .whitespacesAndNewlines),
            avatar: avatar
        )
    }

    init() {
        let d = UserDefaults.standard
        self.serverAddress = d.string(forKey: Keys.serverAddress) ?? "127.0.0.1:8765"
        self.roomSecret = d.string(forKey: Keys.roomSecret) ?? ""
        if let existingID = d.string(forKey: Keys.userId), !existingID.isEmpty {
            self.userId = existingID
        } else {
            let newID = UUID().uuidString.lowercased()
            d.set(newID, forKey: Keys.userId)
            self.userId = newID
        }
        self.nickname = d.string(forKey: Keys.nickname) ?? NSFullUserName().split(separator: " ").first.map(String.init) ?? "guest"
        self.avatar = d.string(forKey: Keys.avatar) ?? "🍿"
        self.themeMode = d.string(forKey: Keys.themeMode).flatMap(ThemeMode.init(rawValue:)) ?? .dark
        self.fullscreenChatSide = d.string(forKey: Keys.fullscreenChatSide).flatMap(FullscreenChatSide.init(rawValue:)) ?? .trailing

        playerBridge.onLocalPlayback = { [weak self] action, time in
            self?.sendPlayback(action: action, time: time)
        }
        playerBridge.onVideoHookedChange = { [weak self] hooked in
            self?.isVideoHooked = hooked
        }
    }

    func start() {
        shouldAutoReconnect = true
        connect()
    }

    func stop() {
        shouldAutoReconnect = false
        reconnectTask?.cancel()
        reconnectTask = nil
        disconnectCurrent()
    }

    func saveSettings(address: String, secret: String, nickname: String, avatar: String) {
        let cleanAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNick = nickname.trimmingCharacters(in: .whitespacesAndNewlines)

        let serverChanged = (cleanAddress != self.serverAddress) || (cleanSecret != self.roomSecret)

        self.serverAddress = cleanAddress
        self.roomSecret = cleanSecret
        self.nickname = cleanNick.isEmpty ? "guest" : cleanNick
        self.avatar = avatar

        let d = UserDefaults.standard
        d.set(self.serverAddress, forKey: Keys.serverAddress)
        d.set(self.roomSecret, forKey: Keys.roomSecret)
        d.set(self.nickname, forKey: Keys.nickname)
        d.set(self.avatar, forKey: Keys.avatar)

        if serverChanged {
            reconnectAttempt = 0
            connect()
            if let url = playerURL {
                playerBridge.configureServerPlayerURL(url)
            }
        } else if connectionState == .connected {
            send(OutgoingWSMessage(type: "profile_update", user: currentUser))
        }
    }

    func connect() {
        reconnectTask?.cancel()
        reconnectTask = nil
        disconnectCurrent()

        guard let ep = endpoint else {
            connectionState = .error("неверный адрес")
            return
        }

        connectionState = .connecting
        let task = session.webSocketTask(with: ep.wsURL)
        self.wsTask = task
        task.resume()

        send(OutgoingWSMessage(type: "hello", user: currentUser))

        receiveLoopTask = Task { [weak self] in
            await self?.runReceiveLoop(task: task)
        }
    }

    private func disconnectCurrent() {
        receiveLoopTask?.cancel()
        receiveLoopTask = nil
        wsTask?.cancel(with: .normalClosure, reason: nil)
        wsTask = nil
    }

    private func runReceiveLoop(task: URLSessionWebSocketTask) async {
        while !Task.isCancelled {
            do {
                let message = try await task.receive()
                if connectionState != .connected {
                    connectionState = .connected
                    reconnectAttempt = 0
                }
                switch message {
                case .string(let text):
                    if let data = text.data(using: .utf8) {
                        handleIncoming(data: data)
                    }
                case .data(let data):
                    handleIncoming(data: data)
                @unknown default:
                    break
                }
            } catch {
                if Task.isCancelled || self.wsTask !== task {
                    return
                }
                connectionState = .error("нет связи")
                scheduleReconnect()
                return
            }
        }
    }

    private func scheduleReconnect() {
        guard shouldAutoReconnect else { return }
        reconnectTask?.cancel()
        reconnectAttempt = min(reconnectAttempt + 1, 5)
        let delay = Double(min(2 * reconnectAttempt, 6))
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.connect()
        }
    }

    private func handleIncoming(data: Data) {
        guard let msg = try? JSONDecoder().decode(IncomingWSMessage.self, from: data) else {
            return
        }

        switch msg.type {
        case "state":
            guard let room = msg.room else { return }
            self.users = room.users
            self.messages = room.messages
            let provider = MediaProvider(rawOrDefault: room.provider)
            let media = MediaSource(
                provider: provider,
                videoId: room.videoId,
                embedUrl: room.embedUrl ?? "",
                sourceUrl: room.sourceUrl ?? (provider == .youtube && !room.videoId.isEmpty ? "https://youtu.be/\(room.videoId)" : (room.embedUrl ?? ""))
            )
            applyMediaState(media)
            if !media.isEmpty {
                playerBridge.loadMedia(media, startSeconds: room.time, shouldPlay: room.playing)
            } else {
                playerBridge.clearVideo()
            }

        case "users":
            if let users = msg.users {
                self.users = users
            }

        case "video_load":
            let provider = MediaProvider(rawOrDefault: msg.provider)
            let videoId = msg.videoId ?? ""
            let embedUrl = msg.embedUrl ?? ""
            let sourceUrl = msg.sourceUrl ?? (provider == .youtube && !videoId.isEmpty ? "https://youtu.be/\(videoId)" : embedUrl)
            let media = MediaSource(provider: provider, videoId: videoId, embedUrl: embedUrl, sourceUrl: sourceUrl)
            if !media.isEmpty {
                applyMediaState(media)
                playerBridge.loadMedia(media, startSeconds: msg.time ?? 0, shouldPlay: false)
            }

        case "video_clear":
            self.currentProvider = .youtube
            self.currentVideoID = ""
            self.currentEmbedURL = ""
            self.currentSourceURL = ""
            self.urlInput = ""
            self.urlError = nil
            playerBridge.clearVideo()

        case "playback":
            if let action = msg.action {
                playerBridge.applyPlayback(action: action, time: msg.time ?? 0)
            }

        case "chat_message":
            if let chatMsg = msg.message {
                self.messages.append(chatMsg)
                if self.messages.count > 100 {
                    self.messages.removeFirst(self.messages.count - 100)
                }
                let chatVisible = isWindowFullscreen ? showFullscreenChatOverlay : isChatExpanded
                let isWindowVisible = NSApp.windows.contains(where: { $0.isVisible && !$0.isMiniaturized })
                let isChatFocused = chatVisible && NSApp.isActive && isWindowVisible
                if !chatVisible {
                    unreadCount += 1
                }
                if chatMsg.user.id != userId && !isChatFocused {
                    postSystemNotification(for: chatMsg)
                }
            }

        case "chat_reaction":
            if let messageId = msg.messageId, let reactions = msg.reactions,
               let idx = self.messages.firstIndex(where: { $0.id == messageId }) {
                self.messages[idx].reactions = reactions
            }

        default:
            break
        }
    }

    private func enqueueFloatingBubble(_ msg: ChatMessage) {
        let bubble = FloatingBubble(id: msg.id, message: msg)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
            floatingBubbles.append(bubble)
            if floatingBubbles.count > 4 {
                floatingBubbles.removeFirst(floatingBubbles.count - 4)
            }
        }

        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            guard let self else { return }
            withAnimation(.easeOut(duration: 0.35)) {
                self.floatingBubbles.removeAll { $0.id == bubble.id }
            }
        }
    }

    private func postSystemNotification(for msg: ChatMessage) {
        guard Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.bundleIdentifier != nil else {
            return
        }
        let content = UNMutableNotificationContent()
        content.title = msg.user.name
        content.body = msg.text
        content.sound = .default
        content.threadIdentifier = "us.chat"

        let request = UNNotificationRequest(
            identifier: "us.chat.\(msg.id)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func openChatFromNotification() {
        if isWindowFullscreen {
            showFullscreenChatOverlay = true
        } else {
            isChatExpanded = true
        }
    }

    private func applyMediaState(_ media: MediaSource) {
        self.currentProvider = media.provider
        self.currentVideoID = media.videoId
        self.currentEmbedURL = media.embedUrl
        self.currentSourceURL = media.sourceUrl
        self.urlInput = media.sourceUrl
    }

    func reloadPlayerForAccounts() {
        guard hasActiveMedia else { return }
        let media = MediaSource(
            provider: currentProvider,
            videoId: currentVideoID,
            embedUrl: currentEmbedURL,
            sourceUrl: currentSourceURL
        )
        playerBridge.loadMedia(media, startSeconds: 0, shouldPlay: false, forceReload: true)
    }

    func submitVideoURL() {
        let raw = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = MediaURLParser.parse(raw) else {
            urlError = "нужна ссылка youtube, vk видео или .mp4/.m3u8"
            return
        }
        urlError = nil
        loadAndBroadcastMedia(parsed)
    }

    private func loadAndBroadcastMedia(_ media: MediaSource) {
        applyMediaState(media)
        playerBridge.loadMedia(media, startSeconds: 0, shouldPlay: false)
        send(OutgoingWSMessage(
            type: "video_load",
            provider: media.provider.rawValue,
            videoId: media.videoId,
            embedUrl: media.embedUrl.isEmpty ? nil : media.embedUrl,
            sourceUrl: media.sourceUrl.isEmpty ? nil : media.sourceUrl
        ))
    }

    private func fetchResolvedMedia(from url: URL) async -> MediaSource? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let decoded = try JSONDecoder().decode(MediaSource.self, from: data)
            return decoded.isEmpty ? nil : decoded
        } catch {
            return nil
        }
    }

    func clearVideo() {
        urlError = nil
        currentProvider = .youtube
        currentVideoID = ""
        currentEmbedURL = ""
        currentSourceURL = ""
        urlInput = ""
        playerBridge.clearVideo()
        send(OutgoingWSMessage(type: "video_clear"))
    }

    func sendPlayback(action: String, time: Double) {
        send(OutgoingWSMessage(type: "playback", action: action, time: time))
    }

    func sendChatMessage(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        send(OutgoingWSMessage(type: "chat_send", text: trimmed))
    }

    func toggleReaction(messageId: String, emoji: String) {
        if let msg = messages.first(where: { $0.id == messageId }) {
            let alreadyReacted = msg.reactions[emoji]?.contains(userId) ?? false
            if !alreadyReacted {
                let currentCount = msg.reactions.values.filter { $0.contains(userId) }.count
                if currentCount >= Self.maxReactionsPerUser {
                    return
                }
            }
        }
        send(OutgoingWSMessage(type: "chat_react", messageId: messageId, emoji: emoji))
    }

    private func send(_ payload: OutgoingWSMessage) {
        guard let wsTask,
              let data = try? JSONEncoder().encode(payload),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        wsTask.send(.string(text)) { _ in }
    }
}
