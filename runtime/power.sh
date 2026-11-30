#!/bin/sh
# power.sh saver|balanced|performance|normal
# Tuned for TrimUI Smart Pro S (Allwinner A523 octa-core + Mali-G57 MC1)
# and compatible with standard Allwinner/Rockchip cpufreq + devfreq sysfs.

saved=/tmp/3ds_runner_governors
gpu=$(ls -d /sys/class/devfreq/*gpu* /sys/class/devfreq/*mali* 2>/dev/null | head -1)
dmc=/sys/devices/platform/dmc/devfreq/dmc

set_to() {
    [ -w "$1" ] 2>/dev/null || [ "$(id -u)" = 0 ] || {
        echo "$2" | sudo -n tee "$1" >/dev/null 2>&1
        return
    }
    if [ "$(id -u)" = 0 ]; then
        echo "$2" > "$1" 2>/dev/null
    else
        echo "$2" | sudo -n tee "$1" >/dev/null 2>&1
    fi
}

governor() {
    cat "$1/$2" 2>/dev/null || echo -
}

save_state() {
    [ -f "$saved" ] && return 0
    {
        for p in /sys/devices/system/cpu/cpufreq/policy*; do
            [ -d "$p" ] || continue
            echo "cpu|$p|$(governor "$p" scaling_governor)|$(governor "$p" scaling_max_freq)"
        done
        [ -n "$gpu" ] && echo "gpu|$gpu|$(governor "$gpu" governor)|$(governor "$gpu" min_freq)"
        [ -d "$dmc" ] && echo "dmc|$dmc|$(governor "$dmc" governor)|-"
    } > "$saved"
}

restore_state() {
    [ -f "$saved" ] || exit 0
    while IFS='|' read -r kind path gov freq; do
        case "$kind" in
            cpu)
                [ "$gov" = - ] || set_to "$path/scaling_governor" "$gov"
                [ "$freq" = - ] || set_to "$path/scaling_max_freq" "$freq"
                ;;
            gpu)
                [ "$gov" = - ] || set_to "$path/governor" "$gov"
                [ "$freq" = - ] || set_to "$path/min_freq" "$freq"
                ;;
            dmc)
                [ "$gov" = - ] || set_to "$path/governor" "$gov"
                ;;
        esac
    done < "$saved"
    rm -f "$saved"
}

case "${1:-normal}" in
    performance)
        save_state
        for p in /sys/devices/system/cpu/cpufreq/policy*; do
            [ -d "$p" ] || continue
            [ -f "$p/cpuinfo_max_freq" ] && set_to "$p/scaling_max_freq" "$(cat "$p/cpuinfo_max_freq")"
            set_to "$p/scaling_governor" "performance"
        done
        if [ -n "$gpu" ]; then
            set_to "$gpu/governor" "performance"
            [ -f "$gpu/max_freq" ] && set_to "$gpu/min_freq" "$(cat "$gpu/max_freq")"
        fi
        [ -d "$dmc" ] && set_to "$dmc/governor" "performance"
        ;;
    balanced)
        save_state
        for p in /sys/devices/system/cpu/cpufreq/policy*; do
            [ -d "$p" ] || continue
            [ -f "$p/cpuinfo_max_freq" ] && set_to "$p/scaling_max_freq" "$(cat "$p/cpuinfo_max_freq")"
            set_to "$p/scaling_governor" "schedutil"
            [ "$(governor "$p" scaling_governor)" = "schedutil" ] || set_to "$p/scaling_governor" "ondemand"
        done
        if [ -n "$gpu" ]; then
            set_to "$gpu/governor" "performance"
            [ -f "$gpu/max_freq" ] && set_to "$gpu/min_freq" "$(cat "$gpu/max_freq")"
        fi
        [ -d "$dmc" ] && set_to "$dmc/governor" "performance"
        ;;
    saver)
        save_state
        for p in /sys/devices/system/cpu/cpufreq/policy*; do
            [ -d "$p" ] || continue
            set_to "$p/scaling_governor" "ondemand"
            set_to "$p/scaling_max_freq" "1400000"
        done
        if [ -n "$gpu" ]; then
            set_to "$gpu/governor" "simple_ondemand"
        fi
        ;;
    *)
        restore_state
        ;;
esac

echo "power ${1:-normal}: gpu=${gpu:-none} ($(governor "${gpu:-/nonexistent}" cur_freq))"
exit 0
