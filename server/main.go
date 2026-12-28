package main

import (
	"context"
	"crypto/subtle"
	_ "embed"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/gorilla/websocket"
)

//go:embed player.html
var playerHTML []byte

type ServerOptions struct {
	RoomSecret       string
	AllowedOrigins   []string
	ResolveRateBurst float64
	ResolveRateSec   float64
	ResolveCacheTTL  time.Duration
}

func parseAllowedOrigins(raw string) []string {
	var out []string
	for _, part := range strings.Split(raw, ",") {
		o := strings.TrimRight(strings.ToLower(strings.TrimSpace(part)), "/")
		if o != "" {
			out = append(out, o)
		}
	}
	return out
}

func makeOriginChecker(allowed []string) func(r *http.Request) bool {
	if len(allowed) == 0 {
		return func(r *http.Request) bool { return true }
	}
	allowAll := false
	set := make(map[string]struct{}, len(allowed))
	for _, o := range allowed {
		norm := strings.TrimRight(strings.ToLower(strings.TrimSpace(o)), "/")
		if norm == "*" {
			allowAll = true
		} else if norm != "" {
			set[norm] = struct{}{}
		}
	}
	return func(r *http.Request) bool {
		if allowAll {
			return true
		}
		origin := strings.TrimRight(strings.ToLower(strings.TrimSpace(r.Header.Get("Origin"))), "/")
		if origin == "" {
			// Native clients (macOS URLSessionWebSocketTask) omit Origin header.
			return true
		}
		_, ok := set[origin]
		return ok
	}
}

func newServerHandler(hub *Hub, roomSecret string) http.Handler {
	return newServerHandlerWithOptions(hub, ServerOptions{
		RoomSecret: roomSecret,
	})
}

func newServerHandlerWithOptions(hub *Hub, opts ServerOptions) http.Handler {
	roomSecret := opts.RoomSecret
	upgrader := websocket.Upgrader{
		ReadBufferSize:  4096,
		WriteBufferSize: 4096,
		CheckOrigin:     makeOriginChecker(opts.AllowedOrigins),
	}
	resolveLimiter := newIPRateLimiter(opts.ResolveRateBurst, opts.ResolveRateSec)
	cache := newResolveCache(opts.ResolveCacheTTL, 512)

	mux := http.NewServeMux()

	servePlayer := func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		_, _ = w.Write(playerHTML)
	}

	mux.HandleFunc("/", servePlayer)
	mux.HandleFunc("/player", servePlayer)

	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"status":         "ok",
			"clients":        hub.ClientCount(),
			"secretRequired": roomSecret != "",
		})
	})

	mux.HandleFunc("/resolve", func(w http.ResponseWriter, r *http.Request) {
		if roomSecret != "" {
			provided := r.URL.Query().Get("secret")
			if provided == "" {
				provided = r.Header.Get("X-Room-Secret")
			}
			if subtle.ConstantTimeCompare([]byte(provided), []byte(roomSecret)) != 1 {
				http.Error(w, "unauthorized", http.StatusUnauthorized)
				return
			}
		}

		if !resolveLimiter.allow(clientIPFromRequest(r), time.Now()) {
			w.Header().Set("Content-Type", "application/json")
			w.Header().Set("Retry-After", "1")
			w.WriteHeader(http.StatusTooManyRequests)
			_ = json.NewEncoder(w).Encode(map[string]string{"error": "rate limit exceeded"})
			return
		}

		rawURL := strings.TrimSpace(r.URL.Query().Get("url"))
		w.Header().Set("Content-Type", "application/json")
		media, err := resolveMediaURLCached(r.Context(), rawURL, cache)
		if err != nil {
			w.WriteHeader(http.StatusBadRequest)
			_ = json.NewEncoder(w).Encode(map[string]string{"error": err.Error()})
			return
		}
		_ = json.NewEncoder(w).Encode(media)
	})

	mux.HandleFunc("/ws", func(w http.ResponseWriter, r *http.Request) {
		if roomSecret != "" {
			provided := r.URL.Query().Get("secret")
			if provided == "" {
				provided = r.Header.Get("X-Room-Secret")
			}
			if subtle.ConstantTimeCompare([]byte(provided), []byte(roomSecret)) != 1 {
				http.Error(w, "unauthorized", http.StatusUnauthorized)
				return
			}
		}

		if !hub.HasCapacity() {
			http.Error(w, "room is full", http.StatusServiceUnavailable)
			return
		}

		conn, err := upgrader.Upgrade(w, r, nil)
		if err != nil {
			log.Printf("ws upgrade failed: %v", err)
			return
		}

		client := &Client{
			hub:  hub,
			conn: conn,
			send: make(chan []byte, 64),
			user: UserProfile{
				ID:   randomID(8),
				Name: "guest",
			},
		}
		if !hub.Register(client) {
			_ = conn.WriteControl(
				websocket.CloseMessage,
				websocket.FormatCloseMessage(websocket.CloseTryAgainLater, "room is full"),
				time.Now().Add(time.Second),
			)
			_ = conn.Close()
			return
		}
		go client.writePump()
		go client.readPump()
	})

	return mux
}

func main() {
	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8765"
	}
	host := strings.TrimSpace(os.Getenv("HOST"))
	addr := host + ":" + port
	roomSecret := strings.TrimSpace(os.Getenv("ROOM_SECRET"))
	allowedOrigins := parseAllowedOrigins(os.Getenv("ALLOWED_ORIGINS"))

	hubCfg := HubConfig{}
	if rawMax := strings.TrimSpace(os.Getenv("MAX_CLIENTS")); rawMax != "" {
		if v, err := strconv.Atoi(rawMax); err == nil && v > 0 {
			hubCfg.MaxClients = v
		}
	}

	hub := NewHubWithConfig(hubCfg)
	srv := &http.Server{
		Addr: addr,
		Handler: newServerHandlerWithOptions(hub, ServerOptions{
			RoomSecret:     roomSecret,
			AllowedOrigins: allowedOrigins,
		}),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      15 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	errCh := make(chan error, 1)
	go func() {
		log.Printf("us server listening on %s (secret_required=%v, max_clients=%d, allowed_origins=%d)",
			addr, roomSecret != "", hub.maxClients, len(allowedOrigins))
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- err
		}
		close(errCh)
	}()

	select {
	case err := <-errCh:
		if err != nil {
			log.Fatal(err)
		}
	case <-ctx.Done():
		log.Printf("shutting down server...")
		hub.CloseAll()
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if err := srv.Shutdown(shutdownCtx); err != nil {
			log.Printf("server shutdown error: %v", err)
		}
	}
}
