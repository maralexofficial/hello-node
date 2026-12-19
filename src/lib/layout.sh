#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Two-column layout: main content left, pinboard right.
# Narrow terminals fall back to a single column (pinboard below).

# Strip ANSI CSI/OSC escape sequences from a string.
hn_strip_ansi() {
    printf '%s' "$1" | sed -e 's/\x1b\[[0-9;]*[A-Za-z]//g' \
        -e 's/\x1b\][^\x07]*\x07//g' -e 's/\x1b.//g'
}

# Visible terminal-cell length without ANSI escapes (audit M-09):
# character count plus one extra cell for known wide glyphs.
hn_visible_len() {
    local plain extra=0 LC_ALL=C.utf8
    plain="$(hn_strip_ansi "$1")"
    case "$plain" in *📌*) extra=$((extra + 1)) ;; esac
    printf '%s' $((${#plain} + extra))
}

# Truncate a line to a visible width, marking the cut with an
# ellipsis. Colored lines that fit are returned unchanged; lines
# that do not fit lose their colors rather than breaking layout.
hn_truncate_visible() {
    local line="$1" width="$2" plain LC_ALL=C.utf8
    [ "$(hn_visible_len "$line")" -le "$width" ] && { printf '%s' "$line"; return 0; }
    plain="$(hn_strip_ansi "$line")"
    printf '%s…' "${plain:0:$((width - 1))}"
}

# Pad a (possibly colored) line to a visible width.
hn_pad() {
    local line="$1" width="$2" len pad
    line="$(hn_truncate_visible "$line" "$width")"
    len="$(hn_visible_len "$line")"
    pad=$((width - len))
    if [ "$pad" -gt 0 ]; then
        printf '%s%*s' "$line" "$pad" ''
    else
        printf '%s' "$line"
    fi
}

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

# Width of the controlling terminal. pam_motd runs the renderer
# with stdout piped and COLUMNS unset; /dev/tty may still point
# at the login terminal, so stty can see the real size there.
# HELLO_NODE_TTY_DEVICE overrides the device for tests/demo only, under
# the same override rules as the config paths (audit M-10).
hn_tty_width() {
    local dev="/dev/tty"
    if hn_allow_overrides && [ -n "${HELLO_NODE_TTY_DEVICE:-}" ]; then
        dev="$HELLO_NODE_TTY_DEVICE"
    fi
    hn_stty_width "$dev"
}

# pam_motd may run without a controlling terminal at all
# (/dev/tty unavailable), while an ancestor process (the sshd
# session) still holds the login pty. That pty is NOT on the
# ancestor's stdin/stdout/stderr (those are the network socket);
# sshd holds master (/dev/pts/ptmx) and slave (/dev/pts/N) on
# higher fds. Walk up the process tree (bounded) and probe all
# ancestor fds (bounded), slave devices first: opening the
# master via /proc yields a fresh pty with size 0, which the
# width validation rejects, so it is only a last resort.
# HELLO_NODE_PROC_DIR overrides /proc for tests, same rules.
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

# Detection order: controlling terminal, ancestor pty,
# COLUMNS, tput, 80.
hn_terminal_width() {
    local cols
    cols="$(hn_tty_width)" && { printf '%s' "$cols"; return 0; }
    cols="$(hn_ancestor_tty_width)" && { printf '%s' "$cols"; return 0; }
    cols="${COLUMNS:-}"
    hn_valid_width "$cols" && { printf '%s' "$cols"; return 0; }
    cols="$(tput cols 2>/dev/null || printf '')"
    hn_valid_width "$cols" && { printf '%s' "$cols"; return 0; }
    printf '80'
}

# Left column: ~55% of the terminal, clamped so the pinboard
# always keeps a usable width on wide and narrow terminals.
hn_left_width() {
    local width="$1" left
    left=$((width * 55 / 100))
    [ "$left" -lt 48 ] && left=48
    [ "$left" -gt 110 ] && left=110
    [ "$left" -gt $((width - 33)) ] && left=$((width - 33))
    printf '%s' "$left"
}

# hn_render_columns <left-file> <right-file>
# Columns span the full terminal width: left ~55%, pinboard
# right after a divider. Narrow terminals: single column.
hn_render_columns() {
    local left_file="$1" right_file="$2"
    local width min_width left_width
    width="$(hn_terminal_width)"
    min_width="$(hn_num "$LAYOUT_MIN_WIDTH" 100)"
    left_width="$(hn_left_width "$width")"

    if [ ! -s "$right_file" ] || [ "$width" -lt "$min_width" ]; then
        cat "$left_file"
        if [ -s "$right_file" ]; then
            printf '\n'
            cat "$right_file"
        fi
        return 0
    fi

    local -a left_lines right_lines
    mapfile -t left_lines < "$left_file"
    mapfile -t right_lines < "$right_file"
    local total=${#left_lines[@]}
    [ "${#right_lines[@]}" -gt "$total" ] && total=${#right_lines[@]}

    local i left right
    for ((i = 0; i < total; i++)); do
        left="${left_lines[i]:-}"
        right="${right_lines[i]:-}"
        if [ -n "$right" ]; then
            printf '%s %s│%s %s\n' \
                "$(hn_pad "$left" "$left_width")" "$C_DIM" "$C_RESET" \
                "$(hn_truncate_visible "$right" $((width - left_width - 3)))"
        else
            printf '%s\n' "$(hn_truncate_visible "$left" "$width")"
        fi
    done
}
