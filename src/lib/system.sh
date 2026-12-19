#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# System module: uptime, load, RAM, disk, IPs, mail status.
# Also exposes HN_PCT_* values for the pinboard thresholds.

HN_PCT_DISK=0 HN_PCT_RAM=0 HN_PCT_SWAP=0 HN_PCT_LOAD=0
HN_DISK_USED="" HN_DISK_TOTAL="" HN_RAM_USED="" HN_RAM_TOTAL=""
HN_LOAD_AVG="" HN_CPU_COUNT=1

hn_collect_system() {
    if [ "$HN_DEMO" = "1" ]; then
        HN_PCT_DISK=72 HN_PCT_RAM=61 HN_PCT_SWAP=12 HN_PCT_LOAD=34
        HN_DISK_USED="57G" HN_DISK_TOTAL="79G"
        HN_RAM_USED="4.9G" HN_RAM_TOTAL="7.8G"
        HN_LOAD_AVG="0.68 0.54 0.41" HN_CPU_COUNT=2
        return 0
    fi

    local disk_line
    disk_line="$(df -hP / 2>/dev/null | awk 'NR==2 {print $3, $2, $5}')"
    HN_DISK_USED="$(printf '%s' "$disk_line" | awk '{print $1}')"
    HN_DISK_TOTAL="$(printf '%s' "$disk_line" | awk '{print $2}')"
    HN_PCT_DISK="$(printf '%s' "$disk_line" | awk '{gsub(/%/,"",$3); print $3}')"
    HN_PCT_DISK="$(hn_num "$HN_PCT_DISK" 0)"

    local mem_line swap_line
    mem_line="$(free -m 2>/dev/null | awk '/^Mem:/ {print $2, $3}')"
    swap_line="$(free -m 2>/dev/null | awk '/^Swap:/ {print $2, $3}')"
    HN_RAM_TOTAL="$(printf '%s' "$mem_line" | awk '{printf "%.1fG", $1/1024}')"
    HN_RAM_USED="$(printf '%s' "$mem_line" | awk '{printf "%.1fG", $2/1024}')"
    HN_PCT_RAM="$(printf '%s' "$mem_line" | awk '{if ($1>0) printf "%d", $2*100/$1; else print 0}')"
    HN_PCT_SWAP="$(printf '%s' "$swap_line" | awk '{if ($1>0) printf "%d", $2*100/$1; else print 0}')"

    HN_LOAD_AVG="$(awk '{print $1, $2, $3}' /proc/loadavg 2>/dev/null)"
    HN_CPU_COUNT="$(nproc 2>/dev/null || printf '1')"
    HN_PCT_LOAD="$(awk -v c="$HN_CPU_COUNT" \
        '{if (c>0) printf "%d", $1*100/c; else print 0}' /proc/loadavg 2>/dev/null)"
    HN_PCT_LOAD="$(hn_num "$HN_PCT_LOAD" 0)"
}

hn_uptime_text() {
    if [ "$HN_DEMO" = "1" ]; then
        printf 'up 6 days, 4:12'
        return 0
    fi
    uptime -p 2>/dev/null || printf 'uptime unknown'
}

hn_ip_addresses() {
    if [ "$HN_DEMO" = "1" ]; then
        printf '203.0.113.10'
        return 0
    fi
    hostname -I 2>/dev/null | awk '{print $1, $2}' | sed 's/[[:space:]]*$//'
}

# Mail spool of the login user: $MAIL when it is a plain absolute
# path, else /var/mail/<login-user>. Only existence/size are ever
# stat'ed; mail content is never read. HELLO_NODE_MAIL_FILE
# overrides the spool for tests, same override rules as config.
hn_mail_file() {
    if hn_allow_overrides && [ -n "${HELLO_NODE_MAIL_FILE:-}" ]; then
        printf '%s' "$HELLO_NODE_MAIL_FILE"
        return 0
    fi
    case "${MAIL:-}" in
        /*)
            case "$MAIL" in *..*) ;; *) printf '%s' "$MAIL"; return 0 ;; esac
            ;;
    esac
    local user
    user="$(hn_login_user)"
    [ -n "$user" ] && hn_valid_username "$user" || return 0
    printf '/var/mail/%s' "$user"
}

# "new|<bytes>", "none|0", or empty when no spool can be derived.
hn_mail_status() {
    if [ "$HN_DEMO" = "1" ]; then
        printf 'new|12288'
        return 0
    fi
    local file size
    file="$(hn_mail_file)"
    [ -n "$file" ] || return 0
    size="$(stat -c %s "$file" 2>/dev/null)" || size=0
    case "$size" in ''|*[!0-9]*) size=0 ;; esac
    if [ "$size" -gt 0 ]; then
        printf 'new|%s' "$size"
    else
        printf 'none|0'
    fi
}

hn_module_system() {
    hn_is_true "$SHOW_SYSTEM" || return 0
    printf '\n%sSystem%s\n' "$C_BOLD" "$C_RESET"
    printf '  Uptime   %s\n' "$(hn_uptime_text)"
    printf '  Load     %s (%s CPU)\n' "$HN_LOAD_AVG" "$HN_CPU_COUNT"
    printf '  RAM      %s / %s (%s%%)\n' "$HN_RAM_USED" "$HN_RAM_TOTAL" "$HN_PCT_RAM"
    printf '  Disk /   %s / %s (%s%%)\n' "$HN_DISK_USED" "$HN_DISK_TOTAL" "$HN_PCT_DISK"
    local ips
    ips="$(hn_ip_addresses)"
    [ -n "$ips" ] && printf '  IP       %s\n' "$ips"
    if hn_is_true "$SHOW_MAIL"; then
        local mail mail_state mail_size
        mail="$(hn_mail_status)"
        if [ -n "$mail" ]; then
            mail_state="${mail%%|*}"
            mail_size="${mail#*|}"
            if [ "$mail_state" = "new" ]; then
                printf '  Mail     %s You have new mail (%s KiB)\n' \
                    "$(hn_symbol warn)" $(( (mail_size + 1023) / 1024 ))
            else
                printf '  Mail     %s No new mail\n' "$(hn_symbol ok)"
            fi
        fi
    fi
}
