#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Pinboard (right column): SSH security, thresholds, certificates, backup.
# Every block self-checks relevance and stays silent when not applicable.

hn_pinboard_title() {
    printf '%s📌 Pinboard%s\n' "$C_BOLD" "$C_RESET"
}

# --- SSH security at a glance ---------------------------------------------

hn_failed_logins_since_last() {
    if [ "$HN_DEMO" = "1" ]; then
        printf '4'
        return 0
    fi
    local user last_time count=""
    user="${USER:-$(id -un)}"
    last_time="$(last -1 -F "$user" 2>/dev/null | head -n 1 | \
        awk '{print $5, $6, $7, $8}')"
    if command -v journalctl >/dev/null 2>&1 && [ -n "$last_time" ]; then
        count="$(journalctl -u ssh -u sshd --since "$last_time" \
            --no-pager -q 2>/dev/null | grep -c 'Failed password' || true)"
    fi
    if [ -z "$count" ] && [ -r /var/log/auth.log ]; then
        count="$(grep -c 'Failed password' /var/log/auth.log 2>/dev/null || true)"
    fi
    printf '%s' "$(hn_num "$count" 0)"
}

hn_pinboard_ssh() {
    printf '\n%sSSH security%s\n' "$C_BOLD" "$C_RESET"
    local failed
    failed="$(hn_failed_logins_since_last)"
    if [ "$failed" -gt 0 ]; then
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
    users="$(who 2>/dev/null | awk '{print $1}' | sort -u | tr '\n' ' ')"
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
    local days warn_days
    days="$(hn_num "$CACHE_CERT_MIN_DAYS" 9999)"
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
    [ -n "$BACKUP_PATH" ] && [ -e "$BACKUP_PATH" ] || return 1
    local newest now
    if [ -d "$BACKUP_PATH" ]; then
        newest="$(find "$BACKUP_PATH" -type f -printf '%T@\n' 2>/dev/null | \
            sort -nr | head -n 1)"
    else
        newest="$(stat -c %Y "$BACKUP_PATH" 2>/dev/null)"
    fi
    [ -n "$newest" ] || return 1
    now="$(date +%s)"
    printf '%s' $(( (now - ${newest%.*}) / 86400 ))
}

hn_pinboard_backup() {
    local age max_age
    age="$(hn_backup_age_days)" || return 0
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
