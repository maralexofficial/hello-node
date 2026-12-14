#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Color handling: NO_COLOR respected, auto-detect terminal support.

C_RESET="" C_BOLD="" C_DIM="" C_ACCENT="" C_OK="" C_WARN="" C_CRIT=""

hn_init_colors() {
    if [ -n "${NO_COLOR:-}" ] || [ "${TERM:-dumb}" = "dumb" ] || [ ! -t 1 ]; then
        # Demo/test rendering may force colors via HELLO_NODE_FORCE_COLOR=1.
        hn_allow_overrides && [ "${HELLO_NODE_FORCE_COLOR:-0}" = "1" ] || return 0
    fi
    C_RESET=$'\033[0m'
    C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'
    C_OK=$'\033[32m'
    C_WARN=$'\033[33m'
    C_CRIT=$'\033[31m'
    case "$ACCENT_COLOR" in
        black)   C_ACCENT=$'\033[30m' ;;
        red)     C_ACCENT=$'\033[31m' ;;
        green)   C_ACCENT=$'\033[32m' ;;
        yellow)  C_ACCENT=$'\033[33m' ;;
        blue)    C_ACCENT=$'\033[34m' ;;
        violet|magenta|purple) C_ACCENT=$'\033[35m' ;;
        cyan)    C_ACCENT=$'\033[36m' ;;
        white)   C_ACCENT=$'\033[37m' ;;
        *)       C_ACCENT=$'\033[36m' ;;
    esac
}

# Status symbol with color: hn_symbol ok|warn|crit
hn_symbol() {
    case "$1" in
        ok)   printf '%s✓%s' "$C_OK" "$C_RESET" ;;
        warn) printf '%s⚠%s' "$C_WARN" "$C_RESET" ;;
        crit) printf '%s✗%s' "$C_CRIT" "$C_RESET" ;;
    esac
}

# Threshold status: hn_threshold_status <percent> <warn> <crit>
hn_threshold_status() {
    local pct warn crit
    pct="$(hn_num "$1" 0)"
    warn="$(hn_num "$2" 80)"
    crit="$(hn_num "$3" 90)"
    if [ "$pct" -ge "$crit" ]; then
        printf 'crit'
    elif [ "$pct" -ge "$warn" ]; then
        printf 'warn'
    else
        printf 'ok'
    fi
}
