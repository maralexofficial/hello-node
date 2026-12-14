#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Two-column layout: main content left, pinboard right.
# Narrow terminals fall back to a single column (pinboard below).

# Visible length of a string without ANSI escapes.
hn_visible_len() {
    local plain
    plain="$(printf '%s' "$1" | sed -e 's/\x1b\[[0-9;]*m//g')"
    printf '%s' "${#plain}"
}

# Pad a (possibly colored) line to a visible width.
hn_pad() {
    local line="$1" width="$2" len pad
    len="$(hn_visible_len "$line")"
    pad=$((width - len))
    if [ "$pad" -gt 0 ]; then
        printf '%s%*s' "$line" "$pad" ''
    else
        printf '%s' "$line"
    fi
}

hn_terminal_width() {
    local cols="${COLUMNS:-}"
    case "$cols" in ''|*[!0-9]*)
        cols="$(tput cols 2>/dev/null || printf '80')" ;;
    esac
    printf '%s' "$cols"
}

# hn_render_columns <left-file> <right-file>
# Left column width is fixed; right column follows after a divider.
hn_render_columns() {
    local left_file="$1" right_file="$2"
    local width min_width left_width=58
    width="$(hn_terminal_width)"
    min_width="$(hn_num "$LAYOUT_MIN_WIDTH" 100)"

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
                "$(hn_pad "$left" "$left_width")" "$C_DIM" "$C_RESET" "$right"
        else
            printf '%s\n' "$left"
        fi
    done
}
