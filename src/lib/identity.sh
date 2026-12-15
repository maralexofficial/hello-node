#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Login identity: never trust $USER (unset/root under pam_motd and
# spoofable via the environment). Derive the user from the owner of
# the controlling terminal device, then who am i / logname (utmp),
# then the real uid as a last resort.

hn_valid_username() {
    case "$1" in
        ''|*[!A-Za-z0-9._-]*|-*) return 1 ;;
    esac
    id -u "$1" >/dev/null 2>&1
}

# Owner of a terminal device path, or empty.
hn_tty_owner() {
    local path="$1" owner
    [ -n "$path" ] && [ -e "$path" ] || return 0
    owner="$(stat -c %U "$path" 2>/dev/null)"
    if hn_valid_username "$owner"; then
        printf '%s' "$owner"
    fi
}

# Terminal device of this process: an fd pointing at a pts/tty device,
# else the controlling terminal resolved through /proc.
hn_tty_path() {
    local fd target
    for fd in 0 1 2; do
        target="$(readlink "/proc/$$/fd/$fd" 2>/dev/null)"
        case "$target" in
            /dev/pts/*|/dev/tty[0-9]*)
                printf '%s' "$target"
                return 0
                ;;
        esac
    done
    target="$(readlink /proc/$$/fd/0 2>/dev/null)"
    case "$target" in
        /dev/tty)
            # /dev/tty itself is root-owned; resolve via the session's
            # controlling terminal number when available.
            local tty_nr
            tty_nr="$(awk '{print $7}' /proc/$$/stat 2>/dev/null)"
            if [ -n "$tty_nr" ] && [ "$tty_nr" != "0" ]; then
                local major minor
                major=$(( (tty_nr >> 8) & 0xfff ))
                minor=$(( (tty_nr & 0xff) | ((tty_nr >> 12) & 0xfff00) ))
                if [ "$major" -eq 136 ]; then
                    printf '/dev/pts/%s' "$minor"
                    return 0
                fi
            fi
            ;;
    esac
    printf ''
}

hn_login_user() {
    if [ "${HN_DEMO:-0}" = "1" ]; then
        printf 'demo'
        return 0
    fi
    local user
    user="$(hn_tty_owner "$(hn_tty_path)")"
    if [ -n "$user" ]; then
        printf '%s' "$user"
        return 0
    fi
    user="$(who am i 2>/dev/null | awk '{print $1}')"
    if hn_valid_username "$user"; then
        printf '%s' "$user"
        return 0
    fi
    user="$(logname 2>/dev/null)"
    if hn_valid_username "$user"; then
        printf '%s' "$user"
        return 0
    fi
    user="$(id -un 2>/dev/null)"
    if [ -n "$user" ] && [ "$user" != "root" ]; then
        printf '%s' "$user"
    fi
}

# Previous login of a user from wtmp, as "YYYY-MM-DD HH:MM|host|epoch".
# Skips the still-running current session. Empty when there is no
# earlier entry. Demo data in demo mode.
hn_last_login_info() {
    local user="$1"
    if [ "${HN_DEMO:-0}" = "1" ]; then
        printf '2026-12-14 09:12|203.0.113.5|0'
        return 0
    fi
    [ -n "$user" ] || return 0
    command -v last >/dev/null 2>&1 || return 0
    local line
    line="$(last -F -w "$user" 2>/dev/null | grep -v '^$' | \
        grep -v '^wtmp begins' | grep -v 'still logged in' | head -n 1)"
    [ -n "$line" ] || return 0
    # Fields: user tty [host] Wday Mon Day HH:MM:SS Year ...
    # Host is absent for local logins; then field 3 is the weekday.
    local host="" datestr
    case "$(printf '%s' "$line" | awk '{print $3}')" in
        Mon|Tue|Wed|Thu|Fri|Sat|Sun)
            datestr="$(printf '%s' "$line" | awk '{print $3, $4, $5, $6, $7}')"
            ;;
        *)
            host="$(printf '%s' "$line" | awk '{print $3}')"
            datestr="$(printf '%s' "$line" | awk '{print $4, $5, $6, $7, $8}')"
            ;;
    esac
    local epoch formatted
    epoch="$(date -d "$datestr" +%s 2>/dev/null)"
    [ -n "$epoch" ] || return 0
    formatted="$(date -d "@$epoch" '+%Y-%m-%d %H:%M' 2>/dev/null)"
    [ -n "$formatted" ] || formatted="$datestr"
    printf '%s|%s|%s' "$formatted" "$host" "$epoch"
}
