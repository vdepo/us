import AppKit
import Foundation
import Network
import Observation
import os
import SwiftUI

enum FullscreenChatSide: String, CaseIterable {
    case leading
    case trailing

    var toggled: FullscreenChatSide {
        self == .leading ? .trailing : .leading
    }
}

enum NotificationSoundOption: String, CaseIterable, Identifiable {
    case note = "Note"
    case glass = "Glass"
    case tink = "Tink"
    case pop = "Pop"
    case ping = "Ping"
    case purr = "Purr"
    case submarine = "Submarine"
    case hero = "Hero"
    case none = "none"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "без звука"
        default: return rawValue
        }
    }
}

enum CinemaToastTone: Equatable, Sendable {
    case neutral
    case accent
    case success
    case warning
}

struct CinemaToast: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let detail: String?
    let icon: String?
    let avatar: String?
    let actorName: String?
    let tone: CinemaToastTone
    let opensChatOnTap: Bool
    let messageId: String?

    init(
        id: UUID = UUID(),
        title: String,
        detail: String? = nil,
        icon: String? = nil,
        avatar: String? = nil,
        actorName: String? = nil,
        tone: CinemaToastTone = .neutral,
        opensChatOnTap: Bool = false,
        messageId: String? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.icon = icon
        self.avatar = avatar
        self.actorName = actorName
        self.tone = tone
        self.opensChatOnTap = opensChatOnTap
        self.messageId = messageId
    }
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
        static let accentTheme = "us.accentTheme"
        static let visualStyle = "us.visualStyle"
        static let appIconPreset = "us.appIconPreset"
        static let appIconAppearance = "us.appIconAppearance"
        static let fullscreenChatSide = "us.fullscreenChatSide"
        static let watchHistory = "us.watchHistory"
        static let customVideoReactions = "us.customVideoReactions"
        static let showVideoReactionsBar = "us.showVideoReactionsBar"
        static let reactionBarPosition = "us.reactionBarPosition"
        static let reactionBarVertical = "us.reactionBarVertical"
        static let fullscreenControlsPosition = "us.fullscreenControlsPosition"
        static let toastPosition = "us.toastPosition"
        static let shortcuts = "us.shortcuts"
        static let notificationSound = "us.notificationSound"
        static let chatPanelWidth = "us.chatPanelWidth"
        static let chatMessageStyle = "us.chatMessageStyle"
        static let chatMessageAnimationsEnabled = "us.chatMessageAnimationsEnabled"
        static let chatQuickReactionEmoji = "us.chatQuickReactionEmoji"
        static let autoPauseOnPartnerBuffering = "us.autoPauseOnPartnerBuffering"
    }

    static let defaultChatQuickReactionEmoji = "❤️"
    static let chatQuickReactionPresets: [String] = ["❤️", "🔥", "😂", "👍", "😍", "😮", "😢"]

    static let minChatWidth: CGFloat = 240
    static let maxChatWidth: CGFloat = 520
    static let defaultChatWidth: CGFloat = 320

    static func maxChatWidth(forWindowWidth windowWidth: CGFloat) -> CGFloat {
        guard windowWidth > 0 else { return maxChatWidth }
        return max(minChatWidth, min(maxChatWidth, windowWidth - 480))
    }

    struct NormalizedPosition: Codable, Equatable {
        var x: Double
        var y: Double
    }

    var serverAddress: String
    var roomSecret: String
    var userId: String
    var nickname: String
    var avatar: String
    var themeMode: ThemeMode {
        didSet {
            if !Self.isSnapshotMock {
                UserDefaults.standard.set(themeMode.rawValue, forKey: Keys.themeMode)
            }
            AppThemeState.shared.themeMode = themeMode
            if appIconAppearance == .matchTheme {
                applyAppIcon()
            }
        }
    }
    var accentTheme: AccentTheme {
        didSet {
            if !Self.isSnapshotMock {
                UserDefaults.standard.set(accentTheme.rawValue, forKey: Keys.accentTheme)
            }
            AppThemeState.shared.accentTheme = accentTheme
            if appIconPreset == .accent {
                applyAppIcon()
            }
        }
    }
    var visualStyle: VisualStyle {
        didSet {
            if !Self.isSnapshotMock {
                UserDefaults.standard.set(visualStyle.rawValue, forKey: Keys.visualStyle)
            }
        }
    }
    var appIconPreset: AppIconPreset {
        didSet {
            if !Self.isSnapshotMock {
                UserDefaults.standard.set(appIconPreset.rawValue, forKey: Keys.appIconPreset)
            }
            applyAppIcon()
        }
    }
    var appIconAppearance: AppIconAppearance {
        didSet {
            if !Self.isSnapshotMock {
                UserDefaults.standard.set(appIconAppearance.rawValue, forKey: Keys.appIconAppearance)
            }
            applyAppIcon()
        }
    }

    func applyAppIcon() {
        AppIconManager.shared.apply(
            preset: appIconPreset,
            appearance: appIconAppearance,
            themeMode: themeMode,
            accentTheme: accentTheme,
            persistToBundle: true
        )
    }
    var notificationSound: NotificationSoundOption = .note {
        didSet {
            UserDefaults.standard.set(notificationSound.rawValue, forKey: Keys.notificationSound)
        }
    }
    var chatMessageStyle: ChatMessageStyle = .bubbles {
        didSet {
            UserDefaults.standard.set(chatMessageStyle.rawValue, forKey: Keys.chatMessageStyle)
        }
    }
    var chatMessageAnimationsEnabled: Bool = true {
        didSet {
            if !Self.isSnapshotMock {
                UserDefaults.standard.set(chatMessageAnimationsEnabled, forKey: Keys.chatMessageAnimationsEnabled)
            }
        }
    }
    var chatQuickReactionEmoji: String = RoomStore.defaultChatQuickReactionEmoji {
        didSet {
            let trimmed = chatQuickReactionEmoji.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = trimmed.isEmpty ? Self.defaultChatQuickReactionEmoji : trimmed
            if value != chatQuickReactionEmoji {
                chatQuickReactionEmoji = value
                return
            }
            UserDefaults.standard.set(value, forKey: Keys.chatQuickReactionEmoji)
        }
    }
    var chatPanelWidth: CGFloat = RoomStore.defaultChatWidth
    var chatFocusRequestID: Int = 0
    var fullscreenChatSide: FullscreenChatSide {
        didSet {
            if !Self.isSnapshotMock {
                UserDefaults.standard.set(fullscreenChatSide.rawValue, forKey: Keys.fullscreenChatSide)
            }
        }
    }

    var connectionState: ConnectionState = .disconnected
    var users: [UserProfile] = []
    var lastKnownPartner: UserProfile? = nil
    var messages: [ChatMessage] = []
    var lastLiveMessageId: String? = nil
    @ObservationIgnored var onBeforeAppendIncomingMessage: ((ChatMessage) -> Void)?
    private var pendingLocalMessageIDs: [String] = []
    private var stableRenderIdByMessageId: [String: String] = [:]

    func stableRenderId(for message: ChatMessage) -> String {
        stableRenderIdByMessageId[message.id] ?? message.id
    }

    func stableRenderId(forMessageId messageId: String) -> String {
        stableRenderIdByMessageId[messageId] ?? messageId
    }
    var toasts: [CinemaToast] = []
    var chatDraftText: String = ""
    var chatReplyingTo: ChatMessage? = nil
    var chatEditingMessage: ChatMessage? = nil
    var pinnedMessageId: String? = nil
    var typingUserIds: Set<String> = []
    private var typingExpiryTasks: [String: Task<Void, Never>] = [:]
    private var localTypingStopTask: Task<Void, Never>? = nil
    private var localTypingFalseDebounceTask: Task<Void, Never>? = nil
    private var isLocalTypingSent: Bool = false
    private var lastLocalTypingSentAt: Date? = nil
    var bufferingUserIds: Set<String> = []
    private var bufferingExpiryTasks: [String: Task<Void, Never>] = [:]
    private var lastSentBuffering: Bool = false
    private var autoPausedForPartnerBuffering: Bool = false

    var pinnedMessage: ChatMessage? {
        guard let id = pinnedMessageId, !id.isEmpty else { return nil }
        return messages.first(where: { $0.id == id })
    }

    var typingUsers: [UserProfile] {
        users.filter { $0.id != userId && typingUserIds.contains($0.id) }
    }

    var bufferingUsers: [UserProfile] {
        users.filter { $0.id != userId && bufferingUserIds.contains($0.id) }
    }

    var currentPlaybackSeconds: Double {
        expectedRoomTime()
    }

    func formattedCurrentTimecode() -> String {
        let total = max(0, Int(expectedRoomTime().rounded(.down)))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }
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

    var currentMedia: MediaSource? {
        guard hasActiveMedia else { return nil }
        return MediaSource(
            provider: currentProvider,
            videoId: currentVideoID,
            embedUrl: currentEmbedURL,
            sourceUrl: currentSourceURL
        )
    }

    var watchHistory: [WatchHistoryItem] = []
    var queue: [QueueItem] = []
    var videoReactions: [FloatingVideoReaction] = []
    var reactionCombo: ReactionComboBadge? = nil
    var centerHUD: CenterHUDNotice? = nil
    var isMiniMode: Bool = false {
        didSet {
            if isMiniMode != oldValue {
                syncLocalChatStateIfNeeded()
            }
        }
    }
    var isPlayerMuted: Bool = false
    var customVideoReactions: [String] = RoomStore.quickVideoReactions {
        didSet {
            UserDefaults.standard.set(customVideoReactions, forKey: Keys.customVideoReactions)
        }
    }
    var showVideoReactionsBar: Bool = true {
        didSet {
            UserDefaults.standard.set(showVideoReactionsBar, forKey: Keys.showVideoReactionsBar)
        }
    }
    var autoPauseOnPartnerBuffering: Bool = false {
        didSet {
            if !Self.isSnapshotMock {
                UserDefaults.standard.set(autoPauseOnPartnerBuffering, forKey: Keys.autoPauseOnPartnerBuffering)
            }
        }
    }
    var reactionBarPosition: NormalizedPosition? = nil {
        didSet {
            if !Self.isSnapshotMock {
                if let pos = reactionBarPosition, let data = try? JSONEncoder().encode(pos) {
                    UserDefaults.standard.set(data, forKey: Keys.reactionBarPosition)
                } else {
                    UserDefaults.standard.removeObject(forKey: Keys.reactionBarPosition)
                }
            }
        }
    }
    var reactionBarVertical: Bool = true {
        didSet {
            if !Self.isSnapshotMock {
                UserDefaults.standard.set(reactionBarVertical, forKey: Keys.reactionBarVertical)
            }
        }
    }
    var fullscreenControlsPosition: NormalizedPosition? = nil {
        didSet {
            if !Self.isSnapshotMock {
                if let pos = fullscreenControlsPosition, let data = try? JSONEncoder().encode(pos) {
                    UserDefaults.standard.set(data, forKey: Keys.fullscreenControlsPosition)
                } else {
                    UserDefaults.standard.removeObject(forKey: Keys.fullscreenControlsPosition)
                }
            }
        }
    }
    var toastPosition: NormalizedPosition? = nil {
        didSet {
            if let pos = toastPosition, let data = try? JSONEncoder().encode(pos) {
                UserDefaults.standard.set(data, forKey: Keys.toastPosition)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.toastPosition)
            }
        }
    }
    var isLayoutEditMode: Bool = false
    var shortcuts: [AppShortcutAction: KeyCombo] = AppShortcutAction.defaultMap {
        didSet {
            saveShortcuts()
        }
    }

    static let maxReactionsPerUser = 2
    static let maxQueueItems = 50
    static let quickVideoReactions: [String] = ["❤️", "😂", "🔥", "😮", "👏", "💀"]
    static let videoReactionPalette: [String] = [
        "❤️", "😂", "🔥", "😮", "👏", "💀", "😭", "😍",
        "🤣", "🤯", "😱", "🥹", "😎", "🥳", "🤩", "😈",
        "👀", "🤔", "🫠", "🤡", "💩", "👻", "🫡", "🙏",
        "👍", "👎", "🫶", "💔", "✨", "⚡", "🍿", "🎬",
        "💯", "🎉", "🥶", "🥵", "😴", "🤮", "🤬", "🥺",
        "🐱", "🦊", "🐸", "🗿", "🚩", "👑", "🍷", "🫶🏻",
    ]
    private static let maxWatchHistoryItems = 50
    private static let incomingSoundCooldown: TimeInterval = 1.5

    @ObservationIgnored private var lastIncomingSoundAt: Date = .distantPast
    @ObservationIgnored private var activeNotificationSound: NSSound?
    @ObservationIgnored private var lastHistorySaveAt: Date = .distantPast
    @ObservationIgnored private var lastAutoNextKey: String = ""
    @ObservationIgnored private var lastVideoReactionSentAt: Date = .distantPast
    @ObservationIgnored private var chatExpandedBeforeMiniMode: Bool = true
    @ObservationIgnored private var reactionRemovalTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var reactionComboHideTask: Task<Void, Never>? = nil
    @ObservationIgnored private var centerHUDHideTask: Task<Void, Never>? = nil
    @ObservationIgnored private var toastRemovalTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var hoveredToastIds: Set<UUID> = []
    @ObservationIgnored private var lastSentReadMessageId: String = ""
    @ObservationIgnored private var hasReceivedInitialState: Bool = false
    @ObservationIgnored private var lastSentChatOpen: Bool? = nil

    var isChatExpanded: Bool = true {
        didSet {
            if isChatExpanded {
                unreadCount = 0
            }
            if isChatExpanded != oldValue {
                syncLocalChatStateIfNeeded()
            }
        }
    }
    var isWindowFullscreen: Bool = false {
        didSet {
            if isWindowFullscreen {
                showFullscreenChatOverlay = false
                if isMiniMode {
                    isMiniMode = false
                }
            } else {
                showFullscreenChatOverlay = false
            }
            if isWindowFullscreen != oldValue {
                syncLocalChatStateIfNeeded()
            }
        }
    }
    var showFullscreenChatOverlay: Bool = false {
        didSet {
            if showFullscreenChatOverlay {
                unreadCount = 0
            }
            if showFullscreenChatOverlay != oldValue {
                syncLocalChatStateIfNeeded()
            }
        }
    }

    var isChatVisible: Bool {
        isWindowFullscreen ? showFullscreenChatOverlay : isChatExpanded
    }

    var isChatEffectivelyOpen: Bool {
        !isMiniMode && isChatVisible
    }

    private func syncLocalChatStateIfNeeded(force: Bool = false) {
        let open = isChatEffectivelyOpen
        guard connectionState == .connected else { return }
        if !force, lastSentChatOpen == open { return }
        lastSentChatOpen = open
        send(OutgoingWSMessage(type: "chat_state", chatOpen: open))
    }

    private func updateLastKnownPartner() {
        if let onlinePartner = users.first(where: { $0.id != userId }) {
            lastKnownPartner = onlinePartner
        } else if lastKnownPartner == nil,
                  let msgPartner = messages.last(where: { $0.user.id != userId })?.user {
            lastKnownPartner = msgPartner
        }
    }

    private func hydrateUserAvatar(_ user: UserProfile) -> UserProfile {
        if !user.avatar.isEmpty { return user }
        if let known = users.first(where: { $0.id == user.id && !$0.avatar.isEmpty }) {
            var copy = user
            copy.avatar = known.avatar
            return copy
        }
        if user.id == userId && !avatar.isEmpty {
            var copy = user
            copy.avatar = avatar
            return copy
        }
        if let partner = lastKnownPartner, partner.id == user.id, !partner.avatar.isEmpty {
            var copy = user
            copy.avatar = partner.avatar
            return copy
        }
        return user
    }

    func setChatVisible(_ visible: Bool) {
        if isWindowFullscreen {
            showFullscreenChatOverlay = visible
        } else {
            isChatExpanded = visible
        }
        if visible {
            ChatNotificationManager.shared.clearDeliveredChatNotifications()
            toasts.removeAll { $0.opensChatOnTap }
        }
    }

    var hasActiveChatComposerMode: Bool {
        chatEditingMessage != nil || chatReplyingTo != nil
    }

    func cancelChatComposerMode() {
        if chatEditingMessage != nil {
            chatEditingMessage = nil
            chatDraftText = ""
        } else if chatReplyingTo != nil {
            chatReplyingTo = nil
        }
    }

    func openChatFromNotification() {
        if isMiniMode {
            toggleMiniMode()
        }
        setChatVisible(true)
        unreadCount = 0
        requestChatInputFocus()
    }

    func openChatReplyingTo(messageId: String) {
        if let msg = messages.first(where: { $0.id == messageId }) {
            chatEditingMessage = nil
            chatReplyingTo = msg
        }
        openChatFromNotification()
    }

    func setToastHovered(_ id: UUID, hovered: Bool) {
        if hovered {
            hoveredToastIds.insert(id)
            toastRemovalTasks[id]?.cancel()
            toastRemovalTasks[id] = nil
        } else {
            hoveredToastIds.remove(id)
            scheduleToastRemoval(id: id, after: 1.8)
        }
    }

    private func scheduleToastRemoval(id: UUID, after duration: TimeInterval) {
        toastRemovalTasks[id]?.cancel()
        toastRemovalTasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, !Task.isCancelled else { return }
            guard !self.hoveredToastIds.contains(id) else { return }
            withAnimation(.easeOut(duration: 0.28)) {
                self.toasts.removeAll { $0.id == id }
            }
            self.toastRemovalTasks[id] = nil
        }
    }

    func pushCenterHUD(
        icon: String,
        title: String,
        detail: String? = nil,
        avatar: String? = nil,
        actorName: String? = nil,
        tone: CinemaToastTone = .neutral,
        duration: TimeInterval = 1.35
    ) {
        guard hasActiveMedia, !isMiniMode else { return }
        let notice = CenterHUDNotice(
            icon: icon,
            title: title,
            detail: detail,
            avatar: avatar,
            actorName: actorName,
            tone: tone
        )
        withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
            centerHUD = notice
        }
        centerHUDHideTask?.cancel()
        centerHUDHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, !Task.isCancelled else { return }
            if self.centerHUD?.id == notice.id {
                withAnimation(.easeOut(duration: 0.24)) {
                    self.centerHUD = nil
                }
            }
        }
    }

    func toggleChatVisible() {
        setChatVisible(!isChatVisible)
    }

    func requestChatInputFocus() {
        chatFocusRequestID += 1
    }

    func saveChatPanelWidth() {
        let clamped = min(max(chatPanelWidth, Self.minChatWidth), Self.maxChatWidth)
        chatPanelWidth = clamped
        UserDefaults.standard.set(Double(clamped), forKey: Keys.chatPanelWidth)
    }

    func toggleVideoReactionsBar() {
        showVideoReactionsBar.toggle()
    }

    func setCustomVideoReaction(_ rawEmoji: String, at index: Int) {
        let trimmed = rawEmoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 32, trimmed.unicodeScalars.count <= 8 else { return }
        guard customVideoReactions.indices.contains(index) else { return }
        var updated = customVideoReactions
        updated[index] = trimmed
        customVideoReactions = updated
    }

    func resetCustomVideoReactions() {
        customVideoReactions = Self.quickVideoReactions
    }

    func setChatQuickReactionEmoji(_ emoji: String) {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 32 else { return }
        chatQuickReactionEmoji = trimmed
    }

    func resetChatQuickReactionEmoji() {
        chatQuickReactionEmoji = Self.defaultChatQuickReactionEmoji
    }

    func resetReactionBarPosition() {
        reactionBarPosition = nil
    }

    func resetAllOverlayPositions() {
        reactionBarPosition = nil
        reactionBarVertical = true
        fullscreenControlsPosition = nil
        toastPosition = nil
    }

    func shortcut(for action: AppShortcutAction) -> KeyCombo? {
        shortcuts[action]
    }

    func setShortcut(_ combo: KeyCombo?, for action: AppShortcutAction) {
        var updated = shortcuts
        if let combo {
            // Avoid duplicate bindings across actions
            for (existingAction, existingCombo) in updated where existingAction != action && existingCombo == combo {
                updated.removeValue(forKey: existingAction)
            }
            updated[action] = combo
        } else {
            updated.removeValue(forKey: action)
        }
        shortcuts = updated
    }

    func resetShortcuts() {
        shortcuts = AppShortcutAction.defaultMap
    }

    private func saveShortcuts() {
        var dict: [String: KeyCombo?] = [:]
        for action in AppShortcutAction.allCases {
            dict[action.rawValue] = shortcuts[action]
        }
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: Keys.shortcuts)
        }
    }
    var unreadCount: Int = 0
    var showSettings: Bool = false
    var isVideoHooked: Bool = false

    // Slice 2 UI hooks: live sync status & latest room sync event
    var syncStatus: SyncStatus = .idle
    var lastSyncEvent: SyncEvent?
    var lastDriftSeconds: Double = 0
    var reconnectAttemptCount: Int = 0

    var syncIndicator: (text: String, tone: CinemaToastTone, isActive: Bool)? {
        if case .connecting = connectionState, reconnectAttemptCount > 0 {
            let suffix = reconnectAttemptCount > 1 ? " #\(reconnectAttemptCount)" : ""
            return ("переподключение\(suffix)…", .warning, true)
        }
        guard hasActiveMedia else { return nil }
        switch syncStatus {
        case .synced:
            return ("синхронизировано", .success, false)
        case .catchingUp(let drift, _):
            let effective = abs(drift) > 0.05 ? drift : lastDriftSeconds
            return ("догоняем \(Self.formatSignedDrift(effective))", .warning, true)
        case .seeking(let drift):
            let effective = abs(drift) > 0.05 ? drift : lastDriftSeconds
            return ("выравниваем \(Self.formatSignedDrift(effective))", .warning, true)
        case .buffering:
            return ("буферизация…", .warning, true)
        case .idle:
            if !isVideoHooked {
                return ("подключаем плеер…", .neutral, true)
            }
            return nil
        }
    }

    var roomInviteText: String {
        let addr = serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = roomSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        if secret.isEmpty {
            return addr
        }
        return "\(addr) (секрет: \(secret))"
    }

    func copyRoomInvite() {
        let invite = roomInviteText
        guard !invite.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(invite, forType: .string)
        pushToast(
            title: "инвайт скопирован",
            detail: serverAddress.trimmingCharacters(in: .whitespacesAndNewlines),
            icon: "checkmark.circle.fill",
            tone: .success,
            duration: 2.4
        )
    }

    let playerBridge = PlayerBridge()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    private var wsTask: URLSessionWebSocketTask?
    private var receiveLoopTask: Task<Void, Never>?
    private var pingLoopTask: Task<Void, Never>?
    private var driftLoopTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var wakeVerifyTask: Task<Void, Never>?
    @ObservationIgnored private var verifyConnectionTask: Task<Void, Never>?
    private var reconnectAttempt: Int = 0
    private var shouldAutoReconnect = true

    @ObservationIgnored private let jsonEncoder = JSONEncoder()
    @ObservationIgnored private let jsonDecoder = JSONDecoder()
    @ObservationIgnored private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "us.app", category: "sync")
    @ObservationIgnored private(set) var latestRawDriftSeconds: Double = 0
    @ObservationIgnored private var pendingProgressByKey: [String: (position: Double, duration: Double, updatedAt: Date)] = [:]

    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private let pathMonitorQueue = DispatchQueue(label: "us.network.monitor")
    @ObservationIgnored private var lastNetworkSatisfied: Bool?
    @ObservationIgnored private var lastInterfaceSignature: String = ""
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?

    @ObservationIgnored private var lastAppliedSeq: UInt64 = 0
    @ObservationIgnored private var lastAppliedUpdatedAt: Int64 = 0
    @ObservationIgnored private var serverClockOffsetMs: Double = 0
    @ObservationIgnored private var hasServerClockOffset: Bool = false
    @ObservationIgnored private var recentClockSamples: [(offsetMs: Double, rttMs: Double)] = []
    @ObservationIgnored private var estimatedMinRttMs: Double = 0
    @ObservationIgnored private var startupPingSamplesRemaining: Int = 0
    @ObservationIgnored private var startupBestRttMs: Double = .greatestFiniteMagnitude
    @ObservationIgnored private var startupPingTask: Task<Void, Never>?
    @ObservationIgnored private var postPlaySyncTask: Task<Void, Never>?
    private(set) var isMediaPlaying: Bool = false
    @ObservationIgnored private var roomIsPlaying: Bool = false
    @ObservationIgnored private var roomAnchorTime: Double = 0
    @ObservationIgnored private var roomAnchorUptime: TimeInterval = ProcessInfo.processInfo.systemUptime

    private static let pingIntervalSeconds: Double = 5.0
    private static let pingTimeoutSeconds: Double = 3.0
    private static let driftCheckIntervalSeconds: Double = 1.5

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
            avatar: avatar,
            chatOpen: isChatEffectivelyOpen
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
        let savedThemeMode = d.string(forKey: Keys.themeMode).flatMap(ThemeMode.init(rawValue:)) ?? .dark
        let savedAccentTheme = d.string(forKey: Keys.accentTheme).flatMap(AccentTheme.init(rawValue:)) ?? .blue
        self.themeMode = savedThemeMode
        self.accentTheme = savedAccentTheme
        AppThemeState.shared.themeMode = savedThemeMode
        AppThemeState.shared.accentTheme = savedAccentTheme
        self.visualStyle = d.string(forKey: Keys.visualStyle).flatMap(VisualStyle.init(rawValue:)) ?? .liquidGlass
        self.appIconPreset = d.string(forKey: Keys.appIconPreset).flatMap(AppIconPreset.init(rawValue:)) ?? .classic
        self.appIconAppearance = d.string(forKey: Keys.appIconAppearance).flatMap(AppIconAppearance.init(rawValue:)) ?? .matchTheme
        self.notificationSound = d.string(forKey: Keys.notificationSound).flatMap(NotificationSoundOption.init(rawValue:)) ?? .note
        self.chatMessageStyle = d.string(forKey: Keys.chatMessageStyle).flatMap(ChatMessageStyle.init(rawValue:)) ?? .bubbles
        if d.object(forKey: Keys.chatMessageAnimationsEnabled) != nil {
            self.chatMessageAnimationsEnabled = d.bool(forKey: Keys.chatMessageAnimationsEnabled)
        }
        if let savedQuickReaction = d.string(forKey: Keys.chatQuickReactionEmoji)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !savedQuickReaction.isEmpty {
            self.chatQuickReactionEmoji = savedQuickReaction
        }
        let savedChatWidth = d.double(forKey: Keys.chatPanelWidth)
        if savedChatWidth > 0 {
            self.chatPanelWidth = min(max(CGFloat(savedChatWidth), Self.minChatWidth), Self.maxChatWidth)
        }
        self.fullscreenChatSide = d.string(forKey: Keys.fullscreenChatSide).flatMap(FullscreenChatSide.init(rawValue:)) ?? .trailing
        if let rawHistory = d.data(forKey: Keys.watchHistory),
           let decoded = try? JSONDecoder().decode([WatchHistoryItem].self, from: rawHistory) {
            self.watchHistory = decoded.sorted { $0.updatedAt > $1.updatedAt }
        }
        if let savedReactions = d.stringArray(forKey: Keys.customVideoReactions),
           savedReactions.count == 6 {
            self.customVideoReactions = savedReactions
        }
        if d.object(forKey: Keys.showVideoReactionsBar) != nil {
            self.showVideoReactionsBar = d.bool(forKey: Keys.showVideoReactionsBar)
        }
        if d.object(forKey: Keys.autoPauseOnPartnerBuffering) != nil {
            self.autoPauseOnPartnerBuffering = d.bool(forKey: Keys.autoPauseOnPartnerBuffering)
        }
        if let rawPos = d.data(forKey: Keys.reactionBarPosition),
           let decodedPos = try? JSONDecoder().decode(NormalizedPosition.self, from: rawPos) {
            self.reactionBarPosition = decodedPos
        }
        if d.object(forKey: Keys.reactionBarVertical) != nil {
            self.reactionBarVertical = d.bool(forKey: Keys.reactionBarVertical)
        }
        if let rawPos = d.data(forKey: Keys.fullscreenControlsPosition),
           let decodedPos = try? JSONDecoder().decode(NormalizedPosition.self, from: rawPos) {
            self.fullscreenControlsPosition = decodedPos
        }
        if let rawPos = d.data(forKey: Keys.toastPosition),
           let decodedPos = try? JSONDecoder().decode(NormalizedPosition.self, from: rawPos) {
            self.toastPosition = decodedPos
        }
        if let rawShortcuts = d.data(forKey: Keys.shortcuts),
           let decodedMap = try? JSONDecoder().decode([String: KeyCombo?].self, from: rawShortcuts) {
            var merged = AppShortcutAction.defaultMap
            for action in AppShortcutAction.allCases {
                if let entry = decodedMap[action.rawValue] {
                    if let combo = entry {
                        merged[action] = combo
                    } else {
                        merged.removeValue(forKey: action)
                    }
                }
            }
            self.shortcuts = merged
        }

        playerBridge.onLocalPlayback = { [weak self] action, time in
            self?.sendPlayback(action: action, time: time)
        }
        playerBridge.onVideoHookedChange = { [weak self] hooked in
            guard let self else { return }
            self.isVideoHooked = hooked
            if hooked {
                self.performDriftCheckIfNeeded(forceStateSync: true)
            }
        }
        playerBridge.onProgress = { [weak self] time, duration, ended, title in
            self?.updateCurrentMediaProgress(time: time, duration: duration, ended: ended, title: title)
        }
        playerBridge.onMuteChanged = { [weak self] muted in
            self?.handleMuteStateChanged(muted)
        }
        playerBridge.onSyncStatus = { [weak self] status, drift in
            self?.handleSyncStatusUpdate(status: status, drift: drift)
        }
        playerBridge.onWebContentProcessTerminated = { [weak self] in
            self?.handleWebContentProcessTerminated()
        }
        if Self.isSnapshotMock {
            applySnapshotMockState()
        }
    }

    private func handleSyncStatusUpdate(status: SyncStatus, drift: Double) {
        let safeDrift = drift.isFinite ? drift : 0
        latestRawDriftSeconds = safeDrift

        switch status {
        case .synced:
            if case .synced = syncStatus {
                return
            }
            syncStatus = .synced(drift: 0)
            lastDriftSeconds = 0
        case .catchingUp(let d, let rate):
            let rounded = ((d.isFinite ? d : safeDrift) * 10).rounded() / 10
            let roundedRate = (rate * 100).rounded() / 100
            let normalized = SyncStatus.catchingUp(drift: rounded, rate: roundedRate)
            if syncStatus != normalized {
                syncStatus = normalized
            }
            if abs(lastDriftSeconds - rounded) >= 0.05 {
                lastDriftSeconds = rounded
            }
        case .seeking(let d):
            let rounded = ((d.isFinite ? d : safeDrift) * 10).rounded() / 10
            let normalized = SyncStatus.seeking(drift: rounded)
            if syncStatus != normalized {
                syncStatus = normalized
            }
            if abs(lastDriftSeconds - rounded) >= 0.05 {
                lastDriftSeconds = rounded
            }
        case .buffering:
            if syncStatus != .buffering {
                syncStatus = .buffering
            }
        case .idle:
            if syncStatus != .idle {
                syncStatus = .idle
            }
        }
        notifyLocalBufferingIfNeeded(active: status == .buffering)
    }

    private func notifyLocalBufferingIfNeeded(active: Bool) {
        let shouldSend = active && currentMedia != nil && connectionState == .connected
        guard shouldSend != lastSentBuffering else { return }
        lastSentBuffering = shouldSend
        guard connectionState == .connected else { return }
        send(OutgoingWSMessage(type: "buffering", buffering: shouldSend))
    }

    private func handleWebContentProcessTerminated() {
        guard let media = currentMedia else { return }
        let target = expectedRoomTime()
        syncStatus = .idle
        playerBridge.loadMedia(media, startSeconds: target, shouldPlay: roomIsPlaying, forceReload: true)
        pushToast(title: "плеер перезапущен", detail: "восстанавливаем воспроизведение", icon: "arrow.clockwise", tone: .warning)
    }

    func forceResyncNow() {
        guard connectionState == .connected else {
            connect()
            return
        }
        send(OutgoingWSMessage(type: "ping", clientTime: Self.nowMillis()))
        guard hasActiveMedia, isVideoHooked else { return }
        let expected = expectedRoomTime()
        playerBridge.syncDrift(expectedTime: expected, shouldPlay: roomIsPlaying, forceStateSync: true)
        pushToast(title: "синхронизируем", detail: Self.formatMediaTimestamp(expected), icon: "arrow.triangle.2.circlepath", tone: .accent, duration: 2.0)
    }

    func start() {
        if Self.isSnapshotMock { return }
        shouldAutoReconnect = true
        startSystemMonitors()
        startDriftLoop()
        connect()
    }

    func stop() {
        flushPendingWatchHistory(forcePersist: true)
        shouldAutoReconnect = false
        stopSystemMonitors()
        driftLoopTask?.cancel()
        driftLoopTask = nil
        wakeVerifyTask?.cancel()
        wakeVerifyTask = nil
        verifyConnectionTask?.cancel()
        verifyConnectionTask = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        disconnectCurrent()
    }

    func saveSettings(address: String, secret: String, nickname: String, avatar: String) {
        var cleanAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanAddress.lowercased().hasPrefix("us://"),
           let invite = ServerEndpoint.parseInvite(cleanAddress) {
            cleanAddress = invite.address
            if cleanSecret.isEmpty {
                cleanSecret = invite.secret
            }
        }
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
            reconnectAttemptCount = 0
            lastAppliedSeq = 0
            lastAppliedUpdatedAt = 0
            hasServerClockOffset = false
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
        logger.info("ws connect: \(ep.wsURL.host ?? "unknown", privacy: .public)")
        let task = session.webSocketTask(with: ep.wsURL)
        task.maximumMessageSize = 8 * 1024 * 1024
        self.wsTask = task
        task.resume()

        startupPingSamplesRemaining = 3
        startupBestRttMs = .greatestFiniteMagnitude
        recentClockSamples.removeAll()
        send(OutgoingWSMessage(type: "ping", clientTime: Self.nowMillis()))
        lastSentChatOpen = isChatEffectivelyOpen
        send(OutgoingWSMessage(type: "hello", user: currentUser))

        startupPingTask = Task { [weak self] in
            for _ in 0..<2 {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, self.wsTask === task else { return }
                self.send(OutgoingWSMessage(type: "ping", clientTime: Self.nowMillis()))
            }
        }

        receiveLoopTask = Task { [weak self] in
            await self?.runReceiveLoop(task: task)
        }
        pingLoopTask = Task { [weak self] in
            await self?.runPingLoop(task: task)
        }
    }

    private func disconnectCurrent() {
        let hadTask = wsTask != nil
        receiveLoopTask?.cancel()
        receiveLoopTask = nil
        pingLoopTask?.cancel()
        pingLoopTask = nil
        startupPingTask?.cancel()
        startupPingTask = nil
        postPlaySyncTask?.cancel()
        postPlaySyncTask = nil
        verifyConnectionTask?.cancel()
        verifyConnectionTask = nil
        wsTask?.cancel(with: .normalClosure, reason: nil)
        wsTask = nil
        lastSentChatOpen = nil
        localTypingStopTask?.cancel()
        localTypingStopTask = nil
        localTypingFalseDebounceTask?.cancel()
        localTypingFalseDebounceTask = nil
        isLocalTypingSent = false
        lastLocalTypingSentAt = nil
        typingExpiryTasks.values.forEach { $0.cancel() }
        typingExpiryTasks.removeAll()
        typingUserIds.removeAll()
        bufferingExpiryTasks.values.forEach { $0.cancel() }
        bufferingExpiryTasks.removeAll()
        bufferingUserIds.removeAll()
        lastSentBuffering = false
        autoPausedForPartnerBuffering = false
        if hadTask {
            logger.info("ws disconnect")
        }
    }

    private func runReceiveLoop(task: URLSessionWebSocketTask) async {
        while !Task.isCancelled {
            do {
                let message = try await task.receive()
                guard !Task.isCancelled, self.wsTask === task else { return }
                if connectionState != .connected {
                    connectionState = .connected
                    reconnectAttempt = 0
                    reconnectAttemptCount = 0
                    logger.info("ws connected")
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
                logger.error("ws receive error: \(error.localizedDescription, privacy: .public)")
                disconnectCurrent()
                connectionState = .error("нет связи")
                scheduleReconnect()
                return
            }
        }
    }

    private func runPingLoop(task: URLSessionWebSocketTask) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Self.pingIntervalSeconds))
            guard !Task.isCancelled, self.wsTask === task else { return }

            let alive = await sendNativePing(task: task, timeout: Self.pingTimeoutSeconds)
            guard !Task.isCancelled, self.wsTask === task else { return }
            if !alive {
                logger.warning("ws ping timeout/failure")
                disconnectCurrent()
                connectionState = .error("нет связи")
                scheduleReconnect()
                return
            }

            send(OutgoingWSMessage(type: "ping", clientTime: Self.nowMillis()))
        }
    }

    private func sendNativePing(task: URLSessionWebSocketTask, timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { cont in
            let resumed = OSAllocatedUnfairLock(initialState: false)

            task.sendPing { error in
                let shouldResume = resumed.withLock { already -> Bool in
                    if already { return false }
                    already = true
                    return true
                }
                if shouldResume {
                    cont.resume(returning: error == nil)
                }
            }

            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                let timedOut = resumed.withLock { already -> Bool in
                    if already { return false }
                    already = true
                    return true
                }
                if timedOut {
                    task.cancel(with: .goingAway, reason: nil)
                    cont.resume(returning: false)
                }
            }
        }
    }

    private func startDriftLoop() {
        driftLoopTask?.cancel()
        driftLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.driftCheckIntervalSeconds))
                guard !Task.isCancelled, let self else { return }
                self.performDriftCheckIfNeeded()
            }
        }
    }

    private func performDriftCheckIfNeeded(forceStateSync: Bool = false) {
        guard connectionState == .connected, hasActiveMedia, isVideoHooked else {
            return
        }
        if !forceStateSync && !roomIsPlaying, case .synced = syncStatus {
            return
        }
        let expected = expectedRoomTime()
        playerBridge.syncDrift(expectedTime: expected, shouldPlay: roomIsPlaying, forceStateSync: forceStateSync)
    }

    private func schedulePostPlaySyncCheck() {
        postPlaySyncTask?.cancel()
        postPlaySyncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2600))
            guard !Task.isCancelled, let self else { return }
            self.performDriftCheckIfNeeded(forceStateSync: false)
        }
    }

    private func startSystemMonitors() {
        stopSystemMonitors()

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = (path.status == .satisfied)
            let sig = path.availableInterfaces
                .map { "\($0.name):\($0.type)" }
                .sorted()
                .joined(separator: ",")
            Task { @MainActor [weak self] in
                self?.handleNetworkPathChange(satisfied: satisfied, interfaceSignature: sig)
            }
        }
        monitor.start(queue: pathMonitorQueue)
        pathMonitor = monitor

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemWake()
            }
        }
    }

    private func stopSystemMonitors() {
        pathMonitor?.cancel()
        pathMonitor = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    private func handleNetworkPathChange(satisfied: Bool, interfaceSignature: String) {
        let prevSatisfied = lastNetworkSatisfied
        let prevSig = lastInterfaceSignature
        lastNetworkSatisfied = satisfied
        lastInterfaceSignature = interfaceSignature

        guard shouldAutoReconnect else { return }

        if !satisfied {
            reconnectTask?.cancel()
            reconnectTask = nil
            disconnectCurrent()
            if connectionState != .disconnected {
                connectionState = .error("нет сети")
            }
            return
        }

        let becameOnline = (prevSatisfied == false)
        let interfaceChanged = (!prevSig.isEmpty && prevSig != interfaceSignature)
        if becameOnline || (connectionState != .connected && connectionState != .connecting) {
            reconnectAttempt = 0
            reconnectAttemptCount = 0
            connect()
        } else if interfaceChanged, let task = wsTask {
            verifyConnectionOrReconnect(task: task)
        }
    }

    private func handleSystemWake() {
        guard shouldAutoReconnect else { return }
        wakeVerifyTask?.cancel()
        wakeVerifyTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, let self, self.shouldAutoReconnect else { return }
            if self.connectionState != .connected {
                self.reconnectAttempt = 0
                self.reconnectAttemptCount = 0
                self.connect()
            } else if let task = self.wsTask {
                self.verifyConnectionOrReconnect(task: task)
            }
        }
    }

    private func verifyConnectionOrReconnect(task: URLSessionWebSocketTask) {
        verifyConnectionTask?.cancel()
        verifyConnectionTask = Task { [weak self] in
            guard let self else { return }
            let alive = await self.sendNativePing(task: task, timeout: 4.0)
            guard !Task.isCancelled, self.shouldAutoReconnect, self.wsTask === task else { return }
            if !alive {
                self.reconnectAttempt = 0
                self.reconnectAttemptCount = 0
                self.connect()
            } else {
                self.send(OutgoingWSMessage(type: "ping", clientTime: Self.nowMillis()))
                self.performDriftCheckIfNeeded()
            }
        }
    }

    private func scheduleReconnect() {
        guard shouldAutoReconnect else { return }
        reconnectTask?.cancel()
        reconnectAttempt = min(reconnectAttempt + 1, 8)
        reconnectAttemptCount = reconnectAttempt

        let delay: Double
        if reconnectAttempt == 1 {
            delay = Double.random(in: 0.15...0.25)
        } else {
            let base = min(pow(2.0, Double(reconnectAttempt - 2)), 20.0)
            let jitter = Double.random(in: 0.75...1.25)
            delay = max(0.5, base * jitter)
        }

        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.connect()
        }
    }

    private static func nowMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }

    private func updateClockOffset(serverTimeMs: Int64?, rttMs: Double) {
        guard let serverTimeMs, serverTimeMs > 0 else { return }
        let safeRtt = max(0, rttMs)
        let localNow = Double(Self.nowMillis())
        let sample = Double(serverTimeMs) - (localNow - safeRtt * 0.5)

        if hasServerClockOffset && abs(sample - serverClockOffsetMs) > 10_000 {
            recentClockSamples.removeAll()
        }
        recentClockSamples.append((offsetMs: sample, rttMs: safeRtt))
        if recentClockSamples.count > 5 {
            recentClockSamples.removeFirst(recentClockSamples.count - 5)
        }

        if startupPingSamplesRemaining > 0 {
            startupPingSamplesRemaining -= 1
            if !hasServerClockOffset || safeRtt < startupBestRttMs {
                startupBestRttMs = safeRtt
                serverClockOffsetMs = sample
                estimatedMinRttMs = safeRtt
                hasServerClockOffset = true
            }
            return
        }

        if let best = recentClockSamples.min(by: { $0.rttMs < $1.rttMs }) {
            estimatedMinRttMs = best.rttMs
            if !hasServerClockOffset || abs(best.offsetMs - serverClockOffsetMs) > 10_000 {
                serverClockOffsetMs = best.offsetMs
                hasServerClockOffset = true
            } else {
                serverClockOffsetMs = serverClockOffsetMs * 0.65 + best.offsetMs * 0.35
            }
        }
    }

    private var estimatedOneWayLatencySeconds: Double {
        guard hasServerClockOffset, estimatedMinRttMs > 0 else { return 0 }
        return min(max(estimatedMinRttMs / 2000.0, 0), 0.25)
    }

    private func compensatedTime(baseTime: Double, playing: Bool, updatedAtMs: Int64?, serverTimeMs: Int64?) -> Double {
        let cleanBase = baseTime.isFinite ? max(0, baseTime) : 0
        guard playing else { return cleanBase }
        guard let refMs = updatedAtMs ?? serverTimeMs, refMs > 0 else { return cleanBase }
        let estServerNow = Double(Self.nowMillis()) + (hasServerClockOffset ? serverClockOffsetMs : 0)
        let elapsed = min(max((estServerNow - Double(refMs)) / 1000.0, 0), 5.0)
        return max(0, cleanBase + elapsed)
    }

    private func shouldAcceptRoomEvent(seq: UInt64?, updatedAt: Int64?) -> Bool {
        if let seq, seq > 0 {
            if seq <= lastAppliedSeq {
                return false
            }
            lastAppliedSeq = seq
            if let updatedAt, updatedAt > lastAppliedUpdatedAt {
                lastAppliedUpdatedAt = updatedAt
            }
            return true
        }
        if let updatedAt, updatedAt > 0 {
            if updatedAt < lastAppliedUpdatedAt {
                return false
            }
            lastAppliedUpdatedAt = updatedAt
        }
        return true
    }

    private func setRoomAnchor(time: Double, playing: Bool, atUptime uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        roomAnchorTime = time.isFinite ? max(0, time) : 0
        roomIsPlaying = playing
        if isMediaPlaying != playing {
            isMediaPlaying = playing
        }
        roomAnchorUptime = uptime
    }

    private func expectedRoomTime(atUptime nowUptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Double {
        if roomIsPlaying {
            let elapsed = max(0, nowUptime - roomAnchorUptime)
            return max(0, roomAnchorTime + elapsed)
        }
        return max(0, roomAnchorTime)
    }

    private func recordSyncEvent(senderId: String?, kind: SyncEventKind, mediaTime: Double?, isLocal: Bool) {
        let actor: UserProfile
        if isLocal {
            actor = currentUser
        } else if let senderId, let found = users.first(where: { $0.id == senderId }) {
            actor = found
        } else if let senderId, !senderId.isEmpty {
            actor = UserProfile(id: senderId, name: "участник", avatar: "🍿")
        } else {
            actor = UserProfile(id: "room", name: "комната", avatar: "🔄")
        }

        let event = SyncEvent(
            id: UUID(),
            actorId: actor.id,
            actorName: actor.name,
            actorAvatar: actor.avatar,
            kind: kind,
            mediaTime: mediaTime,
            timestamp: Date(),
            isLocal: isLocal
        )
        lastSyncEvent = event
        enqueueToast(for: event)
    }

    private func handleIncoming(data: Data) {
        let msg: IncomingWSMessage
        do {
            msg = try jsonDecoder.decode(IncomingWSMessage.self, from: data)
        } catch {
            logger.error("ws decode error: \(error.localizedDescription, privacy: .public) bytes=\(data.count)")
            return
        }

        switch msg.type {
        case "pong":
            if let clientMs = msg.clientTime, clientMs > 0 {
                let rtt = max(0, Double(Self.nowMillis() - clientMs))
                updateClockOffset(serverTimeMs: msg.serverTime, rttMs: rtt)
            }

        case "state":
            guard let room = msg.room else { return }
            let previousMedia = currentMedia
            self.users = room.users
            self.hasReceivedInitialState = true
            self.lastLiveMessageId = nil
            self.pendingLocalMessageIDs.removeAll()
            self.stableRenderIdByMessageId.removeAll()
            self.messages = room.messages.map { m in
                var copy = m
                copy.user = self.hydrateUserAvatar(m.user)
                return copy
            }
            self.updateLastKnownPartner()
            self.lastSentReadMessageId = ""
            self.pinnedMessageId = (room.pinnedMessageId?.isEmpty == false) ? room.pinnedMessageId : nil
            self.typingUserIds.removeAll()
            self.typingExpiryTasks.values.forEach { $0.cancel() }
            self.typingExpiryTasks.removeAll()
            self.bufferingUserIds.removeAll()
            self.bufferingExpiryTasks.values.forEach { $0.cancel() }
            self.bufferingExpiryTasks.removeAll()
            self.lastSentBuffering = false
            self.autoPausedForPartnerBuffering = false
            self.queue = room.queue ?? []
            lastAppliedSeq = room.seq
            lastAppliedUpdatedAt = room.updatedAt

            let provider = MediaProvider(rawOrDefault: room.provider)
            let media = MediaSource(
                provider: provider,
                videoId: room.videoId,
                embedUrl: room.embedUrl ?? "",
                sourceUrl: room.sourceUrl ?? (provider == .youtube && !room.videoId.isEmpty ? "https://youtu.be/\(room.videoId)" : (room.embedUrl ?? ""))
            )
            let targetTime = compensatedTime(
                baseTime: room.time,
                playing: room.playing,
                updatedAtMs: room.updatedAt,
                serverTimeMs: room.serverTime
            )
            let isSameDisplayedMedia = !media.isEmpty
                && previousMedia?.historyKey == media.historyKey
                && playerBridge.isDisplaying(media)

            applyMediaState(media)
            setRoomAnchor(time: targetTime, playing: !media.isEmpty && room.playing)

            if isSameDisplayedMedia {
                playerBridge.syncDrift(expectedTime: targetTime, shouldPlay: room.playing, forceStateSync: true)
                recordSyncEvent(senderId: nil, kind: .resync, mediaTime: targetTime, isLocal: false)
            } else if !media.isEmpty {
                syncStatus = .idle
                playerBridge.loadMedia(media, startSeconds: targetTime, shouldPlay: room.playing)
            } else {
                syncStatus = .idle
                lastDriftSeconds = 0
                playerBridge.clearVideo()
            }

        case "users":
            if let users = msg.users {
                let previous = self.users
                self.users = users
                if hasReceivedInitialState {
                    let oldById = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
                    let newById = Dictionary(uniqueKeysWithValues: users.map { ($0.id, $0) })
                    for u in users where u.id != userId && oldById[u.id] == nil {
                        pushToast(
                            title: "\(u.name) в комнате",
                            icon: "person.fill.checkmark",
                            avatar: u.avatar,
                            actorName: u.name,
                            tone: .success,
                            duration: 2.8
                        )
                    }
                    for u in previous where u.id != userId && newById[u.id] == nil {
                        self.typingExpiryTasks.removeValue(forKey: u.id)?.cancel()
                        self.typingUserIds.remove(u.id)
                        self.bufferingExpiryTasks.removeValue(forKey: u.id)?.cancel()
                        self.bufferingUserIds.remove(u.id)
                        pushToast(
                            title: "\(u.name) вышел",
                            icon: "person.fill.xmark",
                            avatar: u.avatar,
                            actorName: u.name,
                            tone: .neutral,
                            duration: 2.8
                        )
                    }
                    if self.bufferingUserIds.isEmpty && self.autoPausedForPartnerBuffering {
                        self.autoPausedForPartnerBuffering = false
                        if !self.roomIsPlaying && self.currentMedia != nil {
                            self.sendPlayback(action: "play", time: self.expectedRoomTime())
                        }
                    }
                }
                self.updateLastKnownPartner()
                for i in self.messages.indices where self.messages[i].user.avatar.isEmpty {
                    let hydrated = self.hydrateUserAvatar(self.messages[i].user)
                    if !hydrated.avatar.isEmpty {
                        self.messages[i].user = hydrated
                    }
                }
            }

        case "video_load":
            guard shouldAcceptRoomEvent(seq: msg.seq, updatedAt: msg.updatedAt) else { return }

            let provider = MediaProvider(rawOrDefault: msg.provider)
            let videoId = msg.videoId ?? ""
            let embedUrl = msg.embedUrl ?? ""
            let sourceUrl = msg.sourceUrl ?? (provider == .youtube && !videoId.isEmpty ? "https://youtu.be/\(videoId)" : embedUrl)
            let media = MediaSource(provider: provider, videoId: videoId, embedUrl: embedUrl, sourceUrl: sourceUrl)
            if !media.isEmpty {
                let startAt = max(0, msg.startTime ?? msg.time ?? 0)
                let shouldPlay = msg.action == "play"
                let isSameDisplayedMedia = currentMedia?.historyKey == media.historyKey
                    && playerBridge.isDisplaying(media)
                lastAutoNextKey = ""
                applyMediaState(media)
                setRoomAnchor(time: startAt, playing: shouldPlay)
                if isSameDisplayedMedia {
                    playerBridge.syncDrift(expectedTime: startAt, shouldPlay: shouldPlay, forceStateSync: true)
                } else {
                    syncStatus = .idle
                    playerBridge.loadMedia(media, startSeconds: startAt, shouldPlay: shouldPlay)
                }
                recordSyncEvent(senderId: msg.senderId, kind: .videoLoad, mediaTime: startAt, isLocal: false)
            }

        case "video_clear":
            guard shouldAcceptRoomEvent(seq: msg.seq, updatedAt: msg.updatedAt) else { return }

            self.currentProvider = .youtube
            self.currentVideoID = ""
            self.currentEmbedURL = ""
            self.currentSourceURL = ""
            self.urlInput = ""
            self.urlError = nil
            flushPendingWatchHistory(forcePersist: true)
            setRoomAnchor(time: 0, playing: false)
            syncStatus = .idle
            lastDriftSeconds = 0
            playerBridge.clearVideo()
            recordSyncEvent(senderId: msg.senderId, kind: .videoClear, mediaTime: nil, isLocal: false)

        case "playback":
            if let senderId = msg.senderId, senderId == userId { return }
            guard shouldAcceptRoomEvent(seq: msg.seq, updatedAt: msg.updatedAt) else { return }

            if let action = msg.action {
                let nextPlaying: Bool
                let kind: SyncEventKind
                switch action {
                case "play":
                    nextPlaying = true
                    kind = .play
                case "pause":
                    nextPlaying = false
                    kind = .pause
                default:
                    nextPlaying = roomIsPlaying
                    kind = .seek
                }
                let targetTime = compensatedTime(
                    baseTime: msg.time ?? 0,
                    playing: nextPlaying,
                    updatedAtMs: msg.updatedAt,
                    serverTimeMs: msg.serverTime
                )
                setRoomAnchor(time: targetTime, playing: nextPlaying)
                playerBridge.applyPlayback(action: action, time: targetTime)
                if action == "play" || (action == "seek" && nextPlaying) {
                    schedulePostPlaySyncCheck()
                } else {
                    postPlaySyncTask?.cancel()
                    postPlaySyncTask = nil
                }
                updateCurrentMediaProgress(time: targetTime, duration: 0, ended: false, title: nil, forceFlush: action != "play")
                recordSyncEvent(senderId: msg.senderId, kind: kind, mediaTime: targetTime, isLocal: false)
            }

        case "chat_message":
            if var chatMsg = msg.message {
                chatMsg.user = self.hydrateUserAvatar(chatMsg.user)
                self.typingUserIds.remove(chatMsg.user.id)
                self.typingExpiryTasks.removeValue(forKey: chatMsg.user.id)?.cancel()
                if chatMsg.user.id == userId,
                   let pendingIdx = self.messages.firstIndex(where: { existing in
                       self.pendingLocalMessageIDs.contains(existing.id)
                           && existing.text == chatMsg.text
                           && existing.replyTo?.id == chatMsg.replyTo?.id
                   })
                {
                    let pendingId = self.messages[pendingIdx].id
                    var ackTx = Transaction()
                    ackTx.disablesAnimations = true
                    withTransaction(ackTx) {
                        self.pendingLocalMessageIDs.removeAll { $0 == pendingId }
                        self.stableRenderIdByMessageId[chatMsg.id] = pendingId
                        self.messages[pendingIdx] = chatMsg
                        if self.lastLiveMessageId == pendingId {
                            self.lastLiveMessageId = chatMsg.id
                        }
                    }
                } else {
                    self.lastLiveMessageId = chatMsg.id
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        self.onBeforeAppendIncomingMessage?(chatMsg)
                        self.messages.append(chatMsg)
                        if self.messages.count > 100 {
                            self.messages.removeFirst(self.messages.count - 100)
                        }
                    }
                }
                if chatMsg.user.id != userId {
                    self.lastKnownPartner = chatMsg.user
                }
                let chatVisible = !isMiniMode && (isWindowFullscreen ? showFullscreenChatOverlay : isChatExpanded)
                if !chatVisible {
                    unreadCount += 1
                }
                if chatMsg.user.id != userId {
                    let windowActive = isMainWindowActiveAndVisible()
                    if !chatVisible && windowActive {
                        pushToast(
                            title: chatMsg.user.name,
                            detail: Self.chatToastPreview(chatMsg.text),
                            icon: "bubble.left.fill",
                            avatar: chatMsg.user.avatar,
                            actorName: chatMsg.user.name,
                            tone: .accent,
                            duration: 4.5,
                            opensChatOnTap: true,
                            messageId: chatMsg.id
                        )
                    }
                    if !chatVisible || !windowActive {
                        playIncomingMessageSoundIfNeeded()
                        ChatNotificationManager.shared.postChatMessage(
                            id: chatMsg.id,
                            senderName: chatMsg.user.name,
                            text: chatMsg.text
                        )
                    }
                }
            }

        case "chat_reaction":
            if let messageId = msg.messageId,
               let idx = self.messages.firstIndex(where: { $0.id == messageId }) {
                self.messages[idx].reactions = msg.reactions ?? [:]
            }

        case "chat_edit":
            if let messageId = msg.messageId,
               let newText = msg.text,
               let idx = self.messages.firstIndex(where: { $0.id == messageId }) {
                self.messages[idx].text = newText
                if let editedAt = msg.editedAt {
                    self.messages[idx].editedAt = editedAt
                }
                let preview = newText.count > 120 ? String(newText.prefix(120)) : newText
                for j in self.messages.indices where self.messages[j].replyTo?.id == messageId {
                    self.messages[j].replyTo?.text = preview
                }
                if self.chatReplyingTo?.id == messageId {
                    self.chatReplyingTo?.text = newText
                }
            }

        case "chat_read":
            if let readerId = msg.senderId, !readerId.isEmpty,
               let messageId = msg.messageId,
               let targetIdx = self.messages.lastIndex(where: { $0.id == messageId }) {
                for i in 0...targetIdx {
                    if self.messages[i].user.id == readerId { continue }
                    var list = self.messages[i].readBy ?? []
                    if !list.contains(readerId) {
                        list.append(readerId)
                        self.messages[i].readBy = list
                    }
                }
            }

        case "chat_delete":
            if let messageId = msg.messageId, !messageId.isEmpty {
                self.messages.removeAll { $0.id == messageId }
                if self.chatReplyingTo?.id == messageId {
                    self.chatReplyingTo = nil
                }
                if self.chatEditingMessage?.id == messageId {
                    self.chatEditingMessage = nil
                }
                if self.pinnedMessageId == messageId {
                    self.pinnedMessageId = nil
                }
            }

        case "chat_pin":
            if let messageId = msg.messageId, !messageId.isEmpty {
                self.pinnedMessageId = messageId
            } else {
                self.pinnedMessageId = nil
            }

        case "chat_typing":
            if let senderId = msg.senderId, !senderId.isEmpty, senderId != userId {
                let active = msg.typing ?? false
                self.typingExpiryTasks.removeValue(forKey: senderId)?.cancel()
                if active {
                    self.typingUserIds.insert(senderId)
                    self.typingExpiryTasks[senderId] = Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(6))
                        guard !Task.isCancelled else { return }
                        self?.typingUserIds.remove(senderId)
                        self?.typingExpiryTasks.removeValue(forKey: senderId)
                    }
                } else {
                    self.typingUserIds.remove(senderId)
                }
            }

        case "chat_state":
            if let senderId = msg.senderId, !senderId.isEmpty, senderId != userId,
               let chatOpen = msg.chatOpen,
               let idx = self.users.firstIndex(where: { $0.id == senderId }) {
                self.users[idx].chatOpen = chatOpen
                if self.lastKnownPartner?.id == senderId {
                    self.lastKnownPartner?.chatOpen = chatOpen
                }
            }

        case "queue_state":
            self.queue = msg.queue ?? []

        case "video_reaction":
            if let emoji = msg.emoji, !emoji.isEmpty {
                spawnVideoReaction(emoji: emoji, senderId: msg.senderId)
            }

        case "buffering":
            if let senderId = msg.senderId, !senderId.isEmpty, senderId != userId {
                let active = msg.buffering ?? false
                self.bufferingExpiryTasks.removeValue(forKey: senderId)?.cancel()
                if active {
                    let wasEmpty = self.bufferingUserIds.isEmpty
                    self.bufferingUserIds.insert(senderId)
                    let peer = self.users.first(where: { $0.id == senderId })
                    let peerName = peer?.name ?? "партнёр"
                    if wasEmpty {
                        pushToast(
                            title: "\(peerName) буферизует…",
                            detail: (autoPauseOnPartnerBuffering && roomIsPlaying) ? "мягкая пауза до подгрузки" : nil,
                            icon: "hourglass",
                            avatar: peer?.avatar,
                            actorName: peerName,
                            tone: .warning,
                            duration: 3.0
                        )
                    }
                    if autoPauseOnPartnerBuffering && roomIsPlaying && !autoPausedForPartnerBuffering && currentMedia != nil {
                        autoPausedForPartnerBuffering = true
                        sendPlayback(action: "pause", time: expectedRoomTime())
                    }
                    self.bufferingExpiryTasks[senderId] = Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(12))
                        guard !Task.isCancelled, let self else { return }
                        self.bufferingUserIds.remove(senderId)
                        self.bufferingExpiryTasks.removeValue(forKey: senderId)
                        if self.bufferingUserIds.isEmpty && self.autoPausedForPartnerBuffering {
                            self.autoPausedForPartnerBuffering = false
                            if !self.roomIsPlaying && self.currentMedia != nil {
                                self.sendPlayback(action: "play", time: self.expectedRoomTime())
                            }
                        }
                    }
                } else {
                    self.bufferingUserIds.remove(senderId)
                    if self.bufferingUserIds.isEmpty && self.autoPausedForPartnerBuffering {
                        self.autoPausedForPartnerBuffering = false
                        if !self.roomIsPlaying && self.currentMedia != nil {
                            self.sendPlayback(action: "play", time: self.expectedRoomTime())
                        }
                    }
                }
            }

        default:
            break
        }
    }

    func pushToast(
        title: String,
        detail: String? = nil,
        icon: String? = nil,
        avatar: String? = nil,
        actorName: String? = nil,
        tone: CinemaToastTone = .neutral,
        duration: TimeInterval = 3.2,
        opensChatOnTap: Bool = false,
        messageId: String? = nil
    ) {
        let toast = CinemaToast(
            title: title,
            detail: detail,
            icon: icon,
            avatar: avatar,
            actorName: actorName,
            tone: tone,
            opensChatOnTap: opensChatOnTap,
            messageId: messageId
        )
        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
            toasts.append(toast)
            if toasts.count > 3 {
                let overflowCount = toasts.count - 3
                let removed = Array(toasts.prefix(overflowCount))
                toasts.removeFirst(overflowCount)
                for old in removed {
                    toastRemovalTasks[old.id]?.cancel()
                    toastRemovalTasks[old.id] = nil
                    hoveredToastIds.remove(old.id)
                }
            }
        }
        scheduleToastRemoval(id: toast.id, after: duration)
    }

    private static func chatToastPreview(_ raw: String) -> String {
        var result = ""
        var cursor = raw.startIndex
        while cursor < raw.endIndex {
            guard let openRange = raw.range(of: "||", range: cursor..<raw.endIndex) else {
                result += raw[cursor..<raw.endIndex]
                break
            }
            result += raw[cursor..<openRange.lowerBound]
            if let closeRange = raw.range(of: "||", range: openRange.upperBound..<raw.endIndex),
               closeRange.lowerBound > openRange.upperBound {
                result += "••••"
                cursor = closeRange.upperBound
            } else {
                result += raw[openRange.lowerBound..<raw.endIndex]
                break
            }
        }
        let collapsed = result
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.count > 48 {
            return String(collapsed.prefix(48)) + "…"
        }
        return collapsed
    }

    private func enqueueToast(for event: SyncEvent) {
        // Show non-intrusive toasts for remote actions and room resyncs
        if event.isLocal && event.kind != .resync {
            return
        }
        let timeText = event.mediaTime.map { Self.formatMediaTimestamp($0) }
        switch event.kind {
        case .play:
            pushToast(
                title: "\(event.actorName) продолжил",
                detail: timeText,
                icon: "play.fill",
                avatar: event.actorAvatar,
                actorName: event.actorName,
                tone: .accent
            )
            pushCenterHUD(
                icon: "play.fill",
                title: "\(event.actorName) продолжил",
                detail: timeText,
                avatar: event.actorAvatar,
                actorName: event.actorName,
                tone: .accent
            )
        case .pause:
            pushToast(
                title: "\(event.actorName) на паузе",
                detail: timeText,
                icon: "pause.fill",
                avatar: event.actorAvatar,
                actorName: event.actorName,
                tone: .neutral
            )
            pushCenterHUD(
                icon: "pause.fill",
                title: "\(event.actorName) на паузе",
                detail: timeText,
                avatar: event.actorAvatar,
                actorName: event.actorName,
                tone: .neutral
            )
        case .seek:
            pushToast(
                title: "\(event.actorName) перемотал",
                detail: timeText,
                icon: "forward.end.alt.fill",
                avatar: event.actorAvatar,
                actorName: event.actorName,
                tone: .accent
            )
            pushCenterHUD(
                icon: "forward.end.alt.fill",
                title: "\(event.actorName) перемотал",
                detail: timeText,
                avatar: event.actorAvatar,
                actorName: event.actorName,
                tone: .accent
            )
        case .videoLoad:
            pushToast(
                title: "\(event.actorName) включил видео",
                detail: timeText.flatMap { $0 == "0:00" ? nil : $0 },
                icon: "film.fill",
                avatar: event.actorAvatar,
                actorName: event.actorName,
                tone: .accent
            )
        case .videoClear:
            pushToast(
                title: "\(event.actorName) очистил плеер",
                icon: "xmark.circle.fill",
                avatar: event.actorAvatar,
                actorName: event.actorName,
                tone: .neutral
            )
        case .resync:
            pushToast(
                title: "синхронизировано",
                detail: timeText,
                icon: "arrow.triangle.2.circlepath",
                tone: .success,
                duration: 2.5
            )
        }
    }

    private static func formatSignedDrift(_ seconds: Double) -> String {
        let clamped = max(-99.9, min(99.9, seconds))
        let sign = clamped >= 0 ? "+" : "−"
        return String(format: "%@%.1fс", sign, abs(clamped))
    }

    private static func formatMediaTimestamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    private func isMainWindowActiveAndVisible() -> Bool {
        guard NSApp.isActive else { return false }
        let window = AppDelegate.shared?.mainWindow ?? NSApp.keyWindow
        guard let window else { return false }
        return window.isVisible && !window.isMiniaturized && window.isKeyWindow
    }

    private func playIncomingMessageSoundIfNeeded() {
        let now = Date()
        guard now.timeIntervalSince(lastIncomingSoundAt) >= Self.incomingSoundCooldown else {
            return
        }
        lastIncomingSoundAt = now
        playNotificationSound(notificationSound)
    }

    func previewNotificationSound(_ option: NotificationSoundOption) {
        playNotificationSound(option)
    }

    private func playNotificationSound(_ option: NotificationSoundOption) {
        guard option != .none else { return }
        let baseSound: NSSound?
        if option == .note {
            let notePath = "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources/AlertTones/Modern/Note.m4r"
            baseSound = NSSound(contentsOfFile: notePath, byReference: true)
                ?? NSSound(named: NSSound.Name("Glass"))
                ?? NSSound(named: NSSound.Name("Tink"))
        } else {
            baseSound = NSSound(named: NSSound.Name(option.rawValue))
                ?? NSSound(named: NSSound.Name("Tink"))
        }
        guard let sound = baseSound?.copy() as? NSSound else {
            return
        }
        sound.volume = 0.45
        activeNotificationSound = sound
        sound.play()
    }

    private func applyMediaState(_ media: MediaSource) {
        self.currentProvider = media.provider
        self.currentVideoID = media.videoId
        self.currentEmbedURL = media.embedUrl
        self.currentSourceURL = media.sourceUrl
        self.urlInput = media.sourceUrl
        if !media.isEmpty {
            recordMediaOpened(media)
        }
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

    func addURLToQueue() {
        let raw = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.contains("\n") {
            let added = addURLsToQueueBatch(raw)
            if added > 0 {
                urlError = nil
                urlInput = ""
            } else {
                urlError = "не найдено валидных ссылок youtube, vk или .mp4/.m3u8"
            }
            return
        }
        guard let parsed = MediaURLParser.parse(raw) else {
            urlError = "нужна ссылка youtube, vk видео или .mp4/.m3u8"
            return
        }
        urlError = nil
        if queue.count >= Self.maxQueueItems {
            urlError = "очередь заполнена (макс. \(Self.maxQueueItems))"
            return
        }
        addMediaToQueue(parsed)
        urlInput = ""
    }

    @discardableResult
    func addURLsToQueueBatch(_ rawText: String) -> Int {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var remaining = max(0, Self.maxQueueItems - queue.count)
        guard remaining > 0 else { return 0 }

        var added = 0
        for line in lines where remaining > 0 {
            guard let media = MediaURLParser.parse(line) else { continue }
            send(OutgoingWSMessage(
                type: "queue_add",
                provider: media.provider.rawValue,
                videoId: media.videoId,
                embedUrl: media.embedUrl.isEmpty ? nil : media.embedUrl,
                sourceUrl: media.sourceUrl.isEmpty ? nil : media.sourceUrl,
                title: media.fallbackTitle
            ))
            added += 1
            remaining -= 1
        }
        if added > 0 {
            pushToast(
                title: added == 1 ? "в очереди" : "добавлено в очередь: \(added)",
                icon: "text.badge.plus",
                tone: .accent,
                duration: 2.2
            )
        }
        return added
    }

    func exportQueueURLsText() -> String {
        queue
            .compactMap { item -> String? in
                if let src = item.sourceUrl, !src.isEmpty { return src }
                if let emb = item.embedUrl, !emb.isEmpty { return emb }
                let fallback = item.mediaSource.sourceUrl
                return fallback.isEmpty ? nil : fallback
            }
            .joined(separator: "\n")
    }

    func moveQueueItem(id: String, toIndex: Int) {
        guard queue.count >= 2 else { return }
        let clamped = min(max(0, toIndex), queue.count - 1)
        send(OutgoingWSMessage(type: "queue_move", queueItemId: id, toIndex: clamped))
    }

    func addMediaToQueue(_ media: MediaSource, title: String? = nil) {
        guard queue.count < Self.maxQueueItems else { return }
        let label = title ?? media.fallbackTitle
        send(OutgoingWSMessage(
            type: "queue_add",
            provider: media.provider.rawValue,
            videoId: media.videoId,
            embedUrl: media.embedUrl.isEmpty ? nil : media.embedUrl,
            sourceUrl: media.sourceUrl.isEmpty ? nil : media.sourceUrl,
            title: label
        ))
        pushToast(
            title: "в очереди",
            detail: label,
            icon: "text.badge.plus",
            tone: .accent,
            duration: 2.0
        )
    }

    func removeQueueItem(id: String) {
        send(OutgoingWSMessage(type: "queue_remove", queueItemId: id))
    }

    func playNextInQueue(autoTriggered: Bool = false, itemId: String? = nil) {
        guard !queue.isEmpty else { return }
        if autoTriggered {
            let key = "\(currentMedia?.historyKey ?? "")|\(lastAppliedSeq)"
            guard key != lastAutoNextKey else { return }
            lastAutoNextKey = key
            send(OutgoingWSMessage(
                type: "queue_play_next",
                videoId: currentVideoID.isEmpty ? nil : currentVideoID,
                seq: lastAppliedSeq > 0 ? lastAppliedSeq : nil
            ))
        } else {
            send(OutgoingWSMessage(
                type: "queue_play_next",
                queueItemId: itemId
            ))
        }
    }

    func sendVideoReaction(_ emoji: String) {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let now = Date()
        guard now.timeIntervalSince(lastVideoReactionSentAt) >= 0.22 else { return }
        lastVideoReactionSentAt = now
        spawnVideoReaction(emoji: trimmed, senderId: userId)
        send(OutgoingWSMessage(type: "video_reaction", emoji: trimmed))
    }

    private func spawnVideoReaction(emoji: String, senderId: String?) {
        let resolvedSenderId = senderId ?? ""
        let senderName: String
        if resolvedSenderId == userId {
            senderName = nickname
        } else if !resolvedSenderId.isEmpty, let found = users.first(where: { $0.id == resolvedSenderId }) {
            senderName = found.name
        } else {
            senderName = ""
        }
        let now = Date()
        let item = FloatingVideoReaction(
            id: UUID(),
            emoji: emoji,
            senderName: senderName,
            senderId: resolvedSenderId,
            xFraction: Double.random(in: 0.18...0.82),
            driftX: Double.random(in: -34...34),
            swayAmplitude: Double.random(in: 10...22) * (Bool.random() ? 1 : -1),
            rotationDegrees: Double.random(in: -14...14),
            scale: Double.random(in: 0.96...1.22),
            createdAt: now
        )
        videoReactions.append(item)
        if videoReactions.count > 24 {
            let overflow = videoReactions.removeFirst()
            reactionRemovalTasks[overflow.id]?.cancel()
            reactionRemovalTasks[overflow.id] = nil
        }

        // Detect live reaction combo (2+ same emoji within 2.8s; "вместе!" if multiple people reacted)
        let recentSame = videoReactions.filter {
            $0.emoji == emoji && now.timeIntervalSince($0.createdAt) <= 2.8
        }
        if recentSame.count >= 2 {
            let distinctSenders = Set(recentSame.map(\.senderId).filter { !$0.isEmpty })
            let isTogether = distinctSenders.count >= 2
            let badge = ReactionComboBadge(
                id: UUID(),
                emoji: emoji,
                count: recentSame.count,
                isTogether: isTogether
            )
            withAnimation(.spring(response: 0.24, dampingFraction: 0.68)) {
                reactionCombo = badge
            }
            reactionComboHideTask?.cancel()
            reactionComboHideTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(1800))
                guard let self, !Task.isCancelled else { return }
                if self.reactionCombo?.id == badge.id {
                    withAnimation(.easeOut(duration: 0.28)) {
                        self.reactionCombo = nil
                    }
                }
            }
        }

        reactionRemovalTasks[item.id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(2550))
            guard let self, !Task.isCancelled else { return }
            self.videoReactions.removeAll { $0.id == item.id }
            self.reactionRemovalTasks[item.id] = nil
        }
    }

    func toggleMiniMode() {
        if isWindowFullscreen {
            NSApp.keyWindow?.toggleFullScreen(nil)
            return
        }
        if isMiniMode {
            isMiniMode = false
            isChatExpanded = chatExpandedBeforeMiniMode
        } else {
            chatExpandedBeforeMiniMode = isChatExpanded
            isChatExpanded = false
            isMiniMode = true
        }
    }

    func togglePlayPauseFromHotkey() {
        guard hasActiveMedia else { return }
        playerBridge.togglePlayPause()
    }

    func seekByFromHotkey(delta: Double) {
        guard hasActiveMedia else { return }
        playerBridge.seekBy(delta: delta)
    }

    func seekToTimecode(seconds: Double) {
        guard hasActiveMedia, seconds.isFinite else { return }
        let target = max(0, seconds)
        playerBridge.seekTo(seconds: target)
        setRoomAnchor(time: target, playing: roomIsPlaying)
        let outgoingTime = roomIsPlaying ? (target + estimatedOneWayLatencySeconds) : target
        send(OutgoingWSMessage(
            type: "playback",
            action: "seek",
            time: outgoingTime,
            seq: lastAppliedSeq > 0 ? lastAppliedSeq : nil
        ))
        recordSyncEvent(senderId: userId, kind: .seek, mediaTime: target, isLocal: true)
    }

    @discardableResult
    func loadOrEnqueueDroppedURL(_ raw: String, enqueueIfPlaying: Bool = false) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = MediaURLParser.parse(trimmed) else { return false }
        urlError = nil
        if enqueueIfPlaying && hasActiveMedia {
            addMediaToQueue(parsed)
        } else {
            loadAndBroadcastMedia(parsed)
        }
        return true
    }

    func toggleMuteFromHotkey() {
        guard hasActiveMedia else { return }
        playerBridge.toggleMute()
    }

    func handleMuteStateChanged(_ muted: Bool) {
        isPlayerMuted = muted
        pushToast(
            title: muted ? "звук выключен" : "звук включён",
            icon: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
            tone: .neutral,
            duration: 1.5
        )
    }

    private func loadAndBroadcastMedia(_ media: MediaSource, startSeconds: Double = 0) {
        let cleanStart = startSeconds.isFinite ? max(0, startSeconds) : 0
        applyMediaState(media)
        setRoomAnchor(time: cleanStart, playing: false)
        syncStatus = .idle
        playerBridge.loadMedia(media, startSeconds: cleanStart, shouldPlay: false)
        send(OutgoingWSMessage(
            type: "video_load",
            provider: media.provider.rawValue,
            videoId: media.videoId,
            embedUrl: media.embedUrl.isEmpty ? nil : media.embedUrl,
            sourceUrl: media.sourceUrl.isEmpty ? nil : media.sourceUrl,
            startTime: cleanStart > 0 ? cleanStart : nil
        ))
        recordSyncEvent(senderId: userId, kind: .videoLoad, mediaTime: cleanStart, isLocal: true)
    }

    func resumeFromHistory(_ item: WatchHistoryItem) {
        urlError = nil
        let startAt = item.isWatched ? 0 : item.lastPosition
        loadAndBroadcastMedia(item.media, startSeconds: startAt)
    }

    func toggleHistoryWatched(id: String) {
        guard let idx = watchHistory.firstIndex(where: { $0.id == id }) else { return }
        watchHistory[idx].isWatched.toggle()
        watchHistory[idx].updatedAt = Date()
        persistWatchHistory(force: true)
    }

    func removeHistoryItem(id: String) {
        watchHistory.removeAll { $0.id == id }
        persistWatchHistory(force: true)
    }

    func clearWatchHistory() {
        watchHistory.removeAll()
        persistWatchHistory(force: true)
    }

    private func recordMediaOpened(_ media: MediaSource) {
        let key = media.historyKey
        let now = Date()
        if let idx = watchHistory.firstIndex(where: { $0.id == key }) {
            var item = watchHistory.remove(at: idx)
            item.media = media
            item.updatedAt = now
            watchHistory.insert(item, at: 0)
        } else {
            let item = WatchHistoryItem(
                id: key,
                media: media,
                title: media.fallbackTitle,
                lastPosition: 0,
                duration: 0,
                isWatched: false,
                updatedAt: now
            )
            watchHistory.insert(item, at: 0)
            if watchHistory.count > Self.maxWatchHistoryItems {
                watchHistory.removeLast(watchHistory.count - Self.maxWatchHistoryItems)
            }
        }
        persistWatchHistory(force: true)
    }

    func flushPendingWatchHistory(forcePersist: Bool = false) {
        guard !pendingProgressByKey.isEmpty else {
            if forcePersist {
                persistWatchHistory(force: true)
            }
            return
        }
        var didChange = false
        for (key, pending) in pendingProgressByKey {
            guard let idx = watchHistory.firstIndex(where: { $0.id == key }) else { continue }
            var item = watchHistory[idx]
            if pending.duration > 1 {
                item.duration = pending.duration
            }
            item.lastPosition = pending.position
            item.updatedAt = pending.updatedAt
            watchHistory[idx] = item
            didChange = true
        }
        pendingProgressByKey.removeAll()
        if didChange || forcePersist {
            persistWatchHistory(force: forcePersist)
        }
    }

    private func updateCurrentMediaProgress(
        time: Double,
        duration: Double,
        ended: Bool,
        title: String?,
        forceFlush: Bool = false
    ) {
        guard let media = currentMedia else { return }
        let key = media.historyKey
        if !watchHistory.contains(where: { $0.id == key }) {
            recordMediaOpened(media)
        }
        guard let idx = watchHistory.firstIndex(where: { $0.id == key }) else { return }

        let existing = watchHistory[idx]
        var nextDuration = existing.duration
        if duration > 1 {
            nextDuration = duration
        }
        var nextPosition = existing.lastPosition
        if time > 0 || ended {
            nextPosition = ended && nextDuration > 0 ? nextDuration : max(0, time)
        }

        let cleanedTitle = cleanPageTitle(title, provider: media.provider)
        let titleChanged = (cleanedTitle != nil && !cleanedTitle!.isEmpty && existing.title != cleanedTitle!)
        let autoWatched = ended || (nextDuration >= 30 && (nextPosition / nextDuration) >= 0.90)
        let watchedFlipped = autoWatched && !existing.isWatched

        if ended {
            setRoomAnchor(time: nextPosition, playing: false)
            if !queue.isEmpty {
                playNextInQueue(autoTriggered: true)
            }
        }

        let now = Date()
        let dueForPeriodicFlush = now.timeIntervalSince(lastHistorySaveAt) >= 25.0
        let shouldCommitNow = forceFlush || titleChanged || watchedFlipped || ended || dueForPeriodicFlush

        if shouldCommitNow {
            var item = existing
            if let cleanedTitle, !cleanedTitle.isEmpty {
                item.title = cleanedTitle
            }
            item.duration = nextDuration
            item.lastPosition = nextPosition
            if autoWatched {
                item.isWatched = true
            }
            item.updatedAt = now
            watchHistory[idx] = item
            pendingProgressByKey.removeValue(forKey: key)
            persistWatchHistory(force: true)
        } else {
            pendingProgressByKey[key] = (position: nextPosition, duration: nextDuration, updatedAt: now)
        }
    }

    private func cleanPageTitle(_ raw: String?, provider: MediaProvider) -> String? {
        guard let raw else { return nil }
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let suffixes = [" - YouTube", " — Видео | ВКонтакте", " — VK Видео", " | ВКонтакте"]
        for s in suffixes where t.hasSuffix(s) {
            t = String(t.dropLast(s.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let generic: Set<String> = ["YouTube", "VK Видео", "ВКонтакте", "us", ""]
        return generic.contains(t) ? nil : t
    }

    private func persistWatchHistory(force: Bool) {
        let now = Date()
        if !force && now.timeIntervalSince(lastHistorySaveAt) < 25.0 {
            return
        }
        lastHistorySaveAt = now
        if let data = try? jsonEncoder.encode(watchHistory) {
            UserDefaults.standard.set(data, forKey: Keys.watchHistory)
        }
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
        persistWatchHistory(force: true)
        urlError = nil
        currentProvider = .youtube
        currentVideoID = ""
        currentEmbedURL = ""
        currentSourceURL = ""
        urlInput = ""
        setRoomAnchor(time: 0, playing: false)
        syncStatus = .idle
        lastDriftSeconds = 0
        playerBridge.clearVideo()
        send(OutgoingWSMessage(type: "video_clear"))
        recordSyncEvent(senderId: userId, kind: .videoClear, mediaTime: nil, isLocal: true)
    }

    func sendPlayback(action: String, time: Double) {
        let cleanTime = time.isFinite ? max(0, time) : 0
        let nextPlaying: Bool
        let kind: SyncEventKind
        switch action {
        case "play":
            nextPlaying = true
            kind = .play
        case "pause":
            nextPlaying = false
            kind = .pause
        default:
            nextPlaying = roomIsPlaying
            kind = .seek
        }
        setRoomAnchor(time: cleanTime, playing: nextPlaying)
        updateCurrentMediaProgress(time: cleanTime, duration: 0, ended: false, title: nil, forceFlush: action != "play")
        let outgoingTime = nextPlaying ? (cleanTime + estimatedOneWayLatencySeconds) : cleanTime
        send(OutgoingWSMessage(
            type: "playback",
            action: action,
            time: outgoingTime,
            seq: lastAppliedSeq > 0 ? lastAppliedSeq : nil
        ))
        recordSyncEvent(senderId: userId, kind: kind, mediaTime: cleanTime, isLocal: true)
    }

    static let maxChatMessageRunes = 1000

    static func truncateToMaxRunes(_ text: String, maxRunes: Int = RoomStore.maxChatMessageRunes) -> String {
        let scalars = text.unicodeScalars
        guard scalars.count > maxRunes else { return text }
        return String(String.UnicodeScalarView(scalars.prefix(maxRunes)))
    }

    @discardableResult
    func sendChatMessage(_ text: String, replyToId: String? = nil) -> Bool {
        let trimmed = Self.truncateToMaxRunes(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !trimmed.isEmpty else { return false }
        guard connectionState == .connected, wsTask != nil else {
            logger.warning("chat_send blocked: state=\(self.connectionState.label, privacy: .public)")
            return false
        }
        logger.debug("chat_send len=\(trimmed.count)")
        notifyLocalTyping(active: false, immediate: true)
        let pendingId = "local-pending-\(UUID().uuidString)"
        let replyPreview: ChatReplyPreview? = replyToId.flatMap { rid in
            if let target = messages.first(where: { $0.id == rid }) {
                return ChatReplyPreview(id: target.id, author: target.user.name, text: target.text)
            }
            if let replying = chatReplyingTo, replying.id == rid {
                return ChatReplyPreview(id: replying.id, author: replying.user.name, text: replying.text)
            }
            return nil
        }
        let localUser = users.first(where: { $0.id == userId })
            ?? UserProfile(id: userId, name: nickname, avatar: avatar, chatOpen: true)
        let pendingMessage = ChatMessage(
            id: pendingId,
            user: localUser,
            text: trimmed,
            ts: Int64(Date().timeIntervalSince1970 * 1000),
            reactions: [:],
            replyTo: replyPreview,
            editedAt: nil,
            readBy: nil
        )
        pendingLocalMessageIDs.append(pendingId)
        lastLiveMessageId = pendingId
        messages.append(pendingMessage)
        if messages.count > 100 {
            messages.removeFirst(messages.count - 100)
        }
        send(OutgoingWSMessage(type: "chat_send", text: trimmed, replyToId: replyToId))
        return true
    }

    @discardableResult
    func editChatMessage(messageId: String, text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !messageId.isEmpty else { return false }
        guard connectionState == .connected, wsTask != nil else {
            logger.warning("chat_edit blocked: state=\(self.connectionState.label, privacy: .public)")
            return false
        }
        logger.debug("chat_edit id=\(messageId, privacy: .public) len=\(trimmed.count)")
        notifyLocalTyping(active: false, immediate: true)
        send(OutgoingWSMessage(type: "chat_edit", text: trimmed, messageId: messageId))
        return true
    }

    func deleteChatMessage(messageId: String) {
        guard !messageId.isEmpty, connectionState == .connected, wsTask != nil else { return }
        send(OutgoingWSMessage(type: "chat_delete", messageId: messageId))
    }

    func pinChatMessage(messageId: String?) {
        guard connectionState == .connected, wsTask != nil else { return }
        send(OutgoingWSMessage(type: "chat_pin", messageId: messageId ?? ""))
    }

    func notifyLocalTyping(active: Bool, immediate: Bool = false) {
        guard connectionState == .connected, wsTask != nil else {
            isLocalTypingSent = false
            lastLocalTypingSentAt = nil
            localTypingStopTask?.cancel()
            localTypingStopTask = nil
            localTypingFalseDebounceTask?.cancel()
            localTypingFalseDebounceTask = nil
            return
        }
        if active {
            localTypingFalseDebounceTask?.cancel()
            localTypingFalseDebounceTask = nil
            let now = Date()
            let shouldRefresh = !isLocalTypingSent
                || (lastLocalTypingSentAt.map { now.timeIntervalSince($0) >= 2.5 } ?? true)
            if shouldRefresh {
                isLocalTypingSent = true
                lastLocalTypingSentAt = now
                send(OutgoingWSMessage(type: "chat_typing", typing: true))
            }
            localTypingStopTask?.cancel()
            localTypingStopTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(3.5))
                guard !Task.isCancelled else { return }
                self?.notifyLocalTyping(active: false, immediate: true)
            }
        } else {
            localTypingStopTask?.cancel()
            localTypingStopTask = nil
            guard isLocalTypingSent else {
                localTypingFalseDebounceTask?.cancel()
                localTypingFalseDebounceTask = nil
                return
            }
            if immediate {
                localTypingFalseDebounceTask?.cancel()
                localTypingFalseDebounceTask = nil
                isLocalTypingSent = false
                lastLocalTypingSentAt = nil
                send(OutgoingWSMessage(type: "chat_typing", typing: false))
            } else {
                localTypingFalseDebounceTask?.cancel()
                localTypingFalseDebounceTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled else { return }
                    self?.notifyLocalTyping(active: false, immediate: true)
                }
            }
        }
    }

    func markChatRead(upTo messageId: String) {
        guard !messageId.isEmpty,
              messageId != lastSentReadMessageId,
              connectionState == .connected,
              wsTask != nil else {
            return
        }
        guard let targetIdx = messages.lastIndex(where: { $0.id == messageId }) else {
            return
        }
        let hasUnreadOther = messages[0...targetIdx].contains { msg in
            msg.user.id != userId && !(msg.readBy?.contains(userId) ?? false)
        }
        guard hasUnreadOther else {
            lastSentReadMessageId = messageId
            return
        }
        lastSentReadMessageId = messageId
        send(OutgoingWSMessage(type: "chat_read", messageId: messageId))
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
        guard let currentTask = wsTask else {
            logger.warning("ws send dropped (no socket): type=\(payload.type, privacy: .public)")
            return
        }
        guard let data = try? jsonEncoder.encode(payload),
              let text = String(data: data, encoding: .utf8) else {
            logger.error("ws encode failed: type=\(payload.type, privacy: .public)")
            return
        }
        currentTask.send(.string(text)) { [weak self] error in
            guard let error else { return }
            Task { @MainActor [weak self] in
                guard let self, self.wsTask === currentTask else { return }
                self.logger.error("ws send error (type=\(payload.type, privacy: .public)): \(error.localizedDescription, privacy: .public)")
                self.disconnectCurrent()
                self.connectionState = .error("нет связи")
                self.scheduleReconnect()
            }
        }
    }
}
