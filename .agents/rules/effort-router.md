# Local Effort Router (us)

- **0-tok check (после правок):** `./check.sh` (Go tests `-race` + `swift build` + `.gitignore` check; при ошибке пишет `.cache/failure.json`).
- **Сборка релиза:**
  - macOS bundle: `./macos/scripts/build_app.sh`
  - Linux server: `cd server && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o bin/us-server-linux-amd64 .`
- **Хрупкие зоны (план перед правкой):**
  - `server/hub.go` — WS-протокол, синхронизация и защита от эхо-петли.
  - `macos/Sources/UsApp/PlayerWebView.swift` — `WKUserScript` синхронизация `<video>` и куки.
  - `macos/scripts/build_app.sh` — CLT SDK fallback (`MacOSX26.5.sdk`), `Info.plist`, codesign.
