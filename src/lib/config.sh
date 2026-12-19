#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# hello-node configuration: parsed as data, never executed.
# Format: KEY=value per line, '#' comments, optional double quotes.
# Only whitelisted keys are accepted; anything else is ignored.

# Environment overrides (audit M-10): honored for non-root users
# (own session/demo) and when HELLO_NODE_ALLOW_OVERRIDES=1 is set
# explicitly (tests, installer banner generation). A root renderer
# or collector ignores them, so a stray environment cannot redirect
# config/cache paths or fake demo data at login.
hn_allow_overrides() {
    [ "${HELLO_NODE_ALLOW_OVERRIDES:-0}" = "1" ] && return 0
    [ "$(id -u)" -ne 0 ]
}
if hn_allow_overrides; then
    HN_CONFIG_FILE="${HELLO_NODE_CONFIG:-/etc/hello-node/config}"
    HN_CACHE_FILE="${HELLO_NODE_CACHE:-/var/cache/hello-node/status}"
    HN_DEMO="${HELLO_NODE_DEMO:-0}"
else
    HN_CONFIG_FILE="/etc/hello-node/config"
    HN_CACHE_FILE="/var/cache/hello-node/status"
    HN_DEMO="0"
fi

# Strip terminal control characters (audit M-01): ESC and other C0
# controls except tab/newline, plus DEL. Applied to every config /
# cache value and to banner file content before printing.
hn_sanitize_text() {
    printf '%s' "$1" | tr -d '\000-\010\013-\037\177'
}
hn_sanitize_stream() {
    tr -d '\000-\010\013-\037\177'
}

# Defaults (config only overrides)
HEADER_TEXT=""
HEADER_FONT=""
HEADER_FILE=""
HEADER_ALIGN="left"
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
SHOW_MAIL="true"
RENDER_USER=""
# Deprecated alias for RENDER_USER (pre-menu-removal configs);
# read as fallback only, RENDER_USER wins when both are set.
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

HN_KNOWN_KEYS=" HEADER_TEXT HEADER_FONT HEADER_FILE HEADER_ALIGN SERVER_NAME SERVER_NAME_OVERWRITE \
SERVER_ROLE ACCENT_COLOR SHOW_SYSTEM SHOW_HEALTH SHOW_DOCKER SHOW_UPDATES \
SHOW_SERVICES SHOW_LAST_LOGIN SHOW_PINBOARD SHOW_MAIL RENDER_USER MENU_USER \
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
        value="$(hn_sanitize_text "$value")"
        printf -v "$key" '%s' "$value"
    done < "$file"
}

hn_load_config() {
    hn_parse_file "$HN_CONFIG_FILE" "$HN_KNOWN_KEYS"
    # Validate enums; fall back to safe defaults on bad values.
    case "$SERVER_NAME" in auto|overwrite) ;; *) SERVER_NAME="auto" ;; esac
    case "$HEADER_ALIGN" in left|right) ;; *) HEADER_ALIGN="left" ;; esac
    # Invalid font name: fall back to the plain text header.
    case "$HEADER_FONT" in
        ''|*[!A-Za-z0-9_-]*|-*|_*) HEADER_FONT="" ;;
    esac
    [ "${#HEADER_FONT}" -le 64 ] || HEADER_FONT=""
    # Deprecated MENU_USER alias: only when RENDER_USER is unset.
    [ -n "$RENDER_USER" ] || RENDER_USER="$MENU_USER"
    hn_validate_numbers
}

# Range checks (audit M-04): invalid values fall back to defaults.
hn_validate_numbers() {
    local pair warn crit warn_name crit_name
    for pair in DISK RAM SWAP LOAD; do
        warn_name="${pair}_WARN_PERCENT"
        crit_name="${pair}_CRIT_PERCENT"
        warn="$(hn_num_range "${!warn_name}" 80 0 100)"
        crit="$(hn_num_range "${!crit_name}" 90 0 100)"
        if [ "$warn" -gt "$crit" ]; then
            warn=80; crit=90
        fi
        printf -v "${pair}_WARN_PERCENT" '%s' "$warn"
        printf -v "${pair}_CRIT_PERCENT" '%s' "$crit"
    done
    CERT_WARN_DAYS="$(hn_num_range "$CERT_WARN_DAYS" 14 0 3650)"
    BACKUP_MAX_AGE_DAYS="$(hn_num_range "$BACKUP_MAX_AGE_DAYS" 7 0 3650)"
    LAYOUT_MIN_WIDTH="$(hn_num_range "$LAYOUT_MIN_WIDTH" 100 40 500)"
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

# Unsigned numeric config with fallback: hn_num <value> <fallback>.
# Strict digits only (audit M-04): no sign, no lone "-", bounded
# length so shell arithmetic cannot overflow.
hn_num() {
    case "$1" in ''|*[!0-9]*) printf '%s' "$2"; return 0 ;; esac
    [ "${#1}" -le 9 ] || { printf '%s' "$2"; return 0; }
    printf '%s' "$1"
}

# Signed variant for values that may be negative (certificate days).
hn_signed_num() {
    local digits="${1#-}"
    case "$digits" in ''|*[!0-9]*) printf '%s' "$2"; return 0 ;; esac
    [ "${#digits}" -le 9 ] || { printf '%s' "$2"; return 0; }
    printf '%s' "$1"
}

# hn_num_range <value> <fallback> <min> <max>
hn_num_range() {
    local value
    value="$(hn_num "$1" "$2")"
    if [ "$value" -lt "$3" ] || [ "$value" -gt "$4" ]; then
        printf '%s' "$2"
    else
        printf '%s' "$value"
    fi
}
