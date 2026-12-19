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

# Content width of a column file, clamped to [min, cap]: the
# space the column really needs. One overlong line (failed
# services list) must not force single-column forever, so the
# need is capped and such lines truncate with an ellipsis.
hn_content_width() {
    local file="$1" min="$2" cap="$3" line len need="$2"
    while IFS= read -r line || [ -n "$line" ]; do
        len="$(hn_visible_len "$line")"
        [ "$len" -gt "$need" ] && need="$len"
    done < "$file"
    [ "$need" -gt "$cap" ] && need="$cap"
    printf '%s' "$need"
}

# hn_render_columns <left-file> <right-file>
# Two columns only when the terminal is at least
# LAYOUT_MIN_WIDTH wide AND left need + divider + pinboard
# need really fit; otherwise single column, pinboard below.
# No rendered line ever exceeds the terminal width, so
# nothing wraps across the column boundary.
hn_render_columns() {
    local left_file="$1" right_file="$2"
    local width min_width left_width left_need right_need
    width="$(hn_terminal_width)"
    min_width="$(hn_num "$LAYOUT_MIN_WIDTH" 100)"
    left_need="$(hn_content_width "$left_file" 48 76)"
    right_need="$(hn_content_width "$right_file" 36 52)"

    if [ ! -s "$right_file" ] || [ "$width" -lt "$min_width" ] ||
            [ $((left_need + 3 + right_need)) -gt "$width" ]; then
        local line
        while IFS= read -r line || [ -n "$line" ]; do
            printf '%s\n' "$(hn_truncate_visible "$line" "$width")"
        done < "$left_file"
        if [ -s "$right_file" ]; then
            printf '\n'
            while IFS= read -r line || [ -n "$line" ]; do
                printf '%s\n' "$(hn_truncate_visible "$line" "$width")"
            done < "$right_file"
        fi
        return 0
    fi

    left_width="$(hn_left_width "$width")"
    [ "$left_width" -lt "$left_need" ] && left_width="$left_need"
    [ "$left_width" -gt $((width - 3 - right_need)) ] &&
        left_width=$((width - 3 - right_need))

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
