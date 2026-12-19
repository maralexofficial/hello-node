#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Terminal width detection: controlling terminal, SSH_TTY,
# ancestor pty, own pts scan, COLUMNS, tput, 80. Only own
# terminals are ever probed, read-only via stty.

# A width is only trusted inside a sane range (audit M-09).
hn_valid_width() {
    case "$1" in ''|*[!0-9]*) return 1 ;; esac
    [ "${#1}" -le 9 ] && [ "$1" -ge 20 ] && [ "$1" -le 500 ]
}

# Width of a terminal device via stty. stderr is redirected
# before stdin so a missing device fails silently (no shell
# redirection error spam when there is no terminal at all).
hn_stty_width() {
    local size rows cols
    size="$(stty size 2>/dev/null < "$1")" || return 1
    read -r rows cols <<< "$size"
    hn_valid_width "${cols:-}" || return 1
    printf '%s' "$cols"
}

# Width of the controlling terminal. HELLO_NODE_TTY_DEVICE
# overrides the device for tests/demo only (audit M-10).
hn_tty_width() {
    local dev="/dev/tty"
    if hn_allow_overrides && [ -n "${HELLO_NODE_TTY_DEVICE:-}" ]; then
        dev="$HELLO_NODE_TTY_DEVICE"
    fi
    hn_stty_width "$dev"
}

# Strict terminal device shape; anything else is never probed.
hn_valid_tty_device() {
    local rest
    case "$1" in
        /dev/pts/*) rest="${1#/dev/pts/}" ;;
        /dev/tty) return 0 ;;
        /dev/ttyS*) rest="${1#/dev/ttyS}" ;;
        /dev/tty*) rest="${1#/dev/tty}" ;;
        /dev/console) return 0 ;;
        *) return 1 ;;
    esac
    case "$rest" in ''|*[!0-9]*) return 1 ;; esac
}

hn_device_owner_uid() { stat -c %u "$1" 2>/dev/null; }

# Only our own terminal: owner is the effective user, or — under
# pam_motd as root — the derived login user. Never foreign ttys.
hn_tty_owner_allowed() {
    local owner euid login
    owner="$(hn_device_owner_uid "$1")" || return 1
    case "$owner" in ''|*[!0-9]*) return 1 ;; esac
    euid="$(id -u)"
    [ "$owner" = "$euid" ] && return 0
    if [ "$euid" -eq 0 ] && declare -F hn_login_user >/dev/null; then
        login="$(hn_login_user)"
        [ -n "$login" ] && [ "$owner" = "$(id -u "$login" 2>/dev/null)" ] && return 0
    fi
    return 1
}

# sshd exports SSH_TTY for the session.
hn_ssh_tty_width() {
    local dev="${SSH_TTY:-}"
    [ -n "$dev" ] && hn_valid_tty_device "$dev" || return 1
    hn_tty_owner_allowed "$dev" || return 1
    hn_stty_width "$dev"
}

# Ancestor pty probe (bounded walk/fds, slaves first; the
# ptmx master yields size 0 and is rejected). HELLO_NODE_PROC_DIR
# overrides /proc for tests, same override rules.
hn_ancestor_tty_width() {
    local proc="/proc" pid="$$" depth=0 ppid line fdpath fd target pass count
    if hn_allow_overrides && [ -n "${HELLO_NODE_PROC_DIR:-}" ]; then
        proc="$HELLO_NODE_PROC_DIR"
    fi
    while [ "$depth" -lt 12 ]; do
        depth=$((depth + 1))
        ppid=""
        while IFS= read -r line; do
            case "$line" in
                PPid:*) ppid="${line#PPid:}"; ppid="${ppid//[[:space:]]/}"; break ;;
            esac
        done 2>/dev/null < "$proc/$pid/status"
        case "$ppid" in ''|*[!0-9]*|0|1) return 1 ;; esac
        pid="$ppid"
        for pass in 1 2; do
            count=0
            for fdpath in "$proc/$pid/fd/"*; do
                count=$((count + 1))
                [ "$count" -gt 128 ] && break
                fd="${fdpath##*/}"
                case "$fd" in ''|*[!0-9]*) continue ;; esac
                target="$(readlink "$fdpath" 2>/dev/null)" || continue
                if [ "$pass" -eq 1 ]; then
                    case "$target" in
                        /dev/pts/[0-9]*|/dev/tty[0-9]*|/dev/ttyS[0-9]*|/dev/console)
                            hn_stty_width "$target" && return 0
                            ;;
                    esac
                elif [ "$target" = "/dev/pts/ptmx" ]; then
                    hn_stty_width "$fdpath" && return 0
                fi
            done
        done
    done
    return 1
}

# Last device resort: scan /dev/pts for our own sessions,
# newest first (the login just created is the newest). Only
# numeric slaves, no symlinks, owner-checked, bounded.
# HELLO_NODE_PTS_DIR overrides the directory for tests.
hn_pts_scan_width() {
    local dir="/dev/pts" entry name mtime count=0
    if hn_allow_overrides && [ -n "${HELLO_NODE_PTS_DIR:-}" ]; then
        dir="$HELLO_NODE_PTS_DIR"
    fi
    [ -d "$dir" ] || return 1
    while IFS="$(printf '\t')" read -r mtime entry; do
        count=$((count + 1))
        [ "$count" -gt 64 ] && break
        hn_tty_owner_allowed "$entry" || continue
        hn_stty_width "$entry" && return 0
    done <<EOF
$(for entry in "$dir"/*; do
    name="${entry##*/}"
    case "$name" in ''|*[!0-9]*) continue ;; esac
    [ -e "$entry" ] && [ ! -L "$entry" ] || continue
    mtime="$(stat -c %Y "$entry" 2>/dev/null)" || continue
    printf '%s\t%s\n' "$mtime" "$entry"
done | sort -rn)
EOF
    return 1
}

# Detection order: controlling terminal, SSH_TTY, ancestor
# pty, own pts scan, COLUMNS, tput, 80.
hn_terminal_width() {
    local cols
    cols="$(hn_tty_width)" && { printf '%s' "$cols"; return 0; }
    cols="$(hn_ssh_tty_width)" && { printf '%s' "$cols"; return 0; }
    cols="$(hn_ancestor_tty_width)" && { printf '%s' "$cols"; return 0; }
    cols="$(hn_pts_scan_width)" && { printf '%s' "$cols"; return 0; }
    cols="${COLUMNS:-}"
    hn_valid_width "$cols" && { printf '%s' "$cols"; return 0; }
    cols="$(tput cols 2>/dev/null || printf '')"
    hn_valid_width "$cols" && { printf '%s' "$cols"; return 0; }
    printf '80'
}

