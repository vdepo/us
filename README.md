# us

**🇬🇧 English** · [🇷🇺 Русский](#ru)

Lightweight self-hosted watch-together app for two — native macOS client (`SwiftUI` + `WKWebView`) + single-binary Go server with zero database (~5 MB RAM).

## Screenshots / Скриншоты

![us macOS client](docs/screenshots/app.png)

<a id="ru"></a>
<details>
<summary><strong>🇷🇺 Читать на русском (раскрывается прямо здесь)</strong></summary>

<br>

**us** — лёгкое self-hosted приложение для совместного просмотра видео вдвоём: нативный клиент под macOS (`SwiftUI` + `WKWebView`) и минималистичный Go-сервер без БД (~5 MB RAM).

### Возможности

- **Провайдеры:** YouTube, VK Видео и прямые `.mp4` / `.m3u8` потоки.
- **Синхронизация:** общее воспроизведение (`play` / `pause` / `seek`) с защитой от эхо-петли, автоматическим реконнектом и коррекцией дрейфа.
- **Общая очередь:** добавление, удаление и переход к следующему видео из общего плейлиста (до 50 элементов).
- **Авторизация в сервисах:** встроенное окно входа с общими куками — работают ролики 18+ и видео с запретом встраивания.
- **Чат и реакции:** боковая панель чата (выдвигается в фуллскрине по `⌘K`), до 3 реакций на сообщение, быстрые реакции поверх видео и системные уведомления macOS.
- **Окно и управление:** плавающее мини-окно (PiP поверх окон), настраиваемые горячие клавиши и редактор расположения оверлеев.
- **Приватность:** self-hosted, опциональный `ROOM_SECRET` и `ALLOWED_ORIGINS`, хорошо работает поверх Tailscale или локальной сети.

### Требования

- **Клиент:** macOS 15+ (Apple Silicon), Windows или Linux (Tauri v2, `desktop/`)
- **Сервер:** бесплатный деплой на Render, либо Docker / Go 1.24+ (Linux / macOS / Windows)

### Бесплатный запуск за 2 минуты (без VPS)

[![Deploy to Render](https://render.com/images/deploy-to-render-button.svg)](https://render.com/deploy?repo=https://github.com/vdepo/us)

1. Нажми **Deploy to Render** — сервер соберётся из `server/Dockerfile` на бесплатном тарифе, `ROOM_SECRET` сгенерируется автоматически (посмотреть его можно во вкладке **Environment**).
2. Скопируй выданный адрес (`https://....onrender.com`) и `ROOM_SECRET` в настройки `us` (macOS, Windows или Linux).
3. Нажми **Скопировать приглашение** (`us://...`) и отправь партнёру — ему достаточно вставить ссылку в настройках.

> На бесплатном тарифе Render сервер засыпает после 15 минут простоя (первое подключение занимает ~30–50 сек); во время просмотра активный WebSocket держит его онлайн.

### Быстрый старт (self-hosted)

**Сервер (Docker Compose):**
```bash
cd server
ROOM_SECRET=your-secret docker compose up -d
```

**Сервер (бинарник из Releases или сборка из исходников):**
```bash
cd server
go build -o bin/us-server .
PORT=8765 ROOM_SECRET=your-secret ./bin/us-server
```

**macOS-клиент:**
1. Скачай `us-macos-arm64.zip` из раздела **Releases** (или собери локально через `./macos/scripts/build_app.sh`).
2. Открой `us.app` и укажи адрес сервера (`host:8765`) и `ROOM_SECRET` (если задан).

### Планы (Roadmap)

- [x] **Спецификация протокола:** единый HTTP/WS контракт ([`docs/PROTOCOL.md`](docs/PROTOCOL.md)).
- [x] **CI и авто-релизы:** GitHub Actions (`ubuntu-latest`, `macos-latest`, `windows-latest`) для тестов и сборки артефактов.
- [x] **Клиент под Windows и Linux:** Tauri v2 (`desktop/`) поверх [`docs/PROTOCOL.md`](docs/PROTOCOL.md) с общим JS-мостом `shared/direct_site_bridge.js`.
- [ ] **Демо-гиф и доп. скриншоты** (мини-окно, очередь, редактор оверлеев).

### Баг-репорты и связь

Нашёл баг или есть идея?

- **Telegram (отвечаю быстрее всего):** [@v_depo](https://t.me/v_depo)
- **GitHub Issues:** создай тикет по [шаблону баг-репорта](.github/ISSUE_TEMPLATE/bug_report.md) и укажи ОС, версию клиента/сервера и провайдер видео.

</details>

---

## Features

- **Video sources:** YouTube, VK Video, and direct `.mp4` / `.m3u8` streams.
- **Playback sync:** synced `play`, `pause`, and `seek` with echo-loop protection, auto-reconnect, and drift correction.
- **Shared queue:** collaborative playlist (`add` / `remove` / `play next`, up to 50 items).
- **First-party logins:** sign into YouTube/VK inside the app using shared cookies (supports age-restricted and embed-disabled videos).
- **Live chat & reactions:** fullscreen slide-over chat (`⌘K`, left or right side), up to 3 reactions per message, floating video reactions, and native macOS notifications.
- **Flexible UI:** floating mini-window, customizable hotkeys, and draggable overlay layout editor.
- **Lightweight & private:** single Go binary (~5 MB RAM), in-memory room state, no database, optional `ROOM_SECRET` and `ALLOWED_ORIGINS`, works cleanly over Tailscale or LAN.

## Requirements

- **Client:** macOS 15+ (Apple Silicon), Windows, or Linux (Tauri v2, `desktop/`)
- **Server:** free Render deploy, or Docker / Go 1.24+ (Linux / macOS / Windows)

## Free 2-Minute Deploy (No VPS)

[![Deploy to Render](https://render.com/images/deploy-to-render-button.svg)](https://render.com/deploy?repo=https://github.com/vdepo/us)

1. Click **Deploy to Render** — the server builds from `server/Dockerfile` on the free tier and auto-generates `ROOM_SECRET` (visible under **Environment**).
2. Paste your `https://....onrender.com` URL and `ROOM_SECRET` into the `us` app (macOS, Windows, or Linux).
3. Click **Copy invite** (`us://...`) and send it to your partner to paste in Settings.

> On Render's free tier, the service spins down after 15 minutes of inactivity (~30–50 s cold start); an active WebSocket keeps it awake while watching.

## Quick Start (Self-Hosted)

### 1. Run the server

**Docker Compose**
```bash
cd server
ROOM_SECRET=change-me docker compose up -d
```

**Go binary (from Releases or built from source)**
```bash
cd server
go test -race ./...
go build -o bin/us-server .
PORT=8765 ROOM_SECRET=change-me ./bin/us-server
```

> Leave `ROOM_SECRET` empty if the server is only reachable inside a private network (e.g. Tailscale). A sample `systemd` unit is available in [`server/us.service`](server/us.service).

### 2. Run the macOS client

1. Download `us-macos-arm64.zip` from **Releases** (or build locally with `./macos/scripts/build_app.sh`).
2. Open `us.app` and enter your server address (`host:8765`) and `ROOM_SECRET` (if configured).

## Build from Source

```bash
./check.sh
./macos/scripts/build_app.sh
open macos/dist/us.app
```

## Roadmap

- [x] **Protocol specification:** documented HTTP/WS contract in [`docs/PROTOCOL.md`](docs/PROTOCOL.md).
- [x] **CI & automated releases:** GitHub Actions matrix (`ubuntu-latest`, `macos-latest`, `windows-latest`).
- [x] **Windows & Linux desktop client:** Tauri v2 client (`desktop/`) built on [`docs/PROTOCOL.md`](docs/PROTOCOL.md) sharing `shared/direct_site_bridge.js`.
- [ ] **Demo GIF & extra screenshots** (mini-window, queue, overlay editor).

## Bug Reports & Contact

Found a bug or have a suggestion?

- **Telegram (fastest reply):** [@v_depo](https://t.me/v_depo)
- **GitHub Issues:** open an issue using the [bug report template](.github/ISSUE_TEMPLATE/bug_report.md) and include your OS, client/server versions, and video source.

## License

[MIT](LICENSE) © 2026 depo
