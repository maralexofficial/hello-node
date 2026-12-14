#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# hello-node configuration: parsed as data, never executed.
# Format: KEY=value per line, '#' comments, optional double quotes.
# Only whitelisted keys are accepted; anything else is ignored.

HN_CONFIG_FILE="${HELLO_NODE_CONFIG:-/etc/hello-node/config}"
HN_CACHE_FILE="${HELLO_NODE_CACHE:-/var/cache/hello-node/status}"
HN_DEMO="${HELLO_NODE_DEMO:-0}"

# Defaults (config only overrides)
HEADER_TEXT=""
HEADER_FONT=""
HEADER_FILE=""
SERVER_NAME="auto"
SERVER_NAME_OVERWRITE=""
SERVER_ROLE=""
ACCENT_COLOR="cyan"
SHOW_SYSTEM="true"
SHOW_HEALTH="true"
SHOW_DOCKER="true"
SHOW_UPDATES="true"
SHOW_SERVICES="true"
SHOW_LAST_LOGIN="true"
SHOW_PINBOARD="true"
SHOW_MENU="true"
MENU_TIMEOUT="10"
MENU_USER=""
DISK_WARN_PERCENT="80"
DISK_CRIT_PERCENT="90"
RAM_WARN_PERCENT="80"
RAM_CRIT_PERCENT="90"
SWAP_WARN_PERCENT="80"
SWAP_CRIT_PERCENT="90"
LOAD_WARN_PERCENT="80"
LOAD_CRIT_PERCENT="90"
CERT_DIR="/etc/letsencrypt/live"
CERT_WARN_DAYS="14"
BACKUP_PATH=""
BACKUP_MAX_AGE_DAYS="7"
LAYOUT_MIN_WIDTH="100"

HN_KNOWN_KEYS=" HEADER_TEXT HEADER_FONT HEADER_FILE SERVER_NAME SERVER_NAME_OVERWRITE \
SERVER_ROLE ACCENT_COLOR SHOW_SYSTEM SHOW_HEALTH SHOW_DOCKER SHOW_UPDATES \
SHOW_SERVICES SHOW_LAST_LOGIN SHOW_PINBOARD SHOW_MENU MENU_TIMEOUT MENU_USER \
DISK_WARN_PERCENT DISK_CRIT_PERCENT RAM_WARN_PERCENT RAM_CRIT_PERCENT \
SWAP_WARN_PERCENT SWAP_CRIT_PERCENT LOAD_WARN_PERCENT LOAD_CRIT_PERCENT \
CERT_DIR CERT_WARN_DAYS BACKUP_PATH BACKUP_MAX_AGE_DAYS LAYOUT_MIN_WIDTH "

# hn_parse_file <file> <known-keys>: read KEY=value lines as pure data.
hn_parse_file() {
    local file="$1" known="$2" line key value
    [ -r "$file" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in
            ''|'#'*) continue ;;
            *=*) ;;
            *) continue ;;
        esac
        key="${line%%=*}"
        value="${line#*=}"
        key="$(printf '%s' "$key" | tr -d ' \t')"
        case "$known" in
            *" $key "*) ;;
            *) continue ;;
        esac
        # Trim surrounding whitespace and one pair of double quotes.
        value="$(printf '%s' "$value" | sed -e 's/^[ \t]*//' -e 's/[ \t]*$//')"
        case "$value" in
            \"*\") value="${value#\"}"; value="${value%\"}" ;;
        esac
        printf -v "$key" '%s' "$value"
    done < "$file"
}

hn_load_config() {
    hn_parse_file "$HN_CONFIG_FILE" "$HN_KNOWN_KEYS"
    # Validate enums; fall back to safe defaults on bad values.
    case "$SERVER_NAME" in auto|overwrite) ;; *) SERVER_NAME="auto" ;; esac
    case "$MENU_TIMEOUT" in ''|*[!0-9]*) MENU_TIMEOUT="10" ;; esac
    # Invalid font name: fall back to the plain text header.
    case "$HEADER_FONT" in
        ''|*[!A-Za-z0-9_-]*|-*|_*) HEADER_FONT="" ;;
    esac
    [ "${#HEADER_FONT}" -le 64 ] || HEADER_FONT=""
}

# Effective server name: hostname in auto mode, overwrite value otherwise.
hn_server_name() {
    if [ "$SERVER_NAME" = "overwrite" ] && [ -n "$SERVER_NAME_OVERWRITE" ]; then
        printf '%s' "$SERVER_NAME_OVERWRITE"
    else
        hostname -s 2>/dev/null || printf 'server'
    fi
}

hn_is_true() {
    case "$1" in true|yes|1|on) return 0 ;; *) return 1 ;; esac
}

# Numeric config with fallback: hn_num <value> <fallback>
hn_num() {
    case "$1" in ''|*[!0-9-]*) printf '%s' "$2" ;; *) printf '%s' "$1" ;; esac
}
