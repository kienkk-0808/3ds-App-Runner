#!/usr/bin/env bash
set -euo pipefail

APP_DIR="${1:?Missing app root}"
APP_REAL="$(cd -- "$APP_DIR" && pwd -P)"

list="$(mktemp /tmp/3ds-runner-scan.XXXXXX)"
trap 'rm -f -- "$list"' EXIT

# Scan all common native 3DS locations on TrimUI Smart Pro S SD card.
candidates=(
    "$APP_REAL/native"
    "$APP_REAL/games"
    "/mnt/SDCARD/native"
    "/mnt/SDCARD/Roms/3DS_NATIVE"
    "/mnt/SDCARD/Roms/3DS"
)

# Also check sibling 'native' folder if placed in a custom folder
parent_two="$(cd -- "$APP_REAL/../.." 2>/dev/null && pwd -P || true)"
if [[ -n "$parent_two" && -d "$parent_two/native" ]]; then
    candidates+=("$parent_two/native")
fi

declare -A seen_roots=()
declare -A seen_games=()

for root in "${candidates[@]}"; do
    [[ -d "$root" ]] || continue
    real_root="$(cd -- "$root" 2>/dev/null && pwd -P || true)"
    [[ -n "$real_root" ]] || continue
    if [[ -n "${seen_roots[$real_root]+x}" ]]; then
        continue
    fi
    seen_roots["$real_root"]=1
    mkdir -p "$real_root/.metadata" 2>/dev/null || true

    while IFS= read -r -d '' dir; do
        real_dir="$(cd -- "$dir" 2>/dev/null && pwd -P || true)"
        [[ -n "$real_dir" ]] || continue
        if [[ -s "$real_dir/game.3ds" && -s "$real_dir/title.so" ]]; then
            if [[ -z "${seen_games[$real_dir]+x}" ]]; then
                seen_games["$real_dir"]=1
                printf '%s\n' "$real_dir" >> "$list"
            fi
        fi
    done < <(find "$real_root" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -print0 2>/dev/null)
done

sort -o "$list" "$list"
mv -f -- "$list" /tmp/3ds_runner_list
