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
  let suppressUntil = 0;
  let lastRemoteTarget = null;
  let isBuffering = false;
  let rateResetTimer = null;
  let seekDebounceTimer = null;
  let pauseDebounceTimer = null;
  let lastLocalEmit = null;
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
    const until = Date.now() + (ms || 900);
    if (until > suppressUntil) suppressUntil = until;
  }

  function isSuppressed() {
    return Date.now() < suppressUntil;
  }

  function markRemoteTarget(action, time) {
    lastRemoteTarget = {
      action,
      time: Number(time) || 0,
      at: Date.now()
    };
  }

  function isEchoEvent(action, time) {
    if (!lastRemoteTarget) return false;
    const age = Date.now() - lastRemoteTarget.at;
    if (age > 1500) return false;
    if (lastRemoteTarget.action !== action) return false;
    return Math.abs((Number(time) || 0) - lastRemoteTarget.time) < 1.3;
  }

  function emitLocalPlayback(action, time) {
    const t = Math.max(0, Number(time) || 0);
    if (isSuppressed() || isYouTubeAd() || isEchoEvent(action, t)) return;
    const now = Date.now();
    if (lastLocalEmit && lastLocalEmit.action === action &&
        (now - lastLocalEmit.at) < 350 && Math.abs(t - lastLocalEmit.time) < 0.6) {
      return;
    }
    lastLocalEmit = { action, time: t, at: now };
    post({ type: 'playback', action, time: t });
  }

  function resetPlaybackRate(video) {
    if (rateResetTimer) {
      clearTimeout(rateResetTimer);
      rateResetTimer = null;
    }
    const v = video || currentVideo;
    if (v && Math.abs((v.playbackRate || 1) - 1.0) > 0.001) {
      try { v.playbackRate = 1.0; } catch (_) {}
    }
  }

  function computeCatchupRate(drift) {
    const abs = Math.abs(drift);
    const delta = Math.min(0.08, Math.max(0.03, abs * 0.08));
    return drift >= 0 ? (1.0 + delta) : (1.0 - delta);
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
    const targetTime = Math.max(0, Number(time) || 0);
    resetPlaybackRate(video);
    markRemoteTarget(action, targetTime);
    suppress(950);
    if (action === 'play') {
      if (Math.abs((video.currentTime || 0) - targetTime) > 0.5) {
        try { video.currentTime = targetTime; } catch (_) {}
      }
      safePlay(video);
    } else if (action === 'pause') {
      safePause(video);
      if (Math.abs((video.currentTime || 0) - targetTime) > 0.5) {
        try { video.currentTime = targetTime; } catch (_) {}
      }
    } else if (action === 'seek') {
      if (Math.abs((video.currentTime || 0) - targetTime) > 0.35) {
        try { video.currentTime = targetTime; } catch (_) {}
      }
    }
  }

  function tryApplyPending(video) {
    if (!video) return;
    if (pendingInit && !initApplied && video.readyState >= 1) {
      initApplied = true;
      const { startSeconds, shouldPlay } = pendingInit;
      pendingInit = null;
      resetPlaybackRate(video);
      markRemoteTarget(shouldPlay ? 'play' : 'pause', startSeconds);
      suppress(1200);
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
    let lastProgressSentAt = 0;

    function emitProgress(ended) {
      if (isYouTubeAd()) return;
      const now = Date.now();
      if (!ended && now - lastProgressSentAt < 4500) return;
      lastProgressSentAt = now;
      const dur = Number.isFinite(video.duration) && video.duration > 0 ? video.duration : 0;
      post({
        type: 'progress',
        time: video.currentTime || 0,
        duration: dur,
        ended: !!ended,
        title: document.title || ''
      });
    }

    video.addEventListener('loadedmetadata', () => {
      activateCinemaIfReady(video);
      tryApplyPending(video);
      lastProgressSentAt = 0;
      emitProgress(false);
    });

    video.addEventListener('canplay', () => {
      activateCinemaIfReady(video);
      tryApplyPending(video);
    });

    video.addEventListener('waiting', () => {
      if (video !== currentVideo) return;
      isBuffering = true;
      resetPlaybackRate(video);
      post({ type: 'sync_status', mode: 'buffering', drift: 0, rate: 1 });
    });

    video.addEventListener('stalled', () => {
      if (video !== currentVideo) return;
      isBuffering = true;
      resetPlaybackRate(video);
    });

    video.addEventListener('playing', () => {
      if (video !== currentVideo) return;
      isBuffering = false;
    });

    video.addEventListener('canplaythrough', () => {
      if (video !== currentVideo) return;
      isBuffering = false;
    });

    video.addEventListener('timeupdate', () => {
      emitProgress(false);
    });

    video.addEventListener('ended', () => {
      resetPlaybackRate(video);
      emitProgress(true);
    });

    video.addEventListener('play', () => {
      currentVideo = video;
      activateCinemaIfReady(video);
      if (pauseDebounceTimer) {
        clearTimeout(pauseDebounceTimer);
        pauseDebounceTimer = null;
      }
      emitLocalPlayback('play', video.currentTime || 0);
    });

    video.addEventListener('pause', () => {
      resetPlaybackRate(video);
      lastProgressSentAt = 0;
      emitProgress(false);
      if (isSuppressed() || isYouTubeAd() || video.ended || video.seeking) return;
      if (isBuffering || video.readyState < 3) {
        if (pauseDebounceTimer) clearTimeout(pauseDebounceTimer);
        pauseDebounceTimer = setTimeout(() => {
          pauseDebounceTimer = null;
          if (!video || !video.paused || video.seeking || video.ended || isSuppressed() || isYouTubeAd()) return;
          emitLocalPlayback('pause', video.currentTime || 0);
        }, 280);
        return;
      }
      emitLocalPlayback('pause', video.currentTime || 0);
    });

    video.addEventListener('seeked', () => {
      lastProgressSentAt = 0;
      emitProgress(false);
      if (isSuppressed() || isYouTubeAd()) return;
      if (seekDebounceTimer) clearTimeout(seekDebounceTimer);
      seekDebounceTimer = setTimeout(() => {
        seekDebounceTimer = null;
        if (!video || isSuppressed() || isYouTubeAd()) return;
        emitLocalPlayback('seek', video.currentTime || 0);
      }, 220);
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

  function handleSyncDrift(expectedTime, shouldPlay, forceStateSync) {
    scan();
    const video = currentVideo;
    if (!video || video.readyState < 1) {
      relayToChildFrames({
        __usDirectRelay: true,
        cmd: 'syncDrift',
        expectedTime: Number(expectedTime) || 0,
        shouldPlay: !!shouldPlay,
        forceStateSync: !!forceStateSync
      });
      return;
    }

    if (isYouTubeAd() || isSuppressed()) return;
    if (isBuffering || video.readyState < 2) {
      resetPlaybackRate(video);
      post({ type: 'sync_status', mode: 'buffering', drift: 0, rate: 1 });
      return;
    }

    const target = Math.max(0, Number(expectedTime) || 0);
    let cur = video.currentTime || 0;
    let drift = target - cur;
    let absDrift = Math.abs(drift);

    if (shouldPlay && video.paused) {
      resetPlaybackRate(video);
      markRemoteTarget('play', target);
      suppress(950);
      if (absDrift > 1.8) {
        try { video.currentTime = target; } catch (_) {}
      }
      safePlay(video);
    } else if (!shouldPlay && !video.paused) {
      resetPlaybackRate(video);
      markRemoteTarget('pause', target);
      suppress(950);
      safePause(video);
      if (absDrift > 0.35) {
        try { video.currentTime = target; } catch (_) {}
      }
      post({ type: 'sync_status', mode: 'synced', drift: 0, rate: 1 });
      return;
    }

    cur = video.currentTime || 0;
    drift = target - cur;
    absDrift = Math.abs(drift);

    if (!shouldPlay) {
      resetPlaybackRate(video);
      if (absDrift > 0.35) {
        markRemoteTarget('seek', target);
        suppress(950);
        try { video.currentTime = target; } catch (_) {}
        post({ type: 'sync_status', mode: 'seeking', drift, rate: 1 });
      } else {
        post({ type: 'sync_status', mode: 'synced', drift, rate: 1 });
      }
      return;
    }

    if (absDrift < 0.35) {
      resetPlaybackRate(video);
      post({ type: 'sync_status', mode: 'synced', drift, rate: 1 });
    } else if (absDrift <= 1.8) {
      const rate = computeCatchupRate(drift);
      try { video.playbackRate = rate; } catch (_) {}
      if (rateResetTimer) clearTimeout(rateResetTimer);
      const catchupMs = Math.min(5500, Math.max(1200, Math.round((absDrift / Math.abs(rate - 1.0)) * 1000)));
      rateResetTimer = setTimeout(() => {
        resetPlaybackRate(video);
      }, catchupMs);
      post({ type: 'sync_status', mode: 'catching_up', drift, rate });
    } else {
      resetPlaybackRate(video);
      markRemoteTarget('seek', target);
      suppress(1000);
      try { video.currentTime = target; } catch (_) {}
      post({ type: 'sync_status', mode: 'seeking', drift, rate: 1 });
    }
  }

  function isEditableElement(el) {
    if (!el) return false;
    const tag = (el.tagName || '').toUpperCase();
    if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT') return true;
    if (el.isContentEditable) return true;
    if (typeof el.closest === 'function' && el.closest('[contenteditable="true"], [role="textbox"]')) return true;
    return false;
  }

  let lastInputFocused = false;
  function notifyInputFocus() {
    const focused = isEditableElement(document.activeElement);
    if (focused !== lastInputFocused) {
      lastInputFocused = focused;
      post({ type: 'input_focus', focused });
    }
  }
  document.addEventListener('focusin', notifyInputFocus, true);
  document.addEventListener('focusout', () => setTimeout(notifyInputFocus, 0), true);

  function handleTogglePlay() {
    scan();
    const video = currentVideo;
    if (video) {
      if (video.paused) {
        safePlay(video);
      } else {
        safePause(video);
      }
      return;
    }
    relayToChildFrames({ __usDirectRelay: true, cmd: 'togglePlay' });
  }

  function handleSeekBy(delta) {
    scan();
    const video = currentVideo;
    if (video) {
      const cur = Number(video.currentTime) || 0;
      const dur = isFinite(video.duration) && video.duration > 0 ? video.duration : Infinity;
      const next = Math.max(0, Math.min(dur, cur + (Number(delta) || 0)));
      try { video.currentTime = next; } catch (_) {}
      post({ type: 'playback', action: 'seek', time: next });
      return;
    }
    relayToChildFrames({ __usDirectRelay: true, cmd: 'seekBy', delta: Number(delta) || 0 });
  }

  function handleToggleMute() {
    scan();
    const video = currentVideo;
    if (video) {
      try { video.muted = !video.muted; } catch (_) {}
      post({ type: 'mute_state', muted: !!video.muted });
      return;
    }
    relayToChildFrames({ __usDirectRelay: true, cmd: 'toggleMute' });
  }

  window.addEventListener('message', (ev) => {
    const data = ev && ev.data;
    if (!data || data.__usDirectRelay !== true) return;
    if (data.cmd === 'applyPlayback') {
      handleApplyPlayback(data.action, data.time);
    } else if (data.cmd === 'setInitialState') {
      handleSetInitialState(data.startSeconds, data.shouldPlay);
    } else if (data.cmd === 'syncDrift') {
      handleSyncDrift(data.expectedTime, data.shouldPlay, data.forceStateSync);
    } else if (data.cmd === 'togglePlay') {
      handleTogglePlay();
    } else if (data.cmd === 'seekBy') {
      handleSeekBy(data.delta);
    } else if (data.cmd === 'toggleMute') {
      handleToggleMute();
    }
  });

  window.__usDirectAPI = {
    setInitialState: handleSetInitialState,
    applyPlayback: handleApplyPlayback,
    syncDrift: handleSyncDrift,
    togglePlay: handleTogglePlay,
    seekBy: handleSeekBy,
    toggleMute: handleToggleMute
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
    var onProgress: ((Double, Double, Bool, String?) -> Void)?
    var onSyncStatus: ((SyncStatus, Double) -> Void)?
    var onMuteChanged: ((Bool) -> Void)?
    private(set) var isWebInputFocused: Bool = false

    private var mode: Mode = .serverPlayer
    private var apiReady = false
    private var directReady = false
    private var configuredServerPlayerURL: URL?
    private var currentDirectURL: URL?
    private var currentLoadedMediaKey: String?
    private var pendingLoad: (media: MediaSource, startSeconds: Double, shouldPlay: Bool)?
    private var pendingDirectInit: (startSeconds: Double, shouldPlay: Bool)?
    private var pendingPlayback: (action: String, time: Double)?

    func isDisplaying(_ media: MediaSource) -> Bool {
        guard !media.isEmpty, currentLoadedMediaKey == media.historyKey else {
            return false
        }
        switch mode {
        case .directSite:
            return directReady && currentDirectURL == directURL(for: media)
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
        guard let webView else {
            pendingLoad = (media, startSeconds, shouldPlay)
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
