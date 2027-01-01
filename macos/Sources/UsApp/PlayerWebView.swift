import SwiftUI
import WebKit

private func loadDirectSiteBridgeScript() -> String {
    if let bundledURL = Bundle.main.url(forResource: "direct_site_bridge", withExtension: "js"),
       let source = try? String(contentsOf: bundledURL, encoding: .utf8),
       !source.isEmpty {
        return source
    }
    let devURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("shared/direct_site_bridge.js")
    if let source = try? String(contentsOf: devURL, encoding: .utf8), !source.isEmpty {
        return source
    }
    assertionFailure("direct_site_bridge.js not found in bundle or shared/")
    return ""
}

private let directSiteUserScriptSource: String = loadDirectSiteBridgeScript()

@MainActor
final class PlayerBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private enum Mode {
        case serverPlayer
        case directSite
    }

    weak var webView: WKWebView?
    var onLocalPlayback: ((String, Double) -> Void)?
    var onVideoHookedChange: ((Bool) -> Void)?
    var onProgress: ((Double, Double, Bool, String?) -> Void)?
    var onSyncStatus: ((SyncStatus, Double) -> Void)?
    var onMuteChanged: ((Bool) -> Void)?
    var onWebContentProcessTerminated: (() -> Void)?
    private(set) var isWebInputFocused: Bool = false

    var isWebViewFirstResponder: Bool {
        guard let webView, let responder = webView.window?.firstResponder as? NSView else {
            return false
        }
        return responder === webView || responder.isDescendant(of: webView)
    }

    func resetWebInputFocus() {
        isWebInputFocused = false
    }

    private var mode: Mode = .serverPlayer
    private var apiReady = false
    private var directReady = false
    private var configuredServerPlayerURL: URL?
    private var currentDirectURL: URL?
    private var currentLoadedMediaKey: String?
    private var pendingLoad: (media: MediaSource, startSeconds: Double, shouldPlay: Bool, receivedAt: TimeInterval)?
    private var pendingDirectInit: (startSeconds: Double, shouldPlay: Bool, receivedAt: TimeInterval)?
    private var pendingPlayback: (action: String, time: Double, receivedAt: TimeInterval)?

    private func adjustedPendingTime(_ base: Double, playing: Bool, receivedAt: TimeInterval) -> Double {
        let clean = base.isFinite ? max(0, base) : 0
        guard playing else { return clean }
        let elapsed = min(max(ProcessInfo.processInfo.systemUptime - receivedAt, 0), 15.0)
        return clean + elapsed
    }

    func isDisplaying(_ media: MediaSource) -> Bool {
        guard !media.isEmpty, currentLoadedMediaKey == media.historyKey else {
            return false
        }
        switch mode {
        case .directSite:
            guard directReady, currentDirectURL == directURL(for: media) else {
                return false
            }
            if !media.videoId.isEmpty, let activeURL = webView?.url?.absoluteString {
                return activeURL.contains(media.videoId)
            }
            return true
        case .serverPlayer:
            return apiReady
        }
    }

    func configureServerPlayerURL(_ url: URL) {
        guard let webView else { return }
        if configuredServerPlayerURL == url { return }
        configuredServerPlayerURL = url
        if mode == .serverPlayer {
            loadServerPlayerPage(url: url, in: webView)
        }
    }

    private func loadServerPlayerPage(url: URL, in webView: WKWebView) {
        mode = .serverPlayer
        currentDirectURL = nil
        currentLoadedMediaKey = nil
        apiReady = false
        directReady = false
        isWebInputFocused = false
        onVideoHookedChange?(false)
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        webView.load(req)
    }

    func loadMedia(_ media: MediaSource, startSeconds: Double, shouldPlay: Bool, forceReload: Bool = false) {
        guard !media.isEmpty else { return }
        let nowUptime = ProcessInfo.processInfo.systemUptime
        guard let webView else {
            pendingLoad = (media, startSeconds, shouldPlay, nowUptime)
            return
        }

        if let directURL = directURL(for: media) {
            mode = .directSite
            pendingLoad = nil
            pendingPlayback = nil
            currentLoadedMediaKey = media.historyKey

            if !forceReload, currentDirectURL == directURL, directReady {
                sendDirectInitialState(startSeconds: startSeconds, shouldPlay: shouldPlay, in: webView)
                return
            }

            currentDirectURL = directURL
            directReady = false
            isWebInputFocused = false
            onVideoHookedChange?(false)
            pendingDirectInit = (startSeconds, shouldPlay, nowUptime)
            let req = URLRequest(url: directURL)
            webView.load(req)
            return
        }

        // Direct HTML5 stream (.mp4 / .m3u8) uses server's player.html
        if (mode != .serverPlayer || forceReload), let serverURL = configuredServerPlayerURL {
            pendingLoad = (media, startSeconds, shouldPlay, nowUptime)
            loadServerPlayerPage(url: serverURL, in: webView)
            return
        }

        guard apiReady else {
            pendingLoad = (media, startSeconds, shouldPlay, nowUptime)
            return
        }

        currentLoadedMediaKey = media.historyKey
        onVideoHookedChange?(true)
        sendServerPlayerLoadMedia(media, startSeconds: startSeconds, shouldPlay: shouldPlay, in: webView)
    }

    func syncDrift(expectedTime: Double, shouldPlay: Bool, forceStateSync: Bool = false) {
        guard let webView else { return }
        let safeTime = expectedTime.isFinite ? max(0, expectedTime) : 0
        let playArg = shouldPlay ? "true" : "false"
        let forceArg = forceStateSync ? "true" : "false"

        switch mode {
        case .directSite:
            guard directReady else { return }
            let js = "window.__usDirectAPI && window.__usDirectAPI.syncDrift(\(safeTime), \(playArg), \(forceArg));"
            webView.evaluateJavaScript(js, completionHandler: nil)

        case .serverPlayer:
            guard apiReady else { return }
            let js = "window.usPlayerAPI && window.usPlayerAPI.syncDrift(\(safeTime), \(playArg), \(forceArg));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func applyPlayback(action: String, time: Double) {
        guard action == "play" || action == "pause" || action == "seek" else { return }
        let safeTime = time.isFinite ? max(0, time) : 0
        let nowUptime = ProcessInfo.processInfo.systemUptime
        guard let webView else {
            pendingPlayback = (action, safeTime, nowUptime)
            return
        }

        switch mode {
        case .directSite:
            if directReady {
                let js = "window.__usDirectAPI && window.__usDirectAPI.applyPlayback('\(action)', \(safeTime));"
                webView.evaluateJavaScript(js, completionHandler: nil)
            } else {
                pendingPlayback = (action, safeTime, nowUptime)
            }

        case .serverPlayer:
            guard apiReady else {
                pendingPlayback = (action, safeTime, nowUptime)
                return
            }
            let js = "window.usPlayerAPI && window.usPlayerAPI.applyPlayback('\(action)', \(safeTime));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func clearVideo() {
        pendingLoad = nil
        pendingDirectInit = nil
        pendingPlayback = nil
        currentDirectURL = nil
        currentLoadedMediaKey = nil
        isWebInputFocused = false
        onVideoHookedChange?(false)
        guard let webView else { return }

        if mode == .directSite {
            if let serverURL = configuredServerPlayerURL {
                loadServerPlayerPage(url: serverURL, in: webView)
            } else {
                mode = .serverPlayer
                webView.loadHTMLString("<html><body style='margin:0;background:#000;'></body></html>", baseURL: nil)
            }
            return
        }

        guard apiReady else { return }
        let js = "window.usPlayerAPI && window.usPlayerAPI.clearVideo();"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func togglePlayPause() {
        guard let webView else { return }
        switch mode {
        case .directSite:
            webView.evaluateJavaScript("window.__usDirectAPI && window.__usDirectAPI.togglePlay();", completionHandler: nil)
        case .serverPlayer:
            let js = """
            (function(){
              var v = document.querySelector('video');
              if (!v) return;
              if (v.paused) { var p = v.play(); if (p && p.catch) p.catch(function(){}); }
              else { v.pause(); }
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func seekBy(delta: Double) {
        guard let webView, delta.isFinite else { return }
        switch mode {
        case .directSite:
            webView.evaluateJavaScript("window.__usDirectAPI && window.__usDirectAPI.seekBy(\(delta));", completionHandler: nil)
        case .serverPlayer:
            let js = """
            (function(){
              var v = document.querySelector('video');
              if (!v) return;
              var dur = isFinite(v.duration) && v.duration > 0 ? v.duration : Infinity;
              v.currentTime = Math.max(0, Math.min(dur, (v.currentTime || 0) + (\(delta))));
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func seekTo(seconds: Double) {
        guard let webView, seconds.isFinite else { return }
        let target = max(0, seconds)
        switch mode {
        case .directSite:
            let js = """
            (function(){
              if (window.__usDirectAPI && typeof window.__usDirectAPI.seekTo === 'function') {
                window.__usDirectAPI.seekTo(\(target));
                return;
              }
              var v = document.querySelector('video');
              if (!v) return;
              var dur = isFinite(v.duration) && v.duration > 0 ? v.duration : Infinity;
              v.currentTime = Math.max(0, Math.min(dur, \(target)));
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        case .serverPlayer:
            let js = """
            (function(){
              if (window.usPlayerAPI && typeof window.usPlayerAPI.applyPlayback === 'function') {
                window.usPlayerAPI.applyPlayback('seek', \(target));
                return;
              }
              var v = document.querySelector('video');
              if (!v) return;
              var dur = isFinite(v.duration) && v.duration > 0 ? v.duration : Infinity;
              v.currentTime = Math.max(0, Math.min(dur, \(target)));
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func toggleMute() {
        guard let webView else { return }
        switch mode {
        case .directSite:
            webView.evaluateJavaScript("window.__usDirectAPI && window.__usDirectAPI.toggleMute();", completionHandler: nil)
        case .serverPlayer:
            let js = """
            (function(){
              var v = document.querySelector('video');
              if (!v) return;
              v.muted = !v.muted;
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.usPlayer) {
                window.webkit.messageHandlers.usPlayer.postMessage({ type: 'mute_state', muted: !!v.muted });
              }
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isWebInputFocused = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isWebInputFocused = false
        if mode == .directSite {
            directReady = true
            if let initState = pendingDirectInit {
                pendingDirectInit = nil
                let resolved = adjustedPendingTime(initState.startSeconds, playing: initState.shouldPlay, receivedAt: initState.receivedAt)
                sendDirectInitialState(startSeconds: resolved, shouldPlay: initState.shouldPlay, in: webView)
            }
            if let pb = pendingPlayback {
                pendingPlayback = nil
                let resolved = adjustedPendingTime(pb.time, playing: pb.action == "play", receivedAt: pb.receivedAt)
                applyPlayback(action: pb.action, time: resolved)
            }
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        apiReady = false
        directReady = false
        currentDirectURL = nil
        currentLoadedMediaKey = nil
        isWebInputFocused = false
        onVideoHookedChange?(false)
        onWebContentProcessTerminated?()
    }

    private func directURL(for media: MediaSource) -> URL? {
        switch media.provider {
        case .youtube:
            guard !media.videoId.isEmpty else { return nil }
            return URL(string: "https://www.youtube.com/watch?v=\(media.videoId)")
        case .vk:
            if !media.sourceUrl.isEmpty, let u = URL(string: media.sourceUrl) {
                return u
            }
            guard !media.videoId.isEmpty else { return nil }
            return URL(string: "https://vkvideo.ru/video\(media.videoId)")
        case .direct:
            return nil
        }
    }

    private func sendDirectInitialState(startSeconds: Double, shouldPlay: Bool, in webView: WKWebView) {
        let js = "window.__usDirectAPI && window.__usDirectAPI.setInitialState(\(startSeconds), \(shouldPlay ? "true" : "false"));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private func sendServerPlayerLoadMedia(_ media: MediaSource, startSeconds: Double, shouldPlay: Bool, in webView: WKWebView) {
        let payload: [String: String] = [
            "provider": media.provider.rawValue,
            "videoId": media.videoId,
            "embedUrl": media.embedUrl,
            "sourceUrl": media.sourceUrl
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        let js = "window.usPlayerAPI && window.usPlayerAPI.loadMedia(\(json), \(startSeconds), \(shouldPlay ? "true" : "false"));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "usPlayer",
              let dict = message.body as? [String: Any],
              let type = dict["type"] as? String else {
            return
        }
        let action = dict["action"] as? String
        let time = dict["time"] as? Double ?? 0

        switch type {
        case "api_ready":
            self.apiReady = true
            if let pending = self.pendingLoad {
                self.pendingLoad = nil
                let resolved = self.adjustedPendingTime(pending.startSeconds, playing: pending.shouldPlay, receivedAt: pending.receivedAt)
                self.loadMedia(pending.media, startSeconds: resolved, shouldPlay: pending.shouldPlay)
            }
            if let pb = self.pendingPlayback, self.mode == .serverPlayer {
                self.pendingPlayback = nil
                let resolved = self.adjustedPendingTime(pb.time, playing: pb.action == "play", receivedAt: pb.receivedAt)
                self.applyPlayback(action: pb.action, time: resolved)
            }
        case "direct_ready":
            self.directReady = true
            if let initState = self.pendingDirectInit, let webView {
                self.pendingDirectInit = nil
                let resolved = self.adjustedPendingTime(initState.startSeconds, playing: initState.shouldPlay, receivedAt: initState.receivedAt)
                self.sendDirectInitialState(startSeconds: resolved, shouldPlay: initState.shouldPlay, in: webView)
            }
            if let pb = self.pendingPlayback, self.mode == .directSite {
                self.pendingPlayback = nil
                let resolved = self.adjustedPendingTime(pb.time, playing: pb.action == "play", receivedAt: pb.receivedAt)
                self.applyPlayback(action: pb.action, time: resolved)
            }
        case "video_hooked":
            let hooked = dict["hooked"] as? Bool ?? true
            self.onVideoHookedChange?(hooked)
        case "playback":
            if let action {
                self.onLocalPlayback?(action, time)
            }
        case "progress":
            let duration = dict["duration"] as? Double ?? 0
            let ended = dict["ended"] as? Bool ?? false
            let title = dict["title"] as? String
            self.onProgress?(time, duration, ended, title)
        case "sync_status":
            let modeStr = dict["mode"] as? String ?? "synced"
            let drift = dict["drift"] as? Double ?? 0
            let rate = dict["rate"] as? Double ?? 1.0
            let status: SyncStatus
            switch modeStr {
            case "catching_up":
                status = .catchingUp(drift: drift, rate: rate)
            case "seeking":
                status = .seeking(drift: drift)
            case "buffering":
                status = .buffering
            default:
                status = .synced(drift: drift)
            }
            self.onSyncStatus?(status, drift)
        case "input_focus":
            let focused = dict["focused"] as? Bool ?? false
            self.isWebInputFocused = focused
        case "mute_state":
            let muted = dict["muted"] as? Bool ?? false
            self.onMuteChanged?(muted)
        default:
            break
        }
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

struct PlayerWebView: NSViewRepresentable {
    let bridge: PlayerBridge
    let playerURL: URL?

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = false

        let controller = WKUserContentController()
        controller.add(WeakScriptMessageHandler(target: bridge), name: "usPlayer")
        let directScript = WKUserScript(
            source: directSiteUserScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        controller.addUserScript(directScript)
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = bridge
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        webView.setValue(false, forKey: "drawsBackground")
        bridge.webView = webView

        if let playerURL {
            bridge.configureServerPlayerURL(playerURL)
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if let playerURL {
            bridge.configureServerPlayerURL(playerURL)
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: ()) {
        webView.navigationDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "usPlayer")
    }
}
