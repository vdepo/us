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
      if (raw) {
        const parsed = JSON.parse(raw);
        if (typeof parsed.chatMessageAnimationsEnabled !== "boolean") {
          parsed.chatMessageAnimationsEnabled = true;
        }
        return parsed;
      }
    } catch (_) {}
    return {
      userId: randomId(),
      server: "127.0.0.1:8765",
      secret: "",
      name: "guest",
      autoPauseOnBuffering: false,
      chatMessageAnimationsEnabled: true,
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
    hasClockOffset: false,
    clockSamples: [],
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

  const ICONS = {
    reply: '<path d="M6.5 5 3 8.5 6.5 12"/><path d="M3 8.5h6.5a3.5 3.5 0 0 1 3.5 3.5v1"/>',
    smile: '<circle cx="8" cy="8" r="5.5"/><path d="M5.7 9.5a2.6 2.6 0 0 0 4.6 0M6.2 6.6h.01M9.8 6.6h.01"/>',
    pin: '<path d="M9.5 2.5 13.5 6.5l-2 2-1.5 4.5-3.5-3.5L3 13l3.5-3.5L3 6l4.5-1.5 2-2Z"/>',
    edit: '<path d="M11.2 2.8a1.5 1.5 0 0 1 2.1 2.1L5.8 12.4 3 13l.6-2.8 7.6-7.4Z"/>',
    close: '<path d="M4 4l8 8M12 4l-8 8"/>',
    up: '<path d="M8 12.5v-9M4.5 7 8 3.5 11.5 7"/>',
    down: '<path d="M8 3.5v9M4.5 9 8 12.5 11.5 9"/>',
    play: '<path d="M5.5 3.5 12.5 8l-7 4.5v-9Z"/>',
  };

  function createIconSvg(name, className = "") {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("width", "14");
    svg.setAttribute("height", "14");
    svg.setAttribute("viewBox", "0 0 16 16");
    svg.setAttribute("fill", "none");
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "1.6");
    svg.setAttribute("stroke-linecap", "round");
    svg.setAttribute("stroke-linejoin", "round");
    svg.setAttribute("aria-hidden", "true");
    if (className) svg.setAttribute("class", className);
    svg.innerHTML = ICONS[name] || "";
    return svg;
  }

  function setButtonIcon(btn, name) {
    btn.textContent = "";
    btn.appendChild(createIconSvg(name));
  }

  function setStatus(kind, text) {
    const isErr = kind === "err" || text === "error" || text === "no server";
    connDot.className = kind === "err" ? "dot" : `dot ${kind}`;
    syncPill.textContent = text;
    syncPill.classList.toggle("error", isErr);
    syncPill.classList.toggle("warn", kind === "warn");
  }

  function setSyncPillError(text) {
    syncPill.textContent = text;
    syncPill.classList.add("error");
    syncPill.classList.remove("warn");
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
    renderChatHeader();
  }

  let lastKnownPartner = null;
  let lastSentChatOpen = null;
  let unreadChatCount = 0;
  let chatSearchQuery = "";

  function isChatCurrentlyOpen() {
    const chatTab = $("tab-chat");
    return (
      !sidebar.classList.contains("hidden") &&
      !!chatTab &&
      chatTab.classList.contains("active") &&
      document.visibilityState !== "hidden"
    );
  }

  function syncChatOpenState(force = false) {
    if (!state.connected) return;
    const open = isChatCurrentlyOpen();
    if (!force && lastSentChatOpen === open) return;
    lastSentChatOpen = open;
    sendWS({ type: "chat_state", chatOpen: open });
  }

  function renderUnreadBadge() {
    const badge = $("chat-unread-badge");
    if (!badge) return;
    if (unreadChatCount > 0 && !isChatCurrentlyOpen()) {
      badge.textContent = unreadChatCount > 99 ? "99+" : String(unreadChatCount);
      badge.classList.remove("hidden");
    } else {
      unreadChatCount = 0;
      badge.textContent = "0";
      badge.classList.add("hidden");
    }
  }

  function updateLastKnownPartner() {
    const others = (state.room.users || []).filter((u) => u && u.id !== state.cfg.userId);
    if (others.length > 0) {
      lastKnownPartner = others[0];
      return;
    }
    if (!lastKnownPartner) {
      const msgs = state.room.messages || [];
      for (let i = msgs.length - 1; i >= 0; i--) {
        const u = msgs[i]?.user;
        if (u && u.id && u.id !== state.cfg.userId) {
          lastKnownPartner = u;
          return;
        }
      }
    }
  }

  function typingStatusLabel() {
    const names = [];
    for (const uid of typingTimers.keys()) {
      const u = (state.room.users || []).find((x) => x.id === uid);
      names.push(u?.name || "кто-то");
    }
    if (!names.length) return null;
    return names.length === 1 ? `${names[0]} печатает…` : `${names.join(", ")} печатают…`;
  }

  function renderChatHeader() {
    const avatarEl = $("chat-header-avatar");
    const nameEl = $("chat-header-name");
    const statusEl = $("chat-header-status");
    if (!avatarEl || !nameEl || !statusEl) return;

    const otherUsers = (state.room.users || []).filter((u) => u && u.id !== state.cfg.userId);
    const typing = typingStatusLabel();

    avatarEl.classList.remove("online", "offline");
    statusEl.classList.remove("accent");

    if (otherUsers.length === 1) {
      const partner = otherUsers[0];
      const name = partner.name || "guest";
      avatarEl.textContent = name.slice(0, 1).toUpperCase();
      avatarEl.classList.add("online");
      nameEl.textContent = name;
      if (typing) {
        statusEl.textContent = typing;
        statusEl.classList.add("accent");
      } else if (typeof partner.chatOpen === "boolean") {
        statusEl.textContent = partner.chatOpen ? "в сети · чат открыт" : "в сети · чат закрыт";
      } else {
        statusEl.textContent = "в сети";
      }
    } else if (otherUsers.length > 1) {
      const shown = otherUsers.slice(0, 2).map((u) => u.name || "guest").join(", ");
      const extra = otherUsers.length > 2 ? ` +${otherUsers.length - 2}` : "";
      avatarEl.textContent = String(otherUsers.length);
      avatarEl.classList.add("online");
      nameEl.textContent = `${shown}${extra}`;
      if (typing) {
        statusEl.textContent = typing;
        statusEl.classList.add("accent");
      } else {
        const openCount = otherUsers.filter((u) => u.chatOpen === true).length;
        statusEl.textContent =
          openCount > 0
            ? `${otherUsers.length} в сети · чат открыт (${openCount})`
            : `${otherUsers.length} в сети`;
      }
    } else if (lastKnownPartner) {
      const name = lastKnownPartner.name || "guest";
      avatarEl.textContent = name.slice(0, 1).toUpperCase();
      avatarEl.classList.add("offline");
      nameEl.textContent = name;
      statusEl.textContent = "не в сети";
    } else {
      avatarEl.textContent = "💬";
      avatarEl.classList.add("offline");
      nameEl.textContent = "чат";
      statusEl.textContent = state.connected ? "никого нет" : "не в сети";
    }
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
    setButtonIcon(cancelBtn, "close");
    cancelBtn.title = "отменить";
    cancelBtn.setAttribute("aria-label", "отменить");
    cancelBtn.onclick = () => {
      chatReplyTo = null;
      chatEditing = null;
      renderChatModeBanner();
    };
    banner.append(info, cancelBtn);
  }

  function parseTimecodeSeconds(str) {
    const parts = str.split(":").map(Number);
    if (parts.some((n) => !Number.isFinite(n) || n < 0)) return null;
    if (parts.length === 2) {
      const [m, s] = parts;
      return s < 60 ? m * 60 + s : null;
    }
    if (parts.length === 3) {
      const [h, m, s] = parts;
      return m < 60 && s < 60 ? h * 3600 + m * 60 + s : null;
    }
    return null;
  }

  function appendFormattedInline(parent, text) {
    const tokenRe = /(https?:\/\/[^\s<>]+|\*\*[^*\n]+\*\*|~~[^~\n]+~~|`[^`\n]+`|\*[^*\n]+\*|\b\d{1,2}:\d{2}(?::\d{2})?\b)/g;
    let last = 0;
    let match;
    while ((match = tokenRe.exec(text)) !== null) {
      if (match.index > last) {
        parent.appendChild(document.createTextNode(text.slice(last, match.index)));
      }
      const tok = match[0];
      if (/^https?:\/\//i.test(tok)) {
        const a = document.createElement("a");
        a.className = "msg-link";
        a.href = tok;
        a.target = "_blank";
        a.rel = "noopener noreferrer";
        a.textContent = tok;
        parent.appendChild(a);
      } else if (tok.startsWith("**") && tok.endsWith("**") && tok.length > 4) {
        const el = document.createElement("strong");
        el.textContent = tok.slice(2, -2);
        parent.appendChild(el);
      } else if (tok.startsWith("~~") && tok.endsWith("~~") && tok.length > 4) {
        const el = document.createElement("s");
        el.textContent = tok.slice(2, -2);
        parent.appendChild(el);
      } else if (tok.startsWith("`") && tok.endsWith("`") && tok.length > 2) {
        const el = document.createElement("code");
        el.className = "msg-code";
        el.textContent = tok.slice(1, -1);
        parent.appendChild(el);
      } else if (tok.startsWith("*") && tok.endsWith("*") && tok.length > 2) {
        const el = document.createElement("em");
        el.textContent = tok.slice(1, -1);
        parent.appendChild(el);
      } else {
        const sec = parseTimecodeSeconds(tok);
        if (sec !== null) {
          const tc = document.createElement("button");
          tc.type = "button";
          tc.className = "msg-timecode";
          tc.textContent = tok;
          tc.title = `перемотать на ${tok}`;
          tc.setAttribute("aria-label", `перемотать на ${tok}`);
          tc.onclick = () => {
            if (!state.room.videoId) return;
            state.room.time = sec;
            state.room.updatedAt = serverNowMs();
            sendWS({ type: "playback", action: "seek", time: sec, seq: state.room.seq });
            invoke("apply_playback", { action: "seek", time: sec }).catch(() => {});
          };
          parent.appendChild(tc);
        } else {
          parent.appendChild(document.createTextNode(tok));
        }
      }
      last = match.index + tok.length;
    }
    if (last < text.length) {
      parent.appendChild(document.createTextNode(text.slice(last)));
    }
  }

  function renderMessageText(container, rawText) {
    container.textContent = "";
    const text = String(rawText || "");
    const parts = text.split(/(\|\|[^|]+\|\|)/g);
    for (const part of parts) {
      if (!part) continue;
      if (part.startsWith("||") && part.endsWith("||") && part.length > 4) {
        const sp = document.createElement("button");
        sp.type = "button";
        sp.className = "msg-spoiler";
        sp.textContent = part.slice(2, -2);
        sp.title = "нажми чтобы открыть спойлер";
        sp.setAttribute("aria-label", "открыть спойлер");
        sp.onclick = () => sp.classList.add("revealed");
        container.appendChild(sp);
      } else {
        appendFormattedInline(container, part);
      }
    }
  }

  const QUICK_REACT_EMOJIS = ["❤️", "😂", "🔥", "😮", "👍", "😢"];

  function createChatMessageEl(m, { animate = false } = {}) {
    const isOwn = !!(m.user && m.user.id === state.cfg.userId);
    const el = document.createElement("div");
    el.className = `msg${isOwn ? " msg-own" : ""}${animate ? " msg-enter" : ""}`;
    if (m.id) el.dataset.msgId = m.id;

    const head = document.createElement("div");
    head.className = "msg-head";
    const authorEl = document.createElement("strong");
    authorEl.textContent = m.user?.name || "guest";
    const metaEl = document.createElement("span");
    metaEl.className = "msg-meta";
    const timeStr = m.ts ? new Date(m.ts).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }) : "";
    const editedMark = m.editedAt ? " · изм." : "";
    metaEl.textContent = `${timeStr}${editedMark}`;
    const isReadByOther = isOwn && Array.isArray(m.readBy) && m.readBy.some((uid) => uid && uid !== state.cfg.userId);
    if (isReadByOther) {
      const readSpan = document.createElement("span");
      readSpan.className = "msg-read";
      readSpan.title = "прочитано";
      readSpan.textContent = " ✓✓";
      metaEl.appendChild(readSpan);
    }
    head.append(authorEl, metaEl);

    const actions = document.createElement("span");
    actions.className = "msg-actions";
    const replyBtn = document.createElement("button");
    replyBtn.type = "button";
    replyBtn.className = "msg-act-btn";
    setButtonIcon(replyBtn, "reply");
    replyBtn.title = "ответить";
    replyBtn.setAttribute("aria-label", "ответить на сообщение");
    replyBtn.onclick = () => {
      chatEditing = null;
      chatReplyTo = m;
      renderChatModeBanner();
      $("chat-input").focus();
    };
    actions.appendChild(replyBtn);

    if (m.id) {
      const reactBtn = document.createElement("button");
      reactBtn.type = "button";
      reactBtn.className = "msg-act-btn";
      setButtonIcon(reactBtn, "smile");
      reactBtn.title = "реакция";
      reactBtn.setAttribute("aria-label", "поставить реакцию");
      reactBtn.onclick = () => {
        const existing = el.querySelector(".msg-react-picker");
        if (existing) {
          existing.remove();
          return;
        }
        const picker = document.createElement("div");
        picker.className = "msg-react-picker";
        for (const em of QUICK_REACT_EMOJIS) {
          const b = document.createElement("button");
          b.type = "button";
          b.textContent = em;
          b.setAttribute("aria-label", `реакция ${em}`);
          b.onclick = () => {
            sendWS({ type: "chat_react", messageId: m.id, emoji: em });
            picker.remove();
          };
          picker.appendChild(b);
        }
        el.appendChild(picker);
      };
      actions.appendChild(reactBtn);

      const pinBtn = document.createElement("button");
      pinBtn.type = "button";
      pinBtn.className = "msg-act-btn";
      const isPinned = state.room.pinnedMessageId === m.id;
      setButtonIcon(pinBtn, "pin");
      pinBtn.title = isPinned ? "открепить" : "закрепить";
      pinBtn.setAttribute("aria-label", isPinned ? "открепить сообщение" : "закрепить сообщение");
      pinBtn.onclick = () => sendWS({ type: "chat_pin", messageId: isPinned ? "" : m.id });
      actions.appendChild(pinBtn);
    }

    if (isOwn && m.id) {
      const editBtn = document.createElement("button");
      editBtn.type = "button";
      editBtn.className = "msg-act-btn";
      setButtonIcon(editBtn, "edit");
      editBtn.title = "редактировать";
      editBtn.setAttribute("aria-label", "редактировать сообщение");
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
      setButtonIcon(delBtn, "close");
      delBtn.title = "удалить";
      delBtn.setAttribute("aria-label", "удалить сообщение");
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
  let lastPongAt = 0;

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
    const pinBtnText = document.createElement("button");
    pinBtnText.type = "button";
    pinBtnText.className = "chat-pin-text";
    pinBtnText.title = msg.text || "";
    pinBtnText.setAttribute("aria-label", `перейти к закреплённому сообщению: ${msg.user?.name || "guest"}`);
    const pinIcon = createIconSvg("pin", "chat-pin-icon");
    const pinLabel = document.createElement("span");
    pinLabel.className = "chat-pin-label";
    pinLabel.textContent = `${msg.user?.name || "guest"}: ${msg.text || ""}`;
    pinBtnText.append(pinIcon, pinLabel);
    pinBtnText.onclick = () => {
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
    setButtonIcon(unpinBtn, "close");
    unpinBtn.title = "открепить";
    unpinBtn.setAttribute("aria-label", "открепить сообщение");
    unpinBtn.onclick = () => sendWS({ type: "chat_pin", messageId: "" });
    banner.append(pinBtnText, unpinBtn);
    banner.classList.remove("hidden");
  }

  function renderTypingBar() {
    renderChatHeader();
  }

  function setChatOfflineBanner(text, { showRetry = false } = {}) {
    const banner = $("chat-offline-banner");
    if (!banner) return;
    if (!text) {
      banner.classList.add("hidden");
      banner.textContent = "";
      return;
    }
    banner.textContent = "";
    const label = document.createElement("span");
    label.textContent = text;
    banner.appendChild(label);
    if (showRetry) {
      const retryBtn = document.createElement("button");
      retryBtn.type = "button";
      retryBtn.className = "btn chat-offline-retry";
      retryBtn.textContent = "Повторить";
      retryBtn.onclick = () => {
        clearTimeout(state.reconnectTimer);
        state.reconnectMs = 1000;
        connect();
      };
      banner.appendChild(retryBtn);
    }
    banner.classList.remove("hidden");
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

  function applyChatSearchFilter() {
    const q = chatSearchQuery.trim().toLowerCase();
    const countEl = $("chat-search-count");
    let matched = 0;
    for (const el of chatList.children) {
      if (!el.classList.contains("msg")) continue;
      if (!q) {
        el.classList.remove("search-hidden");
        continue;
      }
      const txt = (el.textContent || "").toLowerCase();
      const ok = txt.includes(q);
      el.classList.toggle("search-hidden", !ok);
      if (ok) matched++;
    }
    let noMatchEl = chatList.querySelector(".chat-empty-search");
    if (q && matched === 0 && state.room.messages.length > 0) {
      if (!noMatchEl) {
        noMatchEl = document.createElement("div");
        noMatchEl.className = "chat-empty chat-empty-search";
        noMatchEl.textContent = "ничего не найдено";
        chatList.appendChild(noMatchEl);
      }
    } else if (noMatchEl) {
      noMatchEl.remove();
    }
    if (countEl) {
      countEl.textContent = q ? `${matched}` : "";
    }
  }

  function updateChatReadMarkers() {
    const byId = new Map(state.room.messages.map((m) => [m.id, m]));
    for (const el of chatList.children) {
      const id = el.dataset?.msgId;
      if (!id) continue;
      const m = byId.get(id);
      if (!m || !m.user || m.user.id !== state.cfg.userId) continue;
      const isRead = Array.isArray(m.readBy) && m.readBy.some((uid) => uid && uid !== state.cfg.userId);
      if (!isRead) continue;
      const metaSpan = el.querySelector(".msg-head > span:not(.msg-actions)");
      if (metaSpan && !metaSpan.querySelector(".msg-read")) {
        const mark = document.createElement("span");
        mark.className = "msg-read";
        mark.title = "прочитано";
        mark.textContent = " ✓✓";
        metaSpan.appendChild(mark);
      }
    }
  }

  function renderChat({ preserveScroll = false } = {}) {
    const wasNearBottom = !preserveScroll || isChatNearBottom();
    const prevScrollTop = chatList.scrollTop;
    chatList.textContent = "";
    if (!state.room.messages.length) {
      const empty = document.createElement("div");
      empty.className = "chat-empty";
      empty.textContent = "пока тихо — напиши что-нибудь";
      chatList.appendChild(empty);
    } else {
      const frag = document.createDocumentFragment();
      for (const m of state.room.messages) {
        frag.appendChild(createChatMessageEl(m, { animate: false }));
      }
      chatList.appendChild(frag);
    }
    applyChatSearchFilter();
    chatList.scrollTop = wasNearBottom ? chatList.scrollHeight : prevScrollTop;
    renderPinBanner();
    markLatestChatRead();
  }

  function appendChatMessage(m) {
    const stick = isChatNearBottom() || (m.user && m.user.id === state.cfg.userId);
    const emptyEl = chatList.querySelector(".chat-empty:not(.chat-empty-search)");
    if (emptyEl) emptyEl.remove();
    const animate = state.cfg.chatMessageAnimationsEnabled !== false;
    const el = createChatMessageEl(m, { animate });
    chatList.appendChild(el);
    while (chatList.querySelectorAll(".msg").length > 100) {
      const firstMsg = chatList.querySelector(".msg");
      if (!firstMsg) break;
      firstMsg.remove();
    }
    if (chatSearchQuery.trim()) applyChatSearchFilter();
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
      empty.className = "chat-empty";
      const title = document.createElement("div");
      title.textContent = "очередь пуста";
      const hint = document.createElement("div");
      hint.className = "chat-empty-hint";
      hint.textContent = "вставь ссылку сверху и нажми «+ Очередь» или вставь список";
      empty.append(title, hint);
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
        setButtonIcon(upBtn, "up");
        upBtn.title = "поднять выше";
        upBtn.setAttribute("aria-label", `поднять выше: ${title.textContent}`);
        upBtn.disabled = idx === 0;
        upBtn.onclick = () => sendWS({ type: "queue_move", queueItemId: item.id, toIndex: idx - 1 });

        const downBtn = document.createElement("button");
        downBtn.type = "button";
        downBtn.className = "btn";
        setButtonIcon(downBtn, "down");
        downBtn.title = "опустить ниже";
        downBtn.setAttribute("aria-label", `опустить ниже: ${title.textContent}`);
        downBtn.disabled = idx === q.length - 1;
        downBtn.onclick = () => sendWS({ type: "queue_move", queueItemId: item.id, toIndex: idx + 1 });

        row.append(title, upBtn, downBtn);
      } else {
        row.append(title);
      }

      const playBtn = document.createElement("button");
      playBtn.type = "button";
      playBtn.className = "btn";
      setButtonIcon(playBtn, "play");
      playBtn.title = "включить сейчас";
      playBtn.setAttribute("aria-label", `включить сейчас: ${title.textContent}`);
      playBtn.onclick = () => sendWS({ type: "queue_play_next", queueItemId: item.id });

      const delBtn = document.createElement("button");
      delBtn.type = "button";
      delBtn.className = "btn";
      setButtonIcon(delBtn, "close");
      delBtn.title = "удалить из очереди";
      delBtn.setAttribute("aria-label", `удалить из очереди: ${title.textContent}`);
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
        lastPongAt = Date.now();
        if (msg.serverTime && msg.clientTime) {
          const rtt = Math.max(0, Date.now() - msg.clientTime);
          const sample = msg.serverTime - (msg.clientTime + rtt / 2);
          if (state.hasClockOffset && Math.abs(sample - state.clockOffsetMs) > 10000) {
            state.clockSamples = [];
          }
          state.clockSamples.push({ offsetMs: sample, rttMs: rtt });
          if (state.clockSamples.length > 5) {
            state.clockSamples.shift();
          }
          let best = state.clockSamples[0];
          for (let i = 1; i < state.clockSamples.length; i++) {
            if (state.clockSamples[i].rttMs < best.rttMs) best = state.clockSamples[i];
          }
          if (!state.hasClockOffset || Math.abs(best.offsetMs - state.clockOffsetMs) > 10000) {
            state.clockOffsetMs = best.offsetMs;
            state.hasClockOffset = true;
          } else {
            state.clockOffsetMs = state.clockOffsetMs * 0.65 + best.offsetMs * 0.35;
          }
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
        updateLastKnownPartner();
        renderTypingBar();
        renderUsers();
        renderChat();
        renderQueue();
        loadCurrentRoomMedia();
        syncChatOpenState(true);
        break;
      }
      case "users": {
        state.room.users = msg.users || [];
        updateLastKnownPartner();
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
        if (typeof msg.seq === "number" && msg.seq > 0 && msg.seq < state.room.seq) break;
        state.room.provider = msg.provider || "youtube";
        state.room.videoId = msg.videoId || "";
        state.room.embedUrl = msg.embedUrl || "";
        state.room.sourceUrl = msg.sourceUrl || "";
        state.room.playing = msg.action === "play";
        state.room.time = msg.startTime || 0;
        state.room.updatedAt = msg.updatedAt || serverNowMs();
        state.room.seq = msg.seq || state.room.seq;
        loadCurrentRoomMedia();
        break;
      case "video_clear":
        if (typeof msg.seq === "number" && msg.seq > 0 && msg.seq < state.room.seq) break;
        state.room.provider = "";
        state.room.videoId = "";
        state.room.embedUrl = "";
        state.room.sourceUrl = "";
        state.room.playing = false;
        state.room.time = 0;
        state.room.seq = msg.seq || state.room.seq;
        loadCurrentRoomMedia();
        break;
      case "playback": {
        if (typeof msg.seq === "number" && msg.seq > 0 && msg.seq < state.room.seq) break;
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
          if (msg.message.user?.id && msg.message.user.id !== state.cfg.userId) {
            lastKnownPartner = msg.message.user;
            if (!isChatCurrentlyOpen()) {
              unreadChatCount += 1;
              renderUnreadBadge();
            }
          }
          state.room.messages.push(msg.message);
          if (state.room.messages.length > 100) state.room.messages.shift();
          appendChatMessage(msg.message);
          markLatestChatRead();
          renderChatHeader();
        }
        break;
      case "chat_state":
        if (msg.senderId && msg.senderId !== state.cfg.userId && typeof msg.chatOpen === "boolean") {
          const target = (state.room.users || []).find((u) => u.id === msg.senderId);
          if (target) target.chatOpen = msg.chatOpen;
          if (lastKnownPartner && lastKnownPartner.id === msg.senderId) {
            lastKnownPartner.chatOpen = msg.chatOpen;
          }
          renderChatHeader();
        }
        break;
      case "chat_pin":
        state.room.pinnedMessageId = msg.messageId || "";
        renderPinBanner();
        renderChat({ preserveScroll: true });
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
          const targetIdx = state.room.messages.findIndex((m) => m.id === msg.messageId);
          if (targetIdx >= 0) {
            let changed = false;
            for (let i = 0; i <= targetIdx; i++) {
              const m = state.room.messages[i];
              if (m.user?.id === msg.senderId) continue;
              if (!Array.isArray(m.readBy)) m.readBy = [];
              if (!m.readBy.includes(msg.senderId)) {
                m.readBy.push(msg.senderId);
                changed = true;
              }
            }
            if (changed) updateChatReadMarkers();
          }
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
          renderChat({ preserveScroll: true });
        }
        break;
      }
      case "chat_delete": {
        if (msg.messageId) {
          state.room.messages = state.room.messages.filter((m) => m.id !== msg.messageId);
          if (chatReplyTo && chatReplyTo.id === msg.messageId) chatReplyTo = null;
          if (chatEditing && chatEditing.id === msg.messageId) chatEditing = null;
          renderChatModeBanner();
          renderChat({ preserveScroll: true });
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
    for (const t of typingTimers.values()) clearTimeout(t);
    typingTimers.clear();
    for (const t of bufferingTimers.values()) clearTimeout(t);
    bufferingTimers.clear();
    lastSentBuffering = false;
    autoPausedForPartnerBuffering = false;
    lastPongAt = 0;
    if (state.ws) {
      state.ws.onopen = null;
      state.ws.onmessage = null;
      state.ws.onerror = null;
      state.ws.onclose = null;
      state.ws.close();
      state.ws = null;
    }
    state.connected = false;
    lastSentChatOpen = null;
    renderTypingBar();
    renderChatHeader();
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
      if (state.ws !== ws) return;
      state.connected = true;
      state.reconnectMs = 1000;
      lastPongAt = Date.now();
      setStatus("ok", "synced");
      setChatOfflineBanner("");
      stageHint.textContent = "вставь ссылку на YouTube, VK Видео или прямой поток сверху";
      const chatOpenNow = isChatCurrentlyOpen();
      lastSentChatOpen = chatOpenNow;
      sendWS({
        type: "hello",
        user: { id: state.cfg.userId, name: state.cfg.name, avatar: "", chatOpen: chatOpenNow },
      });
      sendWS({ type: "ping", clientTime: Date.now() });
      clearInterval(state.pingTimer);
      clearInterval(state.driftTimer);
      state.pingTimer = setInterval(() => {
        if (state.ws !== ws) return;
        if (lastPongAt > 0 && Date.now() - lastPongAt > 35000) {
          console.warn("ws pong timeout, closing socket");
          try { ws.close(); } catch (_) {}
          return;
        }
        sendWS({ type: "ping", clientTime: Date.now() });
      }, 15000);
      state.driftTimer = setInterval(() => {
        if (!state.room.videoId || !state.room.playing || document.hidden) return;
        invoke("sync_drift", {
          expectedTime: expectedRoomTime(),
          shouldPlay: !!state.room.playing,
          force: false,
        }).catch(() => {});
      }, 3000);
    };

    ws.onmessage = (ev) => {
      if (state.ws !== ws) return;
      try {
        handleServerMessage(JSON.parse(ev.data));
      } catch (err) {
        console.error("ws onmessage error:", err);
      }
    };

    ws.onerror = () => {
      if (state.ws !== ws) return;
      setStatus("err", "error");
      if (!state.connected) {
        setChatOfflineBanner("нет связи с сервером", { showRetry: true });
      }
    };
    ws.onclose = () => {
      if (state.ws !== ws) return;
      state.connected = false;
      clearInterval(state.pingTimer);
      clearInterval(state.driftTimer);
      setStatus("warn", "reconnecting...");
      setChatOfflineBanner("нет связи с сервером — переподключение…", { showRetry: true });
      clearTimeout(state.reconnectTimer);
      const delay = Math.max(250, Math.round(state.reconnectMs * (0.75 + Math.random() * 0.5)));
      state.reconnectTimer = setTimeout(connect, delay);
      state.reconnectMs = Math.min(15000, Math.round(state.reconnectMs * 1.6));
    };
  }

  async function resolveInput(rawUrl) {
    const ep = parseEndpoint(state.cfg.server, state.cfg.secret);
    if (!ep) throw new Error("сервер не настроен");
    const u = new URL(`${ep.httpBase}/resolve`);
    u.searchParams.set("url", rawUrl);
    if (ep.secret) u.searchParams.set("secret", ep.secret);
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 10000);
    try {
      const res = await fetch(u.toString(), { signal: ctrl.signal });
      const text = await res.text();
      let data = {};
      try {
        data = text ? JSON.parse(text) : {};
      } catch (_) {}
      if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
      return data;
    } catch (err) {
      if (err && err.name === "AbortError") throw new Error("таймаут загрузки ссылки");
      throw err;
    } finally {
      clearTimeout(timer);
    }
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
      syncPill.classList.remove("error");
      const isBuffering = p.mode === "buffering" && !!state.room.videoId && state.connected;
      if (isBuffering !== lastSentBuffering) {
        lastSentBuffering = isBuffering;
        if (state.connected) sendWS({ type: "buffering", buffering: isBuffering });
      }
    }
  });

  // UI handlers
  let urlResolveBusy = false;
  function setUrlControlsBusy(busy) {
    urlResolveBusy = busy;
    const submitBtn = $("url-form")?.querySelector('button[type="submit"]');
    const queueBtn = $("queue-add-btn");
    if (submitBtn) {
      submitBtn.disabled = busy;
      submitBtn.textContent = busy ? "…" : "Смотреть";
    }
    if (queueBtn) queueBtn.disabled = busy;
  }

  $("url-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    if (urlResolveBusy) return;
    const raw = $("url-input").value.trim();
    if (!raw) return;
    setUrlControlsBusy(true);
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
      syncPill.classList.remove("error");
    } catch (err) {
      setSyncPillError(err.message || "resolve error");
    } finally {
      setUrlControlsBusy(false);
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
    if (urlResolveBusy) return;
    const raw = $("url-input").value.trim();
    if (!raw) return;
    setUrlControlsBusy(true);
    try {
      if (raw.includes("\n")) {
        const added = await enqueueBatch(raw);
        if (added > 0) {
          $("url-input").value = "";
          syncPill.textContent = `+${added} в очередь`;
          syncPill.classList.remove("error");
        } else {
          setSyncPillError("нет валидных ссылок");
        }
        return;
      }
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
      syncPill.classList.remove("error");
    } catch (err) {
      setSyncPillError(err.message || "resolve error");
    } finally {
      setUrlControlsBusy(false);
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
      syncPill.classList.remove("error");
    } catch (_) {
      setSyncPillError("не удалось скопировать");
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
    if (!state.connected) {
      setChatOfflineBanner("нет связи — сообщение не отправлено", { showRetry: true });
      return;
    }
    setChatOfflineBanner("");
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
    syncChatOpenState();
    renderUnreadBadge();
    if (isChatCurrentlyOpen()) markLatestChatRead();
  });

  const tabButtons = Array.from(document.querySelectorAll(".tab"));
  function activateTab(btn) {
    tabButtons.forEach((b) => {
      const isActive = b === btn;
      b.classList.toggle("active", isActive);
      b.setAttribute("aria-selected", isActive ? "true" : "false");
    });
    document.querySelectorAll(".tab-panel").forEach((p) => p.classList.remove("active"));
    $(`tab-${btn.dataset.tab}`)?.classList.add("active");
    syncChatOpenState();
    renderUnreadBadge();
    if (btn.dataset.tab === "chat") markLatestChatRead();
  }
  tabButtons.forEach((btn, idx) => {
    btn.addEventListener("click", () => activateTab(btn));
    btn.addEventListener("keydown", (e) => {
      if (e.key !== "ArrowRight" && e.key !== "ArrowLeft") return;
      e.preventDefault();
      const nextIdx = (idx + (e.key === "ArrowRight" ? 1 : -1) + tabButtons.length) % tabButtons.length;
      const nextBtn = tabButtons[nextIdx];
      activateTab(nextBtn);
      nextBtn.focus();
    });
  });

  document.addEventListener("visibilitychange", () => {
    syncChatOpenState();
    if (isChatCurrentlyOpen()) {
      renderUnreadBadge();
      markLatestChatRead();
    }
  });

  function openChatSearch() {
    const bar = $("chat-search-bar");
    const inp = $("chat-search-input");
    if (!bar || !inp) return;
    bar.classList.remove("hidden");
    inp.focus();
    inp.select();
  }

  function closeChatSearch() {
    const bar = $("chat-search-bar");
    const inp = $("chat-search-input");
    if (bar) bar.classList.add("hidden");
    if (inp) inp.value = "";
    chatSearchQuery = "";
    applyChatSearchFilter();
  }

  $("chat-search-btn")?.addEventListener("click", () => {
    const bar = $("chat-search-bar");
    if (bar && bar.classList.contains("hidden")) openChatSearch();
    else closeChatSearch();
  });
  $("chat-search-close")?.addEventListener("click", closeChatSearch);
  $("chat-search-input")?.addEventListener("input", (e) => {
    chatSearchQuery = e.target.value || "";
    applyChatSearchFilter();
  });
  $("chat-search-input")?.addEventListener("keydown", (e) => {
    if (e.key === "Escape") closeChatSearch();
  });

  window.addEventListener("keydown", (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "f" && isChatCurrentlyOpen()) {
      e.preventDefault();
      openChatSearch();
    }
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

  let settingsReturnFocusEl = null;
  const appRoot = $("app");

  function getSettingsFocusable() {
    return Array.from(
      settingsModal.querySelectorAll(
        'a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])'
      )
    ).filter((el) => el.offsetParent !== null);
  }

  function openSettings() {
    settingsReturnFocusEl = document.activeElement;
    $("cfg-server").value = state.cfg.server;
    $("cfg-secret").value = state.cfg.secret;
    $("cfg-name").value = state.cfg.name;
    const autoPauseEl = $("cfg-auto-pause-buffering");
    if (autoPauseEl) autoPauseEl.checked = !!state.cfg.autoPauseOnBuffering;
    const animEl = $("cfg-chat-animations");
    if (animEl) animEl.checked = state.cfg.chatMessageAnimationsEnabled !== false;
    setInviteStatus("");
    state.modalOpen = true;
    settingsModal.classList.remove("hidden");
    if (appRoot) {
      appRoot.inert = true;
      appRoot.setAttribute("aria-hidden", "true");
    }
    syncPlayerBounds();
    $("cfg-server").focus();
  }

  function closeSettings() {
    state.modalOpen = false;
    settingsModal.classList.add("hidden");
    if (appRoot) {
      appRoot.inert = false;
      appRoot.removeAttribute("aria-hidden");
    }
    syncPlayerBounds();
    if (settingsReturnFocusEl && typeof settingsReturnFocusEl.focus === "function") {
      settingsReturnFocusEl.focus();
    }
  }

  $("settings-btn").addEventListener("click", openSettings);
  $("settings-cancel").addEventListener("click", closeSettings);
  settingsModal.addEventListener("click", (e) => {
    if (e.target === settingsModal) closeSettings();
  });
  document.addEventListener("keydown", (e) => {
    if (!state.modalOpen) return;
    if (e.key === "Escape") {
      closeSettings();
      return;
    }
    if (e.key === "Tab") {
      const focusable = getSettingsFocusable();
      if (!focusable.length) return;
      const first = focusable[0];
      const last = focusable[focusable.length - 1];
      if (e.shiftKey && document.activeElement === first) {
        e.preventDefault();
        last.focus();
      } else if (!e.shiftKey && document.activeElement === last) {
        e.preventDefault();
        first.focus();
      }
    }
  });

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
    state.cfg.chatMessageAnimationsEnabled = $("cfg-chat-animations")?.checked !== false;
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
  renderChatHeader();
  renderChat();
  loadAppVersion();
  setTimeout(() => checkForUpdates({ silent: true }), 2500);
  (async () => {
    if (!localStorage.getItem(STORAGE_KEY)) {
      try {
        const initCfg = await invoke("load_initial_config");
        if (initCfg && typeof initCfg === "object") {
          if (typeof initCfg.server === "string" && initCfg.server.trim()) {
            state.cfg.server = initCfg.server.trim();
          }
          if (typeof initCfg.secret === "string") {
            state.cfg.secret = initCfg.secret.trim();
          }
          if (typeof initCfg.name === "string" && initCfg.name.trim()) {
            state.cfg.name = initCfg.name.trim();
          }
          if (typeof initCfg.userId === "string" && initCfg.userId.trim()) {
            state.cfg.userId = initCfg.userId.trim();
          }
          if (typeof initCfg.autoPauseOnBuffering === "boolean") {
            state.cfg.autoPauseOnBuffering = initCfg.autoPauseOnBuffering;
          }
          if (typeof initCfg.chatMessageAnimationsEnabled === "boolean") {
            state.cfg.chatMessageAnimationsEnabled = initCfg.chatMessageAnimationsEnabled;
          }
          saveConfig(state.cfg);
        }
      } catch (_) {}
    }
    connect();
  })();
})();
