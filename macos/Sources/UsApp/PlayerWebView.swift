import SwiftUI
import WebKit

private let directSiteUserScriptSource = #"""
(() => {
  const host = (location.hostname || '').toLowerCase();
  const isYT = host === 'youtube.com' || host.endsWith('.youtube.com');
  const isVK =
    host === 'vkvideo.ru' || host.endsWith('.vkvideo.ru') ||
    host === 'vk.com' || host.endsWith('.vk.com') ||
    host === 'vk.ru' || host.endsWith('.vk.ru') ||
    host.endsWith('.vk-cdn.net') || host.endsWith('.userapi.com');
  if (!isYT && !isVK) return;
  if (window.__usDirectInstalled) return;
  window.__usDirectInstalled = true;

  const isTopFrame = (() => {
    try { return window === window.top; } catch (_) { return false; }
  })();

  const trackedShadowRoots = new Set();
  const trackedVideos = new Set();

  let currentVideo = null;
  let isRemoteApplying = false;
  let lastRemoteAt = 0;
  let remoteTimer = null;
  let pendingInit = null;
  let pendingPlayback = null;
  let initApplied = false;
  let lastReportedHooked = false;

  // Capture open AND closed shadow roots before site scripts run
  const origAttachShadow = Element.prototype.attachShadow;
  if (typeof origAttachShadow === 'function') {
    Element.prototype.attachShadow = function(init) {
      const root = origAttachShadow.call(this, init);
      try { trackedShadowRoots.add(root); } catch (_) {}
      return root;
    };
  }

  // Capture dynamically created <video> elements
  const origCreateElement = Document.prototype.createElement;
  if (typeof origCreateElement === 'function') {
    Document.prototype.createElement = function(tagName, options) {
      const el = origCreateElement.call(this, tagName, options);
      if (typeof tagName === 'string' && tagName.toLowerCase() === 'video') {
        trackedVideos.add(el);
      }
      return el;
    };
  }

  // Capture any <video> when site calls .play() or .pause()
  const origPlay = HTMLMediaElement.prototype.play;
  if (typeof origPlay === 'function') {
    HTMLMediaElement.prototype.play = function(...args) {
      if (this && this.tagName === 'VIDEO') {
        trackedVideos.add(this);
        setTimeout(() => hookVideo(this), 0);
      }
      return origPlay.apply(this, args);
    };
  }

  const origPause = HTMLMediaElement.prototype.pause;
  if (typeof origPause === 'function') {
    HTMLMediaElement.prototype.pause = function(...args) {
      if (this && this.tagName === 'VIDEO') {
        trackedVideos.add(this);
        setTimeout(() => hookVideo(this), 0);
      }
      return origPause.apply(this, args);
    };
  }

  function post(payload) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.usPlayer) {
        window.webkit.messageHandlers.usPlayer.postMessage(payload);
      }
    } catch (_) {}
  }

  function suppress(ms) {
    isRemoteApplying = true;
    lastRemoteAt = Date.now();
    if (remoteTimer) clearTimeout(remoteTimer);
    remoteTimer = setTimeout(() => {
      isRemoteApplying = false;
    }, ms || 450);
  }

  function isSuppressed() {
    return isRemoteApplying || (Date.now() - lastRemoteAt < 450);
  }

  function isYouTubeAd() {
    if (!isYT) return false;
    const p = document.querySelector('.html5-video-player');
    return !!(p && p.classList.contains('ad-showing'));
  }

  function collectDeep(selector) {
    const results = new Set();
    const visited = new Set();
    function walk(root) {
      if (!root || visited.has(root)) return;
      visited.add(root);
      try {
        root.querySelectorAll(selector).forEach(el => results.add(el));
        root.querySelectorAll('*').forEach(el => {
          if (el.shadowRoot) walk(el.shadowRoot);
        });
      } catch (_) {}
    }
    if (document) walk(document);
    trackedShadowRoots.forEach(sr => walk(sr));
    return Array.from(results);
  }

  function relayToChildFrames(msg) {
    const frames = collectDeep('iframe');
    for (const f of frames) {
      try {
        if (f.contentWindow) {
          f.contentWindow.postMessage(msg, '*');
        }
      } catch (_) {}
    }
  }

  function injectCinemaCSS() {
    if (!isTopFrame) return;
    if (document.getElementById('us-direct-cinema-style')) return;
    const target = document.head || document.documentElement;
    if (!target) return;
    const style = document.createElement('style');
    style.id = 'us-direct-cinema-style';
    if (isYT) {
      style.textContent = `
        html.us-cinema, html.us-cinema body {
          overflow: hidden !important;
          background: #000 !important;
        }
        html.us-cinema #masthead-container,
        html.us-cinema #secondary,
        html.us-cinema #below,
        html.us-cinema #comments,
        html.us-cinema ytd-mini-guide-renderer,
        html.us-cinema tp-yt-app-drawer {
          display: none !important;
        }
        html.us-cinema #page-manager {
          margin-top: 0 !important;
        }
        html.us-cinema #movie_player {
          position: fixed !important;
          inset: 0 !important;
          width: 100vw !important;
          height: 100vh !important;
          max-width: 100vw !important;
          max-height: 100vh !important;
          z-index: 99999 !important;
          background: #000 !important;
        }
        html.us-cinema #movie_player video.html5-main-video {
          width: 100% !important;
          height: 100% !important;
          left: 0 !important;
          top: 0 !important;
          object-fit: contain !important;
        }
      `;
    } else if (isVK) {
      style.textContent = `
        html.us-cinema, html.us-cinema body {
          overflow: hidden !important;
          background: #000 !important;
        }
        html.us-cinema .us-vk-player-host {
          position: fixed !important;
          inset: 0 !important;
          width: 100vw !important;
          height: 100vh !important;
          max-width: 100vw !important;
          max-height: 100vh !important;
          z-index: 99999 !important;
          background: #000 !important;
        }
      `;
    }
    target.appendChild(style);
  }

  function findVKPlayerHost(video) {
    if (!video || !isTopFrame) return null;
    const selectors = [
      '.videoplayer',
      '[class*="VideoPlayer"]',
      '[data-testid="video_player"]',
      '.video_box_wrap',
      '#video_player'
    ];
    let node = video;
    while (node) {
      for (const sel of selectors) {
        if (node.closest) {
          const match = node.closest(sel);
          if (match) return match;
        }
      }
      const root = node.getRootNode && node.getRootNode();
      node = (root && root.host) ? root.host : null;
    }
    return null;
  }

  function activateCinemaIfReady(video) {
    if (!isTopFrame || !video || !document.documentElement) return;
    if (isYT && location.pathname.startsWith('/watch')) {
      injectCinemaCSS();
      document.documentElement.classList.add('us-cinema');
      return;
    }
    if (isVK && (location.pathname.includes('/video') || location.pathname.includes('/clip'))) {
      if (video.readyState >= 1 || video.currentSrc || video.src || video.srcObject) {
        injectCinemaCSS();
        const hostEl = findVKPlayerHost(video);
        if (hostEl && !hostEl.classList.contains('us-vk-player-host')) {
          document.querySelectorAll('.us-vk-player-host').forEach(el => el.classList.remove('us-vk-player-host'));
          hostEl.classList.add('us-vk-player-host');
        }
        if (hostEl) {
          document.documentElement.classList.add('us-cinema');
        }
      }
    }
  }

  function findPrimaryVideo() {
    if (isYT) {
      const mainYT = document.querySelector('video.html5-main-video');
      if (mainYT) return mainYT;
    }
    const all = new Set(collectDeep('video'));
    trackedVideos.forEach(v => {
      if (v && v.isConnected) all.add(v);
    });
    if (all.size === 0) return null;

    let best = null;
    let bestScore = -1;
    for (const v of all) {
      const rect = v.getBoundingClientRect ? v.getBoundingClientRect() : { width: 0, height: 0 };
      const area = (rect.width || 0) * (rect.height || 0);
      const hasMedia = (v.readyState > 0 || !!v.currentSrc || !!v.src || !!v.srcObject) ? 1000000 : 0;
      const isPlaying = !v.paused ? 500000 : 0;
      const score = hasMedia + isPlaying + area;
      if (score > bestScore) {
        bestScore = score;
        best = v;
      }
    }
    return best;
  }

  function safePlay(video) {
    try {
      const p = origPlay ? origPlay.call(video) : video.play();
      if (p && typeof p.catch === 'function') p.catch(() => {});
    } catch (_) {}
  }

  function safePause(video) {
    try {
      if (origPause) origPause.call(video);
      else video.pause();
    } catch (_) {}
  }

  function applyPlaybackToVideo(video, action, time) {
    if (!video) return;
    const targetTime = Number(time) || 0;
    suppress(450);
    if (action === 'play') {
      if (Math.abs((video.currentTime || 0) - targetTime) > 0.6) {
        try { video.currentTime = targetTime; } catch (_) {}
      }
      safePlay(video);
    } else if (action === 'pause') {
      safePause(video);
      if (Math.abs((video.currentTime || 0) - targetTime) > 0.5) {
        try { video.currentTime = targetTime; } catch (_) {}
      }
    } else if (action === 'seek') {
      try { video.currentTime = targetTime; } catch (_) {}
    }
  }

  function tryApplyPending(video) {
    if (!video) return;
    if (pendingInit && !initApplied && video.readyState >= 1) {
      initApplied = true;
      const { startSeconds, shouldPlay } = pendingInit;
      pendingInit = null;
      suppress(650);
      if (startSeconds > 0.5) {
        try { video.currentTime = startSeconds; } catch (_) {}
      }
      if (shouldPlay) {
        safePlay(video);
      } else {
        safePause(video);
      }
    }
    if (pendingPlayback && video.readyState >= 1) {
      const pb = pendingPlayback;
      pendingPlayback = null;
      applyPlaybackToVideo(video, pb.action, pb.time);
    }
  }

  function hookVideo(video) {
    if (!video) return;
    currentVideo = video;
    if (!lastReportedHooked) {
      lastReportedHooked = true;
      post({ type: 'video_hooked', hooked: true });
    }
    activateCinemaIfReady(video);
    tryApplyPending(video);
    if (video.__usHooked) return;
    video.__usHooked = true;

    video.addEventListener('loadedmetadata', () => {
      activateCinemaIfReady(video);
      tryApplyPending(video);
    });

    video.addEventListener('canplay', () => {
      activateCinemaIfReady(video);
      tryApplyPending(video);
    });

    video.addEventListener('play', () => {
      currentVideo = video;
      activateCinemaIfReady(video);
      if (isSuppressed() || isYouTubeAd()) return;
      post({ type: 'playback', action: 'play', time: video.currentTime || 0 });
    });

    video.addEventListener('pause', () => {
      if (isSuppressed() || isYouTubeAd()) return;
      if (video.ended) return;
      post({ type: 'playback', action: 'pause', time: video.currentTime || 0 });
    });

    video.addEventListener('seeked', () => {
      if (isSuppressed() || isYouTubeAd()) return;
      post({ type: 'playback', action: 'seek', time: video.currentTime || 0 });
    });
  }

  function scan() {
    const v = findPrimaryVideo();
    if (v) {
      hookVideo(v);
    }
  }

  function handleSetInitialState(startSeconds, shouldPlay) {
    initApplied = false;
    pendingInit = { startSeconds: Number(startSeconds) || 0, shouldPlay: !!shouldPlay };
    scan();
    if (currentVideo) tryApplyPending(currentVideo);
    relayToChildFrames({
      __usDirectRelay: true,
      cmd: 'setInitialState',
      startSeconds: Number(startSeconds) || 0,
      shouldPlay: !!shouldPlay
    });
  }

  function handleApplyPlayback(action, time) {
    scan();
    if (currentVideo && currentVideo.readyState >= 1) {
      applyPlaybackToVideo(currentVideo, action, time);
    } else if (currentVideo) {
      // Even if readyState is 0, store pending and attempt immediate apply
      pendingPlayback = { action, time };
      applyPlaybackToVideo(currentVideo, action, time);
    } else {
      pendingPlayback = { action, time };
    }
    relayToChildFrames({
      __usDirectRelay: true,
      cmd: 'applyPlayback',
      action,
      time: Number(time) || 0
    });
  }

  window.addEventListener('message', (ev) => {
    const data = ev && ev.data;
    if (!data || data.__usDirectRelay !== true) return;
    if (data.cmd === 'applyPlayback') {
      handleApplyPlayback(data.action, data.time);
    } else if (data.cmd === 'setInitialState') {
      handleSetInitialState(data.startSeconds, data.shouldPlay);
    }
  });

  window.__usDirectAPI = {
    setInitialState: handleSetInitialState,
    applyPlayback: handleApplyPlayback
  };

  function startObserving() {
    if (document.documentElement) {
      const observer = new MutationObserver(() => scan());
      observer.observe(document.documentElement, { childList: true, subtree: true });
    }
    scan();
    if (isTopFrame) {
      post({ type: 'direct_ready' });
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', startObserving, { once: true });
  } else {
    startObserving();
  }
  setInterval(scan, 450);
})();
"""#

@MainActor
final class PlayerBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private enum Mode {
        case serverPlayer
        case directSite
    }

    weak var webView: WKWebView?
    var onLocalPlayback: ((String, Double) -> Void)?
    var onVideoHookedChange: ((Bool) -> Void)?

    private var mode: Mode = .serverPlayer
    private var apiReady = false
    private var directReady = false
    private var configuredServerPlayerURL: URL?
    private var currentDirectURL: URL?
    private var pendingLoad: (media: MediaSource, startSeconds: Double, shouldPlay: Bool)?
    private var pendingDirectInit: (startSeconds: Double, shouldPlay: Bool)?
    private var pendingPlayback: (action: String, time: Double)?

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
        apiReady = false
        directReady = false
        onVideoHookedChange?(false)
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        webView.load(req)
    }

    func loadMedia(_ media: MediaSource, startSeconds: Double, shouldPlay: Bool, forceReload: Bool = false) {
        guard !media.isEmpty else { return }
        guard let webView else {
            pendingLoad = (media, startSeconds, shouldPlay)
            return
        }

        if let directURL = directURL(for: media) {
            mode = .directSite
            pendingLoad = nil
            pendingPlayback = nil

            if !forceReload, currentDirectURL == directURL, directReady {
                sendDirectInitialState(startSeconds: startSeconds, shouldPlay: shouldPlay, in: webView)
                return
            }

            currentDirectURL = directURL
            directReady = false
            onVideoHookedChange?(false)
            pendingDirectInit = (startSeconds, shouldPlay)
            let req = URLRequest(url: directURL)
            webView.load(req)
            return
        }

        // Direct HTML5 stream (.mp4 / .m3u8) uses server's player.html
        if mode != .serverPlayer, let serverURL = configuredServerPlayerURL {
            pendingLoad = (media, startSeconds, shouldPlay)
            loadServerPlayerPage(url: serverURL, in: webView)
            return
        }

        guard apiReady else {
            pendingLoad = (media, startSeconds, shouldPlay)
            return
        }

        onVideoHookedChange?(true)
        sendServerPlayerLoadMedia(media, startSeconds: startSeconds, shouldPlay: shouldPlay, in: webView)
    }

    func applyPlayback(action: String, time: Double) {
        guard let webView else {
            pendingPlayback = (action, time)
            return
        }
        let escaped = action.replacingOccurrences(of: "'", with: "")

        switch mode {
        case .directSite:
            let js = "window.__usDirectAPI && window.__usDirectAPI.applyPlayback('\(escaped)', \(time));"
            if directReady {
                webView.evaluateJavaScript(js, completionHandler: nil)
            } else {
                pendingPlayback = (action, time)
                // Also try immediately in case script already loaded before direct_ready arrived
                webView.evaluateJavaScript(js, completionHandler: nil)
            }

        case .serverPlayer:
            guard apiReady else {
                pendingPlayback = (action, time)
                return
            }
            let js = "window.usPlayerAPI && window.usPlayerAPI.applyPlayback('\(escaped)', \(time));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func clearVideo() {
        pendingLoad = nil
        pendingDirectInit = nil
        pendingPlayback = nil
        currentDirectURL = nil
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if mode == .directSite {
            directReady = true
            if let initState = pendingDirectInit {
                pendingDirectInit = nil
                sendDirectInitialState(startSeconds: initState.startSeconds, shouldPlay: initState.shouldPlay, in: webView)
            }
            if let pb = pendingPlayback {
                pendingPlayback = nil
                applyPlayback(action: pb.action, time: pb.time)
            }
        }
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
                self.loadMedia(pending.media, startSeconds: pending.startSeconds, shouldPlay: pending.shouldPlay)
            }
            if let pb = self.pendingPlayback, self.mode == .serverPlayer {
                self.pendingPlayback = nil
                self.applyPlayback(action: pb.action, time: pb.time)
            }
        case "direct_ready":
            self.directReady = true
            if let initState = self.pendingDirectInit, let webView {
                self.pendingDirectInit = nil
                self.sendDirectInitialState(startSeconds: initState.startSeconds, shouldPlay: initState.shouldPlay, in: webView)
            }
            if let pb = self.pendingPlayback, self.mode == .directSite {
                self.pendingPlayback = nil
                self.applyPlayback(action: pb.action, time: pb.time)
            }
        case "video_hooked":
            let hooked = dict["hooked"] as? Bool ?? true
            self.onVideoHookedChange?(hooked)
        case "playback":
            if let action {
                self.onLocalPlayback?(action, time)
            }
        default:
            break
        }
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
        controller.add(bridge, name: "usPlayer")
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
}
