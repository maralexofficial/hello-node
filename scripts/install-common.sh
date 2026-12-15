#!/usr/bin/env bash
# Shared paths/helpers for install.sh, update.sh, uninstall.sh.
# Supports DESTDIR for packaging/tests; empty DESTDIR = real system paths.

# This file lives in scripts/, so the repo root is its parent dir.
HN_SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HN_DEST="${DESTDIR:-}"
HN_LIB_DEST="$HN_DEST/usr/lib/hello-node"
HN_BIN_DEST="$HN_DEST/usr/bin"
HN_ETC_DEST="$HN_DEST/etc/hello-node"
HN_MOTD_DEST="$HN_DEST/etc/update-motd.d"
HN_SYSTEMD_DEST="$HN_DEST/etc/systemd/system"
HN_MARKER="$HN_ETC_DEST/.hello-node-owned"
HN_BACKUP_ROOT="$HN_ETC_DEST/backups"
HN_MOTD_FILE="$HN_DEST/etc/motd"
HN_MOTD_STATIC_FILE="$HN_DEST/etc/motd.static"
HN_SSHD_CONFIG_D="$HN_DEST/etc/ssh/sshd_config.d"
HN_SSHD_DROPIN="$HN_SSHD_CONFIG_D/60-hello-node.conf"
HN_SSHD_MANIFEST="$HN_BACKUP_ROOT/sshd-dropin.manifest"
# Set to 1 by --yes: consent to apt installs and MOTD cleanup/restore.
HN_YES="${HN_YES:-0}"
# Prompt device; overridable for tests, /dev/tty on real systems.
HN_TTY="/dev/tty"
if [ -n "$HN_DEST" ] && [ -n "${HELLO_NODE_TTY:-}" ]; then
    HN_TTY="$HELLO_NODE_TTY"
fi
# Backup retention per type (audit M-05): newest N update, MOTD
# cleanup and foreign-file backups are kept, older ones pruned.
HN_BACKUP_KEEP=5

# Safe root-write helpers (audit H-03).
# shellcheck source=src/lib/paths.sh
. "$HN_SRC_DIR/src/lib/paths.sh"

hn_require_root() {
    if [ -z "$HN_DEST" ] && [ "$(id -u)" -ne 0 ]; then
        printf 'Please run as root: sudo bash %s\n' "$(basename "$0")" >&2
        exit 1
    fi
}

# Ownership marker is verified by content and owner, not mere
# existence (audit M-07).
hn_valid_marker() {
    [ -f "$HN_MARKER" ] && [ ! -L "$HN_MARKER" ] || return 1
    hn_path_owner_ok "$HN_MARKER" || return 1
    [ "$(cat "$HN_MARKER" 2>/dev/null)" = "hello-node" ]
}

hn_require_valid_marker() {
    if ! hn_valid_marker; then
        printf 'hello-node is not installed (no valid ownership marker). Run: sudo bash install.sh\n' >&2
        exit 1
    fi
}

# Prune timestamped backup dirs of one type to the newest
# HN_BACKUP_KEEP. Symlinked dirs are never followed or removed.
hn_prune_backups() {
    local prefix="$1" dir count=0 total=0
    if [ ! -d "$HN_BACKUP_ROOT" ] || [ -L "$HN_BACKUP_ROOT" ]; then
        return 0
    fi
    for dir in "$HN_BACKUP_ROOT/$prefix"-*; do
        [ -d "$dir" ] && [ ! -L "$dir" ] && total=$((total + 1))
    done
    for dir in "$HN_BACKUP_ROOT/$prefix"-*; do
        if [ ! -d "$dir" ] || [ -L "$dir" ]; then
            continue
        fi
        count=$((count + 1))
        if [ $((total - count)) -ge "$HN_BACKUP_KEEP" ]; then
            rm -rf "$dir"
        fi
    done
}

# Tighten directory modes inside a backup without following
# symlinks. File modes are preserved so MOTD entries restore with
# their original permissions; the 700 backup root protects them.
hn_tighten_backup() {
    local dir="$1"
    chmod 700 "$dir"
    find "$dir" -type d -exec chmod 700 {} + 2>/dev/null || true
}

# Install must not silently overwrite foreign files (audit M-07):
# without a valid marker, pre-existing targets are backed up first.
hn_backup_foreign_install_files() {
    hn_valid_marker && return 0
    local target found=0 stamp dir name
    for target in "$HN_BIN_DEST/hello-node" \
            "$HN_BIN_DEST/hello-node-collect" "$HN_LIB_DEST" \
            "$HN_MOTD_DEST/50-hello-node" \
            "$HN_SYSTEMD_DEST/hello-node-collect.service" \
            "$HN_SYSTEMD_DEST/hello-node-collect.timer" "$HN_MARKER"; do
        if [ -e "$target" ] || [ -L "$target" ]; then
            found=1
            break
        fi
    done
    [ "$found" -eq 1 ] || return 0
    hn_ensure_safe_dir "$HN_ETC_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_BACKUP_ROOT" 700 || return 1
    stamp="$(date +%Y%m%d-%H%M%S)"
    dir="$HN_BACKUP_ROOT/foreign-$stamp"
    [ -e "$dir" ] && dir="$dir-$$"
    hn_ensure_safe_dir "$dir" 700 || return 1
    for target in "$HN_BIN_DEST/hello-node" \
            "$HN_BIN_DEST/hello-node-collect" "$HN_LIB_DEST" \
            "$HN_MOTD_DEST/50-hello-node" \
            "$HN_SYSTEMD_DEST/hello-node-collect.service" \
            "$HN_SYSTEMD_DEST/hello-node-collect.timer" "$HN_MARKER"; do
        [ -e "$target" ] || [ -L "$target" ] || continue
        name="$(printf '%s' "${target#"$HN_DEST"}" | tr '/' '_')"
        cp -a "$target" "$dir/$name"
    done
    hn_tighten_backup "$dir"
    printf 'Pre-existing files backed up to %s before installing.\n' "$dir"
    hn_prune_backups foreign
}

hn_install_files() {
    local lib
    hn_ensure_safe_dir "$HN_LIB_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_LIB_DEST/lib" 755 || return 1
    hn_ensure_safe_dir "$HN_BIN_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_ETC_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_BACKUP_ROOT" 700 || return 1
    hn_ensure_safe_dir "$HN_MOTD_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_SYSTEMD_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_DEST/var/cache/hello-node" 755 || return 1
    for lib in "$HN_SRC_DIR"/src/lib/*.sh; do
        hn_safe_copy_file "$lib" "$HN_LIB_DEST/lib/$(basename "$lib")" 644 ||
            return 1
    done
    hn_safe_copy_file "$HN_SRC_DIR/src/hello-node" \
        "$HN_LIB_DEST/hello-node" 755 || return 1
    hn_safe_copy_file "$HN_SRC_DIR/src/hello-node-collect" \
        "$HN_LIB_DEST/hello-node-collect" 755 || return 1
    hn_safe_copy_file "$HN_SRC_DIR/VERSION" "$HN_LIB_DEST/VERSION" 644 ||
        return 1
    hn_safe_remove_file "$HN_BIN_DEST/hello-node" || return 1
    hn_safe_remove_file "$HN_BIN_DEST/hello-node-collect" || return 1
    ln -s ../lib/hello-node/hello-node "$HN_BIN_DEST/hello-node"
    ln -s ../lib/hello-node/hello-node-collect \
        "$HN_BIN_DEST/hello-node-collect"
    hn_safe_copy_file "$HN_SRC_DIR/motd/50-hello-node" \
        "$HN_MOTD_DEST/50-hello-node" 755 || return 1
    hn_safe_copy_file "$HN_SRC_DIR/systemd/hello-node-collect.service" \
        "$HN_SYSTEMD_DEST/hello-node-collect.service" 644 || return 1
    hn_safe_copy_file "$HN_SRC_DIR/systemd/hello-node-collect.timer" \
        "$HN_SYSTEMD_DEST/hello-node-collect.timer" 644 || return 1
    printf 'hello-node\n' | hn_atomic_write "$HN_MARKER" 644 || return 1
}

hn_install_config_if_missing() {
    hn_ensure_safe_dir "$HN_ETC_DEST" 755 || return 1
    if [ -L "$HN_ETC_DEST/config" ]; then
        printf 'Refusing symlinked config %s\n' "$HN_ETC_DEST/config" >&2
        return 1
    fi
    if [ ! -e "$HN_ETC_DEST/config" ]; then
        hn_safe_copy_file "$HN_SRC_DIR/config/hello-node.conf.example" \
            "$HN_ETC_DEST/config" 644 || return 1
        printf 'Created %s (adjust to your server).\n' "$HN_ETC_DEST/config"
    else
        [ -f "$HN_ETC_DEST/config" ] || return 1
        hn_path_owner_ok "$HN_ETC_DEST/config" || return 1
        chmod 644 "$HN_ETC_DEST/config"
        printf 'Keeping existing %s\n' "$HN_ETC_DEST/config"
    fi
}

# Back up config + currently installed files before an update
# overwrites them. Prints the backup path; never touches anything else.
hn_backup_before_update() {
    local stamp dir
    hn_ensure_safe_dir "$HN_ETC_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_BACKUP_ROOT" 700 || return 1
    stamp="$(date +%Y%m%d-%H%M%S)"
    dir="$HN_BACKUP_ROOT/update-$stamp"
    [ -e "$dir" ] && dir="$dir-$$"
    hn_ensure_safe_dir "$dir" 700 || return 1
    [ -e "$HN_ETC_DEST/config" ] && cp -a "$HN_ETC_DEST/config" "$dir/config"
    [ -e "$HN_MARKER" ] && cp -a "$HN_MARKER" "$dir/.hello-node-owned"
    if [ -d "$HN_LIB_DEST" ] && [ ! -L "$HN_LIB_DEST" ]; then
        cp -a "$HN_LIB_DEST" "$dir/lib"
    fi
    if [ -e "$HN_MOTD_DEST/50-hello-node" ]; then
        cp -a "$HN_MOTD_DEST/50-hello-node" "$dir/50-hello-node"
    fi
    hn_ensure_safe_dir "$dir/systemd" 700 || return 1
    for unit in hello-node-collect.service hello-node-collect.timer; do
        if [ -e "$HN_SYSTEMD_DEST/$unit" ]; then
            cp -a "$HN_SYSTEMD_DEST/$unit" "$dir/systemd/$unit"
        fi
    done
    hn_tighten_backup "$dir"
    printf 'Backup of current installation: %s\n' "$dir"
    hn_prune_backups update
}

hn_apt_install_figlet() {
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update -qq && apt-get install -y figlet || \
            printf 'figlet install failed; plain-text header will be used.\n'
    else
        printf 'apt-get not found; plain-text header will be used.\n'
    fi
}

hn_enable_timer() {
    [ -n "$HN_DEST" ] && return 0
    command -v systemctl >/dev/null 2>&1 || return 0
    systemctl daemon-reload 2>/dev/null || true
    systemctl enable --now hello-node-collect.timer 2>/dev/null || true
    # Fill the cache once so the first login already shows real data.
    /usr/bin/hello-node-collect 2>/dev/null || true
}

# Read HEADER_FONT from the installed config as data (never executed).
hn_config_header_font() {
    [ -r "$HN_ETC_DEST/config" ] || return 0
    sed -n 's/^[[:space:]]*HEADER_FONT=[[:space:]]*"\{0,1\}\([A-Za-z0-9_-]*\)"\{0,1\}[[:space:]]*$/\1/p' \
        "$HN_ETC_DEST/config" | head -n 1
}

# If a figlet font is configured but figlet is missing, offer to install
# it. --yes (HN_YES=1) is consent and installs non-interactively;
# otherwise interactive only (prompt on /dev/tty). Without --yes and
# without a terminal, never hang and never install without consent.
hn_maybe_install_figlet() {
    local font answer
    font="$(hn_config_header_font)"
    [ -n "$font" ] || return 0
    command -v figlet >/dev/null 2>&1 && return 0
    if [ "$HN_YES" = "1" ]; then
        # --yes is explicit consent, also non-interactively.
        printf 'Installing figlet via apt (--yes)...\n'
        hn_apt_install_figlet
        return 0
    fi
    if [ -n "$HN_DEST" ] || [ ! -r /dev/tty ] || [ ! -w /dev/tty ]; then
        printf 'Note: HEADER_FONT=%s is set but figlet is not installed;\n' "$font"
        printf 'the header falls back to plain text. Install figlet to enable it.\n'
        return 0
    fi
    printf 'HEADER_FONT=%s is set but figlet is not installed.\n' "$font" > /dev/tty
    printf 'Install figlet via apt now? [y/N] ' > /dev/tty
    IFS= read -r answer < /dev/tty || answer=""
    case "$answer" in
        y|Y|yes|YES)
            hn_apt_install_figlet
            ;;
        *)
            printf 'Skipping figlet; plain-text header will be used.\n'
            ;;
    esac
}

# Generate the cached figlet banner once at install/update time so the
# first login already shows it (the collector keeps it fresh afterwards).
hn_generate_banner() {
    (
        HELLO_NODE_ALLOW_OVERRIDES=1
        HELLO_NODE_CONFIG="$HN_ETC_DEST/config"
        HELLO_NODE_BANNER_CACHE="$HN_DEST/var/cache/hello-node/banner"
        export HELLO_NODE_ALLOW_OVERRIDES HELLO_NODE_CONFIG \
            HELLO_NODE_BANNER_CACHE
        # shellcheck source=src/lib/config.sh
        . "$HN_SRC_DIR/src/lib/config.sh"
        # shellcheck source=src/lib/paths.sh
        . "$HN_SRC_DIR/src/lib/paths.sh"
        # shellcheck source=src/lib/banner.sh
        . "$HN_SRC_DIR/src/lib/banner.sh"
        hn_load_config
        hn_banner_refresh
    ) || true
}

# Ask a yes/no question on the terminal. Returns 0 for yes, 1 for no,
# 2 when no terminal is available (caller decides the fallback).
# --yes (HN_YES=1) is consent and never prompts. In DESTDIR mode there
# is no real terminal unless HELLO_NODE_TTY points at one (tests).
hn_ask_yes() {
    local question="$1" answer
    [ "$HN_YES" = "1" ] && return 0
    if [ -n "$HN_DEST" ] && [ -z "${HELLO_NODE_TTY:-}" ]; then
        return 2
    fi
    if [ ! -r "$HN_TTY" ] || [ ! -w "$HN_TTY" ]; then
        return 2
    fi
    printf '%s [y/N] ' "$question" >> "$HN_TTY"
    IFS= read -r answer < "$HN_TTY" || answer=""
    case "$answer" in
        y|Y|yes|YES) return 0 ;;
        *) return 1 ;;
    esac
}

# MOTD cleanup/restore + SSH drop-in live in their own module.
# shellcheck source=scripts/install-motd.sh
. "$HN_SRC_DIR/scripts/install-motd.sh"
