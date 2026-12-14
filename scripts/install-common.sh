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
HN_TTY="${HELLO_NODE_TTY:-/dev/tty}"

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

# Detect known Debian MOTD leftovers: 10-uname, a non-empty
# /etc/motd and/or a non-empty /etc/motd.static (pam_motd appends the
# latter, e.g. the Debian warranty text, to the dynamic MOTD). Prints a comma-separated list of what was found (empty
# when clean). Other entries (e.g. 92-unattended-upgrades) are never
# touched.
hn_motd_leftovers() {
    local found=""
    if [ -e "$HN_MOTD_DEST/10-uname" ]; then
        found="10-uname"
    fi
    if [ -s "$HN_MOTD_FILE" ]; then
        [ -n "$found" ] && found="$found, "
        found="${found}/etc/motd"
    fi
    if [ -s "$HN_MOTD_STATIC_FILE" ]; then
        [ -n "$found" ] && found="$found, "
        found="${found}/etc/motd.static"
    fi
    printf '%s' "$found"
}

# Back up the leftovers and disable them so only hello-node shows.
# 10-uname is moved into the backup (permissions preserved), /etc/motd
# and /etc/motd.static are copied and then truncated (files stay). A manifest in
# the backup dir records what was cleaned so uninstall can restore it.
hn_cleanup_system_motd() {
    local stamp dir
    stamp="$(date +%Y%m%d-%H%M%S)"
    dir="$HN_BACKUP_ROOT/motd-cleanup-$stamp"
    [ -e "$dir" ] && dir="$dir-$$"
    mkdir -p "$dir"
    : > "$dir/manifest"
    if [ -e "$HN_MOTD_DEST/10-uname" ]; then
        mv "$HN_MOTD_DEST/10-uname" "$dir/10-uname"
        printf '10-uname\n' >> "$dir/manifest"
    fi
    if [ -s "$HN_MOTD_FILE" ]; then
        cp -a "$HN_MOTD_FILE" "$dir/motd"
        : > "$HN_MOTD_FILE"
        printf 'motd\n' >> "$dir/manifest"
    fi
    if [ -s "$HN_MOTD_STATIC_FILE" ]; then
        cp -a "$HN_MOTD_STATIC_FILE" "$dir/motd.static"
        : > "$HN_MOTD_STATIC_FILE"
        printf 'motd.static\n' >> "$dir/manifest"
    fi
    printf 'Existing MOTD entries backed up to %s and disabled.\n' "$dir"
}

# Offer to clean up Debian MOTD leftovers during install/update.
hn_maybe_cleanup_system_motd() {
    local found rc
    found="$(hn_motd_leftovers)"
    [ -n "$found" ] || return 0
    rc=0
    hn_ask_yes "Found existing MOTD entries ($found). Back them up and disable them so only hello-node shows?" || rc=$?
    case "$rc" in
        0) hn_cleanup_system_motd ;;
        1) printf 'Keeping existing MOTD entries (%s).\n' "$found" ;;
        *)
            printf 'Note: existing MOTD entries found (%s); they will show\n' "$found"
            printf 'alongside hello-node. Re-run interactively or with --yes\n'
            printf 'to back them up and disable them.\n'
            ;;
    esac
}

# Newest motd-cleanup backup dir with a manifest, or empty.
hn_latest_motd_cleanup_backup() {
    local dir
    for dir in "$HN_BACKUP_ROOT"/motd-cleanup-*; do
        [ -f "$dir/manifest" ] && printf '%s\n' "$dir"
    done | sort | tail -n 1
}

# Restore the entries recorded in a motd-cleanup backup. Consumes the
# backup dir on success; entries that reappeared meanwhile are kept
# and reported instead of being overwritten.
hn_restore_system_motd() {
    local dir="$1" entry restored=0 skipped=0
    while IFS= read -r entry; do
        case "$entry" in
            10-uname)
                if [ -e "$HN_MOTD_DEST/10-uname" ]; then
                    printf '10-uname exists again; keeping the current one.\n'
                    skipped=1
                elif [ -e "$dir/10-uname" ]; then
                    mkdir -p "$HN_MOTD_DEST"
                    mv "$dir/10-uname" "$HN_MOTD_DEST/10-uname"
                    restored=1
                fi
                ;;
            motd)
                if [ -e "$dir/motd" ]; then
                    mkdir -p "$(dirname "$HN_MOTD_FILE")"
                    cp -a "$dir/motd" "$HN_MOTD_FILE"
                    restored=1
                fi
                ;;
            motd.static)
                if [ -e "$dir/motd.static" ]; then
                    mkdir -p "$(dirname "$HN_MOTD_STATIC_FILE")"
                    cp -a "$dir/motd.static" "$HN_MOTD_STATIC_FILE"
                    restored=1
                fi
                ;;
        esac
    done < "$dir/manifest"
    if [ "$skipped" -eq 0 ]; then
        rm -rf "$dir"
    fi
    if [ "$restored" -eq 1 ]; then
        printf 'Restored previous MOTD entries from %s\n' "$dir"
    fi
}

# Offer to restore backed-up MOTD entries during uninstall.
hn_maybe_restore_system_motd() {
    local dir rc
    dir="$(hn_latest_motd_cleanup_backup)"
    [ -n "$dir" ] || return 0
    rc=0
    hn_ask_yes "Restore the MOTD entries backed up in $dir?" || rc=$?
    case "$rc" in
        0) hn_restore_system_motd "$dir" ;;
        1) printf 'Keeping MOTD backup in %s\n' "$dir" ;;
        *)
            printf 'Note: MOTD backup kept in %s\n' "$dir"
            printf '(restore it manually or re-run uninstall interactively / with --yes).\n'
            ;;
    esac
}

# --- SSH PrintLastLog drop-in ----------------------------------------------
# hello-node shows the last login itself (pinboard), so SSH's own
# trailing "Last login:" line is redundant. Offer to disable it via
# a drop-in, with the same consent pattern as the MOTD cleanup.

hn_sshd_bin() {
    if [ -x /usr/sbin/sshd ]; then
        printf '/usr/sbin/sshd'
    else
        command -v sshd 2>/dev/null
    fi
}

# Validate sshd config (real system only). 0 = ok or cannot check.
hn_sshd_config_ok() {
    [ -n "$HN_DEST" ] && return 0
    local bin
    bin="$(hn_sshd_bin)"
    [ -n "$bin" ] || return 0
    "$bin" -t >/dev/null 2>&1
}

hn_reload_sshd() {
    [ -n "$HN_DEST" ] && return 0
    command -v systemctl >/dev/null 2>&1 || return 0
    local unit
    for unit in ssh sshd; do
        if systemctl is-active --quiet "$unit" 2>/dev/null; then
            if systemctl reload "$unit" 2>/dev/null; then
                printf 'Reloaded %s so PrintLastLog takes effect.\n' "$unit"
            else
                printf 'Note: could not reload %s; PrintLastLog applies\n' "$unit"
                printf 'after the next sshd reload/restart.\n'
            fi
            return 0
        fi
    done
    printf 'Note: no active ssh/sshd unit found; PrintLastLog applies\n'
    printf 'after the next sshd start.\n'
}

hn_disable_ssh_lastlog() {
    mkdir -p "$HN_SSHD_CONFIG_D" "$HN_BACKUP_ROOT"
    printf '# Managed by hello-node: last login is shown in the MOTD pinboard.\nPrintLastLog no\n' \
        > "$HN_SSHD_DROPIN"
    chmod 644 "$HN_SSHD_DROPIN"
    printf '60-hello-node.conf\n' > "$HN_SSHD_MANIFEST"
    if ! hn_sshd_config_ok; then
        rm -f "$HN_SSHD_DROPIN" "$HN_SSHD_MANIFEST"
        printf 'sshd -t failed with the drop-in; removed it again,\n' >&2
        printf 'SSH configuration left unchanged.\n' >&2
        return 1
    fi
    printf 'Disabled SSH last-login line via %s\n' "$HN_SSHD_DROPIN"
    hn_reload_sshd
}

hn_maybe_disable_ssh_lastlog() {
    # Only where sshd drop-ins are a thing.
    if [ ! -d "$HN_SSHD_CONFIG_D" ]; then
        [ -n "$(hn_sshd_bin)" ] || return 0
        [ -n "$HN_DEST" ] && return 0
    fi
    if [ -e "$HN_SSHD_DROPIN" ]; then
        if grep -q '^PrintLastLog no' "$HN_SSHD_DROPIN" 2>/dev/null; then
            return 0
        fi
        printf 'Note: %s exists with other content; leaving it alone.\n' \
            "$HN_SSHD_DROPIN"
        return 0
    fi
    if ! hn_sshd_config_ok; then
        printf 'Note: sshd -t already fails; not touching SSH config.\n'
        return 0
    fi
    local rc=0
    hn_ask_yes "hello-node shows the last login itself. Disable SSH's own last-login line (PrintLastLog no)?" || rc=$?
    case "$rc" in
        0) hn_disable_ssh_lastlog || true ;;
        1) printf 'Keeping SSH last-login line.\n' ;;
        *)
            printf 'Note: SSH will keep printing its own last-login line\n'
            printf 'below the MOTD. Re-run interactively or with --yes to\n'
            printf 'disable it (PrintLastLog no drop-in).\n'
            ;;
    esac
}

# Remove our drop-in during uninstall (consent like MOTD restore;
# --purge forces removal).
hn_maybe_remove_sshd_dropin() {
    local force="${1:-0}"
    [ -e "$HN_SSHD_DROPIN" ] || return 0
    [ -e "$HN_SSHD_MANIFEST" ] || return 0
    if [ "$force" != "1" ]; then
        local rc=0
        hn_ask_yes "Remove the hello-node SSH drop-in (re-enables SSH last-login line)?" || rc=$?
        case "$rc" in
            0) ;;
            1) printf 'Keeping SSH drop-in %s\n' "$HN_SSHD_DROPIN"; return 0 ;;
            *)
                printf 'Note: SSH drop-in kept in %s\n' "$HN_SSHD_DROPIN"
                printf '(remove it manually or re-run uninstall with --yes).\n'
                return 0
                ;;
        esac
    fi
    rm -f "$HN_SSHD_DROPIN" "$HN_SSHD_MANIFEST"
    printf 'Removed SSH drop-in %s\n' "$HN_SSHD_DROPIN"
    hn_reload_sshd
}
