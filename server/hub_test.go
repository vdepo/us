package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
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

	// 5. Reaction limit: max 3 per user per message; 4th is ignored, removing 1 allows adding another
	for _, em := range []string{"❤️", "😂", "🔥"} {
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
	// 4th reaction from c2 should be ignored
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
		t.Fatalf("expected 4th reaction ignored and 🔥 removed, got %+v", rAfterRemove.Reactions)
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
