#!/bin/bash

APP_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)" || exit 1
RUNTIME_DIR="$APP_DIR/runtime"
LAUNCHER_DIR="$APP_DIR/launcher"

mkdir -p "$APP_DIR/native/.metadata" "$RUNTIME_DIR/config" || exit 1
echo "$APP_DIR" > /tmp/3ds_runner_dir

chmod +x "$APP_DIR/launch.sh" \
    "$RUNTIME_DIR/scan-3ds.sh" \
    "$RUNTIME_DIR/run-3ds.sh" \
    "$RUNTIME_DIR/power.sh" \
    "$RUNTIME_DIR/pocket_native_jm" \
    "$LAUNCHER_DIR/libs/love" \
    "$LAUNCHER_DIR/libs/gptokeyb2" 2>/dev/null || true

RESUME_FILE="/tmp/3ds_runner_resume"
STATE_FILE="/tmp/3ds_runner_state"
LAUNCH_PATH_FILE="/tmp/3ds_runner_launch_path"

# Cold start from StockOS Apps menu
rm -f "$RESUME_FILE" "$STATE_FILE" "$LAUNCH_PATH_FILE"

run_scan() {
    if ! bash "$RUNTIME_DIR/scan-3ds.sh" "$APP_DIR"; then
        : > /tmp/3ds_runner_list
    fi
}

has_interpose() {
    [ -f "$LAUNCHER_DIR/libs/libs.aarch64/libinterpose.aarch64.so" ] && return 0
    [ -f "/usr/lib/libinterpose.aarch64.so" ] && return 0
    [ -f "/lib/libinterpose.aarch64.so" ] && return 0
    return 1
}

reset_display() {
    printf "\033c" > /dev/tty0 2>/dev/null || true
    echo 0 > /sys/class/drm/card0-DSI-1/rotate 2>/dev/null || true
    echo 0 > /sys/class/drm/card0-DSI-1/force_rotate 2>/dev/null || true
    if [ -x "/usr/trimui/bin/pic2fb_drm" ]; then
        /usr/trimui/bin/pic2fb_drm /usr/trimui/bin/splash.png 60 >/dev/null 2>&1 || true
    fi
}

run_launcher() {
    local libdir="$LAUNCHER_DIR/libs/libs.aarch64"
    local gptokeyb="$LAUNCHER_DIR/libs/gptokeyb2"

    cd "$LAUNCHER_DIR" || exit 1

    if [ -x "$gptokeyb" ] && has_interpose; then
        LD_LIBRARY_PATH="$libdir${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
            "$gptokeyb" "love" &
    fi

    LD_LIBRARY_PATH="$libdir${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
        ./libs/love . > /tmp/3ds_launcher.log 2>&1
    local ret=$?

    pkill -9 -x gptokeyb2 2>/dev/null || true

    # Exit code 2 means the user selected a 3DS game to launch
    if [ "$ret" -ne 2 ]; then
        reset_display
        exit "$ret"
    fi
}

run_game() {
    local game_dir
    game_dir="$(cat "$LAUNCH_PATH_FILE" 2>/dev/null || true)"
    [ -n "$game_dir" ] || return 1
    bash "$RUNTIME_DIR/run-3ds.sh" "$game_dir"
}

cleanup() {
    killall -9 pocket_native_jm 2>/dev/null || true
    pkill -9 -x gptokeyb2 2>/dev/null || true
    reset_display
}
trap cleanup EXIT INT TERM

reset_display
run_scan

while true; do
    run_launcher
    touch "$RESUME_FILE"
    run_game || true

    # Clean up lingering processes and restore display state
    killall -9 pocket_native_jm 2>/dev/null || true
    sleep 0.3
    reset_display

    run_scan
done
