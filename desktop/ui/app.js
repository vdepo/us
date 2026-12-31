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
      autoPauseOnBuffering: false,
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
    const isReadByOther = isOwn && Array.isArray(m.readBy) && m.readBy.some((uid) => uid && uid !== state.cfg.userId);
    const readMark = isReadByOther ? `<span class="msg-read" title="прочитано"> ✓✓</span>` : "";
    head.innerHTML = `<strong></strong><span>${timeStr}${editedMark}${readMark}</span>`;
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

    if (m.id) {
      const pinBtn = document.createElement("button");
      pinBtn.type = "button";
      pinBtn.className = "msg-act-btn";
      const isPinned = state.room.pinnedMessageId === m.id;
      pinBtn.textContent = "📌";
      pinBtn.title = isPinned ? "открепить" : "закрепить";
      pinBtn.onclick = () => sendWS({ type: "chat_pin", messageId: isPinned ? "" : m.id });
      actions.appendChild(pinBtn);
    }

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

  function formatTimecode(sec) {
    const total = Math.max(0, Math.floor(Number(sec) || 0));
    const h = Math.floor(total / 3600);
    const m = Math.floor((total % 3600) / 60);
    const s = total % 60;
    const pad = (n) => String(n).padStart(2, "0");
    return h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${m}:${pad(s)}`;
  }

  const typingTimers = new Map();
  let localTypingSent = false;
  let localTypingStopTimer = null;
  let lastSentReadId = "";

  const bufferingTimers = new Map();
  let lastSentBuffering = false;
  let autoPausedForPartnerBuffering = false;

  function renderPinBanner() {
    const banner = $("chat-pin-banner");
    if (!banner) return;
    const pinId = state.room.pinnedMessageId;
    const msg = pinId ? state.room.messages.find((m) => m.id === pinId) : null;
    if (!msg) {
      banner.classList.add("hidden");
      banner.textContent = "";
      return;
    }
    banner.textContent = "";
    const textSpan = document.createElement("span");
    textSpan.className = "chat-pin-text";
    textSpan.textContent = `📌 ${msg.user?.name || "guest"}: ${msg.text || ""}`;
    textSpan.title = msg.text || "";
    textSpan.onclick = () => {
      for (const el of chatList.children) {
        if (el.dataset.msgId === msg.id) {
          el.scrollIntoView({ behavior: "smooth", block: "center" });
          break;
        }
      }
    };
    const unpinBtn = document.createElement("button");
    unpinBtn.type = "button";
    unpinBtn.className = "msg-act-btn";
    unpinBtn.textContent = "✕";
    unpinBtn.title = "открепить";
    unpinBtn.onclick = () => sendWS({ type: "chat_pin", messageId: "" });
    banner.append(textSpan, unpinBtn);
    banner.classList.remove("hidden");
  }

  function renderTypingBar() {
    const bar = $("chat-typing-bar");
    if (!bar) return;
    const names = [];
    for (const uid of typingTimers.keys()) {
      const u = (state.room.users || []).find((x) => x.id === uid);
      names.push(u?.name || "кто-то");
    }
    if (!names.length) {
      bar.classList.add("hidden");
      bar.textContent = "";
      return;
    }
    bar.textContent = names.length === 1 ? `${names[0]} печатает…` : `${names.join(", ")} печатают…`;
    bar.classList.remove("hidden");
  }

  function notifyLocalTyping(active) {
    clearTimeout(localTypingStopTimer);
    if (active) {
      if (!localTypingSent) {
        localTypingSent = true;
        sendWS({ type: "chat_typing", typing: true });
      }
      localTypingStopTimer = setTimeout(() => {
        if (localTypingSent) {
          localTypingSent = false;
          sendWS({ type: "chat_typing", typing: false });
        }
      }, 3000);
    } else if (localTypingSent) {
      localTypingSent = false;
      sendWS({ type: "chat_typing", typing: false });
    }
  }

  function markLatestChatRead() {
    if (!state.connected || sidebar.classList.contains("hidden")) return;
    const chatTab = $("tab-chat");
    if (!chatTab || !chatTab.classList.contains("active")) return;
    const msgs = state.room.messages || [];
    for (let i = msgs.length - 1; i >= 0; i--) {
      const m = msgs[i];
      if (m.id && m.user?.id !== state.cfg.userId) {
        if (lastSentReadId !== m.id) {
          lastSentReadId = m.id;
          sendWS({ type: "chat_read", messageId: m.id });
        }
        return;
      }
    }
  }

  function renderChat() {
    chatList.textContent = "";
    const frag = document.createDocumentFragment();
    for (const m of state.room.messages) {
      frag.appendChild(createChatMessageEl(m));
    }
    chatList.appendChild(frag);
    chatList.scrollTop = chatList.scrollHeight;
    renderPinBanner();
    markLatestChatRead();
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
    q.forEach((item, idx) => {
      const row = document.createElement("div");
      row.className = "queue-item";

      const title = document.createElement("div");
      title.className = "queue-title";
      title.textContent = item.title || item.sourceUrl || item.videoId;
      title.title = title.textContent;

      if (q.length > 1) {
        const upBtn = document.createElement("button");
        upBtn.type = "button";
        upBtn.className = "btn";
        upBtn.textContent = "↑";
        upBtn.title = "поднять выше";
        upBtn.disabled = idx === 0;
        upBtn.onclick = () => sendWS({ type: "queue_move", queueItemId: item.id, toIndex: idx - 1 });

        const downBtn = document.createElement("button");
        downBtn.type = "button";
        downBtn.className = "btn";
        downBtn.textContent = "↓";
        downBtn.title = "опустить ниже";
        downBtn.disabled = idx === q.length - 1;
        downBtn.onclick = () => sendWS({ type: "queue_move", queueItemId: item.id, toIndex: idx + 1 });

        row.append(title, upBtn, downBtn);
      } else {
        row.append(title);
      }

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

      row.append(playBtn, delBtn);
      queueList.appendChild(row);
    });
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
          pinnedMessageId: r.pinnedMessageId || "",
        };
        for (const t of typingTimers.values()) clearTimeout(t);
        typingTimers.clear();
        for (const t of bufferingTimers.values()) clearTimeout(t);
        bufferingTimers.clear();
        lastSentBuffering = false;
        autoPausedForPartnerBuffering = false;
        lastSentReadId = "";
        renderTypingBar();
        renderUsers();
        renderChat();
        renderQueue();
        loadCurrentRoomMedia();
        break;
      }
      case "users": {
        state.room.users = msg.users || [];
        const aliveIds = new Set(state.room.users.map((u) => u.id));
        for (const [uid, t] of typingTimers.entries()) {
          if (!aliveIds.has(uid)) {
            clearTimeout(t);
            typingTimers.delete(uid);
          }
        }
        for (const [uid, t] of bufferingTimers.entries()) {
          if (!aliveIds.has(uid)) {
            clearTimeout(t);
            bufferingTimers.delete(uid);
          }
        }
        if (bufferingTimers.size === 0 && autoPausedForPartnerBuffering) {
          autoPausedForPartnerBuffering = false;
          if (!state.room.playing && state.room.videoId) {
            const t = expectedRoomTime();
            state.room.playing = true;
            state.room.time = t;
            state.room.updatedAt = serverNowMs();
            sendWS({ type: "playback", action: "play", time: t, seq: state.room.seq });
          }
        }
        renderTypingBar();
        renderUsers();
        break;
      }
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
          if (msg.message.user?.id && typingTimers.has(msg.message.user.id)) {
            clearTimeout(typingTimers.get(msg.message.user.id));
            typingTimers.delete(msg.message.user.id);
            renderTypingBar();
          }
          state.room.messages.push(msg.message);
          if (state.room.messages.length > 100) state.room.messages.shift();
          appendChatMessage(msg.message);
          markLatestChatRead();
        }
        break;
      case "chat_pin":
        state.room.pinnedMessageId = msg.messageId || "";
        renderPinBanner();
        renderChat();
        break;
      case "chat_typing":
        if (msg.senderId && msg.senderId !== state.cfg.userId) {
          if (typingTimers.has(msg.senderId)) {
            clearTimeout(typingTimers.get(msg.senderId));
            typingTimers.delete(msg.senderId);
          }
          if (msg.typing) {
            typingTimers.set(
              msg.senderId,
              setTimeout(() => {
                typingTimers.delete(msg.senderId);
                renderTypingBar();
              }, 5000)
            );
          }
          renderTypingBar();
        }
        break;
      case "chat_read":
        if (msg.senderId && msg.messageId) {
          let reached = false;
          for (const m of state.room.messages) {
            if (!Array.isArray(m.readBy)) m.readBy = [];
            if (!m.readBy.includes(msg.senderId)) m.readBy.push(msg.senderId);
            if (m.id === msg.messageId) {
              reached = true;
              break;
            }
          }
          if (reached) renderChat();
        }
        break;
      case "buffering":
        if (msg.senderId && msg.senderId !== state.cfg.userId) {
          if (bufferingTimers.has(msg.senderId)) {
            clearTimeout(bufferingTimers.get(msg.senderId));
            bufferingTimers.delete(msg.senderId);
          }
          const peer = (state.room.users || []).find((u) => u.id === msg.senderId);
          const peerName = peer?.name || "партнёр";
          if (msg.buffering) {
            bufferingTimers.set(
              msg.senderId,
              setTimeout(() => {
                bufferingTimers.delete(msg.senderId);
                if (bufferingTimers.size === 0 && autoPausedForPartnerBuffering) {
                  autoPausedForPartnerBuffering = false;
                  if (!state.room.playing && state.room.videoId) {
                    const t = expectedRoomTime();
                    state.room.playing = true;
                    state.room.time = t;
                    state.room.updatedAt = serverNowMs();
                    sendWS({ type: "playback", action: "play", time: t, seq: state.room.seq });
                  }
                }
                if (state.connected && bufferingTimers.size === 0) syncPill.textContent = "synced";
              }, 12000)
            );
            syncPill.textContent = `${peerName} буферизует…`;
            if (state.cfg.autoPauseOnBuffering && state.room.playing && !autoPausedForPartnerBuffering && state.room.videoId) {
              autoPausedForPartnerBuffering = true;
              const t = expectedRoomTime();
              state.room.playing = false;
              state.room.time = t;
              state.room.updatedAt = serverNowMs();
              sendWS({ type: "playback", action: "pause", time: t, seq: state.room.seq });
            }
          } else {
            if (bufferingTimers.size === 0 && state.connected) syncPill.textContent = "synced";
            if (bufferingTimers.size === 0 && autoPausedForPartnerBuffering) {
              autoPausedForPartnerBuffering = false;
              if (!state.room.playing && state.room.videoId) {
                const t = expectedRoomTime();
                state.room.playing = true;
                state.room.time = t;
                state.room.updatedAt = serverNowMs();
                sendWS({ type: "playback", action: "play", time: t, seq: state.room.seq });
              }
            }
          }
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
      const isBuffering = p.mode === "buffering" && !!state.room.videoId && state.connected;
      if (isBuffering !== lastSentBuffering) {
        lastSentBuffering = isBuffering;
        if (state.connected) sendWS({ type: "buffering", buffering: isBuffering });
      }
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

  async function enqueueBatch(rawText) {
    const lines = String(rawText || "")
      .split(/\r?\n/)
      .map((s) => s.trim())
      .filter(Boolean);
    let added = 0;
    for (const line of lines) {
      try {
        const media = await resolveInput(line);
        sendWS({
          type: "queue_add",
          provider: media.provider,
          videoId: media.videoId,
          embedUrl: media.embedUrl,
          sourceUrl: media.sourceUrl,
          title: media.sourceUrl || line,
        });
        added++;
      } catch (_) {}
    }
    return added;
  }

  $("queue-add-btn").addEventListener("click", async () => {
    const raw = $("url-input").value.trim();
    if (!raw) return;
    if (raw.includes("\n")) {
      const added = await enqueueBatch(raw);
      if (added > 0) {
        $("url-input").value = "";
        syncPill.textContent = `+${added} в очередь`;
      } else {
        syncPill.textContent = "нет валидных ссылок";
      }
      return;
    }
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

  $("queue-paste-btn")?.addEventListener("click", async () => {
    try {
      const text = await navigator.clipboard.readText();
      const added = await enqueueBatch(text);
      syncPill.textContent = added > 0 ? `+${added} в очередь` : "в буфере нет ссылок";
    } catch (_) {
      syncPill.textContent = "нет доступа к буферу";
    }
  });

  $("queue-copy-btn")?.addEventListener("click", async () => {
    const lines = (state.room.queue || [])
      .map((i) => i.sourceUrl || i.embedUrl)
      .filter(Boolean)
      .join("\n");
    if (!lines) {
      syncPill.textContent = "очередь пуста";
      return;
    }
    try {
      await navigator.clipboard.writeText(lines);
      syncPill.textContent = "очередь скопирована";
    } catch (_) {
      syncPill.textContent = "не удалось скопировать";
    }
  });

  $("queue-next-btn").addEventListener("click", () => {
    sendWS({ type: "queue_play_next" });
  });

  $("chat-timecode-btn")?.addEventListener("click", () => {
    const input = $("chat-input");
    const tc = formatTimecode(expectedRoomTime());
    const prefix = input.value && !input.value.endsWith(" ") ? " " : "";
    input.value = `${input.value}${prefix}${tc} `;
    input.focus();
  });

  $("chat-input")?.addEventListener("input", (e) => {
    if (!chatEditing) {
      notifyLocalTyping(e.target.value.trim().length > 0);
    }
  });

  $("chat-input")?.addEventListener("blur", () => {
    notifyLocalTyping(false);
  });

  $("chat-form").addEventListener("submit", (e) => {
    e.preventDefault();
    notifyLocalTyping(false);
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
      if (btn.dataset.tab === "chat") markLatestChatRead();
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
    const autoPauseEl = $("cfg-auto-pause-buffering");
    if (autoPauseEl) autoPauseEl.checked = !!state.cfg.autoPauseOnBuffering;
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
    state.cfg.autoPauseOnBuffering = !!$("cfg-auto-pause-buffering")?.checked;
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
