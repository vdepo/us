(() => {
  const tauri = window.__TAURI__;
  const invoke = tauri?.core?.invoke || (() => Promise.resolve());
  const listen = tauri?.event?.listen || (() => Promise.resolve());

  const STORAGE_KEY = "us_desktop_cfg_v1";

  function randomId() {
    if (crypto.randomUUID) return crypto.randomUUID().slice(0, 12);
    return Math.random().toString(36).slice(2, 14);
  }

  function loadConfig() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (raw) return JSON.parse(raw);
    } catch (_) {}
    return {
      userId: randomId(),
      server: "127.0.0.1:8765",
      secret: "",
      name: "guest",
    };
  }

  function saveConfig(cfg) {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(cfg));
  }

  function isLocalHost(host) {
    const h = (host || "").toLowerCase();
    if (!h) return true;
    if (h === "localhost" || h.endsWith(".local") || h.includes(":")) return true;
    if (/^\d{1,3}(\.\d{1,3}){3}$/.test(h)) return true;
    return false;
  }

  function parseInviteLink(raw) {
    const trimmed = (raw || "").trim();
    if (!/^(us|https?|wss?):\/\//i.test(trimmed)) return null;
    try {
      const normalized = trimmed.replace(/^us:\/\//i, "http://").replace(/^wss:\/\//i, "https://").replace(/^ws:\/\//i, "http://");
      const u = new URL(normalized);
      if (!u.hostname) return null;
      const secret = (u.searchParams.get("secret") || "").trim();
      const explicitScheme = (u.searchParams.get("scheme") || "").toLowerCase();
      let scheme;
      if (/^(https|wss):\/\//i.test(trimmed)) {
        scheme = "https";
      } else if (/^(http|ws):\/\//i.test(trimmed)) {
        scheme = "http";
      } else if (explicitScheme === "http" || explicitScheme === "https") {
        scheme = explicitScheme;
      } else if (!u.port && !isLocalHost(u.hostname)) {
        scheme = "https";
      } else {
        scheme = "http";
      }
      const address = scheme === "https" ? `https://${u.host}` : u.host;
      return { address, secret };
    } catch (_) {
      return null;
    }
  }

  function parseEndpoint(rawAddress, rawSecret) {
    let addr = (rawAddress || "").trim();
    let secret = (rawSecret || "").trim();
    if (!addr) return null;

    if (/^us:\/\//i.test(addr)) {
      const inv = parseInviteLink(addr);
      if (!inv) return null;
      addr = inv.address;
      if (!secret) secret = inv.secret;
    }

    if (/^wss:\/\//i.test(addr)) {
      addr = "https://" + addr.slice(6);
    } else if (/^ws:\/\//i.test(addr)) {
      addr = "http://" + addr.slice(5);
    } else if (!/^https?:\/\//i.test(addr)) {
      const authority = addr.split("/")[0];
      const hasPort = (authority.includes(":") && !authority.startsWith("[")) || authority.includes("]:");
      const hostOnly = authority.split(":")[0];
      const proto = hasPort || isLocalHost(hostOnly) || !hostOnly.includes(".") ? "http://" : "https://";
      addr = proto + addr;
    }

    try {
      const u = new URL(addr);
      if (!u.hostname) return null;
      const httpBase = `${u.protocol}//${u.host}`;
      const wsProto = u.protocol === "https:" ? "wss:" : "ws:";
      const wsUrl = new URL(`${wsProto}//${u.host}/ws`);
      if (secret) wsUrl.searchParams.set("secret", secret);
      return {
        httpBase,
        playerUrl: `${httpBase}/player`,
        wsUrl: wsUrl.toString(),
        secret,
      };
    } catch (_) {
      return null;
    }
  }

  function buildInviteLink(rawAddress, rawSecret) {
    const ep = parseEndpoint(rawAddress, rawSecret);
    if (!ep) return null;
    const u = new URL(ep.httpBase);
    const params = new URLSearchParams();
    if (ep.secret) params.set("secret", ep.secret);
    const isHTTPS = u.protocol === "https:";
    const inferredHTTPS = !u.port && !isLocalHost(u.hostname);
    if (isHTTPS !== inferredHTTPS) params.set("scheme", isHTTPS ? "https" : "http");
    const qs = params.toString();
    return `us://${u.host}${qs ? "?" + qs : ""}`;
  }

  const state = {
    cfg: loadConfig(),
    ws: null,
    connected: false,
    reconnectMs: 1000,
    reconnectTimer: null,
    pingTimer: null,
    driftTimer: null,
    clockOffsetMs: 0,
    room: {
      provider: "",
      videoId: "",
      embedUrl: "",
      sourceUrl: "",
      playing: false,
      time: 0,
      updatedAt: 0,
      seq: 0,
      users: [],
      messages: [],
      queue: [],
    },
    modalOpen: false,
  };

  // DOM refs
  const $ = (id) => document.getElementById(id);
  const connDot = $("conn-dot");
  const usersPill = $("users-pill");
  const syncPill = $("sync-pill");
  const stageHint = $("stage-hint");
  const playerStage = $("player-stage");
  const sidebar = $("sidebar");
  const chatList = $("chat-list");
  const queueList = $("queue-list");
  const queueCount = $("queue-count");
  const settingsModal = $("settings-modal");

  function setStatus(kind, text) {
    connDot.className = `dot ${kind}`;
    syncPill.textContent = text;
  }

  let playerBoundsRaf = 0;
  let lastPlayerBounds = null;

  function flushPlayerBounds() {
    playerBoundsRaf = 0;
    let next;
    if (state.modalOpen) {
      next = { x: -10000, y: -10000, width: 1, height: 1 };
    } else {
      const r = playerStage.getBoundingClientRect();
      next = {
        x: Math.round(r.left),
        y: Math.round(r.top),
        width: Math.max(1, Math.round(r.width)),
        height: Math.max(1, Math.round(r.height)),
      };
    }
    if (
      lastPlayerBounds &&
      lastPlayerBounds.x === next.x &&
      lastPlayerBounds.y === next.y &&
      lastPlayerBounds.width === next.width &&
      lastPlayerBounds.height === next.height
    ) {
      return;
    }
    lastPlayerBounds = next;
    invoke("set_player_bounds", { bounds: next }).catch(() => {});
  }

  function syncPlayerBounds() {
    if (playerBoundsRaf) return;
    playerBoundsRaf = requestAnimationFrame(flushPlayerBounds);
  }

  new ResizeObserver(syncPlayerBounds).observe(playerStage);
  window.addEventListener("resize", syncPlayerBounds);

  function serverNowMs() {
    return Date.now() + state.clockOffsetMs;
  }

  function expectedRoomTime() {
    const r = state.room;
    if (!r.playing || !r.updatedAt) return Math.max(0, r.time || 0);
    const elapsed = Math.max(0, (serverNowMs() - r.updatedAt) / 1000);
    return Math.max(0, (r.time || 0) + elapsed);
  }

  function compensatedPlaybackTime(baseTime, isPlayingAction, updatedAtMs) {
    const cleanBase = Math.max(0, Number(baseTime) || 0);
    if (!isPlayingAction || !updatedAtMs) return cleanBase;
    const elapsed = Math.min(5, Math.max(0, (serverNowMs() - updatedAtMs) / 1000));
    return Math.max(0, cleanBase + elapsed);
  }

  function sendWS(obj) {
    if (state.ws && state.ws.readyState === WebSocket.OPEN) {
      state.ws.send(JSON.stringify(obj));
    }
  }

  function renderUsers() {
    usersPill.textContent = String(state.room.users.length);
  }

  function isChatNearBottom() {
    return chatList.scrollHeight - chatList.scrollTop - chatList.clientHeight < 40;
  }

  function fillChatReactions(reacts, m) {
    reacts.textContent = "";
    const map = m.reactions || {};
    for (const [emoji, ids] of Object.entries(map)) {
      if (!ids || !ids.length) continue;
      const chip = document.createElement("button");
      chip.type = "button";
      chip.className = "react-chip";
      chip.textContent = `${emoji} ${ids.length}`;
      chip.onclick = () => sendWS({ type: "chat_react", messageId: m.id, emoji });
      reacts.appendChild(chip);
    }
  }

  let chatReplyTo = null;
  let chatEditing = null;

  function renderChatModeBanner() {
    let banner = document.getElementById("chat-mode-banner");
    const form = $("chat-form");
    if (!form) return;
    if (!chatReplyTo && !chatEditing) {
      if (banner) banner.remove();
      return;
    }
    if (!banner) {
      banner = document.createElement("div");
      banner.id = "chat-mode-banner";
      banner.className = "chat-mode-banner";
      form.parentNode.insertBefore(banner, form);
    }
    banner.textContent = "";
    const info = document.createElement("span");
    info.className = "chat-mode-text";
    if (chatEditing) {
      info.textContent = `редактирование: ${chatEditing.text}`;
    } else if (chatReplyTo) {
      info.textContent = `ответ ${chatReplyTo.user?.name || "guest"}: ${chatReplyTo.text}`;
    }
    const cancelBtn = document.createElement("button");
    cancelBtn.type = "button";
    cancelBtn.className = "msg-act-btn";
    cancelBtn.textContent = "✕";
    cancelBtn.onclick = () => {
      chatReplyTo = null;
      chatEditing = null;
      renderChatModeBanner();
    };
    banner.append(info, cancelBtn);
  }

  function renderMessageText(container, rawText) {
    container.textContent = "";
    const text = String(rawText || "");
    const parts = text.split(/(\|\|[^|]+\|\|)/g);
    for (const part of parts) {
      if (!part) continue;
      if (part.startsWith("||") && part.endsWith("||") && part.length > 4) {
        const sp = document.createElement("span");
        sp.className = "msg-spoiler";
        sp.textContent = part.slice(2, -2);
        sp.title = "нажми чтобы открыть спойлер";
        sp.onclick = () => sp.classList.add("revealed");
        container.appendChild(sp);
      } else {
        container.appendChild(document.createTextNode(part));
      }
    }
  }

  function createChatMessageEl(m) {
    const el = document.createElement("div");
    el.className = "msg";
    if (m.id) el.dataset.msgId = m.id;
    const isOwn = m.user && m.user.id === state.cfg.userId;

    const head = document.createElement("div");
    head.className = "msg-head";
    const timeStr = m.ts ? new Date(m.ts).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }) : "";
    const editedMark = m.editedAt ? " · изм." : "";
    head.innerHTML = `<strong></strong><span>${timeStr}${editedMark}</span>`;
    head.querySelector("strong").textContent = m.user?.name || "guest";

    const actions = document.createElement("span");
    actions.className = "msg-actions";
    const replyBtn = document.createElement("button");
    replyBtn.type = "button";
    replyBtn.className = "msg-act-btn";
    replyBtn.textContent = "↩";
    replyBtn.title = "ответить";
    replyBtn.onclick = () => {
      chatEditing = null;
      chatReplyTo = m;
      renderChatModeBanner();
      $("chat-input").focus();
    };
    actions.appendChild(replyBtn);

    if (isOwn && m.id) {
      const editBtn = document.createElement("button");
      editBtn.type = "button";
      editBtn.className = "msg-act-btn";
      editBtn.textContent = "✎";
      editBtn.title = "редактировать";
      editBtn.onclick = () => {
        chatReplyTo = null;
        chatEditing = m;
        $("chat-input").value = m.text || "";
        renderChatModeBanner();
        $("chat-input").focus();
      };
      const delBtn = document.createElement("button");
      delBtn.type = "button";
      delBtn.className = "msg-act-btn";
      delBtn.textContent = "✕";
      delBtn.title = "удалить";
      delBtn.onclick = () => sendWS({ type: "chat_delete", messageId: m.id });
      actions.append(editBtn, delBtn);
    }
    head.appendChild(actions);

    if (m.replyTo) {
      const quote = document.createElement("div");
      quote.className = "msg-reply";
      const author = document.createElement("strong");
      author.textContent = m.replyTo.author || "";
      const preview = document.createElement("span");
      preview.textContent = ` ${m.replyTo.text || ""}`;
      quote.append(author, preview);
      el.appendChild(quote);
    }

    const body = document.createElement("div");
    body.className = "msg-text";
    renderMessageText(body, m.text);

    const reacts = document.createElement("div");
    reacts.className = "msg-reacts";
    fillChatReactions(reacts, m);

    el.append(head, body, reacts);
    return el;
  }

  function renderChat() {
    chatList.textContent = "";
    const frag = document.createDocumentFragment();
    for (const m of state.room.messages) {
      frag.appendChild(createChatMessageEl(m));
    }
    chatList.appendChild(frag);
    chatList.scrollTop = chatList.scrollHeight;
  }

  function appendChatMessage(m) {
    const stick = isChatNearBottom() || (m.user && m.user.id === state.cfg.userId);
    chatList.appendChild(createChatMessageEl(m));
    while (chatList.children.length > 100) {
      chatList.firstElementChild.remove();
    }
    if (stick) {
      chatList.scrollTop = chatList.scrollHeight;
    }
  }

  function updateChatReactions(m) {
    for (const el of chatList.children) {
      if (el.dataset.msgId === m.id) {
        const reacts = el.querySelector(".msg-reacts");
        if (reacts) fillChatReactions(reacts, m);
        return;
      }
    }
  }

  function renderQueue() {
    const q = state.room.queue || [];
    queueCount.textContent = String(q.length);
    queueList.innerHTML = "";
    if (!q.length) {
      const empty = document.createElement("div");
      empty.style.color = "var(--muted)";
      empty.textContent = "очередь пуста";
      queueList.appendChild(empty);
      return;
    }
    for (const item of q) {
      const row = document.createElement("div");
      row.className = "queue-item";

      const title = document.createElement("div");
      title.className = "queue-title";
      title.textContent = item.title || item.sourceUrl || item.videoId;
      title.title = title.textContent;

      const playBtn = document.createElement("button");
      playBtn.type = "button";
      playBtn.className = "btn";
      playBtn.textContent = "▶";
      playBtn.onclick = () => sendWS({ type: "queue_play_next", queueItemId: item.id });

      const delBtn = document.createElement("button");
      delBtn.type = "button";
      delBtn.className = "btn";
      delBtn.textContent = "✕";
      delBtn.onclick = () => sendWS({ type: "queue_remove", queueItemId: item.id });

      row.append(title, playBtn, delBtn);
      queueList.appendChild(row);
    }
  }

  function loadCurrentRoomMedia() {
    const ep = parseEndpoint(state.cfg.server, state.cfg.secret);
    if (!ep) return;
    const r = state.room;
    if (!r.videoId) {
      invoke("clear_media", { serverPlayerUrl: ep.playerUrl }).catch(() => {});
      return;
    }
    invoke("load_media", {
      args: {
        provider: r.provider || "youtube",
        videoId: r.videoId,
        embedUrl: r.embedUrl || "",
        sourceUrl: r.sourceUrl || "",
        serverPlayerUrl: ep.playerUrl,
        startSeconds: expectedRoomTime(),
        shouldPlay: !!r.playing,
      },
    }).catch(() => {});
  }

  function handleServerMessage(msg) {
    switch (msg.type) {
      case "pong": {
        if (msg.serverTime && msg.clientTime) {
          const rtt = Date.now() - msg.clientTime;
          state.clockOffsetMs = msg.serverTime - (msg.clientTime + rtt / 2);
        }
        break;
      }
      case "state": {
        if (!msg.room) break;
        const r = msg.room;
        state.room = {
          provider: r.provider || "",
          videoId: r.videoId || "",
          embedUrl: r.embedUrl || "",
          sourceUrl: r.sourceUrl || "",
          playing: !!r.playing,
          time: r.time || 0,
          updatedAt: r.updatedAt || Date.now(),
          seq: r.seq || 0,
          users: r.users || [],
          messages: r.messages || [],
          queue: r.queue || [],
        };
        renderUsers();
        renderChat();
        renderQueue();
        loadCurrentRoomMedia();
        break;
      }
      case "users":
        state.room.users = msg.users || [];
        renderUsers();
        break;
      case "video_load":
        state.room.provider = msg.provider || "youtube";
        state.room.videoId = msg.videoId || "";
        state.room.embedUrl = msg.embedUrl || "";
        state.room.sourceUrl = msg.sourceUrl || "";
        state.room.playing = false;
        state.room.time = msg.startTime || 0;
        state.room.updatedAt = msg.updatedAt || serverNowMs();
        state.room.seq = msg.seq || state.room.seq;
        loadCurrentRoomMedia();
        break;
      case "video_clear":
        state.room.videoId = "";
        state.room.playing = false;
        state.room.time = 0;
        loadCurrentRoomMedia();
        break;
      case "playback": {
        if (msg.senderId === state.cfg.userId) break;
        const targetTime = compensatedPlaybackTime(msg.time, msg.action === "play", msg.updatedAt);
        state.room.playing = msg.action === "play" ? true : msg.action === "pause" ? false : state.room.playing;
        state.room.time = msg.time || 0;
        state.room.updatedAt = msg.updatedAt || serverNowMs();
        state.room.seq = msg.seq || state.room.seq;
        invoke("apply_playback", { action: msg.action, time: targetTime }).catch(() => {});
        break;
      }
      case "chat_message":
        if (msg.message) {
          state.room.messages.push(msg.message);
          if (state.room.messages.length > 100) state.room.messages.shift();
          appendChatMessage(msg.message);
        }
        break;
      case "chat_reaction": {
        const target = state.room.messages.find((m) => m.id === msg.messageId);
        if (target) {
          target.reactions = msg.reactions || {};
          updateChatReactions(target);
        }
        break;
      }
      case "chat_edit": {
        const target = state.room.messages.find((m) => m.id === msg.messageId);
        if (target && typeof msg.text === "string") {
          target.text = msg.text;
          if (msg.editedAt) target.editedAt = msg.editedAt;
          renderChat();
        }
        break;
      }
      case "chat_delete": {
        if (msg.messageId) {
          state.room.messages = state.room.messages.filter((m) => m.id !== msg.messageId);
          if (chatReplyTo && chatReplyTo.id === msg.messageId) chatReplyTo = null;
          if (chatEditing && chatEditing.id === msg.messageId) chatEditing = null;
          renderChatModeBanner();
          renderChat();
        }
        break;
      }
      case "queue_state":
        state.room.queue = msg.queue || [];
        renderQueue();
        break;
      case "video_reaction":
        if (msg.emoji) {
          syncPill.textContent = `${msg.emoji}`;
          setTimeout(() => {
            if (state.connected) syncPill.textContent = "synced";
          }, 1200);
        }
        break;
    }
  }

  function disconnect() {
    clearTimeout(state.reconnectTimer);
    clearInterval(state.pingTimer);
    clearInterval(state.driftTimer);
    if (state.ws) {
      state.ws.onclose = null;
      state.ws.close();
      state.ws = null;
    }
    state.connected = false;
  }

  function connect() {
    disconnect();
    const ep = parseEndpoint(state.cfg.server, state.cfg.secret);
    if (!ep) {
      setStatus("", "no server");
      return;
    }
    setStatus("warn", "connecting...");
    const ws = new WebSocket(ep.wsUrl);
    state.ws = ws;

    ws.onopen = () => {
      state.connected = true;
      state.reconnectMs = 1000;
      setStatus("ok", "synced");
      stageHint.textContent = "вставь ссылку на YouTube, VK Видео или прямой поток сверху";
      sendWS({
        type: "hello",
        user: { id: state.cfg.userId, name: state.cfg.name, avatar: "" },
      });
      sendWS({ type: "ping", clientTime: Date.now() });
      state.pingTimer = setInterval(() => {
        sendWS({ type: "ping", clientTime: Date.now() });
      }, 15000);
      state.driftTimer = setInterval(() => {
        if (!state.room.videoId) return;
        invoke("sync_drift", {
          expectedTime: expectedRoomTime(),
          shouldPlay: !!state.room.playing,
          force: false,
        }).catch(() => {});
      }, 3000);
    };

    ws.onmessage = (ev) => {
      try {
        handleServerMessage(JSON.parse(ev.data));
      } catch (_) {}
    };

    ws.onerror = () => setStatus("", "error");
    ws.onclose = () => {
      state.connected = false;
      clearInterval(state.pingTimer);
      clearInterval(state.driftTimer);
      setStatus("warn", "reconnecting...");
      state.reconnectTimer = setTimeout(connect, state.reconnectMs);
      state.reconnectMs = Math.min(15000, Math.round(state.reconnectMs * 1.6));
    };
  }

  async function resolveInput(rawUrl) {
    const ep = parseEndpoint(state.cfg.server, state.cfg.secret);
    if (!ep) throw new Error("Server not configured");
    const u = new URL(`${ep.httpBase}/resolve`);
    u.searchParams.set("url", rawUrl);
    if (ep.secret) u.searchParams.set("secret", ep.secret);
    const res = await fetch(u.toString());
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
    return data;
  }

  // Player events relayed from Rust
  listen("player-event", (event) => {
    const p = event.payload || {};
    if (p.type === "direct_ready" && state.room.videoId) {
      invoke("set_direct_initial_state", {
        startSeconds: expectedRoomTime(),
        shouldPlay: !!state.room.playing,
      }).catch(() => {});
    } else if (p.type === "playback" && p.action) {
      const t = Math.max(0, Number(p.time) || 0);
      state.room.playing = p.action === "play" ? true : p.action === "pause" ? false : state.room.playing;
      state.room.time = t;
      state.room.updatedAt = serverNowMs();
      sendWS({ type: "playback", action: p.action, time: t, seq: state.room.seq });
    } else if (p.type === "sync_status" && p.mode) {
      syncPill.textContent = p.mode;
    }
  });

  // UI handlers
  $("url-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const raw = $("url-input").value.trim();
    if (!raw) return;
    try {
      const media = await resolveInput(raw);
      sendWS({
        type: "video_load",
        provider: media.provider,
        videoId: media.videoId,
        embedUrl: media.embedUrl,
        sourceUrl: media.sourceUrl,
        startTime: 0,
      });
      $("url-input").value = "";
    } catch (err) {
      syncPill.textContent = err.message || "resolve error";
    }
  });

  $("queue-add-btn").addEventListener("click", async () => {
    const raw = $("url-input").value.trim();
    if (!raw) return;
    try {
      const media = await resolveInput(raw);
      sendWS({
        type: "queue_add",
        provider: media.provider,
        videoId: media.videoId,
        embedUrl: media.embedUrl,
        sourceUrl: media.sourceUrl,
        title: media.sourceUrl || raw,
      });
      $("url-input").value = "";
    } catch (err) {
      syncPill.textContent = err.message || "resolve error";
    }
  });

  $("queue-next-btn").addEventListener("click", () => {
    sendWS({ type: "queue_play_next" });
  });

  $("chat-form").addEventListener("submit", (e) => {
    e.preventDefault();
    const text = $("chat-input").value.trim();
    if (!text) return;
    if (chatEditing) {
      sendWS({ type: "chat_edit", messageId: chatEditing.id, text });
      chatEditing = null;
    } else {
      sendWS({
        type: "chat_send",
        text,
        replyToId: chatReplyTo ? chatReplyTo.id : undefined,
      });
      chatReplyTo = null;
    }
    renderChatModeBanner();
    $("chat-input").value = "";
  });

  $("video-reactions").addEventListener("click", (e) => {
    const emoji = e.target?.dataset?.emoji;
    if (emoji) sendWS({ type: "video_reaction", emoji });
  });

  $("toggle-sidebar-btn").addEventListener("click", () => {
    sidebar.classList.toggle("hidden");
    requestAnimationFrame(syncPlayerBounds);
  });

  document.querySelectorAll(".tab").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll(".tab").forEach((b) => b.classList.remove("active"));
      document.querySelectorAll(".tab-panel").forEach((p) => p.classList.remove("active"));
      btn.classList.add("active");
      $(`tab-${btn.dataset.tab}`).classList.add("active");
    });
  });

  function setInviteStatus(text) {
    const el = $("invite-status");
    if (el) el.textContent = text || "";
  }

  function applyInviteInput(raw) {
    const inv = parseInviteLink(raw);
    if (!inv) return false;
    $("cfg-server").value = inv.address;
    if (inv.secret) $("cfg-secret").value = inv.secret;
    return true;
  }

  function openSettings() {
    $("cfg-server").value = state.cfg.server;
    $("cfg-secret").value = state.cfg.secret;
    $("cfg-name").value = state.cfg.name;
    setInviteStatus("");
    state.modalOpen = true;
    settingsModal.classList.remove("hidden");
    syncPlayerBounds();
  }

  function closeSettings() {
    state.modalOpen = false;
    settingsModal.classList.add("hidden");
    syncPlayerBounds();
  }

  $("settings-btn").addEventListener("click", openSettings);
  $("settings-cancel").addEventListener("click", closeSettings);

  $("cfg-server").addEventListener("input", () => {
    const val = $("cfg-server").value.trim();
    if (/^us:\/\//i.test(val) && applyInviteInput(val)) {
      setInviteStatus("приглашение распознано");
    }
  });

  $("paste-invite-btn").addEventListener("click", async () => {
    let text = "";
    try {
      if (navigator.clipboard && navigator.clipboard.readText) {
        text = await navigator.clipboard.readText();
      }
    } catch (_) {}
    if (!text) {
      text = window.prompt("Вставь ссылку-приглашение (us://...):", "") || "";
    }
    if (applyInviteInput(text)) {
      setInviteStatus("приглашение вставлено");
    } else if (text.trim()) {
      setInviteStatus("неверный формат us:// ссылки");
    } else {
      setInviteStatus("буфер обмена пуст");
    }
  });

  $("copy-invite-btn").addEventListener("click", async () => {
    const link = buildInviteLink($("cfg-server").value, $("cfg-secret").value);
    if (!link) {
      setInviteStatus("сначала укажи адрес сервера");
      return;
    }
    try {
      await navigator.clipboard.writeText(link);
      setInviteStatus("приглашение скопировано");
    } catch (_) {
      window.prompt("Скопируй приглашение:", link);
      setInviteStatus("приглашение готово");
    }
  });

  $("settings-form").addEventListener("submit", (e) => {
    e.preventDefault();
    let server = $("cfg-server").value.trim();
    let secret = $("cfg-secret").value.trim();
    if (/^us:\/\//i.test(server)) {
      const inv = parseInviteLink(server);
      if (inv) {
        server = inv.address;
        if (!secret) secret = inv.secret;
      }
    }
    state.cfg.server = server;
    state.cfg.secret = secret;
    state.cfg.name = $("cfg-name").value.trim() || "guest";
    saveConfig(state.cfg);
    closeSettings();
    connect();
  });

  $("login-yt-btn").addEventListener("click", () => {
    invoke("open_login_window", { provider: "youtube" }).catch(() => {});
  });
  $("login-vk-btn").addEventListener("click", () => {
    invoke("open_login_window", { provider: "vk" }).catch(() => {});
  });

  // Updates (tauri-plugin-updater + tauri-plugin-process)
  let pendingUpdateVersion = null;
  let updateBusy = false;

  function setUpdateStatus(text) {
    const el = $("update-status");
    if (el) el.textContent = text || "";
  }

  function renderUpdateControls() {
    const checkBtn = $("check-update-btn");
    const installBtn = $("install-update-btn");
    const pill = $("update-pill");
    if (checkBtn) checkBtn.disabled = updateBusy;
    if (installBtn) {
      installBtn.disabled = updateBusy;
      if (pendingUpdateVersion) {
        installBtn.textContent = `Установить v${pendingUpdateVersion}`;
        installBtn.classList.remove("hidden");
      } else {
        installBtn.classList.add("hidden");
      }
    }
    if (pill) {
      if (pendingUpdateVersion) {
        pill.textContent = `Обновить до v${pendingUpdateVersion}`;
        pill.classList.remove("hidden");
      } else {
        pill.classList.add("hidden");
      }
    }
  }

  async function loadAppVersion() {
    const el = $("app-version");
    if (!el) return;
    try {
      const ver = await tauri?.app?.getVersion?.();
      if (ver) {
        el.textContent = `версия v${ver}`;
        return;
      }
    } catch (_) {}
    el.textContent = "версия —";
  }

  async function checkForUpdates({ silent = false } = {}) {
    if (updateBusy || !tauri?.core?.invoke) return;
    updateBusy = true;
    renderUpdateControls();
    if (!silent) setUpdateStatus("проверяю обновления...");
    try {
      const info = await invoke("check_update");
      if (info?.currentVersion) {
        const el = $("app-version");
        if (el) el.textContent = `версия v${info.currentVersion}`;
      }
      if (info?.available && info.version) {
        pendingUpdateVersion = info.version;
        setUpdateStatus(`доступна версия v${info.version}`);
      } else {
        pendingUpdateVersion = null;
        if (!silent) setUpdateStatus("установлена последняя версия");
      }
    } catch (err) {
      if (!silent) {
        const msg = typeof err === "string" ? err : err?.message || "не удалось проверить обновления";
        setUpdateStatus(`ошибка: ${msg}`);
      }
    } finally {
      updateBusy = false;
      renderUpdateControls();
    }
  }

  async function installAvailableUpdate() {
    if (updateBusy || !tauri?.core?.invoke) return;
    updateBusy = true;
    renderUpdateControls();
    setUpdateStatus("скачиваю и устанавливаю обновление...");
    try {
      const installed = await invoke("install_update");
      if (installed) {
        setUpdateStatus("обновление установлено, перезапуск...");
        await invoke("plugin:process|restart");
      } else {
        pendingUpdateVersion = null;
        setUpdateStatus("обновлений нет");
      }
    } catch (err) {
      const msg = typeof err === "string" ? err : err?.message || "не удалось установить обновление";
      setUpdateStatus(`ошибка установки: ${msg}`);
    } finally {
      updateBusy = false;
      renderUpdateControls();
    }
  }

  $("check-update-btn")?.addEventListener("click", () => {
    checkForUpdates({ silent: false });
  });
  $("install-update-btn")?.addEventListener("click", () => {
    installAvailableUpdate();
  });
  $("update-pill")?.addEventListener("click", () => {
    openSettings();
  });

  // Init
  requestAnimationFrame(syncPlayerBounds);
  loadAppVersion();
  setTimeout(() => checkForUpdates({ silent: true }), 2500);
  connect();
})();
