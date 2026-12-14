#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Figlet banner: generated once by the collector/installer and cached.
# The MOTD renderer only reads the cache; it never runs figlet at login.
# A fingerprint of HEADER_FONT + HEADER_TEXT sits next to the cache so a
# config change regenerates the banner on the next collector run.

HN_BANNER_CACHE="${HELLO_NODE_BANNER_CACHE:-/var/cache/hello-node/banner}"
HN_BANNER_FINGERPRINT="$HN_BANNER_CACHE.fingerprint"

# Font names are passed to figlet as a plain argument, never evaluated.
# Only a conservative whitelist pattern is accepted.
hn_valid_header_font() {
    case "$1" in
        ''|*[!A-Za-z0-9_-]*|-*|_*) return 1 ;;
    esac
    [ "${#1}" -le 64 ]
}

hn_banner_fingerprint() {
    printf '%s\n%s\n' "$HEADER_FONT" "$HEADER_TEXT" |
        sha256sum 2>/dev/null | cut -d' ' -f1
}

# True when a cached banner exists and matches the current config.
hn_banner_cache_fresh() {
    [ -s "$HN_BANNER_CACHE" ] && [ -r "$HN_BANNER_FINGERPRINT" ] || return 1
    [ "$(cat "$HN_BANNER_FINGERPRINT" 2>/dev/null)" = "$(hn_banner_fingerprint)" ]
}

# Regenerate the cached banner if needed. Silent on every failure:
# missing figlet or an unknown font simply means plain-text fallback.
hn_banner_refresh() {
    [ -n "$HEADER_FONT" ] && [ -n "$HEADER_TEXT" ] || return 0
    hn_valid_header_font "$HEADER_FONT" || return 0
    hn_banner_cache_fresh && return 0
    command -v figlet >/dev/null 2>&1 || return 0

    local dir tmp
    dir="$(dirname "$HN_BANNER_CACHE")"
    mkdir -p "$dir" 2>/dev/null || return 0
    tmp="$(mktemp "$dir/.banner.XXXXXX")" || return 0
    if figlet -f "$HEADER_FONT" -- "$HEADER_TEXT" > "$tmp" 2>/dev/null &&
        [ -s "$tmp" ]; then
        chmod 644 "$tmp"
        mv "$tmp" "$HN_BANNER_CACHE"
        hn_banner_fingerprint > "$HN_BANNER_FINGERPRINT"
        chmod 644 "$HN_BANNER_FINGERPRINT"
    else
        # Unknown font etc.: drop any stale cache so the header falls
        # back to plain HEADER_TEXT instead of showing an old banner.
        rm -f "$tmp" "$HN_BANNER_CACHE" "$HN_BANNER_FINGERPRINT"
    fi
    return 0
}
