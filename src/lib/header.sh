#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Header module: optional banner (file, cached figlet, or text)
# rendered full-width above the columns, aligned per HEADER_ALIGN
# (left|right), then server name and role in the left column.
# HEADER_FILE wins; figlet output comes from the cache only,
# never generated at login.

# Raw banner lines, sanitized, without color. Empty = no banner.
hn_banner_lines() {
    if [ -n "$HEADER_FILE" ] && [ -r "$HEADER_FILE" ]; then
        hn_sanitize_stream < "$HEADER_FILE"
    elif [ -n "$HEADER_FONT" ] && hn_banner_cache_fresh; then
        hn_sanitize_stream < "$HN_BANNER_CACHE"
    elif [ -n "$HEADER_TEXT" ]; then
        printf '%s\n' "$HEADER_TEXT"
    fi
}

hn_module_banner() {
    local -a lines
    mapfile -t lines < <(hn_banner_lines)
    [ "${#lines[@]}" -gt 0 ] || return 0

    # One-column margin on the aligned edge: figlet glyphs that
    # start in column 0 (e.g. slant) otherwise sit flush against
    # the terminal window edge and look clipped.
    local width line len pad too_wide=0
    width="$(hn_terminal_width)"
    # A banner wider than the terminal would wrap line by line
    # into garbage; fall back to the plain HEADER_TEXT instead
    # (truncated to fit). Without a text, lines are truncated.
    for line in "${lines[@]}"; do
        if [ "$(hn_visible_len "$line")" -gt $((width - 1)) ]; then
            too_wide=1
            break
        fi
    done
    if [ "$too_wide" -eq 1 ] && [ -n "$HEADER_TEXT" ]; then
        lines=("$HEADER_TEXT")
    fi
    for line in "${lines[@]}"; do
        line="$(hn_truncate_visible "$line" $((width - 1)))"
        pad=1
        if [ "$HEADER_ALIGN" = "right" ]; then
            len="$(hn_visible_len "$line")"
            pad=$((width - 1 - len))
            [ "$pad" -lt 0 ] && pad=0
        fi
        printf '%*s%s%s%s%s\n' "$pad" '' "$C_BOLD" "$C_ACCENT" \
            "$line" "$C_RESET"
    done
}

hn_module_header() {
    local name role_line
    name="$(hn_server_name)"
    role_line=""
    [ -n "$SERVER_ROLE" ] && role_line=" · $SERVER_ROLE"
    printf '%s%s%s%s\n' "$C_BOLD" "$name" "$C_RESET" "$role_line"
    printf '%s%s%s\n' "$C_DIM" "$(uname -srm 2>/dev/null)" "$C_RESET"
}
