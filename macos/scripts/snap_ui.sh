#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$ROOT_DIR/.snapshots"
mkdir -p "$OUT_DIR"

if [ -n "${US_SNAP_BIN:-}" ] && [ -x "$US_SNAP_BIN" ]; then
    BIN="$US_SNAP_BIN"
elif [ -x "$ROOT_DIR/dist/us.app/Contents/MacOS/us" ]; then
    BIN="$ROOT_DIR/dist/us.app/Contents/MacOS/us"
else
    # shellcheck source=resolve_sdk.sh
    source "$ROOT_DIR/scripts/resolve_sdk.sh"
    (cd "$ROOT_DIR" && swift build --arch arm64 >/dev/null)
    BIN="$(cd "$ROOT_DIR" && swift build --arch arm64 --show-bin-path)/us"
fi

BIN_DIR="$(dirname "$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$BIN")")"
SNAP_DYLD_PATH=""
if [ -d "$BIN_DIR/Sparkle.framework" ]; then
    SNAP_DYLD_PATH="$BIN_DIR"
fi

echo "Using binary: $BIN"
echo "Output dir:   $OUT_DIR"

CURRENT_SNAP_PID=""
CURRENT_SNAP_LOG=""

cleanup_snap() {
    if [ -n "$CURRENT_SNAP_PID" ]; then
        kill "$CURRENT_SNAP_PID" 2>/dev/null || true
        wait "$CURRENT_SNAP_PID" 2>/dev/null || true
        CURRENT_SNAP_PID=""
    fi
    if [ -n "$CURRENT_SNAP_LOG" ]; then
        rm -f "$CURRENT_SNAP_LOG"
        CURRENT_SNAP_LOG=""
    fi
}
trap cleanup_snap EXIT INT TERM

capture_one() {
    local screen="$1"
    local theme="$2"
    local style="$3"
    local accent="$4"
    local name="${theme}_${style}_${accent}_${screen}.png"
    local out="$OUT_DIR/$name"
    local log_file
    log_file="$(mktemp -t us_snap_log.XXXXXX)"
    CURRENT_SNAP_LOG="$log_file"

    local use_inprocess="${US_SNAP_INPROCESS:-0}"
    if [ "$use_inprocess" = "1" ]; then
        DYLD_FRAMEWORK_PATH="${SNAP_DYLD_PATH}${DYLD_FRAMEWORK_PATH:+:$DYLD_FRAMEWORK_PATH}" \
        US_SNAP_MOCK=1 \
        US_SNAP_SCREEN="$screen" \
        US_SNAP_THEME="$theme" \
        US_SNAP_STYLE="$style" \
        US_SNAP_ACCENT="$accent" \
        US_SNAP_OUT="$out" \
        "$BIN" -NSQuitAlwaysKeepsWindows NO >"$log_file" 2>&1 &
    else
        DYLD_FRAMEWORK_PATH="${SNAP_DYLD_PATH}${DYLD_FRAMEWORK_PATH:+:$DYLD_FRAMEWORK_PATH}" \
        US_SNAP_MOCK=1 \
        US_SNAP_SCREEN="$screen" \
        US_SNAP_THEME="$theme" \
        US_SNAP_STYLE="$style" \
        US_SNAP_ACCENT="$accent" \
        "$BIN" -NSQuitAlwaysKeepsWindows NO >"$log_file" 2>&1 &
    fi
    local pid=$!
    CURRENT_SNAP_PID="$pid"

    local wid=""
    local tries=0
    while [ "$tries" -lt 80 ]; do
        if ! kill -0 "$pid" 2>/dev/null; then
            echo "FAIL $name (process exited early):" >&2
            cat "$log_file" >&2
            cleanup_snap
            return 1
        fi
        if [ "$use_inprocess" = "1" ]; then
            if grep -q "^SNAP_SAVED=" "$log_file" 2>/dev/null; then
                wid="$(sed -n 's/^WINDOW_ID=\([0-9][0-9]*\).*/\1/p' "$log_file" | head -n 1 || true)"
                break
            fi
        else
            wid="$(sed -n 's/^WINDOW_ID=\([0-9][0-9]*\).*/\1/p' "$log_file" | head -n 1 || true)"
            if [ -n "$wid" ]; then
                break
            fi
        fi
        sleep 0.1
        tries=$((tries + 1))
    done

    if [ -z "$wid" ]; then
        echo "FAIL $name (timeout waiting for WINDOW_ID)" >&2
        cleanup_snap
        return 1
    fi

    if [ "$use_inprocess" != "1" ]; then
        if [ "$screen" = "settings" ]; then
            sleep 1.1
            local sheet_wid
            sheet_wid="$(sed -n 's/^SHEET_WINDOW_ID=\([0-9][0-9]*\).*/\1/p' "$log_file" | head -n 1 || true)"
            if [ -n "$sheet_wid" ]; then
                wid="$sheet_wid"
            fi
        else
            sleep 0.8
        fi

        if ! screencapture -l "$wid" -o -x "$out" 2>/dev/null; then
            cleanup_snap
            echo "WARN screencapture -l blocked (no Screen Recording permission); falling back to in-process NSView render" >&2
            US_SNAP_INPROCESS=1 capture_one "$screen" "$theme" "$style" "$accent"
            return $?
        fi
    fi

    cleanup_snap
    echo "OK   $name (wid=$wid)"
}

# Matrix: dark/light x liquidGlass/editorial (+ monochrome)
CASES=(
    "lobby dark liquidGlass blue"
    "player dark liquidGlass blue"
    "chat_left dark liquidGlass blue"
    "narrow dark liquidGlass blue"
    "settings dark liquidGlass blue"
    "lobby light liquidGlass blue"
    "player light liquidGlass blue"
    "narrow light liquidGlass blue"
    "settings light liquidGlass blue"
    "player dark editorial blue"
    "chat_left dark editorial blue"
    "lobby light editorial blue"
    "player light editorial blue"
    "player dark liquidGlass monochrome"
)

FILTER="${1:-}"
for entry in "${CASES[@]}"; do
    read -r screen theme style accent <<< "$entry"
    key="${theme}_${style}_${accent}_${screen}"
    if [ -n "$FILTER" ] && [[ "$key" != *"$FILTER"* ]]; then
        continue
    fi
    capture_one "$screen" "$theme" "$style" "$accent"
done

echo "Done. Snapshots saved in $OUT_DIR"
