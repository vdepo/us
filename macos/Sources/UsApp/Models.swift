import Foundation

struct UserProfile: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var avatar: String
    var chatOpen: Bool? = nil
}

struct ChatReplyPreview: Codable, Equatable, Sendable {
    var id: String
    var author: String
    var text: String
}

enum ChatMessageStyle: String, CaseIterable, Identifiable, Sendable {
    case bubbles
    case plain

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bubbles: return "баблы"
        case .plain: return "без баблов"
        }
    }
}

struct ChatMessage: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var user: UserProfile
    var text: String
    var ts: Int64
    var reactions: [String: [String]]
    var replyTo: ChatReplyPreview?
    var editedAt: Int64?
    var readBy: [String]?

    var date: Date {
        Date(timeIntervalSince1970: TimeInterval(ts) / 1000.0)
    }

    var isEdited: Bool {
        (editedAt ?? 0) > 0
    }

    func isReadByOthers(currentUserId: String) -> Bool {
        guard let readBy else { return false }
        return readBy.contains(where: { $0 != currentUserId })
    }
}

enum MediaProvider: String, Codable, Equatable, Sendable {
    case youtube
    case vk
    case direct

    init(rawOrDefault raw: String?) {
        switch raw?.lowercased() {
        case "vk": self = .vk
        case "direct": self = .direct
        default: self = .youtube
        }
    }
}

struct MediaSource: Codable, Equatable, Sendable {
    var provider: MediaProvider
    var videoId: String
    var embedUrl: String
    var sourceUrl: String

    var isEmpty: Bool {
        videoId.isEmpty && embedUrl.isEmpty
    }

    var historyKey: String {
        switch provider {
        case .youtube:
            return videoId.isEmpty ? "youtube:\(sourceUrl)" : "youtube:\(videoId)"
        case .vk:
            return "vk:\(videoId.isEmpty ? (embedUrl.isEmpty ? sourceUrl : embedUrl) : videoId)"
        case .direct:
            return "direct:\(sourceUrl.isEmpty ? embedUrl : sourceUrl)"
        }
    }

    var fallbackTitle: String {
        switch provider {
        case .youtube:
            return videoId.isEmpty ? "youtube видео" : "YouTube · \(videoId)"
        case .vk:
            return videoId.isEmpty ? "vk видео" : "VK Видео · \(videoId)"
        case .direct:
            if let url = URL(string: sourceUrl), !url.lastPathComponent.isEmpty {
                return url.lastPathComponent
            }
            return "видео"
        }
    }
}

struct WatchHistoryItem: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var media: MediaSource
    var title: String
    var lastPosition: Double
    var duration: Double
    var isWatched: Bool
    var updatedAt: Date

    var progressFraction: Double {
        guard duration > 1 else { return isWatched ? 1.0 : 0.0 }
        return min(max(lastPosition / duration, 0.0), 1.0)
    }
}

struct QueueItem: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var provider: String
    var videoId: String
    var embedUrl: String?
    var sourceUrl: String?
    var title: String?
    var addedBy: UserProfile
    var addedAt: Int64

    var mediaSource: MediaSource {
        let p = MediaProvider(rawOrDefault: provider)
        let embed = embedUrl ?? ""
        let src = sourceUrl ?? (p == .youtube && !videoId.isEmpty ? "https://youtu.be/\(videoId)" : embed)
        return MediaSource(provider: p, videoId: videoId, embedUrl: embed, sourceUrl: src)
    }

    var displayTitle: String {
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            return t
        }
        return mediaSource.fallbackTitle
    }
}

struct FloatingVideoReaction: Identifiable, Equatable, Sendable {
    let id: UUID
    let emoji: String
    let senderName: String
    let senderId: String
    let xFraction: Double
    let driftX: Double
    let swayAmplitude: Double
    let rotationDegrees: Double
    let scale: Double
    let createdAt: Date

    init(
        id: UUID,
        emoji: String,
        senderName: String,
        senderId: String = "",
        xFraction: Double,
        driftX: Double,
        swayAmplitude: Double = 14,
        rotationDegrees: Double = 0,
        scale: Double,
        createdAt: Date
    ) {
        self.id = id
        self.emoji = emoji
        self.senderName = senderName
        self.senderId = senderId
        self.xFraction = xFraction
        self.driftX = driftX
        self.swayAmplitude = swayAmplitude
        self.rotationDegrees = rotationDegrees
        self.scale = scale
        self.createdAt = createdAt
    }
}

struct ReactionComboBadge: Identifiable, Equatable, Sendable {
    let id: UUID
    let emoji: String
    let count: Int
    let isTogether: Bool
}

struct CenterHUDNotice: Identifiable, Equatable, Sendable {
    let id: UUID
    let icon: String
    let title: String
    let detail: String?
    let avatar: String?
    let actorName: String?
    let tone: CinemaToastTone

    init(
        id: UUID = UUID(),
        icon: String,
        title: String,
        detail: String? = nil,
        avatar: String? = nil,
        actorName: String? = nil,
        tone: CinemaToastTone = .neutral
    ) {
        self.id = id
        self.icon = icon
        self.title = title
        self.detail = detail
        self.avatar = avatar
        self.actorName = actorName
        self.tone = tone
    }
}

struct RoomSnapshot: Codable, Sendable {
    var provider: String?
    var videoId: String
    var embedUrl: String?
    var sourceUrl: String?
    var playing: Bool
    var time: Double
    var updatedAt: Int64
    var serverTime: Int64?
    var seq: UInt64
    var users: [UserProfile]
    var messages: [ChatMessage]
    var queue: [QueueItem]?
    var pinnedMessageId: String?
}

struct OutgoingWSMessage: Encodable, Sendable {
    var type: String
    var user: UserProfile?
    var provider: String?
    var videoId: String?
    var embedUrl: String?
    var sourceUrl: String?
    var url: String?
    var title: String?
    var queueItemId: String?
    var toIndex: Int?
    var action: String?
    var time: Double?
    var startTime: Double?
    var seq: UInt64?
    var clientTime: Int64?
    var text: String?
    var replyToId: String?
    var messageId: String?
    var emoji: String?
    var typing: Bool?
    var buffering: Bool?
    var chatOpen: Bool?
}

struct IncomingWSMessage: Decodable, Sendable {
    var type: String
    var room: RoomSnapshot?
    var users: [UserProfile]?
    var senderId: String?
    var provider: String?
    var videoId: String?
    var embedUrl: String?
    var sourceUrl: String?
    var action: String?
    var time: Double?
    var startTime: Double?
    var updatedAt: Int64?
    var serverTime: Int64?
    var clientTime: Int64?
    var seq: UInt64?
    var message: ChatMessage?
    var messageId: String?
    var text: String?
    var editedAt: Int64?
    var reactions: [String: [String]]?
    var queue: [QueueItem]?
    var emoji: String?
    var typing: Bool?
    var buffering: Bool?
    var chatOpen: Bool?
}

enum SyncStatus: Equatable, Sendable {
    case idle
    case synced(drift: Double)
    case catchingUp(drift: Double, rate: Double)
    case seeking(drift: Double)
    case buffering

    var label: String {
        switch self {
        case .idle: return ""
        case .synced: return "синхронно"
        case .catchingUp: return "догоняю"
        case .seeking: return "выравниваю"
        case .buffering: return "буферизация"
        }
    }
}

enum SyncEventKind: String, Equatable, Sendable {
    case play
    case pause
    case seek
    case videoLoad
    case videoClear
    case resync
}

struct SyncEvent: Identifiable, Equatable, Sendable {
    let id: UUID
    let actorId: String
    let actorName: String
    let actorAvatar: String
    let kind: SyncEventKind
    let mediaTime: Double?
    let timestamp: Date
    let isLocal: Bool
}

struct FloatingBubble: Identifiable, Equatable {
    let id: String
    let message: ChatMessage
}

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case error(String)

    var label: String {
        switch self {
        case .disconnected: return "отключено"
        case .connecting: return "подключение..."
        case .connected: return "в сети"
        case .error(let msg): return msg
        }
    }
}

enum YouTubeParser {
    static func extractVideoID(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if isValidID(trimmed) {
            return trimmed
        }

        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: normalized), let host = url.host?.lowercased() else {
            return nil
        }

        let cleanHost = host
            .replacingOccurrences(of: "www.", with: "")
            .replacingOccurrences(of: "m.", with: "")

        if cleanHost == "youtu.be" {
            let parts = url.pathComponents.filter { $0 != "/" }
            if let first = parts.first, isValidID(first) {
                return first
            }
        }

        if cleanHost == "youtube.com" || cleanHost == "music.youtube.com" || cleanHost == "youtube-nocookie.com" {
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let v = comps.queryItems?.first(where: { $0.name == "v" })?.value,
               isValidID(v) {
                return v
            }
            let parts = url.pathComponents.filter { $0 != "/" }
            if parts.count >= 2, ["embed", "shorts", "live", "v"].contains(parts[0]), isValidID(parts[1]) {
                return parts[1]
            }
        }

        return nil
    }

    private static func isValidID(_ s: String) -> Bool {
        guard s.count == 11 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        return s.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}

enum MediaURLParser {
    private static let directExtensions: Set<String> = ["mp4", "m3u8", "webm", "mov", "m4v", "ogv"]

    static func parse(_ raw: String) -> MediaSource? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let ytId = YouTubeParser.extractVideoID(from: trimmed) {
            return MediaSource(
                provider: .youtube,
                videoId: ytId,
                embedUrl: "",
                sourceUrl: "https://youtu.be/\(ytId)"
            )
        }

        if let vk = parseVK(trimmed) {
            return vk
        }

        if let direct = parseDirect(trimmed) {
            return direct
        }

        return nil
    }

    private static func parseVK(_ raw: String) -> MediaSource? {
        let normalized = raw.contains("://") ? raw : "https://\(raw)"
        guard let url = URL(string: normalized),
              let host = url.host?.lowercased() else {
            return nil
        }
        let cleanHost = host
            .replacingOccurrences(of: "www.", with: "")
            .replacingOccurrences(of: "m.", with: "")
        guard cleanHost == "vk.com" || cleanHost == "vkvideo.ru" else {
            return nil
        }

        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = comps?.queryItems ?? []
        let queryValue: (String) -> String? = { name in
            queryItems.first(where: { $0.name == name })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if url.path.contains("video_ext.php"),
           let oid = queryValue("oid"), !oid.isEmpty,
           let id = queryValue("id"), !id.isEmpty {
            let hash = queryValue("hash") ?? ""
            return MediaSource(
                provider: .vk,
                videoId: "\(oid)_\(id)",
                embedUrl: buildVKEmbedURL(oid: oid, id: id, hash: hash),
                sourceUrl: "https://vkvideo.ru/video\(oid)_\(id)"
            )
        }

        if let regex = Self.vkPairRegex {
            let candidates = [url.path, queryValue("z") ?? ""]
            for candidate in candidates where !candidate.isEmpty {
                let range = NSRange(candidate.startIndex..., in: candidate)
                if let match = regex.firstMatch(in: candidate, range: range),
                   let oidRange = Range(match.range(at: 1), in: candidate),
                   let idRange = Range(match.range(at: 2), in: candidate) {
                    let oid = String(candidate[oidRange])
                    let id = String(candidate[idRange])
                    let hash = queryValue("hash") ?? ""
                    return MediaSource(
                        provider: .vk,
                        videoId: "\(oid)_\(id)",
                        embedUrl: buildVKEmbedURL(oid: oid, id: id, hash: hash),
                        sourceUrl: "https://vkvideo.ru/video\(oid)_\(id)"
                    )
                }
            }
        }

        return nil
    }

    private static let vkPairRegex = try? NSRegularExpression(pattern: #"(?:video|clip)(-?\d+)_(\d+)"#)

    private static func buildVKEmbedURL(oid: String, id: String, hash: String) -> String {
        var comps = URLComponents(string: "https://vkvideo.ru/video_ext.php")!
        var items = [
            URLQueryItem(name: "oid", value: oid),
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "js_api", value: "1"),
            URLQueryItem(name: "hd", value: "2")
        ]
        if !hash.isEmpty {
            items.insert(URLQueryItem(name: "hash", value: hash), at: 2)
        }
        comps.queryItems = items
        return comps.url?.absoluteString ?? "https://vkvideo.ru/video_ext.php?oid=\(oid)&id=\(id)&js_api=1"
    }

    private static func parseDirect(_ raw: String) -> MediaSource? {
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              url.host != nil else {
            return nil
        }
        let ext = url.pathExtension.lowercased()
        guard directExtensions.contains(ext) else {
            return nil
        }
        return MediaSource(
            provider: .direct,
            videoId: raw,
            embedUrl: raw,
            sourceUrl: raw
        )
    }
}

struct ServerEndpoint {
    let httpBaseURL: URL
    let wsURL: URL
    let secret: String

    private static func isLocalHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "localhost" || lower.hasSuffix(".local") || lower.contains(":") {
            return true
        }
        let parts = lower.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count == 4, parts.allSatisfy({ part in
            guard let n = Int(part), n >= 0, n <= 255 else { return false }
            return String(n) == part
        }) {
            return true
        }
        return false
    }

    static func parseInvite(_ raw: String) -> (address: String, secret: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        guard lower.hasPrefix("us://") || lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("ws://") || lower.hasPrefix("wss://") else {
            return nil
        }

        guard let comps = URLComponents(string: trimmed), let host = comps.host, !host.isEmpty else {
            return nil
        }
        let querySecret = comps.queryItems?.first(where: { $0.name == "secret" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let explicitScheme = comps.queryItems?.first(where: { $0.name == "scheme" })?.value?.lowercased()

        let scheme: String
        if lower.hasPrefix("https://") || lower.hasPrefix("wss://") {
            scheme = "https"
        } else if lower.hasPrefix("http://") || lower.hasPrefix("ws://") {
            scheme = "http"
        } else if explicitScheme == "http" || explicitScheme == "https" {
            scheme = explicitScheme!
        } else if comps.port == nil && !isLocalHost(host) {
            scheme = "https"
        } else {
            scheme = "http"
        }

        let hostPart = host.contains(":") ? "[\(host)]" : host
        let hostWithPort = comps.port.map { "\(hostPart):\($0)" } ?? hostPart
        let address = (scheme == "https") ? "https://\(hostWithPort)" : hostWithPort
        return (address: address, secret: querySecret)
    }

    static func parse(address: String, secret: String) -> ServerEndpoint? {
        var raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        var effectiveSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        if raw.lowercased().hasPrefix("us://") {
            guard let invite = parseInvite(raw) else { return nil }
            raw = invite.address
            if effectiveSecret.isEmpty {
                effectiveSecret = invite.secret
            }
        }

        let lower = raw.lowercased()
        let withScheme: String
        if lower.hasPrefix("https://") {
            withScheme = "https://" + raw.dropFirst(8)
        } else if lower.hasPrefix("http://") {
            withScheme = "http://" + raw.dropFirst(7)
        } else if lower.hasPrefix("wss://") {
            withScheme = "https://" + raw.dropFirst(6)
        } else if lower.hasPrefix("ws://") {
            withScheme = "http://" + raw.dropFirst(5)
        } else {
            let authority = raw.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? raw
            let hasPort = authority.contains(":") && !authority.hasPrefix("[") || authority.contains("]:")
            let hostOnly = authority.split(separator: ":", maxSplits: 1).first.map(String.init) ?? authority
            if hasPort || isLocalHost(hostOnly) || !hostOnly.contains(".") {
                withScheme = "http://\(raw)"
            } else {
                withScheme = "https://\(raw)"
            }
        }

        guard let parsed = URLComponents(string: withScheme),
              let scheme = parsed.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = parsed.host, !host.isEmpty else {
            return nil
        }

        var baseComps = URLComponents()
        baseComps.scheme = scheme
        baseComps.host = host
        baseComps.port = parsed.port

        var wsComps = baseComps
        wsComps.scheme = (scheme == "https") ? "wss" : "ws"
        wsComps.path = "/ws"
        if !effectiveSecret.isEmpty {
            wsComps.queryItems = [URLQueryItem(name: "secret", value: effectiveSecret)]
        }

        guard let httpURL = baseComps.url, let wsURL = wsComps.url else { return nil }
        return ServerEndpoint(httpBaseURL: httpURL, wsURL: wsURL, secret: effectiveSecret)
    }

    var inviteURLString: String? {
        guard let comps = URLComponents(url: httpBaseURL, resolvingAgainstBaseURL: false),
              let host = comps.host, !host.isEmpty else {
            return nil
        }
        var invite = URLComponents()
        invite.scheme = "us"
        invite.host = host
        invite.port = comps.port
        var items: [URLQueryItem] = []
        if !secret.isEmpty {
            items.append(URLQueryItem(name: "secret", value: secret))
        }
        let isHTTPS = (comps.scheme?.lowercased() == "https")
        let inferredHTTPS = (comps.port == nil && !Self.isLocalHost(host))
        if isHTTPS != inferredHTTPS {
            items.append(URLQueryItem(name: "scheme", value: isHTTPS ? "https" : "http"))
        }
        invite.queryItems = items.isEmpty ? nil : items
        return invite.string
    }

    var playerURL: URL {
        httpBaseURL.appendingPathComponent("player")
    }

    func resolveURL(for rawURL: String) -> URL? {
        guard var comps = URLComponents(url: httpBaseURL.appendingPathComponent("resolve"), resolvingAgainstBaseURL: false) else {
            return nil
        }
        var items = [URLQueryItem(name: "url", value: rawURL)]
        if !secret.isEmpty {
            items.append(URLQueryItem(name: "secret", value: secret))
        }
        comps.queryItems = items
        return comps.url
    }
}
