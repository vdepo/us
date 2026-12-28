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
fi

LAST_STEP="go-test"
(cd server && go test -race ./...)

LAST_STEP="swift-build"
if [ -z "${SDKROOT:-}" ]; then
    CLT_26_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    if [ -d "$CLT_26_SDK" ] && ! xcodebuild -version >/dev/null 2>&1; then
        export SDKROOT="$CLT_26_SDK"
    fi
fi
(cd macos && swift build --arch arm64)

rm -f "$FAIL_FILE"
echo "ALL CHECKS PASSED"
