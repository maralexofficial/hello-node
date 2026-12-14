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
# Set to 1 by install.sh/update.sh --yes: consent to apt installs.
HN_YES="${HN_YES:-0}"

hn_require_root() {
    if [ -z "$HN_DEST" ] && [ "$(id -u)" -ne 0 ]; then
        printf 'Please run as root: sudo bash %s\n' "$(basename "$0")" >&2
        exit 1
    fi
}

hn_install_files() {
    mkdir -p "$HN_LIB_DEST/lib" "$HN_BIN_DEST" "$HN_ETC_DEST" \
        "$HN_MOTD_DEST" "$HN_SYSTEMD_DEST" "$HN_DEST/var/cache/hello-node"
    cp "$HN_SRC_DIR"/src/lib/*.sh "$HN_LIB_DEST/lib/"
    cp "$HN_SRC_DIR/src/hello-node" "$HN_LIB_DEST/hello-node"
    cp "$HN_SRC_DIR/src/hello-node-collect" "$HN_LIB_DEST/hello-node-collect"
    cp "$HN_SRC_DIR/VERSION" "$HN_LIB_DEST/VERSION"
    chmod 755 "$HN_LIB_DEST/hello-node" "$HN_LIB_DEST/hello-node-collect"
    ln -sf ../lib/hello-node/hello-node "$HN_BIN_DEST/hello-node"
    ln -sf ../lib/hello-node/hello-node-collect "$HN_BIN_DEST/hello-node-collect"
    cp "$HN_SRC_DIR/motd/50-hello-node" "$HN_MOTD_DEST/50-hello-node"
    chmod 755 "$HN_MOTD_DEST/50-hello-node"
    cp "$HN_SRC_DIR/systemd/hello-node-collect.service" "$HN_SYSTEMD_DEST/"
    cp "$HN_SRC_DIR/systemd/hello-node-collect.timer" "$HN_SYSTEMD_DEST/"
    printf 'hello-node\n' > "$HN_MARKER"
}

hn_install_config_if_missing() {
    if [ ! -e "$HN_ETC_DEST/config" ]; then
        cp "$HN_SRC_DIR/config/hello-node.conf.example" "$HN_ETC_DEST/config"
        printf 'Created %s (adjust to your server).\n' "$HN_ETC_DEST/config"
    else
        printf 'Keeping existing %s\n' "$HN_ETC_DEST/config"
    fi
}

# Back up config + currently installed files before an update
# overwrites them. Prints the backup path; never touches anything else.
hn_backup_before_update() {
    local stamp dir
    stamp="$(date +%Y%m%d-%H%M%S)"
    dir="$HN_BACKUP_ROOT/update-$stamp"
    [ -e "$dir" ] && dir="$dir-$$"
    mkdir -p "$dir"
    [ -e "$HN_ETC_DEST/config" ] && cp -a "$HN_ETC_DEST/config" "$dir/config"
    [ -e "$HN_MARKER" ] && cp -a "$HN_MARKER" "$dir/.hello-node-owned"
    [ -d "$HN_LIB_DEST" ] && cp -a "$HN_LIB_DEST" "$dir/lib"
    if [ -e "$HN_MOTD_DEST/50-hello-node" ]; then
        cp -a "$HN_MOTD_DEST/50-hello-node" "$dir/50-hello-node"
    fi
    mkdir -p "$dir/systemd"
    for unit in hello-node-collect.service hello-node-collect.timer; do
        if [ -e "$HN_SYSTEMD_DEST/$unit" ]; then
            cp -a "$HN_SYSTEMD_DEST/$unit" "$dir/systemd/$unit"
        fi
    done
    printf 'Backup of current installation: %s\n' "$dir"
}

hn_apt_install_figlet() {
    if command -v apt-get >/dev/null 2>&1; then
        apt-get install -y figlet || \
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
        HELLO_NODE_CONFIG="$HN_ETC_DEST/config"
        HELLO_NODE_BANNER_CACHE="$HN_DEST/var/cache/hello-node/banner"
        export HELLO_NODE_CONFIG HELLO_NODE_BANNER_CACHE
        # shellcheck source=src/lib/config.sh
        . "$HN_SRC_DIR/src/lib/config.sh"
        # shellcheck source=src/lib/banner.sh
        . "$HN_SRC_DIR/src/lib/banner.sh"
        hn_load_config
        hn_banner_refresh
    ) || true
}
