package main

import (
	"crypto/subtle"
	_ "embed"
	"encoding/json"
	"log"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/gorilla/websocket"
)

//go:embed player.html
var playerHTML []byte

var upgrader = websocket.Upgrader{
	ReadBufferSize:  4096,
	WriteBufferSize: 4096,
	CheckOrigin: func(r *http.Request) bool {
		return true
	},
}

func newServerHandler(hub *Hub, roomSecret string) http.Handler {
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

		rawURL := strings.TrimSpace(r.URL.Query().Get("url"))
		w.Header().Set("Content-Type", "application/json")
		media, err := resolveMediaURL(r.Context(), rawURL)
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
		hub.Register(client)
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

	hub := NewHub()
	srv := &http.Server{
		Addr:              addr,
		Handler:           newServerHandler(hub, roomSecret),
		ReadHeaderTimeout: 10 * time.Second,
	}

	log.Printf("us server listening on %s (secret_required=%v)", addr, roomSecret != "")
	if err := srv.ListenAndServe(); err != nil {
		log.Fatal(err)
	}
}
