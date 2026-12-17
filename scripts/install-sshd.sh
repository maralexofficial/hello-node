#!/usr/bin/env bash
# SSH PrintLastLog drop-in for install.sh, update.sh, uninstall.sh.
# Sourced by install-common.sh; uses its paths, consent prompt and
# safe-write helpers (audit H-03/M-07).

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
