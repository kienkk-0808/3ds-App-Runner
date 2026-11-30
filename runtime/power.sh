#!/bin/sh
# power.sh saver|balanced|performance|normal
# Tuned for TrimUI Smart Pro S (Allwinner A523 octa-core + Mali-G57 MC1)

GPU_CTL="/sys/class/gpu_ctl/force_max_freq"
GOV_LITTLE="/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"
GOV_BIG="/sys/devices/system/cpu/cpu4/cpufreq/scaling_governor"

set_val() {
    [ -f "$1" ] && echo "$2" > "$1" 2>/dev/null || true
}

case "${1:-normal}" in
    performance)
        set_val "$GOV_LITTLE" "performance"
        set_val "$GOV_BIG" "performance"
        set_val "$GPU_CTL" "1"
        ;;
    balanced)
        set_val "$GOV_LITTLE" "schedutil"
        set_val "$GOV_BIG" "performance"
        set_val "$GPU_CTL" "1"
        ;;
    saver)
        set_val "$GOV_LITTLE" "ondemand"
        set_val "$GOV_BIG" "ondemand"
        set_val "$GPU_CTL" "0"
        ;;
    *)
        set_val "$GOV_LITTLE" "schedutil"
        set_val "$GOV_BIG" "schedutil"
        set_val "$GPU_CTL" "0"
        ;;
esac

exit 0
