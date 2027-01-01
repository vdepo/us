package main

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"log"
	"math"
	"net/url"
	"regexp"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

const (
	maxChatHistory            = 100
	maxQueueItems             = 50
	maxQueueTitleRunes        = 140
	maxMessageRunes           = 1000
	maxReplyPreviewRunes      = 120
	maxReactionsPerUser       = 2
	maxAvatarBytes            = 256 * 1024
	maxEmbeddedAvatarBytes    = 64
	maxMediaTimeSec           = 7 * 86400
	maxReadBytes              = 512 * 1024
	writeWait                 = 10 * time.Second
	pongWait                  = 35 * time.Second
	pingPeriod                = 15 * time.Second
	defaultMaxClients         = 32
	defaultWSRateBurst        = 25.0
	defaultWSRatePerSec       = 12.0
	defaultReactionRateBurst  = 4.0
	defaultReactionRatePerSec = 2.0
)

var ytIDRegex = regexp.MustCompile(`^[A-Za-z0-9_-]{11}$`)

type UserProfile struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Avatar   string `json:"avatar"`
	ChatOpen *bool  `json:"chatOpen,omitempty"`
}

type ChatReplyPreview struct {
	ID     string `json:"id"`
	Author string `json:"author"`
	Text   string `json:"text"`
}

type ChatMessage struct {
	ID        string              `json:"id"`
	User      UserProfile         `json:"user"`
	Text      string              `json:"text"`
	Timestamp int64               `json:"ts"`
	Reactions map[string][]string `json:"reactions"`
	ReplyTo   *ChatReplyPreview   `json:"replyTo,omitempty"`
	EditedAt  int64               `json:"editedAt,omitempty"`
	ReadBy    []string            `json:"readBy,omitempty"`
}

type QueueItem struct {
	ID        string      `json:"id"`
	Provider  string      `json:"provider"`
	VideoID   string      `json:"videoId"`
	EmbedURL  string      `json:"embedUrl,omitempty"`
	SourceURL string      `json:"sourceUrl,omitempty"`
	Title     string      `json:"title,omitempty"`
	AddedBy   UserProfile `json:"addedBy"`
	AddedAt   int64       `json:"addedAt"`
}

type RoomSnapshot struct {
	Provider        string        `json:"provider,omitempty"`
	VideoID         string        `json:"videoId"`
	EmbedURL        string        `json:"embedUrl,omitempty"`
	SourceURL       string        `json:"sourceUrl,omitempty"`
	Playing         bool          `json:"playing"`
	Time            float64       `json:"time"`
	UpdatedAt       int64         `json:"updatedAt"`
	ServerTime      int64         `json:"serverTime,omitempty"`
	Seq             uint64        `json:"seq"`
	Users           []UserProfile `json:"users"`
	Messages        []ChatMessage `json:"messages"`
	Queue           []QueueItem   `json:"queue,omitempty"`
	PinnedMessageID string        `json:"pinnedMessageId,omitempty"`
}

type IncomingMessage struct {
	Type        string       `json:"type"`
	User        *UserProfile `json:"user,omitempty"`
	Provider    string       `json:"provider,omitempty"`
	VideoID     string       `json:"videoId,omitempty"`
	EmbedURL    string       `json:"embedUrl,omitempty"`
	SourceURL   string       `json:"sourceUrl,omitempty"`
	URL         string       `json:"url,omitempty"`
	Title       string       `json:"title,omitempty"`
	QueueItemID string       `json:"queueItemId,omitempty"`
	ToIndex     int          `json:"toIndex,omitempty"`
	Action      string       `json:"action,omitempty"`
	Time        float64      `json:"time,omitempty"`
	StartTime   float64      `json:"startTime,omitempty"`
	Seq         uint64       `json:"seq,omitempty"`
	UpdatedAt   int64        `json:"updatedAt,omitempty"`
	ClientTime  int64        `json:"clientTime,omitempty"`
	Text        string       `json:"text,omitempty"`
	ReplyToID   string       `json:"replyToId,omitempty"`
	MessageID   string       `json:"messageId,omitempty"`
	Emoji       string       `json:"emoji,omitempty"`
	Typing      bool         `json:"typing,omitempty"`
	Buffering   bool         `json:"buffering,omitempty"`
	ChatOpen    *bool        `json:"chatOpen,omitempty"`
}

type OutgoingMessage struct {
	Type       string              `json:"type"`
	Room       *RoomSnapshot       `json:"room,omitempty"`
	Users      []UserProfile       `json:"users,omitempty"`
	SenderID   string              `json:"senderId,omitempty"`
	Provider   string              `json:"provider,omitempty"`
	VideoID    string              `json:"videoId,omitempty"`
	EmbedURL   string              `json:"embedUrl,omitempty"`
	SourceURL  string              `json:"sourceUrl,omitempty"`
	Action     string              `json:"action,omitempty"`
	Time       float64             `json:"time,omitempty"`
	StartTime  float64             `json:"startTime,omitempty"`
	UpdatedAt  int64               `json:"updatedAt,omitempty"`
	ServerTime int64               `json:"serverTime,omitempty"`
	ClientTime int64               `json:"clientTime,omitempty"`
	Seq        uint64              `json:"seq,omitempty"`
	Message    *ChatMessage        `json:"message,omitempty"`
	MessageID  string              `json:"messageId,omitempty"`
	Text       string              `json:"text,omitempty"`
	EditedAt   int64               `json:"editedAt,omitempty"`
	Reactions  map[string][]string `json:"reactions,omitempty"`
	Queue      []QueueItem         `json:"queue,omitempty"`
	Emoji      string              `json:"emoji,omitempty"`
	Typing     *bool               `json:"typing,omitempty"`
	Buffering  *bool               `json:"buffering,omitempty"`
	ChatOpen   *bool               `json:"chatOpen,omitempty"`
}

func (m OutgoingMessage) MarshalJSON() ([]byte, error) {
	type Alias OutgoingMessage
	if m.Type == "chat_reaction" {
		reactions := m.Reactions
		if reactions == nil {
			reactions = map[string][]string{}
		}
		return json.Marshal(struct {
			Alias
			Reactions map[string][]string `json:"reactions"`
		}{
			Alias:     Alias(m),
			Reactions: reactions,
		})
	}
	if m.Type == "chat_pin" {
		return json.Marshal(struct {
			Alias
			MessageID string `json:"messageId"`
		}{
			Alias:     Alias(m),
			MessageID: m.MessageID,
		})
	}
	return json.Marshal(Alias(m))
}

type tokenBucket struct {
	mu     sync.Mutex
	tokens float64
	burst  float64
	rate   float64
	last   time.Time
}

func newTokenBucket(burst, ratePerSec float64) *tokenBucket {
	return &tokenBucket{
		tokens: burst,
		burst:  burst,
		rate:   ratePerSec,
		last:   time.Now(),
	}
}

func (tb *tokenBucket) allow(now time.Time) bool {
	if tb == nil {
		return true
	}
	tb.mu.Lock()
	defer tb.mu.Unlock()
	elapsed := now.Sub(tb.last).Seconds()
	if elapsed > 0 {
		tb.tokens += elapsed * tb.rate
		if tb.tokens > tb.burst {
			tb.tokens = tb.burst
		}
		tb.last = now
	}
	if tb.tokens < 1.0 {
		return false
	}
	tb.tokens -= 1.0
	return true
}

type Client struct {
	hub             *Hub
	conn            *websocket.Conn
	send            chan []byte
	user            UserProfile
	limiter         *tokenBucket
	reactionLimiter *tokenBucket
}

type HubConfig struct {
	MaxClients         int
	RateLimitBurst     float64
	RateLimitPerSec    float64
	ReactionRateBurst  float64
	ReactionRatePerSec float64
}

type Hub struct {
	mu                 sync.RWMutex
	clients            map[*Client]struct{}
	maxClients         int
	rateBurst          float64
	ratePerSec         float64
	reactionBurst      float64
	reactionPerSec     float64
	provider           string
	videoID            string
	embedURL           string
	sourceURL          string
	playing            bool
	timeSec            float64
	updatedAt          int64
	seq                uint64
	mediaSeq           uint64
	lastMutator        *Client
	lastMutatorBaseSeq uint64
	messages           []ChatMessage
	queue              []QueueItem
	pinnedMessageID    string
}

func NewHub() *Hub {
	return NewHubWithConfig(HubConfig{})
}

func NewHubWithConfig(cfg HubConfig) *Hub {
	maxClients := cfg.MaxClients
	if maxClients <= 0 {
		maxClients = defaultMaxClients
	}
	burst := cfg.RateLimitBurst
	if burst <= 0 {
		burst = defaultWSRateBurst
	}
	rate := cfg.RateLimitPerSec
	if rate <= 0 {
		rate = defaultWSRatePerSec
	}
	reactionBurst := cfg.ReactionRateBurst
	if reactionBurst <= 0 {
		reactionBurst = defaultReactionRateBurst
	}
	reactionRate := cfg.ReactionRatePerSec
	if reactionRate <= 0 {
		reactionRate = defaultReactionRatePerSec
	}
	return &Hub{
		clients:        make(map[*Client]struct{}),
		maxClients:     maxClients,
		rateBurst:      burst,
		ratePerSec:     rate,
		reactionBurst:  reactionBurst,
		reactionPerSec: reactionRate,
		messages:       make([]ChatMessage, 0, 32),
		queue:          make([]QueueItem, 0, 16),
	}
}

func (h *Hub) ClientCount() int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.clients)
}

func (h *Hub) HasCapacity() bool {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return h.maxClients <= 0 || len(h.clients) < h.maxClients
}

func (h *Hub) Register(c *Client) bool {
	h.mu.Lock()
	if h.maxClients > 0 && len(h.clients) >= h.maxClients {
		h.mu.Unlock()
		return false
	}
	if c.limiter == nil && h.rateBurst > 0 && h.ratePerSec > 0 {
		c.limiter = newTokenBucket(h.rateBurst, h.ratePerSec)
	}
	if c.reactionLimiter == nil && h.reactionBurst > 0 && h.reactionPerSec > 0 {
		c.reactionLimiter = newTokenBucket(h.reactionBurst, h.reactionPerSec)
	}
	h.clients[c] = struct{}{}
	count := len(h.clients)
	h.mu.Unlock()
	log.Printf("ws register: clients=%d", count)
	return true
}

func (h *Hub) unregisterClient(c *Client, broadcastUsers bool) bool {
	h.mu.Lock()
	_, ok := h.clients[c]
	userID := c.user.ID
	autoPaused := false
	remaining := len(h.clients)
	if ok {
		delete(h.clients, c)
		close(c.send)
		if h.lastMutator == c {
			h.lastMutator = nil
		}
		remaining = len(h.clients)
		if remaining == 0 && h.playing {
			now := h.nextTimestampLocked()
			if h.updatedAt > 0 {
				elapsed := float64(now-h.updatedAt) / 1000.0
				if elapsed > 0 {
					h.timeSec = sanitizeMediaTime(h.timeSec + elapsed)
				}
			}
			h.playing = false
			h.updatedAt = now
			autoPaused = true
		}
	}
	users := h.collectUsersLocked()
	h.mu.Unlock()

	if ok {
		log.Printf("ws unregister: user=%s clients=%d autopaused=%v", userID, remaining, autoPaused)
		if broadcastUsers {
			h.broadcast(OutgoingMessage{Type: "users", Users: users}, nil)
		}
	}
	return ok
}

func (h *Hub) Unregister(c *Client) {
	h.unregisterClient(c, true)
}

func (h *Hub) CloseAll() {
	h.mu.Lock()
	clients := make([]*Client, 0, len(h.clients))
	for c := range h.clients {
		clients = append(clients, c)
		delete(h.clients, c)
		close(c.send)
	}
	h.lastMutator = nil
	h.mu.Unlock()

	for _, c := range clients {
		if c.conn != nil {
			_ = c.conn.WriteControl(
				websocket.CloseMessage,
				websocket.FormatCloseMessage(websocket.CloseGoingAway, "server shutting down"),
				time.Now().Add(time.Second),
			)
			_ = c.conn.Close()
		}
	}
}

func (h *Hub) clientUserID(c *Client) string {
	h.mu.RLock()
	id := c.user.ID
	h.mu.RUnlock()
	return id
}

func (h *Hub) evictSlowClient(c *Client) {
	log.Printf("ws evict slow client: user=%s", h.clientUserID(c))
	h.Unregister(c)
	if c.conn != nil {
		_ = c.conn.Close()
	}
}

func (h *Hub) HandleMessage(c *Client, raw []byte) {
	if c.limiter != nil && !c.limiter.allow(time.Now()) {
		log.Printf("ws rate limit drop: user=%s", h.clientUserID(c))
		return
	}

	var msg IncomingMessage
	if err := json.Unmarshal(raw, &msg); err != nil {
		log.Printf("ws unmarshal error: user=%s err=%v", h.clientUserID(c), err)
		return
	}

	switch msg.Type {
	case "ping":
		now := time.Now().UnixMilli()
		h.sendTo(c, OutgoingMessage{
			Type:       "pong",
			ServerTime: now,
			ClientTime: msg.ClientTime,
		})
	case "hello", "profile_update":
		h.handleProfile(c, msg.User, msg.ChatOpen, msg.Type == "hello")
	case "video_load":
		h.handleVideoLoad(c, msg)
	case "video_clear":
		h.handleVideoClear(c)
	case "playback":
		h.handlePlayback(c, msg.Action, msg.Time, msg.Seq)
	case "chat_send":
		h.handleChatSend(c, msg.Text, msg.ReplyToID)
	case "chat_edit":
		h.handleChatEdit(c, msg.MessageID, msg.Text)
	case "chat_delete":
		h.handleChatDelete(c, msg.MessageID)
	case "chat_pin":
		h.handleChatPin(c, msg.MessageID)
	case "chat_typing":
		h.handleChatTyping(c, msg.Typing)
	case "chat_state":
		h.handleChatState(c, msg.ChatOpen)
	case "chat_read":
		h.handleChatRead(c, msg.MessageID)
	case "chat_react":
		h.handleChatReact(c, msg.MessageID, msg.Emoji)
	case "queue_add":
		h.handleQueueAdd(c, msg)
	case "queue_remove":
		h.handleQueueRemove(c, msg.QueueItemID)
	case "queue_move":
		h.handleQueueMove(c, msg.QueueItemID, msg.ToIndex)
	case "queue_play_next":
		h.handleQueuePlayNext(c, msg)
	case "video_reaction":
		h.handleVideoReaction(c, msg.Emoji)
	case "buffering":
		h.handleBuffering(c, msg.Buffering)
	}
}

func (h *Hub) handleProfile(c *Client, u *UserProfile, topLevelChatOpen *bool, sendSnapshot bool) {
	h.mu.Lock()
	if u != nil {
		if sendSnapshot {
			if id := truncateRunes(strings.TrimSpace(u.ID), 64); id != "" {
				taken := false
				for other := range h.clients {
					if other != c && other.user.ID == id {
						taken = true
						break
					}
				}
				if !taken {
					c.user.ID = id
				}
			}
		}
		if name := strings.TrimSpace(u.Name); name != "" {
			c.user.Name = truncateRunes(name, 40)
		}
		if len(u.Avatar) <= maxAvatarBytes {
			av := strings.TrimSpace(u.Avatar)
			lowerAv := strings.ToLower(av)
			if !strings.HasPrefix(lowerAv, "javascript:") && !strings.HasPrefix(lowerAv, "vbscript:") {
				c.user.Avatar = av
			}
		}
		if u.ChatOpen != nil {
			val := *u.ChatOpen
			c.user.ChatOpen = &val
		}
	}
	if topLevelChatOpen != nil {
		val := *topLevelChatOpen
		c.user.ChatOpen = &val
	}
	if c.user.ID == "" {
		c.user.ID = randomID(8)
	}
	if c.user.Name == "" {
		c.user.Name = "guest"
	}

	users := h.collectUsersLocked()
	var snap *RoomSnapshot
	if sendSnapshot {
		s := h.snapshotLocked(users)
		snap = &s
	}
	h.mu.Unlock()

	if snap != nil {
		h.sendTo(c, OutgoingMessage{Type: "state", Room: snap})
	}
	h.broadcast(OutgoingMessage{Type: "users", Users: users}, nil)
}

func parseMediaInput(msg IncomingMessage) (provider, videoID, embedURL, sourceURL string, ok bool) {
	provider = strings.ToLower(strings.TrimSpace(msg.Provider))

	switch provider {
	case "vk":
		candidate := strings.TrimSpace(msg.EmbedURL)
		if isValidVKEmbedURL(candidate) {
			oid, id, hash, _ := parseVKURL(candidate)
			videoID = oid + "_" + id
			embedURL = buildVKEmbedURL(oid, id, hash)
			sourceURL = strings.TrimSpace(msg.SourceURL)
			if sourceURL == "" {
				sourceURL = "https://vkvideo.ru/video" + videoID
			}
			return provider, videoID, embedURL, sourceURL, true
		} else if oid, id, hash, parsed := parseVKURL(msg.URL); parsed {
			videoID = oid + "_" + id
			embedURL = buildVKEmbedURL(oid, id, hash)
			sourceURL = "https://vkvideo.ru/video" + videoID
			return provider, videoID, embedURL, sourceURL, true
		} else if oid, id, hash, parsed := parseVKURL(msg.SourceURL); parsed {
			videoID = oid + "_" + id
			embedURL = buildVKEmbedURL(oid, id, hash)
			sourceURL = "https://vkvideo.ru/video" + videoID
			return provider, videoID, embedURL, sourceURL, true
		}
		return "", "", "", "", false

	case "direct":
		raw := strings.TrimSpace(msg.EmbedURL)
		if raw == "" {
			raw = strings.TrimSpace(msg.URL)
		}
		if raw == "" {
			raw = strings.TrimSpace(msg.SourceURL)
		}
		if !isDirectMediaURL(raw) {
			return "", "", "", "", false
		}
		return provider, raw, raw, raw, true

	default:
		provider = "youtube"
		id := extractYouTubeID(msg.VideoID)
		if id == "" {
			id = extractYouTubeID(msg.URL)
		}
		if id == "" {
			id = extractYouTubeID(msg.SourceURL)
		}
		if id == "" {
			return "", "", "", "", false
		}
		return provider, id, "", "https://youtu.be/" + id, true
	}
}

func (h *Hub) handleVideoLoad(c *Client, msg IncomingMessage) {
	provider, videoID, embedURL, sourceURL, ok := parseMediaInput(msg)
	if !ok {
		return
	}

	startTime := sanitizeMediaTime(msg.StartTime)
	if startTime == 0 && msg.Time > 0 {
		startTime = sanitizeMediaTime(msg.Time)
	}

	h.mu.Lock()
	now := h.nextTimestampLocked()
	h.provider = provider
	h.videoID = videoID
	h.embedURL = embedURL
	h.sourceURL = sourceURL
	h.playing = false
	h.timeSec = startTime
	h.updatedAt = now
	if c != h.lastMutator {
		h.lastMutator = c
		h.lastMutatorBaseSeq = h.seq
	}
	h.seq++
	h.mediaSeq = h.seq
	seq := h.seq
	senderID := c.user.ID
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:       "video_load",
		SenderID:   senderID,
		Provider:   provider,
		VideoID:    videoID,
		EmbedURL:   embedURL,
		SourceURL:  sourceURL,
		Time:       startTime,
		StartTime:  startTime,
		UpdatedAt:  now,
		ServerTime: now,
		Seq:        seq,
	}, c)
}

func (h *Hub) handleVideoClear(c *Client) {
	h.mu.Lock()
	now := h.nextTimestampLocked()
	h.provider = ""
	h.videoID = ""
	h.embedURL = ""
	h.sourceURL = ""
	h.playing = false
	h.timeSec = 0
	h.updatedAt = now
	if c != h.lastMutator {
		h.lastMutator = c
		h.lastMutatorBaseSeq = h.seq
	}
	h.seq++
	h.mediaSeq = h.seq
	seq := h.seq
	senderID := c.user.ID
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:       "video_clear",
		SenderID:   senderID,
		UpdatedAt:  now,
		ServerTime: now,
		Seq:        seq,
	}, c)
}

func (h *Hub) handlePlayback(c *Client, action string, timeSec float64, clientSeq uint64) {
	if action != "play" && action != "pause" && action != "seek" {
		return
	}
	timeSec = sanitizeMediaTime(timeSec)

	h.mu.Lock()
	hasMedia := h.videoID != "" || h.embedURL != "" || h.sourceURL != ""
	if !hasMedia {
		h.mu.Unlock()
		return
	}
	stale := (c != h.lastMutator && clientSeq < h.seq) ||
		(c == h.lastMutator && clientSeq < h.lastMutatorBaseSeq)
	if stale {
		now := time.Now().UnixMilli()
		curTime := h.timeSec
		if h.playing && h.updatedAt > 0 {
			if elapsed := float64(now-h.updatedAt) / 1000.0; elapsed > 0 {
				curTime += elapsed
			}
		}
		curTime = sanitizeMediaTime(curTime)
		curAction := "pause"
		if h.playing {
			curAction = "play"
		}
		seq := h.seq
		h.mu.Unlock()
		h.sendTo(c, OutgoingMessage{
			Type:       "playback",
			Action:     curAction,
			Time:       curTime,
			UpdatedAt:  now,
			ServerTime: now,
			Seq:        seq,
		})
		return
	}
	now := h.nextTimestampLocked()
	switch action {
	case "play":
		h.playing = true
	case "pause":
		h.playing = false
	}
	h.timeSec = timeSec
	h.updatedAt = now
	if c != h.lastMutator {
		h.lastMutator = c
		h.lastMutatorBaseSeq = h.seq
	}
	h.seq++
	seq := h.seq
	senderID := c.user.ID
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:       "playback",
		SenderID:   senderID,
		Action:     action,
		Time:       timeSec,
		UpdatedAt:  now,
		ServerTime: now,
		Seq:        seq,
	}, c)
}

func (h *Hub) nextTimestampLocked() int64 {
	now := time.Now().UnixMilli()
	if now < h.updatedAt {
		return h.updatedAt
	}
	return now
}

func sanitizeMediaTime(t float64) float64 {
	if math.IsNaN(t) || math.IsInf(t, 0) || t < 0 {
		return 0
	}
	if t > maxMediaTimeSec {
		return maxMediaTimeSec
	}
	return t
}

func compactUserProfile(u UserProfile) UserProfile {
	av := u.Avatar
	if len(av) > maxEmbeddedAvatarBytes || strings.HasPrefix(strings.ToLower(av), "data:") {
		av = ""
	}
	return UserProfile{
		ID:     u.ID,
		Name:   u.Name,
		Avatar: av,
	}
}

func (h *Hub) handleChatSend(c *Client, text, replyToID string) {
	cleaned := strings.TrimSpace(text)
	if cleaned == "" {
		return
	}
	cleaned = truncateRunes(cleaned, maxMessageRunes)
	replyToID = strings.TrimSpace(replyToID)

	h.mu.Lock()
	var replyPreview *ChatReplyPreview
	if replyToID != "" {
		for i := len(h.messages) - 1; i >= 0; i-- {
			if h.messages[i].ID == replyToID {
				replyPreview = &ChatReplyPreview{
					ID:     h.messages[i].ID,
					Author: h.messages[i].User.Name,
					Text:   truncateRunes(h.messages[i].Text, maxReplyPreviewRunes),
				}
				break
			}
		}
	}
	msg := ChatMessage{
		ID:        randomID(10),
		User:      compactUserProfile(c.user),
		Text:      cleaned,
		Timestamp: time.Now().UnixMilli(),
		Reactions: map[string][]string{},
		ReplyTo:   replyPreview,
	}
	h.messages = append(h.messages, msg)
	unpinnedEvicted := false
	if len(h.messages) > maxChatHistory {
		trimmed := make([]ChatMessage, maxChatHistory)
		copy(trimmed, h.messages[len(h.messages)-maxChatHistory:])
		h.messages = trimmed
		if h.pinnedMessageID != "" {
			stillPresent := false
			for i := range h.messages {
				if h.messages[i].ID == h.pinnedMessageID {
					stillPresent = true
					break
				}
			}
			if !stillPresent {
				h.pinnedMessageID = ""
				unpinnedEvicted = true
			}
		}
	}
	outMsg := msg
	outMsg.Reactions = map[string][]string{}
	if msg.ReplyTo != nil {
		r := *msg.ReplyTo
		outMsg.ReplyTo = &r
	}
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:    "chat_message",
		Message: &outMsg,
	}, nil)
	if unpinnedEvicted {
		h.broadcast(OutgoingMessage{
			Type:      "chat_pin",
			MessageID: "",
		}, nil)
	}
}

func (h *Hub) handleChatEdit(c *Client, messageID, text string) {
	messageID = strings.TrimSpace(messageID)
	cleaned := truncateRunes(strings.TrimSpace(text), maxMessageRunes)
	if messageID == "" || cleaned == "" {
		return
	}

	h.mu.Lock()
	var editedAt int64
	found := false
	for i := range h.messages {
		if h.messages[i].ID == messageID {
			if h.messages[i].User.ID != c.user.ID {
				h.mu.Unlock()
				return
			}
			editedAt = time.Now().UnixMilli()
			h.messages[i].Text = cleaned
			h.messages[i].EditedAt = editedAt
			found = true
			break
		}
	}
	if !found {
		h.mu.Unlock()
		return
	}
	previewText := truncateRunes(cleaned, maxReplyPreviewRunes)
	for j := range h.messages {
		if h.messages[j].ReplyTo != nil && h.messages[j].ReplyTo.ID == messageID {
			updatedReply := *h.messages[j].ReplyTo
			updatedReply.Text = previewText
			h.messages[j].ReplyTo = &updatedReply
		}
	}
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:      "chat_edit",
		MessageID: messageID,
		Text:      cleaned,
		EditedAt:  editedAt,
	}, nil)
}

func (h *Hub) handleChatRead(c *Client, messageID string) {
	messageID = strings.TrimSpace(messageID)
	if messageID == "" {
		return
	}

	h.mu.Lock()
	readerID := c.user.ID
	if readerID == "" {
		h.mu.Unlock()
		return
	}
	targetIdx := -1
	for i := len(h.messages) - 1; i >= 0; i-- {
		if h.messages[i].ID == messageID {
			targetIdx = i
			break
		}
	}
	if targetIdx < 0 {
		h.mu.Unlock()
		return
	}
	changed := false
	for i := 0; i <= targetIdx; i++ {
		if h.messages[i].User.ID == readerID {
			continue
		}
		if !slices.Contains(h.messages[i].ReadBy, readerID) {
			h.messages[i].ReadBy = append(h.messages[i].ReadBy, readerID)
			changed = true
		}
	}
	h.mu.Unlock()

	if changed {
		h.broadcast(OutgoingMessage{
			Type:      "chat_read",
			SenderID:  readerID,
			MessageID: messageID,
		}, nil)
	}
}

func (h *Hub) handleChatReact(c *Client, messageID, emoji string) {
	emoji = strings.TrimSpace(emoji)
	if messageID == "" || emoji == "" || len(emoji) > 32 {
		return
	}

	h.mu.Lock()
	var updated map[string][]string
	for i := range h.messages {
		if h.messages[i].ID == messageID {
			if h.messages[i].Reactions == nil {
				h.messages[i].Reactions = map[string][]string{}
			}
			users := h.messages[i].Reactions[emoji]
			if idx := slices.Index(users, c.user.ID); idx >= 0 {
				users = slices.Delete(users, idx, idx+1)
				if len(users) == 0 {
					delete(h.messages[i].Reactions, emoji)
				} else {
					h.messages[i].Reactions[emoji] = users
				}
				updated = cloneReactions(h.messages[i].Reactions)
			} else {
				userCount := 0
				for _, reactedUsers := range h.messages[i].Reactions {
					if slices.Contains(reactedUsers, c.user.ID) {
						userCount++
					}
				}
				if userCount < maxReactionsPerUser {
					h.messages[i].Reactions[emoji] = append(users, c.user.ID)
					updated = cloneReactions(h.messages[i].Reactions)
				}
			}
			break
		}
	}
	h.mu.Unlock()

	if updated != nil {
		h.broadcast(OutgoingMessage{
			Type:      "chat_reaction",
			MessageID: messageID,
			Reactions: updated,
		}, nil)
	}
}

func (h *Hub) handleChatDelete(c *Client, messageID string) {
	messageID = strings.TrimSpace(messageID)
	if messageID == "" {
		return
	}

	h.mu.Lock()
	idx := -1
	for i := range h.messages {
		if h.messages[i].ID == messageID {
			if h.messages[i].User.ID != c.user.ID {
				h.mu.Unlock()
				return
			}
			idx = i
			break
		}
	}
	if idx < 0 {
		h.mu.Unlock()
		return
	}
	h.messages = slices.Delete(h.messages, idx, idx+1)
	senderID := c.user.ID
	unpinned := false
	if h.pinnedMessageID == messageID {
		h.pinnedMessageID = ""
		unpinned = true
	}
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:      "chat_delete",
		MessageID: messageID,
	}, nil)
	if unpinned {
		h.broadcast(OutgoingMessage{
			Type:      "chat_pin",
			MessageID: "",
			SenderID:  senderID,
		}, nil)
	}
}

func (h *Hub) handleChatPin(c *Client, messageID string) {
	messageID = strings.TrimSpace(messageID)

	h.mu.Lock()
	if messageID != "" {
		exists := false
		for i := range h.messages {
			if h.messages[i].ID == messageID {
				exists = true
				break
			}
		}
		if !exists {
			h.mu.Unlock()
			return
		}
	}
	if h.pinnedMessageID == messageID {
		h.mu.Unlock()
		return
	}
	h.pinnedMessageID = messageID
	senderID := c.user.ID
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:      "chat_pin",
		MessageID: messageID,
		SenderID:  senderID,
	}, nil)
}

func (h *Hub) handleChatTyping(c *Client, typing bool) {
	h.mu.RLock()
	senderID := c.user.ID
	h.mu.RUnlock()
	if senderID == "" {
		return
	}
	val := typing
	h.broadcast(OutgoingMessage{
		Type:     "chat_typing",
		SenderID: senderID,
		Typing:   &val,
	}, c)
}

func (h *Hub) handleChatState(c *Client, chatOpen *bool) {
	if chatOpen == nil {
		return
	}
	val := *chatOpen
	h.mu.Lock()
	senderID := c.user.ID
	if senderID == "" {
		h.mu.Unlock()
		return
	}
	c.user.ChatOpen = &val
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:     "chat_state",
		SenderID: senderID,
		ChatOpen: &val,
	}, c)
}

func (h *Hub) handleBuffering(c *Client, buffering bool) {
	h.mu.RLock()
	senderID := c.user.ID
	h.mu.RUnlock()
	if senderID == "" {
		return
	}
	val := buffering
	h.broadcast(OutgoingMessage{
		Type:      "buffering",
		SenderID:  senderID,
		Buffering: &val,
	}, c)
}

func (h *Hub) handleQueueAdd(c *Client, msg IncomingMessage) {
	provider, videoID, embedURL, sourceURL, ok := parseMediaInput(msg)
	if !ok {
		return
	}
	title := truncateRunes(strings.TrimSpace(msg.Title), maxQueueTitleRunes)

	h.mu.Lock()
	if len(h.queue) >= maxQueueItems {
		h.mu.Unlock()
		return
	}
	item := QueueItem{
		ID:        randomID(6),
		Provider:  provider,
		VideoID:   videoID,
		EmbedURL:  embedURL,
		SourceURL: sourceURL,
		Title:     title,
		AddedBy:   compactUserProfile(c.user),
		AddedAt:   time.Now().UnixMilli(),
	}
	h.queue = append(h.queue, item)
	cloned := append([]QueueItem(nil), h.queue...)
	senderID := c.user.ID
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:     "queue_state",
		SenderID: senderID,
		Queue:    cloned,
	}, nil)
}

func (h *Hub) handleQueueRemove(c *Client, itemID string) {
	id := strings.TrimSpace(itemID)
	if id == "" {
		return
	}

	h.mu.Lock()
	idx := -1
	for i := range h.queue {
		if h.queue[i].ID == id {
			idx = i
			break
		}
	}
	if idx < 0 {
		h.mu.Unlock()
		return
	}
	h.queue = slices.Delete(h.queue, idx, idx+1)
	cloned := make([]QueueItem, len(h.queue))
	copy(cloned, h.queue)
	senderID := c.user.ID
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:     "queue_state",
		SenderID: senderID,
		Queue:    cloned,
	}, nil)
}

func (h *Hub) handleQueueMove(c *Client, itemID string, toIndex int) {
	id := strings.TrimSpace(itemID)
	if id == "" {
		return
	}

	h.mu.Lock()
	idx := -1
	for i := range h.queue {
		if h.queue[i].ID == id {
			idx = i
			break
		}
	}
	if idx < 0 || len(h.queue) < 2 {
		h.mu.Unlock()
		return
	}
	if toIndex < 0 {
		toIndex = 0
	}
	if toIndex >= len(h.queue) {
		toIndex = len(h.queue) - 1
	}
	if idx == toIndex {
		h.mu.Unlock()
		return
	}
	item := h.queue[idx]
	h.queue = slices.Delete(h.queue, idx, idx+1)
	h.queue = slices.Insert(h.queue, toIndex, item)
	cloned := make([]QueueItem, len(h.queue))
	copy(cloned, h.queue)
	senderID := c.user.ID
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:     "queue_state",
		SenderID: senderID,
		Queue:    cloned,
	}, nil)
}

func (h *Hub) handleQueuePlayNext(c *Client, msg IncomingMessage) {
	targetID := strings.TrimSpace(msg.QueueItemID)
	expectedVideoID := strings.TrimSpace(msg.VideoID)

	h.mu.Lock()
	if len(h.queue) == 0 {
		h.mu.Unlock()
		return
	}
	// Guard against duplicate auto-advance triggers from multiple clients on media ended.
	if targetID == "" {
		if expectedVideoID != "" && expectedVideoID != h.videoID {
			h.mu.Unlock()
			return
		}
		if msg.Seq > 0 {
			if c != h.lastMutator && msg.Seq < h.mediaSeq {
				h.mu.Unlock()
				return
			}
			if c == h.lastMutator && msg.Seq < h.lastMutatorBaseSeq {
				h.mu.Unlock()
				return
			}
		}
	}

	idx := 0
	if targetID != "" {
		idx = -1
		for i := range h.queue {
			if h.queue[i].ID == targetID {
				idx = i
				break
			}
		}
		if idx < 0 {
			h.mu.Unlock()
			return
		}
	}

	next := h.queue[idx]
	h.queue = slices.Delete(h.queue, idx, idx+1)
	cloned := make([]QueueItem, len(h.queue))
	copy(cloned, h.queue)

	now := h.nextTimestampLocked()
	h.provider = next.Provider
	h.videoID = next.VideoID
	h.embedURL = next.EmbedURL
	h.sourceURL = next.SourceURL
	h.playing = true
	h.timeSec = 0
	h.updatedAt = now
	h.lastMutator = c
	h.lastMutatorBaseSeq = h.seq
	h.seq++
	h.mediaSeq = h.seq
	seq := h.seq
	senderID := c.user.ID
	h.mu.Unlock()

	h.broadcast(OutgoingMessage{
		Type:       "video_load",
		SenderID:   senderID,
		Provider:   next.Provider,
		VideoID:    next.VideoID,
		EmbedURL:   next.EmbedURL,
		SourceURL:  next.SourceURL,
		Action:     "play",
		Time:       0,
		StartTime:  0,
		UpdatedAt:  now,
		ServerTime: now,
		Seq:        seq,
	}, nil)

	h.broadcast(OutgoingMessage{
		Type:     "queue_state",
		SenderID: senderID,
		Queue:    cloned,
	}, nil)
}

func (h *Hub) handleVideoReaction(c *Client, rawEmoji string) {
	if c.reactionLimiter != nil && !c.reactionLimiter.allow(time.Now()) {
		return
	}
	emoji := strings.TrimSpace(rawEmoji)
	if emoji == "" || len(emoji) > 32 || len([]rune(emoji)) > 8 {
		return
	}
	h.mu.RLock()
	senderID := c.user.ID
	h.mu.RUnlock()

	h.broadcast(OutgoingMessage{
		Type:       "video_reaction",
		SenderID:   senderID,
		Emoji:      emoji,
		ServerTime: time.Now().UnixMilli(),
	}, c)
}

func (h *Hub) snapshotLocked(users []UserProfile) RoomSnapshot {
	now := time.Now().UnixMilli()
	curTime := h.timeSec
	if h.playing && h.updatedAt > 0 {
		elapsed := float64(now-h.updatedAt) / 1000.0
		if elapsed > 0 {
			curTime += elapsed
		}
	}
	curTime = sanitizeMediaTime(curTime)

	msgs := make([]ChatMessage, len(h.messages))
	for i, m := range h.messages {
		m.Reactions = cloneReactions(m.Reactions)
		if m.ReplyTo != nil {
			r := *m.ReplyTo
			m.ReplyTo = &r
		}
		if len(m.ReadBy) > 0 {
			rb := make([]string, len(m.ReadBy))
			copy(rb, m.ReadBy)
			m.ReadBy = rb
		}
		msgs[i] = m
	}

	var queueCopy []QueueItem
	if len(h.queue) > 0 {
		queueCopy = make([]QueueItem, len(h.queue))
		copy(queueCopy, h.queue)
	}

	return RoomSnapshot{
		Provider:        h.provider,
		VideoID:         h.videoID,
		EmbedURL:        h.embedURL,
		SourceURL:       h.sourceURL,
		Playing:         h.playing,
		Time:            curTime,
		UpdatedAt:       now,
		ServerTime:      now,
		Seq:             h.seq,
		Users:           users,
		Messages:        msgs,
		Queue:           queueCopy,
		PinnedMessageID: h.pinnedMessageID,
	}
}

func (h *Hub) collectUsersLocked() []UserProfile {
	seen := make(map[string]struct{}, len(h.clients))
	users := make([]UserProfile, 0, len(h.clients))
	for c := range h.clients {
		if c.user.ID == "" {
			continue
		}
		if _, dup := seen[c.user.ID]; dup {
			continue
		}
		seen[c.user.ID] = struct{}{}
		users = append(users, c.user)
	}
	return users
}

func (h *Hub) sendTo(c *Client, out OutgoingMessage) {
	data, err := json.Marshal(out)
	if err != nil {
		return
	}
	evict := false
	h.mu.RLock()
	if _, ok := h.clients[c]; ok {
		select {
		case c.send <- data:
		default:
			evict = true
		}
	}
	h.mu.RUnlock()
	if evict {
		h.evictSlowClient(c)
	}
}

func (h *Hub) broadcast(out OutgoingMessage, exclude *Client) {
	data, err := json.Marshal(out)
	if err != nil {
		return
	}
	var slow []*Client
	h.mu.RLock()
	for c := range h.clients {
		if c == exclude {
			continue
		}
		select {
		case c.send <- data:
		default:
			slow = append(slow, c)
		}
	}
	h.mu.RUnlock()

	if len(slow) > 0 {
		evictedAny := false
		for _, c := range slow {
			if h.unregisterClient(c, false) {
				evictedAny = true
			}
			if c.conn != nil {
				_ = c.conn.Close()
			}
		}
		if evictedAny {
			h.mu.RLock()
			users := h.collectUsersLocked()
			h.mu.RUnlock()
			h.broadcast(OutgoingMessage{Type: "users", Users: users}, nil)
		}
	}
}

func (c *Client) readPump() {
	defer func() {
		c.hub.Unregister(c)
		_ = c.conn.Close()
	}()

	c.conn.SetReadLimit(maxReadBytes)
	_ = c.conn.SetReadDeadline(time.Now().Add(pongWait))
	c.conn.SetPongHandler(func(string) error {
		_ = c.conn.SetReadDeadline(time.Now().Add(pongWait))
		return nil
	})

	for {
		_, data, err := c.conn.ReadMessage()
		if err != nil {
			if websocket.IsUnexpectedCloseError(err, websocket.CloseGoingAway, websocket.CloseAbnormalClosure, websocket.CloseNormalClosure) {
				log.Printf("ws read error: %v", err)
			}
			break
		}
		c.hub.HandleMessage(c, data)
	}
}

func (c *Client) writePump() {
	ticker := time.NewTicker(pingPeriod)
	defer func() {
		ticker.Stop()
		_ = c.conn.Close()
	}()

	for {
		select {
		case msg, ok := <-c.send:
			_ = c.conn.SetWriteDeadline(time.Now().Add(writeWait))
			if !ok {
				_ = c.conn.WriteMessage(websocket.CloseMessage, []byte{})
				return
			}
			if err := c.conn.WriteMessage(websocket.TextMessage, msg); err != nil {
				log.Printf("ws write error: user=%s err=%v", c.hub.clientUserID(c), err)
				return
			}
		case <-ticker.C:
			_ = c.conn.SetWriteDeadline(time.Now().Add(writeWait))
			if err := c.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				log.Printf("ws ping write error: user=%s err=%v", c.hub.clientUserID(c), err)
				return
			}
		}
	}
}

func extractYouTubeID(input string) string {
	s := strings.TrimSpace(input)
	if s == "" {
		return ""
	}
	if ytIDRegex.MatchString(s) {
		return s
	}
	if !strings.Contains(s, "://") {
		s = "https://" + s
	}
	u, err := url.Parse(s)
	if err != nil {
		return ""
	}
	host := strings.ToLower(u.Hostname())
	host = strings.TrimPrefix(host, "www.")
	host = strings.TrimPrefix(host, "m.")

	if host == "youtu.be" {
		seg := strings.Trim(u.Path, "/")
		if parts := strings.Split(seg, "/"); len(parts) > 0 && ytIDRegex.MatchString(parts[0]) {
			return parts[0]
		}
	}
	if host == "youtube.com" || host == "music.youtube.com" || host == "youtube-nocookie.com" {
		if v := u.Query().Get("v"); ytIDRegex.MatchString(v) {
			return v
		}
		parts := strings.Split(strings.Trim(u.Path, "/"), "/")
		if len(parts) >= 2 && (parts[0] == "embed" || parts[0] == "shorts" || parts[0] == "live" || parts[0] == "v") {
			if ytIDRegex.MatchString(parts[1]) {
				return parts[1]
			}
		}
	}
	return ""
}

func cloneReactions(src map[string][]string) map[string][]string {
	dst := make(map[string][]string, len(src))
	for k, v := range src {
		cp := make([]string, len(v))
		copy(cp, v)
		dst[k] = cp
	}
	return dst
}

func truncateRunes(s string, max int) string {
	r := []rune(s)
	if len(r) <= max {
		return s
	}
	return string(r[:max])
}

func randomID(nBytes int) string {
	b := make([]byte, nBytes)
	if _, err := rand.Read(b); err != nil {
		return hex.EncodeToString([]byte(time.Now().Format("150405.000")))
	}
	return hex.EncodeToString(b)
}
