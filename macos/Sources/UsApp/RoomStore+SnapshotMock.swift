import Foundation

extension RoomStore {
    static var isSnapshotMock: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["US_SNAP_MOCK"] == "1"
        #else
        return false
        #endif
    }

    static var snapshotScreen: String {
        ProcessInfo.processInfo.environment["US_SNAP_SCREEN"] ?? "player"
    }

    func applySnapshotMockState() {
        let env = ProcessInfo.processInfo.environment
        let screen = Self.snapshotScreen

        if let rawTheme = env["US_SNAP_THEME"], let mode = ThemeMode(rawValue: rawTheme) {
            themeMode = mode
            AppThemeState.shared.themeMode = mode
        } else {
            themeMode = .dark
            AppThemeState.shared.themeMode = .dark
        }

        if let rawStyle = env["US_SNAP_STYLE"], let style = VisualStyle(rawValue: rawStyle) {
            visualStyle = style
        } else {
            visualStyle = .liquidGlass
        }

        if let rawAccent = env["US_SNAP_ACCENT"], let accent = AccentTheme(rawValue: rawAccent) {
            accentTheme = accent
            AppThemeState.shared.accentTheme = accent
        } else {
            accentTheme = .blue
            AppThemeState.shared.accentTheme = .blue
        }

        let me = UserProfile(id: "snap-me", name: "рома", avatar: "🍿|#5EA8FF")
        let partner = UserProfile(id: "snap-partner", name: "нина", avatar: "🌙|#F472B6")

        userId = me.id
        nickname = me.name
        avatar = me.avatar
        users = [me, partner]
        connectionState = .connected
        serverAddress = "demo.uswatch.local:8765"
        roomSecret = "demo"
        urlInput = ""
        urlError = nil

        let baseMs: Int64 = 1_767_110_400_000
        let msg1 = ChatMessage(
            id: "snap-m1",
            user: partner,
            text: "привет! я уже с чаем, запускай серию 🍵",
            ts: baseMs,
            reactions: [:],
            replyTo: nil,
            editedAt: nil,
            readBy: [me.id]
        )
        let msg2 = ChatMessage(
            id: "snap-m2",
            user: me,
            text: "включаю! сегодня смотрим финал сезона",
            ts: baseMs + 42_000,
            reactions: ["❤️": [partner.id], "🔥": [me.id, partner.id]],
            replyTo: nil,
            editedAt: nil,
            readBy: [partner.id]
        )
        let msg3 = ChatMessage(
            id: "snap-m3",
            user: partner,
            text: "о да, я весь день ждала эту сцену",
            ts: baseMs + 95_000,
            reactions: [:],
            replyTo: ChatReplyPreview(id: msg2.id, author: me.name, text: msg2.text),
            editedAt: nil,
            readBy: [me.id]
        )
        let msg4 = ChatMessage(
            id: "snap-m4",
            user: me,
            text: "только без спойлеров: ||там в конце окажется, что это был сон||",
            ts: baseMs + 148_000,
            reactions: ["😮": [partner.id]],
            replyTo: nil,
            editedAt: baseMs + 160_000,
            readBy: [partner.id]
        )
        let msg5 = ChatMessage(
            id: "snap-m5",
            user: partner,
            text: "🍿✨",
            ts: baseMs + 195_000,
            reactions: ["❤️": [me.id]],
            replyTo: nil,
            editedAt: nil,
            readBy: [me.id]
        )
        let msg6 = ChatMessage(
            id: "snap-m6",
            user: me,
            text: "звук и синхрон ровные, погнали!",
            ts: baseMs + 240_000,
            reactions: ["😂": [partner.id]],
            replyTo: nil,
            editedAt: nil,
            readBy: [partner.id]
        )
        messages = [msg1, msg2, msg3, msg4, msg5, msg6]
        unreadCount = 0

        let media1 = MediaSource(
            provider: .youtube,
            videoId: "usDemo001",
            embedUrl: "",
            sourceUrl: "https://youtu.be/usDemo001"
        )
        let media2 = MediaSource(
            provider: .vk,
            videoId: "-123456_789012",
            embedUrl: "https://vkvideo.ru/video_ext.php?oid=-123456&id=789012",
            sourceUrl: "https://vkvideo.ru/video-123456_789012"
        )
        let media3 = MediaSource(
            provider: .direct,
            videoId: "",
            embedUrl: "https://cdn.example/interstellar_clip.mp4",
            sourceUrl: "https://cdn.example/interstellar_clip.mp4"
        )

        queue = [
            QueueItem(
                id: "snap-q1",
                provider: "youtube",
                videoId: "usNext002",
                embedUrl: nil,
                sourceUrl: "https://youtu.be/usNext002",
                title: "Следующий эпизод · 4K HDR",
                addedBy: partner,
                addedAt: baseMs + 10_000
            ),
            QueueItem(
                id: "snap-q2",
                provider: "vk",
                videoId: "-123456_789012",
                embedUrl: media2.embedUrl,
                sourceUrl: media2.sourceUrl,
                title: "Трейлер второго сезона",
                addedBy: me,
                addedAt: baseMs + 20_000
            )
        ]

        let now = Date(timeIntervalSince1970: TimeInterval(baseMs) / 1000.0)
        watchHistory = [
            WatchHistoryItem(
                id: media1.historyKey,
                media: media1,
                title: "Космическая одиссея · S01E08",
                lastPosition: 1420,
                duration: 2880,
                isWatched: false,
                updatedAt: now.addingTimeInterval(-3600)
            ),
            WatchHistoryItem(
                id: media2.historyKey,
                media: media2,
                title: "Разбор финала и скрытые детали",
                lastPosition: 910,
                duration: 1240,
                isWatched: false,
                updatedAt: now.addingTimeInterval(-86400)
            ),
            WatchHistoryItem(
                id: media3.historyKey,
                media: media3,
                title: "interstellar_clip.mp4",
                lastPosition: 540,
                duration: 540,
                isWatched: true,
                updatedAt: now.addingTimeInterval(-172800)
            )
        ]

        showVideoReactionsBar = true
        reactionBarVertical = false
        reactionBarPosition = nil
        fullscreenControlsPosition = nil
        toastPosition = nil
        isLayoutEditMode = false
        chatPanelWidth = Self.defaultChatWidth

        let applyMedia: (MediaSource?) -> Void = { media in
            if let media {
                self.currentProvider = media.provider
                self.currentVideoID = media.videoId
                self.currentEmbedURL = media.embedUrl
                self.currentSourceURL = media.sourceUrl
            } else {
                self.currentProvider = .youtube
                self.currentVideoID = ""
                self.currentEmbedURL = ""
                self.currentSourceURL = ""
            }
        }

        switch screen {
        case "lobby":
            applyMedia(nil)
            syncStatus = .idle
            isChatExpanded = true
            fullscreenChatSide = .trailing
            showSettings = false
        case "chat_left":
            applyMedia(media1)
            syncStatus = .synced(drift: 0.02)
            isChatExpanded = true
            fullscreenChatSide = .leading
            showSettings = false
        case "narrow":
            applyMedia(media1)
            syncStatus = .synced(drift: 0.03)
            isChatExpanded = true
            fullscreenChatSide = .trailing
            chatPanelWidth = 340
            showSettings = false
        case "settings":
            applyMedia(nil)
            syncStatus = .idle
            isChatExpanded = false
            fullscreenChatSide = .trailing
            showSettings = true
        default: // "player"
            applyMedia(media1)
            syncStatus = .synced(drift: 0.01)
            isChatExpanded = true
            fullscreenChatSide = .trailing
            showSettings = false
        }
    }
}
