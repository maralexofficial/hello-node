#!/usr/bin/env bash
# Backup helpers for install.sh, update.sh, uninstall.sh: prune,
# tighten, foreign-file and pre-update backups. Sourced by
# install-common.sh; uses its paths and safe-write helpers.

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
            "$HN_LEGACY_MOTD_ENTRY" \
            "$HN_PROFILE_SNIPPET" \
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
            "$HN_LEGACY_MOTD_ENTRY" \
            "$HN_PROFILE_SNIPPET" \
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
    if [ -e "$HN_LEGACY_MOTD_ENTRY" ]; then
        cp -a "$HN_LEGACY_MOTD_ENTRY" "$dir/50-hello-node"
    fi
    if [ -e "$HN_PROFILE_SNIPPET" ]; then
        cp -a "$HN_PROFILE_SNIPPET" "$dir/profile-hello-node.sh"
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

