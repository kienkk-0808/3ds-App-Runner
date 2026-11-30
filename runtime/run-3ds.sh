#!/usr/bin/env bash
set -uo pipefail

game="${1:?Missing 3DS native game directory}"
if [[ ! -d "$game" || ! -s "$game/game.3ds" || ! -s "$game/title.so" ]]; then
    echo "[3DS Runner] Invalid game directory: $game" >&2
    exit 1
fi

game="$(cd -- "$game" && pwd -P)"
RUNTIME_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ENGINE="$RUNTIME_DIR/pocket_native_jm"
CFG_DIR="$RUNTIME_DIR/config"
RUNNER_CFG="$CFG_DIR/runner.cfg"
mkdir -p "$CFG_DIR"

if [[ ! -x "$ENGINE" ]]; then
    chmod +x "$ENGINE" 2>/dev/null || true
fi
if [[ ! -x "$ENGINE" ]]; then
    echo "[3DS Runner] Missing executable runtime: $ENGINE" >&2
    exit 1
fi

# Determine 16-hex Title ID
folder_name="${game##*/}"
title_id=""
if [[ "$folder_name" =~ ^[0-9A-Fa-f]{16}$ ]]; then
    title_id="${folder_name^^}"
elif [[ -f "$game/game-info.json" ]]; then
    title_id="$(sed -nE 's/.*"title_id"[[:space:]]*:[[:space:]]*"([0-9A-Fa-f]{16})".*/\1/p' "$game/game-info.json" | head -n 1)"
    title_id="${title_id^^}"
fi
if [[ -z "$title_id" ]]; then
    parent_dir="${game%/*}"
    sh_candidate="$parent_dir/$folder_name.sh"
    if [[ -f "$sh_candidate" ]]; then
        title_id="$(sed -n 's/^# JM_3DS_TITLE_ID=\([0-9A-Fa-f]\{16\}\)\r\{0,1\}$/\1/p' "$sh_candidate" | head -n 1)"
        title_id="${title_id^^}"
    fi
fi

# Read runner settings (display_mode=kms|sdl2, logging=1|0, power_mode=auto|performance|balanced|saver, fast=1|0)
# Default to sdl2 to prevent KMS display-lock when returning to launcher
display_mode="sdl2"
logging="1"
power_mode="auto"
fast_mode="1"
if [[ -r "$RUNNER_CFG" ]]; then
    while IFS='=' read -r k v; do
        v="${v%$'\r'}"
        case "$k" in
            display_mode) [[ "$v" == "kms" || "$v" == "sdl2" ]] && display_mode="$v" ;;
            logging) [[ "$v" == "0" || "$v" == "1" ]] && logging="$v" ;;
            power_mode) [[ "$v" == "auto" || "$v" == "performance" || "$v" == "balanced" || "$v" == "saver" ]] && power_mode="$v" ;;
            fast_mode) [[ "$v" == "0" || "$v" == "1" ]] && fast_mode="$v" ;;
        esac
    done < "$RUNNER_CFG"
fi

data="$game/data"
mkdir -p "$data" "$data/cache"

# Map POCKET_NATIVE_TITLES cleanly even if user renamed the game folder
if [[ -n "$title_id" && "$folder_name" == "$title_id" ]]; then
    export POCKET_NATIVE_TITLES="${game%/*}"
elif [[ -n "$title_id" ]]; then
    title_bridge="/tmp/3ds_runner_titles"
    mkdir -p "$title_bridge"
    ln -sfn "$game" "$title_bridge/$title_id"
    export POCKET_NATIVE_TITLES="$title_bridge"
else
    export POCKET_NATIVE_TITLES="${game%/*}"
fi

if [[ "$fast_mode" == "1" ]]; then
    export ZAKURO_FAST=1
else
    unset ZAKURO_FAST 2>/dev/null || true
fi

if [[ "$display_mode" == "kms" ]]; then
    export ZAKURO_KMS=1
else
    unset ZAKURO_KMS 2>/dev/null || true
fi

export ZAKURO_DATA="$data"
export ZAKURO_RECOMPILED="$game/title.so"
export ZAKURO_SHADER_MANIFEST="$data/shaders.txt"
export ZAKURO_VERTEX_LIST="$game/vertex/vertex.txt"
export POCKET_NATIVE_POWER="$RUNTIME_DIR/power.sh"
export POCKET_NATIVE_CONFIG="$CFG_DIR"
export ZAKURO_AUTO_PROFILE=1
export XDG_CACHE_HOME="$data/cache"

# Optional game title for logs/UI
if [[ -r "$game/game-info.json" ]]; then
    gtitle="$(sed -nE 's/.*"name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$game/game-info.json" | head -n 1)"
    [[ -n "$gtitle" ]] && export ZAKURO_GAME_TITLE="$gtitle"
fi

[ -f "$data/drops.txt" ] && export ZAKURO_DROP_DRAWS="$(cat "$data/drops.txt")"

# Wake any offline CPU cores on Allwinner A523
for c in /sys/devices/system/cpu/cpu[1-9]/online; do
    if [ -f "$c" ] && [ "$(cat "$c" 2>/dev/null)" = "0" ]; then
        echo 1 > "$c" 2>/dev/null || true
    fi
done

if [[ "$power_mode" != "auto" ]]; then
    bash "$RUNTIME_DIR/power.sh" "$power_mode" >/dev/null 2>&1 || true
fi

cd "$game" || exit 1

status=0
while true; do
    if [[ "$logging" == "0" ]]; then
        "$ENGINE" "$game/game.3ds" >/dev/null 2>&1
        status=$?
    else
        [ ! -f "$data/log.txt" ] || cp -f "$data/log.txt" "$data/log.previous.txt" 2>/dev/null || true
        [ ! -f "$data/fps-drop-profile.txt" ] || mv -f "$data/fps-drop-profile.txt" "$data/fps-drop-profile.previous.txt" 2>/dev/null || true
        {
            echo "=== 3DS Native Runner ==="
            echo "Date: $(date)"
            echo "Game: $game (TitleID: ${title_id:-unknown})"
            echo "Display mode: $display_mode | Fast: $fast_mode | Power: $power_mode"
            echo "XDG_CACHE_HOME=$XDG_CACHE_HOME"
            grep -E '^(MemTotal|MemAvailable|SwapTotal|SwapFree):' /proc/meminfo 2>/dev/null || true
            uname -a 2>/dev/null || true
            "$ENGINE" "$game/game.3ds"
        } > "$data/log.txt" 2>&1
        status=$?
    fi
    # Exit code 3 = Pocket Native requested restart after applying settings
    [ "$status" -eq 3 ] || break
done

if [[ "$logging" != "0" && "$status" -ne 0 ]]; then
    {
        echo "Exit status: $status"
        dmesg 2>/dev/null | grep -iE "pocket|segv|sigsegv|fault|Oops|killed" | tail -20 || true
    } >> "$data/log.txt" 2>&1 || true
fi

bash "$RUNTIME_DIR/power.sh" normal >/dev/null 2>&1 || true

# Do NOT turn CPU cores offline upon exit to prevent kernel freezes on A523 Longan

exit "$status"
