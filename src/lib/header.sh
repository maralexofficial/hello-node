#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Header module: optional banner (file, cached figlet, or text),
# server name and role. HEADER_FILE wins; figlet output comes from the
# cache only, never generated at login.

hn_module_header() {
    if [ -n "$HEADER_FILE" ] && [ -r "$HEADER_FILE" ]; then
        printf '%s' "$C_ACCENT"
        hn_sanitize_stream < "$HEADER_FILE"
        printf '%s' "$C_RESET"
    elif [ -n "$HEADER_FONT" ] && hn_banner_cache_fresh; then
        printf '%s' "$C_ACCENT"
        hn_sanitize_stream < "$HN_BANNER_CACHE"
        printf '%s' "$C_RESET"
    elif [ -n "$HEADER_TEXT" ]; then
        printf '%s%s%s%s\n' "$C_BOLD" "$C_ACCENT" "$HEADER_TEXT" "$C_RESET"
    fi

    local name role_line
    name="$(hn_server_name)"
    role_line=""
    [ -n "$SERVER_ROLE" ] && role_line=" · $SERVER_ROLE"
    printf '%s%s%s%s%s\n' "$C_BOLD" "$name" "$C_RESET" "$role_line" ""
    printf '%s%s%s\n' "$C_DIM" "$(uname -srm 2>/dev/null)" "$C_RESET"
}
