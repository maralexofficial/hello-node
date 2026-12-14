#!/usr/bin/env bash
# System MOTD cleanup/restore and SSH PrintLastLog drop-in for
# install.sh, update.sh, uninstall.sh. Sourced by install-common.sh;
# uses its paths and safe-write helpers (audit H-03/M-07).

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
    hn_ensure_safe_dir "$HN_ETC_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_BACKUP_ROOT" 700 || return 1
    stamp="$(date +%Y%m%d-%H%M%S)"
    dir="$HN_BACKUP_ROOT/motd-cleanup-$stamp"
    [ -e "$dir" ] && dir="$dir-$$"
    hn_ensure_safe_dir "$dir" 700 || return 1
    printf '' | hn_atomic_write "$dir/manifest" 600 || return 1
    if [ -e "$HN_MOTD_DEST/10-uname" ] || [ -L "$HN_MOTD_DEST/10-uname" ]; then
        mv "$HN_MOTD_DEST/10-uname" "$dir/10-uname"
        printf '10-uname\n' >> "$dir/manifest"
    fi
    if [ -s "$HN_MOTD_FILE" ]; then
        if [ -L "$HN_MOTD_FILE" ] || ! hn_path_owner_ok "$HN_MOTD_FILE"; then
            printf 'Note: %s is a symlink or foreign-owned; leaving it alone.\n' \
                "$HN_MOTD_FILE"
        else
            cp -a "$HN_MOTD_FILE" "$dir/motd"
            : > "$HN_MOTD_FILE"
            printf 'motd\n' >> "$dir/manifest"
        fi
    fi
    if [ -s "$HN_MOTD_STATIC_FILE" ]; then
        if [ -L "$HN_MOTD_STATIC_FILE" ] || \
                ! hn_path_owner_ok "$HN_MOTD_STATIC_FILE"; then
            printf 'Note: %s is a symlink or foreign-owned; leaving it alone.\n' \
                "$HN_MOTD_STATIC_FILE"
        else
            cp -a "$HN_MOTD_STATIC_FILE" "$dir/motd.static"
            : > "$HN_MOTD_STATIC_FILE"
            printf 'motd.static\n' >> "$dir/manifest"
        fi
    fi
    hn_tighten_backup "$dir"
    printf 'Existing MOTD entries backed up to %s and disabled.\n' "$dir"
    hn_prune_backups motd-cleanup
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
        if [ -d "$dir" ] && [ ! -L "$dir" ] && \
                [ -f "$dir/manifest" ] && [ ! -L "$dir/manifest" ]; then
            printf '%s\n' "$dir"
        fi
    done | sort | tail -n 1
}

# Restore one MOTD file; changed current content is kept, never
# silently overwritten (audit M-07). Returns 0 restored/already
# identical, 1 skipped.
hn_restore_motd_file() {
    local backup="$1" target="$2" label="$3" mode
    [ -e "$backup" ] || return 1
    if [ -L "$backup" ] || [ -L "$target" ]; then
        printf '%s is a symlink; keeping current content and backup.\n' "$label"
        return 1
    fi
    if [ -s "$target" ]; then
        if cmp -s "$backup" "$target"; then
            return 0
        fi
        printf '%s changed since backup; keeping current content and backup.\n' \
            "$label"
        return 1
    fi
    hn_ensure_safe_dir "$(dirname "$target")" 755 || return 1
    mode="$(stat -c %a "$backup" 2>/dev/null || printf '644')"
    case "$mode" in *[!0-9]*|'') mode=644 ;; esac
    hn_safe_copy_file "$backup" "$target" "$mode"
}

# Restore the entries recorded in a motd-cleanup backup. Consumes the
# backup dir only when nothing was skipped; entries that reappeared
# or changed meanwhile are kept and reported instead of overwritten.
hn_restore_system_motd() {
    local dir="$1" entry restored=0 skipped=0
    [ -d "$dir" ] && [ ! -L "$dir" ] || return 1
    [ -f "$dir/manifest" ] && [ ! -L "$dir/manifest" ] || return 1
    while IFS= read -r entry; do
        case "$entry" in
            10-uname)
                if [ -e "$HN_MOTD_DEST/10-uname" ] || \
                        [ -L "$HN_MOTD_DEST/10-uname" ]; then
                    printf '10-uname exists again; keeping the current one.\n'
                    skipped=1
                elif [ -e "$dir/10-uname" ]; then
                    hn_ensure_safe_dir "$HN_MOTD_DEST" 755 || skipped=1
                    mv "$dir/10-uname" "$HN_MOTD_DEST/10-uname"
                    restored=1
                fi
                ;;
            motd)
                if hn_restore_motd_file "$dir/motd" "$HN_MOTD_FILE" \
                        "/etc/motd"; then
                    restored=1
                else
                    skipped=1
                fi
                ;;
            motd.static)
                if hn_restore_motd_file "$dir/motd.static" \
                        "$HN_MOTD_STATIC_FILE" "/etc/motd.static"; then
                    restored=1
                else
                    skipped=1
                fi
                ;;
        esac
    done < "$dir/manifest"
    if [ "$skipped" -eq 0 ]; then
        rm -rf "$dir"
    else
        printf 'MOTD backup kept in %s (not everything was restored).\n' "$dir"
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
    hn_ensure_safe_dir "$HN_SSHD_CONFIG_D" 755 || return 1
    hn_ensure_safe_dir "$HN_ETC_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_BACKUP_ROOT" 700 || return 1
    [ -L "$HN_SSHD_DROPIN" ] && return 1
    [ -L "$HN_SSHD_MANIFEST" ] && return 1
    printf '# Managed by hello-node: last login is shown in the MOTD pinboard.\nPrintLastLog no\n' \
        | hn_atomic_write "$HN_SSHD_DROPIN" 644 || return 1
    printf '60-hello-node.conf\n' \
        | hn_atomic_write "$HN_SSHD_MANIFEST" 600 || return 1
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
    if [ -L "$HN_SSHD_DROPIN" ]; then
        printf 'Note: %s is a symlink; leaving it alone.\n' "$HN_SSHD_DROPIN"
        return 0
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
    [ -L "$HN_SSHD_DROPIN" ] && return 0
    [ -f "$HN_SSHD_MANIFEST" ] && [ ! -L "$HN_SSHD_MANIFEST" ] || return 0
    [ "$(cat "$HN_SSHD_MANIFEST" 2>/dev/null)" = "60-hello-node.conf" ] ||
        return 0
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
