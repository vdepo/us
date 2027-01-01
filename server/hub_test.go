package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

func dialTestWS(t *testing.T, baseURL, query string) *websocket.Conn {
	t.Helper()
	wsURL := "ws" + strings.TrimPrefix(baseURL, "http") + "/ws" + query
	conn, resp, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("dial %s failed (status=%v): %v", wsURL, resp, err)
	}
	t.Cleanup(func() { _ = conn.Close() })
	return conn
}

func readUntilType(t *testing.T, conn *websocket.Conn, want string) OutgoingMessage {
	t.Helper()
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		_ = conn.SetReadDeadline(deadline)
		_, raw, err := conn.ReadMessage()
		if err != nil {
			t.Fatalf("waiting for %q failed: %v", want, err)
		}
		var out OutgoingMessage
		if err := json.Unmarshal(raw, &out); err != nil {
			t.Fatalf("unmarshal failed: %v", err)
		}
		if out.Type == want {
			return out
		}
	}
	t.Fatalf("timed out waiting for message type %q", want)
	return OutgoingMessage{}
}

func readNextMessage(t *testing.T, conn *websocket.Conn) OutgoingMessage {
	t.Helper()
	_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, raw, err := conn.ReadMessage()
	if err != nil {
		t.Fatalf("read next message failed: %v", err)
	}
	var out OutgoingMessage
	if err := json.Unmarshal(raw, &out); err != nil {
		t.Fatalf("unmarshal failed: %v", err)
	}
	return out
}

func TestPlayerAndHealthEndpoints(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	resp, err := http.Get(ts.URL + "/player")
	if err != nil {
		t.Fatalf("GET /player: %v", err)
	}
	_ = resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("expected 200 on /player, got %d", resp.StatusCode)
	}

	resp, err = http.Get(ts.URL + "/health")
	if err != nil {
		t.Fatalf("GET /health: %v", err)
	}
	defer resp.Body.Close()
	var health map[string]any
	if err := json.NewDecoder(resp.Body).Decode(&health); err != nil {
		t.Fatalf("decode /health: %v", err)
	}
	if health["status"] != "ok" || health["secretRequired"] != false {
		t.Fatalf("unexpected health payload: %+v", health)
	}
}

func TestRoomSecretOptionalAuth(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, "topsecret"))
	defer ts.Close()

	wsURL := "ws" + strings.TrimPrefix(ts.URL, "http") + "/ws"
	_, resp, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err == nil || resp == nil || resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 without secret, got err=%v resp=%v", err, resp)
	}

	conn := dialTestWS(t, ts.URL, "?secret=topsecret")
	_ = conn.WriteJSON(IncomingMessage{
		Type: "hello",
		User: &UserProfile{ID: "u1", Name: "alice", Avatar: "🐱"},
	})
	st := readUntilType(t, conn, "state")
	if st.Room == nil {
		t.Fatalf("expected room snapshot")
	}
}

func TestSyncVideoPlaybackChatAndReactions(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	c2 := dialTestWS(t, ts.URL, "")

	// 1. Both users say hello with profiles
	if err := c1.WriteJSON(IncomingMessage{
		Type: "hello",
		User: &UserProfile{ID: "u1", Name: "roma", Avatar: "🦊"},
	}); err != nil {
		t.Fatal(err)
	}
	readUntilType(t, c1, "state")
	readUntilType(t, c1, "users")

	if err := c2.WriteJSON(IncomingMessage{
		Type: "hello",
		User: &UserProfile{ID: "u2", Name: "kate", Avatar: "🌙"},
	}); err != nil {
		t.Fatal(err)
	}
	readUntilType(t, c2, "state")
	usersEvt := readUntilType(t, c1, "users")
	if len(usersEvt.Users) != 2 {
		t.Fatalf("expected 2 users, got %d", len(usersEvt.Users))
	}
	readUntilType(t, c2, "users")

	// 2. Video load from c1 -> c2 receives it, c1 does NOT receive echo
	if err := c1.WriteJSON(IncomingMessage{
		Type: "video_load",
		URL:  "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
	}); err != nil {
		t.Fatal(err)
	}
	vEvt := readUntilType(t, c2, "video_load")
	if vEvt.VideoID != "dQw4w9WgXcQ" || vEvt.SenderID != "u1" {
		t.Fatalf("unexpected video_load event: %+v", vEvt)
	}

	// 3. Playback play/seek/pause without echo loop:
	// First c1 sends play -> c2 receives play (no echo to c1).
	// Then c2 sends seek -> the very next message c1 reads MUST be seek (proving no echo of video_load/play).
	if err := c1.WriteJSON(IncomingMessage{
		Type:   "playback",
		Action: "play",
		Time:   12.5,
	}); err != nil {
		t.Fatal(err)
	}
	pbPlay := readNextMessage(t, c2)
	if pbPlay.Type != "playback" || pbPlay.Action != "play" || pbPlay.Time != 12.5 {
		t.Fatalf("expected playback play on c2, got: %+v", pbPlay)
	}

	if err := c2.WriteJSON(IncomingMessage{
		Type:   "playback",
		Action: "seek",
		Time:   45.0,
		Seq:    pbPlay.Seq,
	}); err != nil {
		t.Fatal(err)
	}
	pbSeek := readNextMessage(t, c1)
	if pbSeek.Type != "playback" || pbSeek.Action != "seek" || pbSeek.Time != 45.0 {
		t.Fatalf("expected playback seek on c1 (no prior echo), got: %+v", pbSeek)
	}

	if err := c2.WriteJSON(IncomingMessage{
		Type:   "playback",
		Action: "pause",
		Time:   45.0,
		Seq:    pbSeek.Seq,
	}); err != nil {
		t.Fatal(err)
	}
	pbPause := readNextMessage(t, c1)
	if pbPause.Type != "playback" || pbPause.Action != "pause" || pbPause.Time != 45.0 {
		t.Fatalf("expected playback pause on c1, got: %+v", pbPause)
	}

	// 4. Chat message + reaction toggle (also proves c2 received no echo of its own seek/pause)
	if err := c1.WriteJSON(IncomingMessage{
		Type: "chat_send",
		Text: "привет 🍿",
	}); err != nil {
		t.Fatal(err)
	}
	m1 := readNextMessage(t, c1)
	m2 := readNextMessage(t, c2)
	if m1.Type != "chat_message" || m2.Type != "chat_message" || m1.Message == nil || m2.Message == nil || m1.Message.ID != m2.Message.ID || m2.Message.Text != "привет 🍿" {
		t.Fatalf("chat_message mismatch (or unexpected echo): m1=%+v m2=%+v", m1, m2)
	}

	// c2 reacts with ❤️
	if err := c2.WriteJSON(IncomingMessage{
		Type:      "chat_react",
		MessageID: m1.Message.ID,
		Emoji:     "❤️",
	}); err != nil {
		t.Fatal(err)
	}
	r1 := readUntilType(t, c1, "chat_reaction")
	readUntilType(t, c2, "chat_reaction")
	if len(r1.Reactions["❤️"]) != 1 || r1.Reactions["❤️"][0] != "u2" {
		t.Fatalf("expected reaction from u2, got %+v", r1.Reactions)
	}

	// c2 toggles ❤️ off
	if err := c2.WriteJSON(IncomingMessage{
		Type:      "chat_react",
		MessageID: m1.Message.ID,
		Emoji:     "❤️",
	}); err != nil {
		t.Fatal(err)
	}
	r2 := readUntilType(t, c1, "chat_reaction")
	readUntilType(t, c2, "chat_reaction")
	if len(r2.Reactions["❤️"]) != 0 {
		t.Fatalf("expected reaction removed, got %+v", r2.Reactions)
	}

	// 5. Reaction limit: max 2 per user per message; 3rd is ignored, removing 1 allows adding another
	for _, em := range []string{"❤️", "🔥"} {
		if err := c2.WriteJSON(IncomingMessage{
			Type:      "chat_react",
			MessageID: m1.Message.ID,
			Emoji:     em,
		}); err != nil {
			t.Fatal(err)
		}
		readUntilType(t, c1, "chat_reaction")
		readUntilType(t, c2, "chat_reaction")
	}
	// 3rd reaction from c2 should be ignored
	if err := c2.WriteJSON(IncomingMessage{
		Type:      "chat_react",
		MessageID: m1.Message.ID,
		Emoji:     "👍",
	}); err != nil {
		t.Fatal(err)
	}
	// Remove 🔥 and then add 👍 -> proves 👍 wasn't added before and can be added after removal
	if err := c2.WriteJSON(IncomingMessage{
		Type:      "chat_react",
		MessageID: m1.Message.ID,
		Emoji:     "🔥",
	}); err != nil {
		t.Fatal(err)
	}
	rAfterRemove := readUntilType(t, c1, "chat_reaction")
	readUntilType(t, c2, "chat_reaction")
	if len(rAfterRemove.Reactions["👍"]) != 0 || len(rAfterRemove.Reactions["🔥"]) != 0 {
		t.Fatalf("expected 3rd reaction ignored and 🔥 removed, got %+v", rAfterRemove.Reactions)
	}
	if err := c2.WriteJSON(IncomingMessage{
		Type:      "chat_react",
		MessageID: m1.Message.ID,
		Emoji:     "👍",
	}); err != nil {
		t.Fatal(err)
	}
	rAfterAdd := readUntilType(t, c1, "chat_reaction")
	readUntilType(t, c2, "chat_reaction")
	if len(rAfterAdd.Reactions["👍"]) != 1 {
		t.Fatalf("expected 👍 added after freeing slot, got %+v", rAfterAdd.Reactions)
	}

	// 6. Video clear broadcasts to peer without echo
	if err := c1.WriteJSON(IncomingMessage{
		Type: "video_clear",
	}); err != nil {
		t.Fatal(err)
	}
	clearEvt := readUntilType(t, c2, "video_clear")
	if clearEvt.SenderID != "u1" {
		t.Fatalf("unexpected video_clear event: %+v", clearEvt)
	}

	// 7. VK and direct video_load preserve provider + embedUrl + sourceUrl
	vkEmbed := "https://vkvideo.ru/video_ext.php?hd=2&id=456241864&js_api=1&oid=-22822305&hash=99fae216cf20dcdc"
	if err := c1.WriteJSON(IncomingMessage{
		Type:      "video_load",
		Provider:  "vk",
		EmbedURL:  vkEmbed,
		SourceURL: "https://vkvideo.ru/video-22822305_456241864",
	}); err != nil {
		t.Fatal(err)
	}
	vkEvt := readUntilType(t, c2, "video_load")
	if vkEvt.Provider != "vk" || vkEvt.VideoID != "-22822305_456241864" || !strings.Contains(vkEvt.EmbedURL, "js_api=1") {
		t.Fatalf("unexpected vk video_load event: %+v", vkEvt)
	}

	directURL := "https://cdn.example.com/movie/stream.m3u8"
	if err := c2.WriteJSON(IncomingMessage{
		Type:     "video_load",
		Provider: "direct",
		EmbedURL: directURL,
	}); err != nil {
		t.Fatal(err)
	}
	directEvt := readUntilType(t, c1, "video_load")
	if directEvt.Provider != "direct" || directEvt.EmbedURL != directURL {
		t.Fatalf("unexpected direct video_load event: %+v", directEvt)
	}
}

func TestParseVKAndDirectURL(t *testing.T) {
	oid, id, hash, ok := parseVKURL("https://vkvideo.ru/video-22822305_456241864")
	if !ok || oid != "-22822305" || id != "456241864" || hash != "" {
		t.Fatalf("unexpected parseVKURL result: oid=%q id=%q hash=%q ok=%v", oid, id, hash, ok)
	}

	oid, id, hash, ok = parseVKURL("https://vk.com/video_ext.php?oid=12345&id=67890&hash=abcdef123456")
	if !ok || oid != "12345" || id != "67890" || hash != "abcdef123456" {
		t.Fatalf("unexpected embed parseVKURL result: oid=%q id=%q hash=%q ok=%v", oid, id, hash, ok)
	}

	oid, id, _, ok = parseVKURL("https://vk.com/wall-1_2?z=video-555_999%2Fabc")
	if !ok || oid != "-555" || id != "999" {
		t.Fatalf("unexpected z= parseVKURL result: oid=%q id=%q ok=%v", oid, id, ok)
	}

	if !isDirectMediaURL("https://example.com/video.mp4?token=123") {
		t.Fatal("expected mp4 direct url to be valid")
	}
	if !isDirectMediaURL("https://example.com/live/master.m3u8") {
		t.Fatal("expected m3u8 direct url to be valid")
	}
	if isDirectMediaURL("https://example.com/page.html") {
		t.Fatal("expected html page not to be direct media url")
	}
}

func TestSeqMonotonicStartTimeAndStaleDrop(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	c2 := dialTestWS(t, ts.URL, "")

	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	readUntilType(t, c1, "state")
	readUntilType(t, c1, "users")

	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "kate"}})
	readUntilType(t, c2, "state")
	readUntilType(t, c1, "users")
	readUntilType(t, c2, "users")

	// video_load with startTime -> seq=1, carries startTime and serverTime
	if err := c1.WriteJSON(IncomingMessage{
		Type:      "video_load",
		URL:       "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
		StartTime: 42.5,
	}); err != nil {
		t.Fatal(err)
	}
	vEvt := readUntilType(t, c2, "video_load")
	if vEvt.Seq != 1 || vEvt.Time != 42.5 || vEvt.StartTime != 42.5 || vEvt.ServerTime <= 0 {
		t.Fatalf("unexpected video_load seq/startTime/serverTime: %+v", vEvt)
	}

	// c1 sends play -> seq=2
	if err := c1.WriteJSON(IncomingMessage{Type: "playback", Action: "play", Time: 42.5}); err != nil {
		t.Fatal(err)
	}
	pbPlay := readNextMessage(t, c2)
	if pbPlay.Type != "playback" || pbPlay.Seq != 2 || pbPlay.ServerTime <= 0 {
		t.Fatalf("expected playback seq=2, got %+v", pbPlay)
	}

	// c2 sends stale playback with seq=1 (< hub seq=2) -> must be dropped and healed back to c2
	if err := c2.WriteJSON(IncomingMessage{Type: "playback", Action: "pause", Time: 10.0, Seq: 1}); err != nil {
		t.Fatal(err)
	}
	corr := readNextMessage(t, c2)
	if corr.Type != "playback" || corr.Action != "play" || corr.Seq != 2 || corr.ServerTime <= 0 {
		t.Fatalf("expected corrective playback seq=2 sent to stale client, got %+v", corr)
	}

	// c2 sends fresh playback with seq=2 -> must be accepted as seq=3 (and is the very next message c1 receives)
	if err := c2.WriteJSON(IncomingMessage{Type: "playback", Action: "pause", Time: 50.0, Seq: 2}); err != nil {
		t.Fatal(err)
	}
	pbPause := readNextMessage(t, c1)
	if pbPause.Type != "playback" || pbPause.Action != "pause" || pbPause.Time != 50.0 || pbPause.Seq != 3 {
		t.Fatalf("expected stale pause dropped and fresh pause seq=3 delivered, got %+v", pbPause)
	}

	// JSON ping -> pong with echoed clientTime and serverTime
	if err := c1.WriteJSON(IncomingMessage{Type: "ping", ClientTime: 123456}); err != nil {
		t.Fatal(err)
	}
	pong := readUntilType(t, c1, "pong")
	if pong.ClientTime != 123456 || pong.ServerTime <= 0 {
		t.Fatalf("unexpected pong payload: %+v", pong)
	}
}

func TestWSRateLimitAndResolveRateLimitCache(t *testing.T) {
	hub := NewHubWithConfig(HubConfig{
		MaxClients:      8,
		RateLimitBurst:  3,
		RateLimitPerSec: 0.1,
	})
	ts := httptest.NewServer(newServerHandlerWithOptions(hub, ServerOptions{
		ResolveRateBurst: 2,
		ResolveRateSec:   0.1,
		ResolveCacheTTL:  time.Minute,
	}))
	defer ts.Close()

	// 1. Per-client WS rate limit: burst=3 (1 hello + 2 chat_send allowed; 3rd chat_send dropped)
	c1 := dialTestWS(t, ts.URL, "")
	if err := c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}}); err != nil {
		t.Fatal(err)
	}
	readUntilType(t, c1, "state")
	readUntilType(t, c1, "users")

	for _, txt := range []string{"m1", "m2", "m3-dropped"} {
		if err := c1.WriteJSON(IncomingMessage{Type: "chat_send", Text: txt}); err != nil {
			t.Fatal(err)
		}
	}
	m1 := readUntilType(t, c1, "chat_message")
	m2 := readUntilType(t, c1, "chat_message")
	if m1.Message == nil || m1.Message.Text != "m1" || m2.Message == nil || m2.Message.Text != "m2" {
		t.Fatalf("unexpected chat messages: m1=%+v m2=%+v", m1, m2)
	}
	_ = c1.SetReadDeadline(time.Now().Add(180 * time.Millisecond))
	if _, raw, err := c1.ReadMessage(); err == nil {
		t.Fatalf("expected 3rd message to be rate-limited, but got: %s", string(raw))
	}

	// 2. /resolve IP rate limit + cache
	resolveURL := ts.URL + "/resolve?url=https://youtu.be/dQw4w9WgXcQ"
	for i := 0; i < 2; i++ {
		resp, err := http.Get(resolveURL)
		if err != nil {
			t.Fatalf("resolve #%d failed: %v", i, err)
		}
		_ = resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			t.Fatalf("resolve #%d expected 200, got %d", i, resp.StatusCode)
		}
	}
	resp, err := http.Get(resolveURL)
	if err != nil {
		t.Fatalf("resolve #3 failed: %v", err)
	}
	_ = resp.Body.Close()
	if resp.StatusCode != http.StatusTooManyRequests {
		t.Fatalf("resolve #3 expected 429, got %d", resp.StatusCode)
	}
}

func TestMaxClientsLimitAndOriginCheck(t *testing.T) {
	hub := NewHubWithConfig(HubConfig{MaxClients: 2})
	ts := httptest.NewServer(newServerHandlerWithOptions(hub, ServerOptions{
		AllowedOrigins: []string{"https://watch.example.com"},
	}))
	defer ts.Close()

	// Foreign browser Origin is rejected (403)
	wsURL := "ws" + strings.TrimPrefix(ts.URL, "http") + "/ws"
	_, resp, err := websocket.DefaultDialer.Dial(wsURL, http.Header{"Origin": []string{"https://evil.example.com"}})
	if err == nil || resp == nil || resp.StatusCode != http.StatusForbidden {
		t.Fatalf("expected 403 for disallowed origin, got err=%v resp=%v", err, resp)
	}

	// Native client (no Origin) and allowed Origin connect up to MaxClients=2
	c1 := dialTestWS(t, ts.URL, "")
	c2, _, err := websocket.DefaultDialer.Dial(wsURL, http.Header{"Origin": []string{"https://watch.example.com"}})
	if err != nil {
		t.Fatalf("allowed origin dial failed: %v", err)
	}
	defer c2.Close()

	// 3rd client hits MaxClients -> 503
	_, resp3, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err == nil || resp3 == nil || resp3.StatusCode != http.StatusServiceUnavailable {
		t.Fatalf("expected 503 when room is full, got err=%v resp=%v", err, resp3)
	}

	// Closing c1 frees a slot so a new client can connect
	_ = c1.Close()
	deadline := time.Now().Add(2 * time.Second)
	for hub.ClientCount() >= 2 && time.Now().Before(deadline) {
		time.Sleep(15 * time.Millisecond)
	}
	c3 := dialTestWS(t, ts.URL, "")
	_ = c3.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u3", Name: "sam"}})
	st := readUntilType(t, c3, "state")
	if st.Room == nil {
		t.Fatal("expected state snapshot after slot freed")
	}
}

func TestReconnectSnapshotAndSlowClientEviction(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	readUntilType(t, c1, "state")
	readUntilType(t, c1, "users")

	_ = c1.WriteJSON(IncomingMessage{
		Type:      "video_load",
		URL:       "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
		StartTime: 100.0,
	})
	_ = c1.WriteJSON(IncomingMessage{
		Type:   "playback",
		Action: "play",
		Time:   100.0,
	})
	_ = c1.WriteJSON(IncomingMessage{
		Type: "chat_send",
		Text: "reconnecting soon",
	})
	readUntilType(t, c1, "chat_message")

	time.Sleep(120 * time.Millisecond)

	// Simulate reconnect: new WS connection sends hello
	c2 := dialTestWS(t, ts.URL, "")
	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "kate"}})
	st := readUntilType(t, c2, "state")
	if st.Room == nil {
		t.Fatal("expected reconnect state snapshot")
	}
	if st.Room.VideoID != "dQw4w9WgXcQ" || !st.Room.Playing || st.Room.Seq < 2 {
		t.Fatalf("unexpected reconnect room state: %+v", st.Room)
	}
	if st.Room.Time < 100.05 || st.Room.ServerTime <= 0 {
		t.Fatalf("expected projected time > 100.05 and serverTime > 0, got time=%v serverTime=%d", st.Room.Time, st.Room.ServerTime)
	}
	if len(st.Room.Messages) != 1 || st.Room.Messages[0].Text != "reconnecting soon" {
		t.Fatalf("expected chat history preserved on reconnect, got %+v", st.Room.Messages)
	}

	// Slow client with full send buffer is evicted cleanly without panic/race
	stuck := &Client{
		hub:  hub,
		send: make(chan []byte, 1),
		user: UserProfile{ID: "stuck", Name: "stuck"},
	}
	if !hub.Register(stuck) {
		t.Fatal("expected stuck client register to succeed")
	}
	stuck.send <- []byte("prefilled")
	before := hub.ClientCount()
	hub.broadcast(OutgoingMessage{Type: "users", Users: nil}, nil)
	if hub.ClientCount() != before-1 {
		t.Fatalf("expected stuck client evicted (before=%d after=%d)", before, hub.ClientCount())
	}
}

func TestQueueAddRemoveLimitSnapshotAndDoubleAdvanceGuard(t *testing.T) {
	hub := NewHubWithConfig(HubConfig{
		RateLimitBurst:  200,
		RateLimitPerSec: 200,
	})
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	c2 := dialTestWS(t, ts.URL, "")
	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	readUntilType(t, c1, "state")
	readUntilType(t, c1, "users")

	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "kate"}})
	readUntilType(t, c2, "state")
	readUntilType(t, c2, "users")
	readUntilType(t, c1, "users")

	// Load initial video
	_ = c1.WriteJSON(IncomingMessage{
		Type: "video_load",
		URL:  "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
	})
	initialLoad := readUntilType(t, c2, "video_load")
	initialSeq := initialLoad.Seq

	// Add 3 items to queue (youtube, vk, direct)
	_ = c1.WriteJSON(IncomingMessage{
		Type:  "queue_add",
		URL:   "https://youtu.be/abcdefghijk",
		Title: "first queued",
	})
	q1 := readUntilType(t, c2, "queue_state")
	_ = readUntilType(t, c1, "queue_state")
	if len(q1.Queue) != 1 || q1.Queue[0].VideoID != "abcdefghijk" || q1.Queue[0].Title != "first queued" {
		t.Fatalf("unexpected queue after first add: %+v", q1.Queue)
	}

	_ = c1.WriteJSON(IncomingMessage{
		Type:     "queue_add",
		Provider: "vk",
		URL:      "https://vkvideo.ru/video-12345_67890",
		Title:    "second queued",
	})
	q2 := readUntilType(t, c2, "queue_state")
	_ = readUntilType(t, c1, "queue_state")
	if len(q2.Queue) != 2 || q2.Queue[1].Provider != "vk" {
		t.Fatalf("unexpected queue after second add: %+v", q2.Queue)
	}

	_ = c1.WriteJSON(IncomingMessage{
		Type:     "queue_add",
		Provider: "direct",
		URL:      "https://cdn.example.com/clip.mp4",
		Title:    "third queued",
	})
	q3 := readUntilType(t, c2, "queue_state")
	_ = readUntilType(t, c1, "queue_state")
	if len(q3.Queue) != 3 {
		t.Fatalf("expected 3 items in queue, got %d", len(q3.Queue))
	}

	// Remove middle item
	_ = c2.WriteJSON(IncomingMessage{
		Type:        "queue_remove",
		QueueItemID: q3.Queue[1].ID,
	})
	qAfterRemove := readUntilType(t, c1, "queue_state")
	_ = readUntilType(t, c2, "queue_state")
	if len(qAfterRemove.Queue) != 2 || qAfterRemove.Queue[1].Provider != "direct" {
		t.Fatalf("unexpected queue after remove: %+v", qAfterRemove.Queue)
	}

	// New client gets queue in RoomSnapshot
	c3 := dialTestWS(t, ts.URL, "")
	_ = c3.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u3", Name: "guest"}})
	snap := readUntilType(t, c3, "state")
	if snap.Room == nil || len(snap.Room.Queue) != 2 {
		t.Fatalf("expected 2 queued items in snapshot, got %+v", snap.Room)
	}

	// Simulate simultaneous ended -> queue_play_next from BOTH c1 and c2 with the same videoId + seq
	_ = c1.WriteJSON(IncomingMessage{
		Type:    "queue_play_next",
		VideoID: "dQw4w9WgXcQ",
		Seq:     initialSeq,
	})
	_ = c2.WriteJSON(IncomingMessage{
		Type:    "queue_play_next",
		VideoID: "dQw4w9WgXcQ",
		Seq:     initialSeq,
	})

	nextLoad := readUntilType(t, c1, "video_load")
	nextQueue := readUntilType(t, c1, "queue_state")
	if nextLoad.VideoID != "abcdefghijk" || nextLoad.Action != "play" {
		t.Fatalf("expected first queued video to load & play, got %+v", nextLoad)
	}
	if len(nextQueue.Queue) != 1 || nextQueue.Queue[0].Provider != "direct" {
		t.Fatalf("expected second client's duplicate queue_play_next to be ignored (1 item left), got %+v", nextQueue.Queue)
	}

	// Verify no second video_load arrives on c1 (double-advance blocked)
	_ = c1.SetReadDeadline(time.Now().Add(120 * time.Millisecond))
	var stray OutgoingMessage
	if err := c1.ReadJSON(&stray); err == nil && stray.Type == "video_load" {
		t.Fatalf("unexpected second video_load from duplicate queue_play_next: %+v", stray)
	}
	_ = c1.SetReadDeadline(time.Time{})

	// Verify queue limit (maxQueueItems = 50)
	for i := 0; i < maxQueueItems+10; i++ {
		_ = c1.WriteJSON(IncomingMessage{
			Type:     "queue_add",
			Provider: "direct",
			URL:      "https://cdn.example.com/item.mp4",
		})
	}
	// Drain briefly and verify via fresh snapshot that queue length never exceeds maxQueueItems
	time.Sleep(150 * time.Millisecond)
	c4 := dialTestWS(t, ts.URL, "")
	_ = c4.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u4", Name: "check"}})
	snapLimit := readUntilType(t, c4, "state")
	if snapLimit.Room == nil || len(snapLimit.Room.Queue) != maxQueueItems {
		t.Fatalf("expected queue capped at %d, got %d", maxQueueItems, len(snapLimit.Room.Queue))
	}
}

func TestVideoReactionEphemeralAndRateLimited(t *testing.T) {
	hub := NewHubWithConfig(HubConfig{
		RateLimitBurst:     100,
		RateLimitPerSec:    100,
		ReactionRateBurst:  3,
		ReactionRatePerSec: 0.5,
	})
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	c2 := dialTestWS(t, ts.URL, "")
	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	readUntilType(t, c1, "state")
	readUntilType(t, c1, "users")

	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "kate"}})
	readUntilType(t, c2, "state")
	readUntilType(t, c2, "users")
	readUntilType(t, c1, "users")

	// Send 8 reactions in a tight burst; burst=3 should allow only 3 through
	for i := 0; i < 8; i++ {
		_ = c1.WriteJSON(IncomingMessage{Type: "video_reaction", Emoji: "🔥"})
	}

	received := 0
	deadline := time.Now().Add(200 * time.Millisecond)
	for {
		_ = c2.SetReadDeadline(deadline)
		var out OutgoingMessage
		if err := c2.ReadJSON(&out); err != nil {
			break
		}
		if out.Type == "video_reaction" {
			if out.Emoji != "🔥" || out.SenderID != "u1" {
				t.Fatalf("unexpected video_reaction payload: %+v", out)
			}
			received++
		}
	}
	if received != 3 {
		t.Fatalf("expected exactly 3 rate-limited reactions, got %d", received)
	}

	// Verify reactions are ephemeral and never written to chat history
	c3 := dialTestWS(t, ts.URL, "")
	_ = c3.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u3", Name: "check"}})
	snap := readUntilType(t, c3, "state")
	if snap.Room == nil || len(snap.Room.Messages) != 0 {
		t.Fatalf("expected 0 chat messages after video reactions, got %+v", snap.Room.Messages)
	}
}

func TestQueueAutoAdvanceByVideoLoader(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	c2 := dialTestWS(t, ts.URL, "")

	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	initSnap := readUntilType(t, c1, "state")
	readUntilType(t, c1, "users")

	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "nina"}})
	readUntilType(t, c2, "state")
	readUntilType(t, c2, "users")
	readUntilType(t, c1, "users")

	// Seed a baseline seq on c1 via playback from c2 so c1 has a non-zero lastAppliedSeq.
	_ = c2.WriteJSON(IncomingMessage{Type: "video_load", Provider: "youtube", VideoID: "aaaaaaaaaaa"})
	v0 := readUntilType(t, c1, "video_load")
	if v0.Seq == 0 {
		t.Fatalf("expected non-zero seq on initial load")
	}
	c1Seq := v0.Seq

	// c1 loads video #1 (server does not echo video_load back to c1, so c1 keeps c1Seq < h.mediaSeq).
	_ = c1.WriteJSON(IncomingMessage{Type: "video_load", Provider: "youtube", VideoID: "bbbbbbbbbbb"})
	v1 := readUntilType(t, c2, "video_load")
	if v1.VideoID != "bbbbbbbbbbb" || v1.Seq <= c1Seq {
		t.Fatalf("unexpected v1 load: %+v", v1)
	}

	// Queue video #2 and video #3.
	_ = c1.WriteJSON(IncomingMessage{Type: "queue_add", Provider: "youtube", VideoID: "ccccccccccc", Title: "next"})
	readUntilType(t, c1, "queue_state")
	readUntilType(t, c2, "queue_state")
	_ = c1.WriteJSON(IncomingMessage{Type: "queue_add", Provider: "youtube", VideoID: "ddddddddddd", Title: "third"})
	readUntilType(t, c1, "queue_state")
	readUntilType(t, c2, "queue_state")

	// Video #1 ends: loader c1 auto-advances with its stale c1Seq (< h.mediaSeq). Must succeed!
	_ = c1.WriteJSON(IncomingMessage{Type: "queue_play_next", VideoID: "bbbbbbbbbbb", Seq: c1Seq})
	v2c1 := readUntilType(t, c1, "video_load")
	v2c2 := readUntilType(t, c2, "video_load")
	q1 := readUntilType(t, c1, "queue_state")
	readUntilType(t, c2, "queue_state")
	if v2c1.VideoID != "ccccccccccc" || v2c2.VideoID != "ccccccccccc" {
		t.Fatalf("expected loader auto-advance to ccccccccccc, got c1=%s c2=%s", v2c1.VideoID, v2c2.VideoID)
	}
	if len(q1.Queue) != 1 || q1.Queue[0].VideoID != "ddddddddddd" {
		t.Fatalf("expected 1 remaining queue item ddddddddddd, got %+v", q1.Queue)
	}

	// Duplicate stale auto-advance from c1 with old seq must be ignored (must not skip ddddddddddd).
	_ = c1.WriteJSON(IncomingMessage{Type: "queue_play_next", VideoID: "ccccccccccc", Seq: c1Seq})
	_ = c2.SetReadDeadline(time.Now().Add(120 * time.Millisecond))
	var stray OutgoingMessage
	if err := c2.ReadJSON(&stray); err == nil {
		t.Fatalf("expected duplicate stale auto-advance to be ignored, got %+v", stray)
	}
	_ = initSnap
}

func TestChatReactionRemovalEmitsEmptyMapAndAutoPauseOnEmptyRoom(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	readUntilType(t, c1, "state")
	readUntilType(t, c1, "users")

	// Send chat message, add single reaction, then remove it.
	_ = c1.WriteJSON(IncomingMessage{Type: "chat_send", Text: "hello"})
	chatEv := readUntilType(t, c1, "chat_message")
	msgID := chatEv.Message.ID

	_ = c1.WriteJSON(IncomingMessage{Type: "chat_react", MessageID: msgID, Emoji: "🔥"})
	added := readUntilType(t, c1, "chat_reaction")
	if len(added.Reactions["🔥"]) != 1 {
		t.Fatalf("expected 1 reaction after add, got %+v", added.Reactions)
	}

	_ = c1.WriteJSON(IncomingMessage{Type: "chat_react", MessageID: msgID, Emoji: "🔥"})
	_ = c1.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, raw, err := c1.ReadMessage()
	if err != nil {
		t.Fatalf("read raw reaction removal failed: %v", err)
	}
	if !strings.Contains(string(raw), `"reactions":{}`) {
		t.Fatalf("expected explicit empty reactions map in JSON, got: %s", string(raw))
	}

	// Start playback, then disconnect the last client; room must auto-pause while preserving timeSec.
	_ = c1.WriteJSON(IncomingMessage{Type: "video_load", Provider: "youtube", VideoID: "dQw4w9WgXcQ", StartTime: 42})
	_ = c1.WriteJSON(IncomingMessage{Type: "playback", Action: "play", Time: 42})
	time.Sleep(120 * time.Millisecond)
	_ = c1.Close()

	deadline := time.Now().Add(2 * time.Second)
	for hub.ClientCount() > 0 && time.Now().Before(deadline) {
		time.Sleep(10 * time.Millisecond)
	}

	c2 := dialTestWS(t, ts.URL, "")
	defer c2.Close()
	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "nina"}})
	snap := readUntilType(t, c2, "state")
	if snap.Room == nil {
		t.Fatalf("expected room snapshot")
	}
	if snap.Room.Playing {
		t.Fatalf("expected room to auto-pause when last client left")
	}
	if snap.Room.Time < 42.0 {
		t.Fatalf("expected preserved timeSec >= 42, got %v", snap.Room.Time)
	}
}

func TestChatReplyEditReadAndLegacyReactionRemoval(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	defer c1.Close()
	c2 := dialTestWS(t, ts.URL, "")
	defer c2.Close()

	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	_ = readUntilType(t, c1, "state")
	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "nina"}})
	_ = readUntilType(t, c2, "state")
	_ = readUntilType(t, c2, "users")
	_ = readUntilType(t, c1, "users")

	// 1. Send original message and reply to it
	_ = c1.WriteJSON(IncomingMessage{Type: "chat_send", Text: "оригинальное сообщение"})
	m1 := readUntilType(t, c1, "chat_message")
	_ = readUntilType(t, c2, "chat_message")

	_ = c2.WriteJSON(IncomingMessage{
		Type:      "chat_send",
		Text:      "ответ на него",
		ReplyToID: m1.Message.ID,
	})
	m2 := readUntilType(t, c1, "chat_message")
	_ = readUntilType(t, c2, "chat_message")
	if m2.Message == nil || m2.Message.ReplyTo == nil {
		t.Fatalf("expected replyTo preview on reply message, got %+v", m2.Message)
	}
	if m2.Message.ReplyTo.ID != m1.Message.ID || m2.Message.ReplyTo.Author != "roma" || m2.Message.ReplyTo.Text != "оригинальное сообщение" {
		t.Fatalf("unexpected replyTo preview: %+v", m2.Message.ReplyTo)
	}

	// 2. Edit by non-author must be ignored; edit by author updates text, editedAt, and reply preview (truncated to 120 runes)
	_ = c2.WriteJSON(IncomingMessage{Type: "chat_edit", MessageID: m1.Message.ID, Text: "чужая правка"})
	longEdited := strings.Repeat("а", 150)
	_ = c1.WriteJSON(IncomingMessage{Type: "chat_edit", MessageID: m1.Message.ID, Text: longEdited})
	editEvt1 := readUntilType(t, c1, "chat_edit")
	editEvt2 := readUntilType(t, c2, "chat_edit")
	if editEvt1.MessageID != m1.Message.ID || editEvt1.Text != longEdited || editEvt1.EditedAt == 0 || editEvt2.Text != longEdited {
		t.Fatalf("unexpected chat_edit event: %+v / %+v", editEvt1, editEvt2)
	}

	// 3. Read receipt marks messages up to messageId and persists in snapshot
	_ = c2.WriteJSON(IncomingMessage{Type: "chat_read", MessageID: m1.Message.ID})
	readEvt1 := readUntilType(t, c1, "chat_read")
	_ = readUntilType(t, c2, "chat_read")
	if readEvt1.SenderID != "u2" || readEvt1.MessageID != m1.Message.ID {
		t.Fatalf("unexpected chat_read event: %+v", readEvt1)
	}

	// 4. Legacy message with 3 reactions from same user still allows removing a reaction under new limit 2
	hub.mu.Lock()
	hub.messages[0].Reactions = map[string][]string{
		"❤️": {"u2"},
		"😂":  {"u2"},
		"🔥":  {"u2"},
	}
	hub.mu.Unlock()

	_ = c2.WriteJSON(IncomingMessage{Type: "chat_react", MessageID: m1.Message.ID, Emoji: "😂"})
	reactEvt := readUntilType(t, c1, "chat_reaction")
	_ = readUntilType(t, c2, "chat_reaction")
	if len(reactEvt.Reactions["😂"]) != 0 || len(reactEvt.Reactions) != 2 {
		t.Fatalf("expected legacy 3rd reaction removed cleanly, got %+v", reactEvt.Reactions)
	}

	// 5. Snapshot reflects editedAt, truncated replyTo preview (120 runes), and readBy
	c3 := dialTestWS(t, ts.URL, "")
	defer c3.Close()
	_ = c3.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u3", Name: "guest"}})
	snap := readUntilType(t, c3, "state")
	if snap.Room == nil || len(snap.Room.Messages) != 2 {
		t.Fatalf("expected 2 messages in snapshot, got %+v", snap.Room)
	}
	if snap.Room.Messages[0].EditedAt == 0 || !slices.Contains(snap.Room.Messages[0].ReadBy, "u2") {
		t.Fatalf("expected editedAt and readBy in snapshot msg[0], got %+v", snap.Room.Messages[0])
	}
	if snap.Room.Messages[1].ReplyTo == nil || len([]rune(snap.Room.Messages[1].ReplyTo.Text)) != maxReplyPreviewRunes {
		t.Fatalf("expected replyTo text truncated to %d runes, got %+v", maxReplyPreviewRunes, snap.Room.Messages[1].ReplyTo)
	}
}

func TestChatTypingPinAndDelete(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	defer c1.Close()
	c2 := dialTestWS(t, ts.URL, "")
	defer c2.Close()

	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	_ = readUntilType(t, c1, "state")
	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "nina"}})
	_ = readUntilType(t, c2, "state")

	// 1. Typing indicator broadcasts to other clients
	_ = c1.WriteJSON(IncomingMessage{Type: "chat_typing", Typing: true})
	typEvt := readUntilType(t, c2, "chat_typing")
	if typEvt.SenderID != "u1" || typEvt.Typing == nil || !*typEvt.Typing {
		t.Fatalf("unexpected chat_typing event: %+v", typEvt)
	}

	// 2. Send message & pin it
	_ = c1.WriteJSON(IncomingMessage{Type: "chat_send", Text: "список фильмов"})
	m1 := readUntilType(t, c1, "chat_message")
	_ = readUntilType(t, c2, "chat_message")

	_ = c2.WriteJSON(IncomingMessage{Type: "chat_pin", MessageID: m1.Message.ID})
	pin1 := readUntilType(t, c1, "chat_pin")
	pin2 := readUntilType(t, c2, "chat_pin")
	if pin1.MessageID != m1.Message.ID || pin2.MessageID != m1.Message.ID {
		t.Fatalf("unexpected chat_pin: %+v / %+v", pin1, pin2)
	}

	// Snapshot includes pinnedMessageId
	c3 := dialTestWS(t, ts.URL, "")
	defer c3.Close()
	_ = c3.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u3", Name: "guest"}})
	snap := readUntilType(t, c3, "state")
	if snap.Room == nil || snap.Room.PinnedMessageID != m1.Message.ID {
		t.Fatalf("expected pinnedMessageId=%s in snapshot, got %+v", m1.Message.ID, snap.Room)
	}

	// 3. Delete by non-author ignored; delete by author removes message and clears pin
	_ = c2.WriteJSON(IncomingMessage{Type: "chat_delete", MessageID: m1.Message.ID})
	_ = c1.WriteJSON(IncomingMessage{Type: "chat_delete", MessageID: m1.Message.ID})
	del1 := readUntilType(t, c1, "chat_delete")
	del2 := readUntilType(t, c2, "chat_delete")
	if del1.MessageID != m1.Message.ID || del2.MessageID != m1.Message.ID {
		t.Fatalf("unexpected chat_delete: %+v / %+v", del1, del2)
	}
	unpin := readUntilType(t, c2, "chat_pin")
	if unpin.MessageID != "" {
		t.Fatalf("expected pin cleared after deleting pinned message, got %+v", unpin)
	}
}

func TestHubQueueMoveAndBuffering(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	defer c1.Close()
	c2 := dialTestWS(t, ts.URL, "")
	defer c2.Close()

	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "depo"}})
	_ = readUntilType(t, c1, "state")
	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "nina"}})
	_ = readUntilType(t, c2, "state")

	// 1. Add 3 items and reorder last item to index 0
	for _, vid := range []string{"dQw4w9WgXcQ", "9bZkp7q19f0", "3JZ_D3ELwOQ"} {
		_ = c1.WriteJSON(IncomingMessage{Type: "queue_add", Provider: "youtube", VideoID: vid})
		_ = readUntilType(t, c1, "queue_state")
		_ = readUntilType(t, c2, "queue_state")
	}
	// Read current queue via moving 3rd item to front
	hub.mu.RLock()
	thirdID := hub.queue[2].ID
	hub.mu.RUnlock()

	_ = c1.WriteJSON(IncomingMessage{Type: "queue_move", QueueItemID: thirdID, ToIndex: 0})
	q1 := readUntilType(t, c1, "queue_state")
	q2 := readUntilType(t, c2, "queue_state")
	if len(q1.Queue) != 3 || q1.Queue[0].VideoID != "3JZ_D3ELwOQ" || q2.Queue[0].ID != thirdID {
		t.Fatalf("unexpected queue after move to 0: %+v / %+v", q1.Queue, q2.Queue)
	}

	// Out-of-bounds toIndex clamps to end
	_ = c2.WriteJSON(IncomingMessage{Type: "queue_move", QueueItemID: thirdID, ToIndex: 99})
	qEnd := readUntilType(t, c1, "queue_state")
	if len(qEnd.Queue) != 3 || qEnd.Queue[2].ID != thirdID {
		t.Fatalf("expected clamped move to end, got %+v", qEnd.Queue)
	}

	// 2. Buffering broadcasts to peers only
	_ = c1.WriteJSON(IncomingMessage{Type: "buffering", Buffering: true})
	bufOn := readUntilType(t, c2, "buffering")
	if bufOn.SenderID != "u1" || bufOn.Buffering == nil || !*bufOn.Buffering {
		t.Fatalf("unexpected buffering true: %+v", bufOn)
	}

	_ = c1.WriteJSON(IncomingMessage{Type: "buffering", Buffering: false})
	bufOff := readUntilType(t, c2, "buffering")
	if bufOff.SenderID != "u1" || bufOff.Buffering == nil || *bufOff.Buffering {
		t.Fatalf("unexpected buffering false: %+v", bufOff)
	}
}

func TestHubChatStatePresence(t *testing.T) {
	hub := NewHub()
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	defer c1.Close()
	c2 := dialTestWS(t, ts.URL, "")
	defer c2.Close()

	openTrue := true
	openFalse := false

	// 1. c1 announces chatOpen=true in hello; c2 is legacy (chatOpen=nil)
	_ = c1.WriteJSON(IncomingMessage{
		Type: "hello",
		User: &UserProfile{ID: "u1", Name: "depo", ChatOpen: &openTrue},
	})
	_ = readUntilType(t, c1, "state")

	_ = c2.WriteJSON(IncomingMessage{
		Type: "hello",
		User: &UserProfile{ID: "u2", Name: "nina"},
	})
	st2 := readUntilType(t, c2, "state")
	var foundU1, foundU2 *UserProfile
	for i := range st2.Room.Users {
		u := &st2.Room.Users[i]
		if u.ID == "u1" {
			foundU1 = u
		}
		if u.ID == "u2" {
			foundU2 = u
		}
	}
	if foundU1 == nil || foundU1.ChatOpen == nil || !*foundU1.ChatOpen {
		t.Fatalf("expected u1 chatOpen=true in snapshot, got %+v", foundU1)
	}
	if foundU2 == nil || foundU2.ChatOpen != nil {
		t.Fatalf("expected legacy u2 chatOpen=nil in snapshot, got %+v", foundU2)
	}

	// 2. c1 closes chat -> broadcasts chat_state to peers
	_ = c1.WriteJSON(IncomingMessage{Type: "chat_state", ChatOpen: &openFalse})
	cs := readUntilType(t, c2, "chat_state")
	if cs.SenderID != "u1" || cs.ChatOpen == nil || *cs.ChatOpen {
		t.Fatalf("unexpected chat_state: %+v", cs)
	}

	// 3. profile_update without chatOpen preserves existing chatOpen=false
	_ = c1.WriteJSON(IncomingMessage{Type: "profile_update", User: &UserProfile{ID: "u1", Name: "depo2"}})
	usersMsg := readUntilType(t, c2, "users")
	var updatedU1 *UserProfile
	for i := range usersMsg.Users {
		if usersMsg.Users[i].ID == "u1" {
			updatedU1 = &usersMsg.Users[i]
		}
	}
	if updatedU1 == nil || updatedU1.Name != "depo2" || updatedU1.ChatOpen == nil || *updatedU1.ChatOpen {
		t.Fatalf("expected preserved chatOpen=false after profile_update, got %+v", updatedU1)
	}
}

func TestProfileUpdateCannotHijackUserIDAndPinEviction(t *testing.T) {
	hub := NewHubWithConfig(HubConfig{
		RateLimitBurst:  500,
		RateLimitPerSec: 500,
	})
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	defer c1.Close()
	c2 := dialTestWS(t, ts.URL, "")
	defer c2.Close()

	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	_ = readUntilType(t, c1, "state")
	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "nina"}})
	_ = readUntilType(t, c2, "state")

	_ = c1.WriteJSON(IncomingMessage{Type: "chat_send", Text: "first pinned"})
	m1 := readUntilType(t, c1, "chat_message")
	_ = readUntilType(t, c2, "chat_message")
	_ = c1.WriteJSON(IncomingMessage{Type: "chat_pin", MessageID: m1.Message.ID})
	_ = readUntilType(t, c1, "chat_pin")
	_ = readUntilType(t, c2, "chat_pin")

	_ = c2.WriteJSON(IncomingMessage{Type: "profile_update", User: &UserProfile{ID: "u1", Name: "nina"}})
	_ = readUntilType(t, c2, "users")
	_ = c2.WriteJSON(IncomingMessage{Type: "chat_edit", MessageID: m1.Message.ID, Text: "hijacked"})
	_ = c2.WriteJSON(IncomingMessage{Type: "chat_delete", MessageID: m1.Message.ID})

	// Send one message from c1 to flush ordering before inspecting hub state
	_ = c1.WriteJSON(IncomingMessage{Type: "chat_send", Text: "check"})
	_ = readUntilType(t, c1, "chat_message")

	hub.mu.RLock()
	if len(hub.messages) < 2 || hub.messages[0].Text != "first pinned" {
		hub.mu.RUnlock()
		t.Fatalf("expected hijacked edit/delete to be blocked")
	}
	hub.mu.RUnlock()

	for i := 0; i < maxChatHistory; i++ {
		_ = c1.WriteJSON(IncomingMessage{Type: "chat_send", Text: "fill"})
	}
	unpin := readUntilType(t, c1, "chat_pin")
	if unpin.MessageID != "" {
		t.Fatalf("expected pinned message cleared after eviction, got %+v", unpin)
	}
}

func TestChatSendAndReactConcurrentNoRace(t *testing.T) {
	hub := NewHubWithConfig(HubConfig{
		RateLimitBurst:  500,
		RateLimitPerSec: 500,
	})
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	defer c1.Close()
	c2 := dialTestWS(t, ts.URL, "")
	defer c2.Close()

	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	_ = readUntilType(t, c1, "state")
	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "nina"}})
	_ = readUntilType(t, c2, "state")

	hub.mu.RLock()
	var client1, client2 *Client
	for c := range hub.clients {
		if c.user.ID == "u1" {
			client1 = c
		} else if c.user.ID == "u2" {
			client2 = c
		}
	}
	hub.mu.RUnlock()
	if client1 == nil || client2 == nil {
		t.Fatalf("expected both clients registered in hub")
	}

	stopDrain := make(chan struct{})
	var drainWG sync.WaitGroup
	for _, conn := range []*websocket.Conn{c1, c2} {
		drainWG.Add(1)
		go func(w *websocket.Conn) {
			defer drainWG.Done()
			for {
				select {
				case <-stopDrain:
					return
				default:
					_ = w.SetReadDeadline(time.Now().Add(50 * time.Millisecond))
					if _, _, err := w.ReadMessage(); err != nil {
						if ne, ok := err.(interface{ Timeout() bool }); ok && ne.Timeout() {
							continue
						}
						return
					}
				}
			}
		}(conn)
	}

	var wg sync.WaitGroup
	wg.Add(3)
	go func() {
		defer wg.Done()
		for i := 0; i < 200; i++ {
			hub.handleChatSend(client1, fmt.Sprintf("msg-%d", i), "")
		}
	}()
	for r := 0; r < 2; r++ {
		go func(tag int) {
			defer wg.Done()
			for i := 0; i < 250; i++ {
				hub.mu.RLock()
				var id string
				if len(hub.messages) > 0 {
					id = hub.messages[len(hub.messages)-1].ID
				}
				hub.mu.RUnlock()
				if id != "" {
					hub.handleChatReact(client2, id, "🔥")
					hub.handleChatReact(client2, id, "❤️")
				}
			}
		}(r)
	}
	wg.Wait()
	close(stopDrain)
	drainWG.Wait()
}

func TestPlaybackValidationAndStaleZeroSeq(t *testing.T) {
	// Case B (unit): sanitizeMediaTime bounds
	const capSec = 7 * 86400.0
	if got := sanitizeMediaTime(-5); got != 0 {
		t.Fatalf("sanitizeMediaTime(-5) = %v, want 0", got)
	}
	if got := sanitizeMediaTime(math.NaN()); got != 0 {
		t.Fatalf("sanitizeMediaTime(NaN) = %v, want 0", got)
	}
	if got := sanitizeMediaTime(math.Inf(1)); got != 0 {
		t.Fatalf("sanitizeMediaTime(+Inf) = %v, want 0", got)
	}
	if got := sanitizeMediaTime(1e9); got != capSec {
		t.Fatalf("sanitizeMediaTime(1e9) = %v, want %v", got, capSec)
	}

	hub := NewHubWithConfig(HubConfig{
		RateLimitBurst:  500,
		RateLimitPerSec: 500,
	})
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	c1 := dialTestWS(t, ts.URL, "")
	defer c1.Close()
	c2 := dialTestWS(t, ts.URL, "")
	defer c2.Close()

	_ = c1.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u1", Name: "roma"}})
	_ = readUntilType(t, c1, "state")
	_ = c2.WriteJSON(IncomingMessage{Type: "hello", User: &UserProfile{ID: "u2", Name: "nina"}})
	_ = readUntilType(t, c2, "state")
	_ = readUntilType(t, c2, "users")
	_ = readUntilType(t, c1, "users")

	// Case A: empty room playback must be ignored
	if err := c1.WriteJSON(IncomingMessage{Type: "playback", Action: "play", Time: 10.0}); err != nil {
		t.Fatal(err)
	}
	if err := c1.WriteJSON(IncomingMessage{Type: "chat_send", Text: "sentinel-empty"}); err != nil {
		t.Fatal(err)
	}
	msg := readNextMessage(t, c2)
	if msg.Type != "chat_message" {
		t.Fatalf("expected chat_message (empty-room playback ignored), got %+v", msg)
	}
	hub.mu.RLock()
	seqAfterEmpty := hub.seq
	hub.mu.RUnlock()
	if seqAfterEmpty != 0 {
		t.Fatalf("expected hub.seq == 0 after empty-room playback, got %d", seqAfterEmpty)
	}

	// Case D: fresh-room invariant — c1 loads video (seq=1), then c1 sends playback with seq=0 -> MUST be accepted
	if err := c1.WriteJSON(IncomingMessage{Type: "video_load", Provider: "youtube", VideoID: "dQw4w9WgXcQ", StartTime: 5}); err != nil {
		t.Fatal(err)
	}
	vl := readUntilType(t, c2, "video_load")
	if vl.Seq != 1 {
		t.Fatalf("expected video_load seq=1, got %d", vl.Seq)
	}
	if err := c1.WriteJSON(IncomingMessage{Type: "playback", Action: "play", Time: 99999999, Seq: 0}); err != nil {
		t.Fatal(err)
	}
	pb := readUntilType(t, c2, "playback")
	if pb.Seq != 2 || pb.Action != "play" || pb.Time != capSec {
		t.Fatalf("expected accepted play seq=2 capped at %v, got %+v", capSec, pb)
	}

	// snapshotLocked elapsed time must also stay capped
	hub.mu.RLock()
	snap := hub.snapshotLocked(hub.collectUsersLocked())
	hub.mu.RUnlock()
	if snap.Time > capSec {
		t.Fatalf("expected snapshotLocked time capped at %v, got %v", capSec, snap.Time)
	}

	// Case C: clientSeq == 0 && h.seq > 0 from non-mutator c2 is stale -> send correction without mutating room
	if err := c2.WriteJSON(IncomingMessage{Type: "playback", Action: "pause", Time: 5.0, Seq: 0}); err != nil {
		t.Fatal(err)
	}
	corr := readNextMessage(t, c2)
	if corr.Type != "playback" || corr.Action != "play" || corr.Seq != 2 {
		t.Fatalf("expected corrective playback (play, seq=2) for stale seq=0, got %+v", corr)
	}
	hub.mu.RLock()
	stillPlaying := hub.playing
	stillSeq := hub.seq
	hub.mu.RUnlock()
	if !stillPlaying || stillSeq != 2 {
		t.Fatalf("expected room to stay playing at seq=2, got playing=%v seq=%d", stillPlaying, stillSeq)
	}
}

func TestStateSnapshotSizeWithHeavyAvatar(t *testing.T) {
	hub := NewHubWithConfig(HubConfig{
		RateLimitBurst:  500,
		RateLimitPerSec: 500,
	})
	ts := httptest.NewServer(newServerHandler(hub, ""))
	defer ts.Close()

	heavyAvatar := "data:image/jpeg;base64," + strings.Repeat("A", 200*1024)
	c1 := dialTestWS(t, ts.URL, "")
	defer c1.Close()

	if err := c1.WriteJSON(IncomingMessage{
		Type: "hello",
		User: &UserProfile{ID: "u1", Name: "roma", Avatar: heavyAvatar},
	}); err != nil {
		t.Fatal(err)
	}
	_ = readUntilType(t, c1, "state")

	hub.mu.RLock()
	var client1 *Client
	for c := range hub.clients {
		if c.user.ID == "u1" {
			client1 = c
			break
		}
	}
	hub.mu.RUnlock()
	if client1 == nil {
		t.Fatal("client1 not registered")
	}

	stopDrain1 := make(chan struct{})
	drain1Done := make(chan struct{})
	go func() {
		defer close(drain1Done)
		for {
			select {
			case <-stopDrain1:
				return
			default:
				_ = c1.SetReadDeadline(time.Now().Add(50 * time.Millisecond))
				if _, _, err := c1.ReadMessage(); err != nil {
					if ne, ok := err.(interface{ Timeout() bool }); ok && ne.Timeout() {
						continue
					}
					return
				}
			}
		}
	}()
	defer func() {
		close(stopDrain1)
		<-drain1Done
	}()

	for i := 0; i < maxChatHistory; i++ {
		hub.handleChatSend(client1, fmt.Sprintf("hello %d", i), "")
	}
	for i := 0; i < maxQueueItems; i++ {
		hub.handleQueueAdd(client1, IncomingMessage{
			Type:     "queue_add",
			Provider: "youtube",
			VideoID:  "dQw4w9WgXcQ",
			Title:    fmt.Sprintf("item %d", i),
		})
	}

	c2 := dialTestWS(t, ts.URL, "")
	defer c2.Close()
	if err := c2.WriteJSON(IncomingMessage{
		Type: "hello",
		User: &UserProfile{ID: "u2", Name: "nina", Avatar: "🍿"},
	}); err != nil {
		t.Fatal(err)
	}

	deadline := time.Now().Add(3 * time.Second)
	var rawState []byte
	var parsed OutgoingMessage
	for time.Now().Before(deadline) {
		_ = c2.SetReadDeadline(deadline)
		_, raw, err := c2.ReadMessage()
		if err != nil {
			t.Fatalf("read state failed: %v", err)
		}
		var out OutgoingMessage
		if err := json.Unmarshal(raw, &out); err != nil {
			t.Fatalf("unmarshal failed: %v", err)
		}
		if out.Type == "state" {
			rawState = raw
			parsed = out
			break
		}
	}
	if parsed.Room == nil {
		t.Fatal("did not receive state snapshot")
	}
	if len(rawState) >= 512*1024 {
		t.Fatalf("expected state snapshot < 512KB, got %d bytes", len(rawState))
	}
	foundHeavy := false
	for _, u := range parsed.Room.Users {
		if u.ID == "u1" && u.Avatar == heavyAvatar {
			foundHeavy = true
		}
	}
	if !foundHeavy {
		t.Fatalf("expected heavy avatar preserved in room.users")
	}
	for i, m := range parsed.Room.Messages {
		if m.User.Avatar != "" {
			t.Fatalf("expected message[%d].user.avatar stripped, got len=%d", i, len(m.User.Avatar))
		}
	}
	for i, q := range parsed.Room.Queue {
		if q.AddedBy.Avatar != "" {
			t.Fatalf("expected queue[%d].addedBy.avatar stripped, got len=%d", i, len(q.AddedBy.Avatar))
		}
	}
}

type roundTripFunc func(*http.Request) (*http.Response, error)

func (f roundTripFunc) RoundTrip(r *http.Request) (*http.Response, error) {
	return f(r)
}

func TestResolveMediaURLCachedFirstCtxCancelDoesNotBreakSecondCaller(t *testing.T) {
	origTransport := vkHTTPClient.Transport
	t.Cleanup(func() {
		vkHTTPClient.Transport = origTransport
	})

	startedCh := make(chan struct{}, 1)
	releaseCh := make(chan struct{})
	vkHTTPClient.Transport = roundTripFunc(func(req *http.Request) (*http.Response, error) {
		select {
		case startedCh <- struct{}{}:
		default:
		}
		select {
		case <-req.Context().Done():
			return nil, req.Context().Err()
		case <-releaseCh:
			body := `<a href="https://vkvideo.ru/video_ext.php?oid=-123&id=456&hash=abc12345def">embed</a>`
			return &http.Response{
				StatusCode: http.StatusOK,
				Header:     make(http.Header),
				Body:       io.NopCloser(strings.NewReader(body)),
				Request:    req,
			}, nil
		}
	})

	cache := newResolveCache(time.Minute, 16)
	rawURL := "https://vkvideo.ru/video-123_456"

	ctx1, cancel1 := context.WithCancel(context.Background())
	defer cancel1()
	done1 := make(chan error, 1)
	go func() {
		_, err := resolveMediaURLCached(ctx1, rawURL, cache)
		done1 <- err
	}()

	<-startedCh

	type result struct {
		media ResolvedMedia
		err   error
	}
	done2 := make(chan result, 1)
	go func() {
		m, err := resolveMediaURLCached(context.Background(), rawURL, cache)
		done2 <- result{media: m, err: err}
	}()

	time.Sleep(25 * time.Millisecond)
	cancel1()
	time.Sleep(25 * time.Millisecond)
	close(releaseCh)

	res2 := <-done2
	<-done1

	if res2.err != nil {
		t.Fatalf("second caller failed: %v", res2.err)
	}
	if !strings.Contains(res2.media.EmbedURL, "hash=abc12345def") {
		t.Fatalf("expected second caller to receive resolved vk hash, got %q", res2.media.EmbedURL)
	}

	cache.mu.RLock()
	inflightLen := len(cache.inflight)
	cache.mu.RUnlock()
	if inflightLen != 0 {
		t.Fatalf("expected cache.inflight empty, got %d", inflightLen)
	}
	if _, ok := cache.get(rawURL, time.Now()); !ok {
		t.Fatalf("expected resolved vk media to be cached")
	}
}
