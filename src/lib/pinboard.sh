#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Pinboard (right column): SSH security, thresholds, certificates, backup.
# Every block self-checks relevance and stays silent when not applicable.

hn_pinboard_title() {
    printf '%s📌 Pinboard%s\n' "$C_BOLD" "$C_RESET"
}

# --- SSH security at a glance ---------------------------------------------

# Prints the failed-login count for the login user since the previous
# login, computed from collector-cached events (epoch:user). The
# renderer never touches the journal: login stays fast and needs no
# journal permission. "unknown" when the cache is missing, stale, or
# the collector could not read the journal. Never a false 0.
hn_failed_logins_since_last() {
    if [ "$HN_DEMO" = "1" ]; then
        printf '4'
        return 0
    fi
    local user="$1" epoch="$2"
    if [ -z "$user" ] || [ -z "$epoch" ] || [ "$epoch" = "0" ]; then
        printf 'unknown'
        return 0
    fi
    if [ "${CACHE_FAILED_LOGINS_STATUS:-}" != "ok" ] || ! hn_cache_fresh; then
        printf 'unknown'
        return 0
    fi
    local count=0 event ev_epoch ev_user old_ifs
    old_ifs="$IFS"
    IFS=','
    # shellcheck disable=SC2086  # deliberate comma splitting of cache data
    set -- ${CACHE_FAILED_LOGINS_EVENTS:-}
    IFS="$old_ifs"
    for event in "$@"; do
        ev_epoch="${event%%:*}"
        ev_user="${event#*:}"
        case "$ev_epoch" in ''|*[!0-9]*) continue ;; esac
        if [ "$ev_user" = "$user" ] && [ "$ev_epoch" -gt "$epoch" ]; then
            count=$((count + 1))
        fi
    done
    printf '%s' "$count"
}

hn_pinboard_ssh() {
    printf '\n%sSSH security%s\n' "$C_BOLD" "$C_RESET"
    local user info formatted host epoch failed
    user="$(hn_login_user)"
    info="$(hn_last_login_info "$user")"
    formatted="$(printf '%s' "$info" | cut -d'|' -f1)"
    host="$(printf '%s' "$info" | cut -d'|' -f2 | hn_sanitize_stream)"
    epoch="$(printf '%s' "$info" | cut -d'|' -f3)"

    if hn_is_true "$SHOW_LAST_LOGIN" && [ -n "$user" ]; then
        if [ -n "$formatted" ]; then
            printf '  Last login: %s' "$formatted"
            [ -n "$host" ] && printf ' from %s' "$host"
            printf '\n'
        else
            printf '  Last login: first login\n'
        fi
    fi

    failed="$(hn_failed_logins_since_last "$user" "$epoch")"
    if [ "$failed" = "unknown" ]; then
        if [ -z "$epoch" ] || [ "$epoch" = "0" ]; then
            printf '  ? Failed logins unknown (no previous login)\n'
        else
            printf '  ? Failed logins unknown (no fresh collector cache)\n'
        fi
    elif [ "$failed" -gt 0 ] 2>/dev/null; then
        printf '  %s %s failed login(s)\n' "$(hn_symbol warn)" "$failed"
        printf '    since your last login\n'
    else
        printf '  %s No failed logins\n' "$(hn_symbol ok)"
    fi

    if [ "$HN_DEMO" = "1" ]; then
        printf '  Sessions: 2 (alex, root)\n'
        return 0
    fi
    local sessions users
    sessions="$(who 2>/dev/null | grep -c . || true)"
    users="$(who 2>/dev/null | awk '{print $1}' | sort -u | tr '\n' ' ' | hn_sanitize_stream)"
    printf '  Sessions: %s' "$sessions"
    [ -n "$users" ] && printf ' (%s)' "$(printf '%s' "$users" | sed 's/ $//')"
    printf '\n'
}

# --- Threshold status ------------------------------------------------------

hn_pinboard_thresholds() {
    printf '\n%sResources%s\n' "$C_BOLD" "$C_RESET"
    local label pct warn crit status
    while IFS='|' read -r label pct warn crit; do
        status="$(hn_threshold_status "$pct" "$warn" "$crit")"
        printf '  %s %-5s %s%%\n' "$(hn_symbol "$status")" "$label" "$pct"
    done <<EOF
Disk|$HN_PCT_DISK|$DISK_WARN_PERCENT|$DISK_CRIT_PERCENT
RAM|$HN_PCT_RAM|$RAM_WARN_PERCENT|$RAM_CRIT_PERCENT
Swap|$HN_PCT_SWAP|$SWAP_WARN_PERCENT|$SWAP_CRIT_PERCENT
Load|$HN_PCT_LOAD|$LOAD_WARN_PERCENT|$LOAD_CRIT_PERCENT
EOF
}

# --- Certificate expiry (from cache, files only, no network) ---------------

hn_pinboard_certs() {
    [ -n "$CACHE_CERT_MIN_DAYS" ] || return 0
    if [ "$HN_DEMO" != "1" ] && ! hn_cache_fresh; then
        printf '\n%sCertificates%s\n' "$C_BOLD" "$C_RESET"
        printf '  ? Certificate status unknown (stale cache)\n'
        return 0
    fi
    local days warn_days
    days="$(hn_signed_num "$CACHE_CERT_MIN_DAYS" 9999)"
    warn_days="$(hn_num "$CERT_WARN_DAYS" 14)"
    printf '\n%sCertificates%s\n' "$C_BOLD" "$C_RESET"
    if [ "$days" -lt 0 ]; then
        printf '  %s %s expired!\n' "$(hn_symbol crit)" "$CACHE_CERT_NAME"
    elif [ "$days" -lt "$warn_days" ]; then
        printf '  %s %s expires in %s day(s)\n' \
            "$(hn_symbol warn)" "$CACHE_CERT_NAME" "$days"
    else
        printf '  %s Valid (%s+ days)\n' "$(hn_symbol ok)" "$days"
    fi
}

# --- Backup status ---------------------------------------------------------

hn_backup_age_days() {
    if [ "$HN_DEMO" = "1" ]; then
        printf '2'
        return 0
    fi
    [ -n "$BACKUP_PATH" ] || return 1
    case "${CACHE_BACKUP_NEWEST_EPOCH:-}" in ''|*[!0-9]*) return 1 ;; esac
    local now
    now="$(date +%s)"
    if [ "$CACHE_BACKUP_NEWEST_EPOCH" -gt "$now" ]; then
        return 1
    fi
    printf '%s' $(( (now - CACHE_BACKUP_NEWEST_EPOCH) / 86400 ))
}

hn_pinboard_backup() {
    local age max_age
    age="$(hn_backup_age_days)" || return 0
    if [ "$HN_DEMO" != "1" ] && ! hn_cache_fresh; then
        printf '\n%sBackup%s\n' "$C_BOLD" "$C_RESET"
        printf '  ? Backup status unknown (stale cache)\n'
        return 0
    fi
    max_age="$(hn_num "$BACKUP_MAX_AGE_DAYS" 7)"
    printf '\n%sBackup%s\n' "$C_BOLD" "$C_RESET"
    if [ "$age" -gt "$max_age" ]; then
        printf '  %s Last backup %s day(s) ago\n' "$(hn_symbol warn)" "$age"
    else
        printf '  %s Last backup %s day(s) ago\n' "$(hn_symbol ok)" "$age"
    fi
}

hn_module_pinboard() {
    hn_is_true "$SHOW_PINBOARD" || return 0
    hn_pinboard_title
    hn_pinboard_ssh
    hn_pinboard_thresholds
    hn_pinboard_certs
    hn_pinboard_backup
}
