#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
CACHE_DIR="$ROOT_DIR/.cache"
FAIL_FILE="$CACHE_DIR/failure.json"
LAST_STEP="init"

record_failure() {
    local code=$?
    mkdir -p "$CACHE_DIR"
    python3 - "$FAIL_FILE" "$LAST_STEP" "$BASH_COMMAND" "$code" <<'PY'
import json, sys, time
out, step, cmd, code = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
with open(out, "w", encoding="utf-8") as f:
    json.dump({"step": step, "command": cmd, "exit_code": code, "ts": int(time.time())}, f, ensure_ascii=False, indent=2)
PY
    exit "$code"
}
trap record_failure ERR

cd "$ROOT_DIR"

LAST_STEP="gitignore-check"
for req in ".env" "PROJECT_CONTEXT.md" "PROJECT_HISTORY.md"; do
    grep -qxF "$req" .gitignore || { echo "Missing $req in .gitignore" >&2; exit 1; }
done

LAST_STEP="shared-bridge-check"
test -s shared/direct_site_bridge.js || { echo "Missing shared/direct_site_bridge.js" >&2; exit 1; }
if command -v node >/dev/null 2>&1; then
    node --check shared/direct_site_bridge.js
    if [ -f desktop/ui/app.js ]; then
        node --check desktop/ui/app.js
    fi
    if [ -f server/player.html ]; then
        python3 - <<'PY'
import os, re, subprocess, sys, tempfile
with open("server/player.html", "r", encoding="utf-8") as f:
    html = f.read()
scripts = re.findall(r"<script(?![^>]*\bsrc=)[^>]*>(.*?)</script>", html, flags=re.S | re.I)
if not scripts:
    sys.exit(0)
tmp_path = ""
try:
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as tf:
        tf.write("\n;\n".join(scripts))
        tmp_path = tf.name
    subprocess.run(["node", "--check", tmp_path], check=True)
finally:
    if tmp_path and os.path.exists(tmp_path):
        os.remove(tmp_path)
PY
    fi
fi

LAST_STEP="go-vet"
(cd server && go vet ./...)

LAST_STEP="go-test"
(cd server && go test -race ./...)

LAST_STEP="swift-build"
# shellcheck source=macos/scripts/resolve_sdk.sh
source "$ROOT_DIR/macos/scripts/resolve_sdk.sh"
(cd macos && swift build --arch arm64)

if command -v cargo >/dev/null 2>&1 && [ -f desktop/src-tauri/Cargo.toml ]; then
    LAST_STEP="cargo-check"
    (cd desktop/src-tauri && cargo check)
fi

rm -f "$FAIL_FILE"
echo "ALL CHECKS PASSED"
