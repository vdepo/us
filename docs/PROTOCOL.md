# us Protocol Specification (v1)

Shared HTTP + WebSocket contract between `us-server` and any desktop client (macOS `SwiftUI`, future Windows/Linux WebView clients).

## 1. Server Environment Variables

| Variable | Default | Description |
| --- | --- | --- |
| `HOST` | `""` | Bind address (all interfaces by default) |
| `PORT` | `8765` | HTTP/WS port |
| `ROOM_SECRET` | `""` | Optional shared secret required on `/ws` and `/resolve` |
| `ALLOWED_ORIGINS` | `""` | Optional comma-separated allowed `Origin` values (empty or `*` allows all; native clients without `Origin` are always allowed) |
| `MAX_CLIENTS` | `32` | Maximum concurrent WebSocket clients |

## 2. Authentication

When `ROOM_SECRET` is set, clients must pass it to `/ws` and `/resolve` via either:
- query parameter `?secret=<ROOM_SECRET>`, or
- HTTP header `X-Room-Secret: <ROOM_SECRET>`.

Invalid or missing secret returns `401 Unauthorized`.

## 3. HTTP Endpoints

- `GET /` and `GET /player` — serves embedded `player.html` (`Cache-Control: no-store`).
- `GET /health` — returns `200 OK`:
  ```json
  { "status": "ok", "clients": 2, "secretRequired": true }
  ```
- `GET /resolve?url=<encoded_url>` — resolves YouTube, VK Video, or direct `.mp4`/`.m3u8` URLs (rate-limited per IP, cached in memory):
  ```json
  {
    "provider": "youtube|vk|direct",
    "videoId": "...",
    "embedUrl": "...",
    "sourceUrl": "..."
  }
  ```

## 4. WebSocket Endpoint (`GET /ws`)

JSON text frames, max message size `512 KB`, per-client rate limit (`burst=25`, `12 msg/s`; `video_reaction` has a stricter bucket `burst=4`, `2 msg/s`).

### Client → Server (`IncomingMessage`)

| `type` | Key fields | Behavior |
| --- | --- | --- |
| `ping` | `clientTime` (ms) | Replies with `pong` (`serverTime`, `clientTime`) for RTT/clock offset |
| `hello` | `user: { id, name, avatar, chatOpen? }` | Registers profile (optional `chatOpen` bool), sends full `state` snapshot to caller, broadcasts `users` |
| `profile_update` | `user: { id, name, avatar }` | Updates profile (`avatar` <= 256 KB), broadcasts `users` |
| `video_load` | `provider`, `videoId`/`url`/`embedUrl`/`sourceUrl`, `startTime` | Loads media for room, increments `seq`, broadcasts `video_load` |
| `video_clear` | — | Clears active media, increments `seq`, broadcasts `video_clear` |
| `playback` | `action` (`play`\|`pause`\|`seek`), `time` (sec), `seq` | Updates playback state, increments `seq`, broadcasts `playback` |
| `chat_send` | `text` (<= 1000 runes) | Appends to history (last 100), broadcasts `chat_message` |
| `chat_typing` | `typing` (bool) | Broadcasts ephemeral `chat_typing` to peers |
| `chat_state` | `chatOpen` (bool) | Updates caller's `chatOpen` presence and broadcasts `chat_state` to peers |
| `chat_react` | `messageId`, `emoji` | Toggles emoji (<= 3 per user per message), broadcasts `chat_reaction` |
| `queue_add` | `provider`, `videoId`/`url`/`embedUrl`/`sourceUrl`, `title` (<= 140 runes) | Appends to queue (max 50), broadcasts `queue_state` |
| `queue_remove` | `queueItemId` | Removes item from queue, broadcasts `queue_state` |
| `queue_play_next` | `queueItemId` (optional) | Pops next (or specific) item, loads it, broadcasts `video_load` + `queue_state` |
| `video_reaction` | `emoji` | Broadcasts ephemeral `video_reaction` overlay |

### Server → Client (`OutgoingMessage`)

- `state`: `{ type, room: RoomSnapshot }` (`provider`, `videoId`, `embedUrl`, `sourceUrl`, `playing`, `time`, `updatedAt`, `serverTime`, `seq`, `users`, `messages`, `queue`)
- `users`: `{ type, users }`
- `pong`: `{ type, serverTime, clientTime }`
- `video_load`: `{ type, senderId, provider, videoId, embedUrl, sourceUrl, startTime, updatedAt, serverTime, seq }`
- `video_clear`: `{ type, senderId, seq }`
- `playback`: `{ type, senderId, action, time, updatedAt, serverTime, seq }`
- `chat_message`: `{ type, message }`
- `chat_typing`: `{ type, senderId, typing }`
- `chat_state`: `{ type, senderId, chatOpen }`
- `chat_reaction`: `{ type, messageId, reactions }`
- `queue_state`: `{ type, queue }`
- `video_reaction`: `{ type, senderId, emoji }`

## 5. Cross-Platform Client Contract

To avoid duplicating sync logic across OSes:
1. Keep all room state, validation, rate limiting, and sequencing (`seq`, `serverTime`) on `us-server`.
2. Clients implement only:
   - WebSocket transport + `ping`/`pong` clock-offset estimation + reconnect backoff,
   - native/system WebView (`WKWebView` on macOS, WebView2 on Windows, WebKitGTK on Linux) with a shared JS `<video>` bridge (`play`/`pause`/`seek` + echo suppression),
   - thin UI shell (chat, queue, reactions, settings).
