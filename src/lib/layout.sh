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

# Width of the controlling terminal. pam_motd runs the renderer
# with stdout piped and COLUMNS unset, but /dev/tty still points
# at the login terminal, so stty sees the real size there.
# HELLO_NODE_TTY_DEVICE overrides the device for tests/demo only, under
# the same override rules as the config paths (audit M-10).
hn_tty_width() {
    local dev="/dev/tty" size rows cols
    if hn_allow_overrides && [ -n "${HELLO_NODE_TTY_DEVICE:-}" ]; then
        dev="$HELLO_NODE_TTY_DEVICE"
    fi
    size="$(stty size < "$dev" 2>/dev/null)" || return 1
    read -r rows cols <<< "$size"
    hn_valid_width "${cols:-}" || return 1
    printf '%s' "$cols"
}

# Detection order: controlling terminal, COLUMNS, tput, 80.
hn_terminal_width() {
    local cols
    cols="$(hn_tty_width)" && { printf '%s' "$cols"; return 0; }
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
