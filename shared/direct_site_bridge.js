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

  const SYNC_DEADZONE_SEC = 0.75;
  const SYNC_CATCHUP_EXIT_SEC = 0.25;
  const SYNC_PAUSED_DEADZONE_SEC = 0.35;
  const SYNC_HARD_SEEK_SEC = 2.5;
  const SYNC_FORCE_SEEK_SEC = 1.5;
  const SYNC_HARD_SEEK_COOLDOWN_MS = 6000;
  const SYNC_REMOTE_GRACE_MS = 2500;
  const SYNC_CATCHUP_MIN_DELTA = 0.03;
  const SYNC_CATCHUP_MAX_DELTA = 0.05;
  const SYNC_SUPPRESS_SEEK_MS = 1200;
  const SYNC_SUPPRESS_STATE_MS = 850;

  let currentVideo = null;
  let suppressUntil = 0;
  let lastRemoteTarget = null;
  let lastRemoteApplyAt = 0;
  let programmaticSyncDepth = 0;
  let lastSyncOrigin = null;
  let programmaticSeek = null;
  let programmaticSeekGraceUntil = 0;
  let lastProgrammaticSeekTarget = 0;
  let lastHardSeekAt = 0;
  let catchupStart = null;
  let rateCatchupDisabledUntil = 0;
  let isBuffering = false;
  let rateResetTimer = null;
  let seekDebounceTimer = null;
  let pauseDebounceTimer = null;
  let scanDebounceTimer = null;
  let lastSlowScanAt = 0;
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
        scheduleScan(0);
      }
      return origPlay.apply(this, args);
    };
  }

  const origPause = HTMLMediaElement.prototype.pause;
  if (typeof origPause === 'function') {
    HTMLMediaElement.prototype.pause = function(...args) {
      if (this && this.tagName === 'VIDEO') {
        trackedVideos.add(this);
        scheduleScan(0);
      }
      return origPause.apply(this, args);
    };
  }

  function post(payload) {
    try {
      if (typeof window.__usPostNative === 'function') {
        window.__usPostNative(payload);
      } else if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.usPlayer) {
        window.webkit.messageHandlers.usPlayer.postMessage(payload);
      } else if (window.__TAURI_INTERNALS__ && typeof window.__TAURI_INTERNALS__.invoke === 'function') {
        window.__TAURI_INTERNALS__.invoke('player_event', { payload }).catch(() => {});
      } else if (window.chrome && window.chrome.webview && typeof window.chrome.webview.postMessage === 'function') {
        window.chrome.webview.postMessage(payload);
      }
    } catch (_) {}
  }

  function nowMs() {
    return (typeof performance !== 'undefined' && typeof performance.now === 'function')
      ? performance.now()
      : Date.now();
  }

  function suppress(ms) {
    const until = nowMs() + (ms || SYNC_SUPPRESS_STATE_MS);
    if (until > suppressUntil) suppressUntil = until;
  }

  function isSuppressed() {
    return programmaticSyncDepth > 0 || nowMs() < suppressUntil;
  }

  function withProgrammaticSync(origin, fn) {
    programmaticSyncDepth += 1;
    lastSyncOrigin = origin || 'remote';
    try {
      return fn();
    } finally {
      programmaticSyncDepth = Math.max(0, programmaticSyncDepth - 1);
    }
  }

  function markRemoteTarget(action, time, origin) {
    lastRemoteTarget = {
      action,
      time: Number(time) || 0,
      at: nowMs(),
      origin: origin || 'remote'
    };
  }

  function clampVideoTime(video, time) {
    const clean = Math.max(0, Number(time) || 0);
    if (video && Number.isFinite(video.duration) && video.duration > 0) {
      return Math.min(video.duration, clean);
    }
    return clean;
  }

  function seekVideoProgrammatically(video, targetTime, origin) {
    if (!video) return;
    const t = clampVideoTime(video, targetTime);
    const now = nowMs();
    lastProgrammaticSeekTarget = t;
    suppress(SYNC_SUPPRESS_SEEK_MS);
    withProgrammaticSync(origin || 'drift', () => {
      try { video.currentTime = t; } catch (_) {}
    });
    programmaticSeek = {
      target: t,
      startedAt: now,
      expiresAt: now + (video.seeking ? 4500 : 1200)
    };
    programmaticSeekGraceUntil = Math.max(programmaticSeekGraceUntil, now + 900);
  }

  function isEchoEvent(action, time) {
    if (programmaticSyncDepth > 0) return true;
    const now = nowMs();
    const t = Number(time) || 0;
    if (programmaticSeek && now <= programmaticSeek.expiresAt) {
      return true;
    }
    if (now < programmaticSeekGraceUntil && Math.abs(t - lastProgrammaticSeekTarget) < 3.5) {
      return true;
    }
    if (!lastRemoteTarget) return false;
    const age = now - lastRemoteTarget.at;
    if (age > 1600) return false;
    if (lastRemoteTarget.action === action) {
      return Math.abs(t - lastRemoteTarget.time) < 2.0;
    }
    // Suppress rebuffer play/pause side-effects triggered right after a programmatic seek
    if (lastRemoteTarget.action === 'seek' && (action === 'play' || action === 'pause')) {
      return Math.abs(t - lastRemoteTarget.time) < 3.5;
    }
    return false;
  }

  function emitLocalPlayback(action, time) {
    const t = Math.max(0, Number(time) || 0);
    if (isSuppressed() || isYouTubeAd() || isEchoEvent(action, t)) return;
    const now = nowMs();
    if (lastLocalEmit && lastLocalEmit.action === action &&
        (now - lastLocalEmit.at) < 180 && Math.abs(t - lastLocalEmit.time) < 0.35) {
      return;
    }
    lastSyncOrigin = 'local';
    lastRemoteApplyAt = 0;
    resetPlaybackRate(currentVideo);
    lastLocalEmit = { action, time: t, at: now };
    post({ type: 'playback', action, time: t });
  }

  function resetPlaybackRate(video) {
    catchupStart = null;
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
    const span = Math.max(0.1, SYNC_HARD_SEEK_SEC - SYNC_DEADZONE_SEC);
    const ratio = Math.min(1, Math.max(0, (abs - SYNC_DEADZONE_SEC) / span));
    const delta = SYNC_CATCHUP_MIN_DELTA + ratio * (SYNC_CATCHUP_MAX_DELTA - SYNC_CATCHUP_MIN_DELTA);
    const rounded = Math.round(delta * 100) / 100;
    return drift >= 0 ? (1.0 + rounded) : (1.0 - rounded);
  }

  function isYouTubeAd() {
    if (!isYT) return false;
    const p = document.querySelector('.html5-video-player');
    return !!(p && p.classList.contains('ad-showing'));
  }

  function pruneTracked() {
    trackedVideos.forEach(v => {
      if (!v || !v.isConnected) trackedVideos.delete(v);
    });
    trackedShadowRoots.forEach(sr => {
      if (!sr || (sr.host && !sr.host.isConnected)) trackedShadowRoots.delete(sr);
    });
  }

  let lastFullShadowWalkAt = 0;
  const FULL_SHADOW_WALK_COOLDOWN_MS = 8000;

  function collectDeep(selector, allowFullFallback) {
    const results = new Set();
    const visited = new Set();
    function queryRoot(root) {
      if (!root || visited.has(root)) return;
      visited.add(root);
      try {
        root.querySelectorAll(selector).forEach(el => results.add(el));
      } catch (_) {}
    }
    if (document) queryRoot(document);
    trackedShadowRoots.forEach(sr => {
      if (sr && (!sr.host || sr.host.isConnected)) queryRoot(sr);
    });
    if (allowFullFallback && results.size === 0 && document && !document.hidden) {
      const now = Date.now();
      if (now - lastFullShadowWalkAt >= FULL_SHADOW_WALK_COOLDOWN_MS) {
        lastFullShadowWalkAt = now;
        const walked = new Set();
        function walkShadow(root) {
          if (!root || walked.has(root)) return;
          walked.add(root);
          try {
            root.querySelectorAll(selector).forEach(el => results.add(el));
            root.querySelectorAll('*').forEach(el => {
              if (el.shadowRoot) {
                trackedShadowRoots.add(el.shadowRoot);
                walkShadow(el.shadowRoot);
              }
            });
          } catch (_) {}
        }
        walkShadow(document);
      }
    }
    return Array.from(results);
  }

  function isAllowedBridgeOrigin(origin) {
    if (!origin || origin === 'null') return false;
    if (origin === location.origin) return true;
    try {
      const host = new URL(origin).hostname.toLowerCase();
      return (
        host === 'youtube.com' ||
        host.endsWith('.youtube.com') ||
        host === 'youtube-nocookie.com' ||
        host.endsWith('.youtube-nocookie.com') ||
        host === 'vk.com' ||
        host.endsWith('.vk.com') ||
        host === 'vk.ru' ||
        host.endsWith('.vk.ru') ||
        host === 'vkvideo.ru' ||
        host.endsWith('.vkvideo.ru') ||
        host.endsWith('.vk-cdn.net') ||
        host.endsWith('.userapi.com')
      );
    } catch (_) {
      return false;
    }
  }

  function relayToChildFrames(msg) {
    const frames = collectDeep('iframe', false);
    for (const f of frames) {
      try {
        if (!f.contentWindow) continue;
        let targetOrigin = location.origin;
        if (f.src) {
          const parsed = new URL(f.src, location.href);
          if (!isAllowedBridgeOrigin(parsed.origin)) continue;
          targetOrigin = parsed.origin;
        }
        f.contentWindow.postMessage(msg, targetOrigin);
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
        html.us-cinema #movie_player .html5-video-container {
          position: absolute !important;
          inset: 0 !important;
          width: 100% !important;
          height: 100% !important;
        }
        html.us-cinema #movie_player video.html5-main-video {
          position: absolute !important;
          inset: 0 !important;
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
    pruneTracked();
    const all = new Set(collectDeep('video', false));
    trackedVideos.forEach(v => {
      if (v && v.isConnected) all.add(v);
    });
    if (all.size === 0) {
      collectDeep('video', true).forEach(v => all.add(v));
    }
    if (all.size === 0) return null;
    if (all.size === 1) {
      return all.values().next().value;
    }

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

  function getYouTubePlayer() {
    if (!isYT) return null;
    return document.getElementById('movie_player') || document.querySelector('.html5-video-player');
  }

  function safePlay(video) {
    try {
      const yt = getYouTubePlayer();
      if (yt && typeof yt.playVideo === 'function') {
        yt.playVideo();
        return;
      }
    } catch (_) {}
    try {
      const p = origPlay ? origPlay.call(video) : video.play();
      if (p && typeof p.catch === 'function') p.catch(() => {});
    } catch (_) {}
  }

  function safePause(video) {
    try {
      const yt = getYouTubePlayer();
      if (yt && typeof yt.pauseVideo === 'function') {
        yt.pauseVideo();
        return;
      }
    } catch (_) {}
    try {
      if (origPause) origPause.call(video);
      else video.pause();
    } catch (_) {}
  }

  function applyPlaybackToVideo(video, action, time) {
    if (!video) return;
    const targetTime = Math.max(0, Number(time) || 0);
    resetPlaybackRate(video);
    lastRemoteApplyAt = nowMs();
    markRemoteTarget(action, targetTime, 'remote');
    suppress(action === 'seek' ? SYNC_SUPPRESS_SEEK_MS : SYNC_SUPPRESS_STATE_MS);
    withProgrammaticSync('remote', () => {
      if (action === 'play') {
        const playSeekThreshold = 0.6;
        if (Math.abs((video.currentTime || 0) - targetTime) > playSeekThreshold) {
          seekVideoProgrammatically(video, targetTime, 'remote');
        }
        safePlay(video);
      } else if (action === 'pause') {
        safePause(video);
        if (Math.abs((video.currentTime || 0) - targetTime) > SYNC_PAUSED_DEADZONE_SEC) {
          seekVideoProgrammatically(video, targetTime, 'remote');
        }
      } else if (action === 'seek') {
        if (Math.abs((video.currentTime || 0) - targetTime) > SYNC_PAUSED_DEADZONE_SEC) {
          seekVideoProgrammatically(video, targetTime, 'remote');
        }
      }
    });
  }

  function tryApplyPending(video) {
    if (!video) return;
    if (pendingInit && !initApplied && video.readyState >= 1) {
      initApplied = true;
      const { startSeconds, shouldPlay, receivedAt } = pendingInit;
      pendingInit = null;
      let targetStart = Math.max(0, Number(startSeconds) || 0);
      if (shouldPlay && receivedAt > 0) {
        const elapsed = Math.min(Math.max((nowMs() - receivedAt) / 1000, 0), 15);
        targetStart += elapsed;
      }
      resetPlaybackRate(video);
      lastRemoteApplyAt = nowMs();
      markRemoteTarget(shouldPlay ? 'play' : 'pause', targetStart, 'init');
      suppress(SYNC_SUPPRESS_SEEK_MS);
      withProgrammaticSync('init', () => {
        if (Math.abs((video.currentTime || 0) - targetStart) > SYNC_PAUSED_DEADZONE_SEC) {
          seekVideoProgrammatically(video, targetStart, 'init');
        }
        if (shouldPlay) {
          safePlay(video);
        } else {
          safePause(video);
        }
      });
    }
    if (pendingPlayback && video.readyState >= 1) {
      const pb = pendingPlayback;
      pendingPlayback = null;
      let targetTime = Math.max(0, Number(pb.time) || 0);
      if (pb.action === 'play' && pb.receivedAt > 0) {
        const elapsed = Math.min(Math.max((nowMs() - pb.receivedAt) / 1000, 0), 15);
        targetTime += elapsed;
      }
      applyPlaybackToVideo(video, pb.action, targetTime);
    }
  }

  function hookVideo(video) {
    if (!video) return;
    if (video !== currentVideo) {
      isBuffering = false;
      programmaticSeek = null;
      if (rateResetTimer) { clearTimeout(rateResetTimer); rateResetTimer = null; }
      if (pauseDebounceTimer) { clearTimeout(pauseDebounceTimer); pauseDebounceTimer = null; }
      if (seekDebounceTimer) { clearTimeout(seekDebounceTimer); seekDebounceTimer = null; }
    }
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
    let lastObservedTime = video.currentTime || 0;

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
      if (video === currentVideo) {
        isBuffering = false;
      }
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
      if (video.readyState >= 3 && !video.paused) return;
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
      const cur = video.currentTime || 0;
      if (video === currentVideo && isBuffering && !video.paused && Math.abs(cur - lastObservedTime) > 0.04) {
        isBuffering = false;
      }
      lastObservedTime = cur;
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
      if (isBuffering || video.readyState < 2) {
        if (pauseDebounceTimer) clearTimeout(pauseDebounceTimer);
        pauseDebounceTimer = setTimeout(() => {
          pauseDebounceTimer = null;
          if (!video || video !== currentVideo || !video.paused || video.seeking || video.ended || isSuppressed() || isYouTubeAd()) return;
          emitLocalPlayback('pause', video.currentTime || 0);
        }, 120);
        return;
      }
      emitLocalPlayback('pause', video.currentTime || 0);
    });

    video.addEventListener('seeked', () => {
      lastProgressSentAt = 0;
      emitProgress(false);
      const now = nowMs();
      const cur = video.currentTime || 0;
      if (programmaticSeek) {
        if (now <= programmaticSeek.expiresAt && Math.abs(cur - programmaticSeek.target) < 4.5) {
          programmaticSeek = null;
          programmaticSeekGraceUntil = Math.max(programmaticSeekGraceUntil, now + 650);
          if (seekDebounceTimer) {
            clearTimeout(seekDebounceTimer);
            seekDebounceTimer = null;
          }
          return;
        }
        if (now > programmaticSeek.expiresAt) {
          programmaticSeek = null;
        }
      }
      if (now < programmaticSeekGraceUntil && Math.abs(cur - lastProgrammaticSeekTarget) < 3.5) {
        if (seekDebounceTimer) {
          clearTimeout(seekDebounceTimer);
          seekDebounceTimer = null;
        }
        return;
      }
      if (isSuppressed() || isYouTubeAd()) return;
      if (seekDebounceTimer) clearTimeout(seekDebounceTimer);
      seekDebounceTimer = setTimeout(() => {
        seekDebounceTimer = null;
        if (!video || video !== currentVideo || video.seeking || isSuppressed() || isYouTubeAd()) return;
        const t = video.currentTime || 0;
        if (nowMs() < programmaticSeekGraceUntil && Math.abs(t - lastProgrammaticSeekTarget) < 3.0) return;
        emitLocalPlayback('seek', t);
      }, 120);
    });
  }

  function isVideoHealthy(v) {
    return !!(v && v.isConnected && (v.readyState >= 1 || v.currentSrc || v.src || v.srcObject));
  }

  function scan(force) {
    if (!force && isVideoHealthy(currentVideo)) {
      if (isYT) {
        const mainYT = document.querySelector('video.html5-main-video');
        if (mainYT && mainYT === currentVideo) {
          activateCinemaIfReady(currentVideo);
          tryApplyPending(currentVideo);
          return;
        }
      } else if (!currentVideo.paused) {
        activateCinemaIfReady(currentVideo);
        tryApplyPending(currentVideo);
        return;
      }
    }
    const v = findPrimaryVideo();
    if (v) {
      hookVideo(v);
    }
  }

  function scheduleScan(delayMs) {
    if (scanDebounceTimer) return;
    scanDebounceTimer = setTimeout(() => {
      scanDebounceTimer = null;
      scan(false);
    }, delayMs);
  }

  function handleSetInitialState(startSeconds, shouldPlay) {
    initApplied = false;
    pendingInit = {
      startSeconds: Number(startSeconds) || 0,
      shouldPlay: !!shouldPlay,
      receivedAt: nowMs()
    };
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
    if (!isVideoHealthy(currentVideo)) {
      scan();
    }
    if (currentVideo && currentVideo.readyState >= 1) {
      applyPlaybackToVideo(currentVideo, action, time);
    } else if (currentVideo) {
      // Even if readyState is 0, store pending and attempt immediate apply
      pendingPlayback = { action, time: Number(time) || 0, receivedAt: nowMs() };
      applyPlaybackToVideo(currentVideo, action, time);
    } else {
      pendingPlayback = { action, time: Number(time) || 0, receivedAt: nowMs() };
    }
    relayToChildFrames({
      __usDirectRelay: true,
      cmd: 'applyPlayback',
      action,
      time: Number(time) || 0
    });
  }

  function handleSyncDrift(expectedTime, shouldPlay, forceStateSync) {
    if (!currentVideo || !currentVideo.isConnected) {
      scan(true);
    }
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
    const now = nowMs();
    if (!forceStateSync && lastRemoteApplyAt > 0 && (now - lastRemoteApplyAt) < SYNC_REMOTE_GRACE_MS) {
      return;
    }
    if (video.seeking) {
      resetPlaybackRate(video);
      return;
    }
    if (isBuffering || video.readyState < 2) {
      resetPlaybackRate(video);
      post({ type: 'sync_status', mode: 'buffering', drift: 0, rate: 1 });
      return;
    }

    const target = Math.max(0, Number(expectedTime) || 0);
    let cur = video.currentTime || 0;
    let drift = target - cur;
    let absDrift = Math.abs(drift);
    const hardSeekThreshold = forceStateSync ? SYNC_FORCE_SEEK_SEC : SYNC_HARD_SEEK_SEC;

    if (shouldPlay && video.paused) {
      resetPlaybackRate(video);
      lastRemoteApplyAt = now;
      markRemoteTarget('play', target, 'drift');
      suppress(SYNC_SUPPRESS_STATE_MS);
      withProgrammaticSync('drift', () => {
        if (absDrift > hardSeekThreshold) {
          lastHardSeekAt = now;
          seekVideoProgrammatically(video, target, 'drift');
        }
        safePlay(video);
      });
      return;
    } else if (!shouldPlay && !video.paused) {
      resetPlaybackRate(video);
      lastRemoteApplyAt = now;
      markRemoteTarget('pause', target, 'drift');
      suppress(SYNC_SUPPRESS_STATE_MS);
      withProgrammaticSync('drift', () => {
        safePause(video);
        if (absDrift > SYNC_PAUSED_DEADZONE_SEC) {
          seekVideoProgrammatically(video, target, 'drift');
        }
      });
      post({ type: 'sync_status', mode: 'synced', drift: 0, rate: 1 });
      return;
    }

    cur = video.currentTime || 0;
    drift = target - cur;
    absDrift = Math.abs(drift);

    if (!shouldPlay) {
      resetPlaybackRate(video);
      if (absDrift > SYNC_PAUSED_DEADZONE_SEC &&
          (forceStateSync || (now - lastHardSeekAt) >= SYNC_HARD_SEEK_COOLDOWN_MS)) {
        lastHardSeekAt = now;
        markRemoteTarget('seek', target, 'drift');
        seekVideoProgrammatically(video, target, 'drift');
        post({ type: 'sync_status', mode: 'seeking', drift, rate: 1 });
      } else {
        post({ type: 'sync_status', mode: 'synced', drift, rate: 1 });
      }
      return;
    }

    const deadzone = catchupStart ? SYNC_CATCHUP_EXIT_SEC : SYNC_DEADZONE_SEC;
    if (absDrift <= deadzone) {
      resetPlaybackRate(video);
      post({ type: 'sync_status', mode: 'synced', drift, rate: 1 });
      return;
    }

    if (absDrift <= hardSeekThreshold) {
      if (now < rateCatchupDisabledUntil) {
        resetPlaybackRate(video);
        post({ type: 'sync_status', mode: 'synced', drift, rate: 1 });
        return;
      }
      if (!catchupStart) {
        catchupStart = { at: now, initialAbsDrift: absDrift };
      }
      const catchupElapsed = now - catchupStart.at;
      const catchupStalled =
        catchupElapsed >= 7000 && absDrift >= catchupStart.initialAbsDrift - 0.15;
      if (catchupStalled) {
        rateCatchupDisabledUntil = now + 20000;
        resetPlaybackRate(video);
        post({ type: 'sync_status', mode: 'synced', drift, rate: 1 });
        return;
      }
      const rate = computeCatchupRate(drift);
      if (Math.abs((video.playbackRate || 1) - rate) >= 0.005) {
        try { video.playbackRate = rate; } catch (_) {}
      }
      if (rateResetTimer) clearTimeout(rateResetTimer);
      const rateDelta = Math.max(SYNC_CATCHUP_MIN_DELTA, Math.abs(rate - 1.0));
      const catchupMs = Math.min(8000, Math.max(1500, Math.round((absDrift / rateDelta) * 1000)));
      rateResetTimer = setTimeout(() => {
        resetPlaybackRate(video);
      }, catchupMs);
      post({ type: 'sync_status', mode: 'catching_up', drift, rate });
      return;
    }

    if (!forceStateSync && (now - lastHardSeekAt) < SYNC_HARD_SEEK_COOLDOWN_MS && absDrift < 8.0) {
      if (now >= rateCatchupDisabledUntil) {
        const rate = computeCatchupRate(drift);
        if (Math.abs((video.playbackRate || 1) - rate) >= 0.005) {
          try { video.playbackRate = rate; } catch (_) {}
        }
        post({ type: 'sync_status', mode: 'catching_up', drift, rate });
      } else {
        resetPlaybackRate(video);
        post({ type: 'sync_status', mode: 'seeking', drift, rate: 1 });
      }
      return;
    }

    lastHardSeekAt = now;
    resetPlaybackRate(video);
    markRemoteTarget('seek', target, 'drift');
    seekVideoProgrammatically(video, target, 'drift');
    post({ type: 'sync_status', mode: 'seeking', drift, rate: 1 });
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
  function clearInputFocus() {
    if (lastInputFocused) {
      lastInputFocused = false;
      post({ type: 'input_focus', focused: false });
    }
  }
  function notifyInputFocus() {
    const focused = isEditableElement(document.activeElement);
    if (focused !== lastInputFocused) {
      lastInputFocused = focused;
      post({ type: 'input_focus', focused });
    }
  }
  document.addEventListener('focusin', notifyInputFocus, true);
  document.addEventListener('focusout', () => setTimeout(notifyInputFocus, 0), true);
  window.addEventListener('blur', clearInputFocus);
  window.addEventListener('pagehide', clearInputFocus);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) clearInputFocus();
  });

  function handleTogglePlay() {
    try {
      const active = document.activeElement;
      if (active && active !== document.body && active !== document.documentElement && typeof active.blur === 'function') {
        const tag = (active.tagName || '').toUpperCase();
        if (tag === 'BUTTON' || active.getAttribute('role') === 'button') {
          active.blur();
        }
      }
    } catch (_) {}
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
      markRemoteTarget('seek', next, 'local_cmd');
      seekVideoProgrammatically(video, next, 'local_cmd');
      post({ type: 'playback', action: 'seek', time: next });
      return;
    }
    relayToChildFrames({ __usDirectRelay: true, cmd: 'seekBy', delta: Number(delta) || 0 });
  }

  function handleSeekTo(targetTime) {
    const raw = Number(targetTime);
    if (!Number.isFinite(raw)) return;
    scan();
    const video = currentVideo;
    if (video) {
      const dur = isFinite(video.duration) && video.duration > 0 ? video.duration : Infinity;
      const next = Math.max(0, Math.min(dur, raw));
      markRemoteTarget('seek', next, 'local_cmd');
      seekVideoProgrammatically(video, next, 'local_cmd');
      return;
    }
    relayToChildFrames({ __usDirectRelay: true, cmd: 'seekTo', time: raw });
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
    if (!ev || !isAllowedBridgeOrigin(ev.origin)) return;
    if (ev.source !== window.parent && ev.source !== window.top && ev.source !== window) return;
    const data = ev.data;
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
    } else if (data.cmd === 'seekTo') {
      handleSeekTo(data.time);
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
    seekTo: handleSeekTo,
    toggleMute: handleToggleMute
  };

  function startObserving() {
    if (document.documentElement) {
      const observer = new MutationObserver((mutations) => {
        if (isVideoHealthy(currentVideo)) return;
        let hasStructuralChange = false;
        for (let i = 0; i < mutations.length; i++) {
          const m = mutations[i];
          if (m.addedNodes.length > 0 || m.removedNodes.length > 0) {
            hasStructuralChange = true;
            break;
          }
        }
        if (!hasStructuralChange) return;
        scheduleScan(160);
      });
      observer.observe(document.documentElement, { childList: true, subtree: true });
    }
    scan(true);
    if (isTopFrame) {
      post({ type: 'direct_ready' });
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', startObserving, { once: true });
  } else {
    startObserving();
  }
  setInterval(() => {
    const now = Date.now();
    if (isVideoHealthy(currentVideo)) {
      if (document.hidden) return;
      if (now - lastSlowScanAt < 4000) return;
      lastSlowScanAt = now;
      pruneTracked();
      scan(false);
      return;
    }
    lastSlowScanAt = now;
    scan(true);
  }, 500);
})();
