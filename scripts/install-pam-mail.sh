#!/usr/bin/env bash
# pam_mail handling for install.sh, update.sh, uninstall.sh.
# Sourced by install-common.sh; uses its paths, consent prompt
# and safe-write helpers.
#
# hello-node shows the mail status itself (System block), so
# pam_mail's "You have new mail." line before the render is
# redundant. Offer to comment the pam_mail line(s) out of
# /etc/pam.d/sshd, with the same consent pattern as the SSH
# PrintLastLog drop-in. Default without consent: pam_mail is
# left exactly as found and the note says so. The original
# file is backed up with a manifest (hashes of original and
# modified content); uninstall restores it only when the
# current file still matches what the installer wrote, so
# foreign changes are never overwritten.

# True when an active (uncommented) pam_mail line exists.
hn_pam_mail_active() {
    [ -f "$HN_PAM_SSHD" ] && [ ! -L "$HN_PAM_SSHD" ] || return 1
    grep -Eq '^[[:space:]]*session[[:space:]]+[^#]*pam_mail\.so' \
        "$HN_PAM_SSHD" 2>/dev/null
}

# Newest pam-mail backup dir with a manifest, or empty.
hn_latest_pam_mail_backup() {
    local dir
    for dir in "$HN_BACKUP_ROOT"/pam-mail-*; do
        if [ -d "$dir" ] && [ ! -L "$dir" ] &&
                [ -f "$dir/manifest" ] && [ ! -L "$dir/manifest" ]; then
            printf '%s\n' "$dir"
        fi
    done | sort | tail -n 1
}

hn_disable_pam_mail() {
    local stamp dir mode orig_hash new_hash
    [ -f "$HN_PAM_SSHD" ] && [ ! -L "$HN_PAM_SSHD" ] || return 1
    hn_path_owner_ok "$HN_PAM_SSHD" || return 1
    hn_ensure_safe_dir "$HN_ETC_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_BACKUP_ROOT" 700 || return 1
    stamp="$(date +%Y%m%d-%H%M%S)"
    dir="$HN_BACKUP_ROOT/pam-mail-$stamp"
    [ -e "$dir" ] && dir="$dir-$$"
    hn_ensure_safe_dir "$dir" 700 || return 1
    cp -a "$HN_PAM_SSHD" "$dir/sshd" || return 1
    mode="$(stat -c %a "$HN_PAM_SSHD" 2>/dev/null || printf '644')"
    case "$mode" in *[!0-9]*|'') mode=644 ;; esac
    orig_hash="$(sha256sum "$HN_PAM_SSHD" | cut -d' ' -f1)"
    # Comment active pam_mail lines; everything else byte-equal.
    sed -E 's|^([[:space:]]*session[[:space:]]+[^#]*pam_mail\.so.*)$|# hello-node: mail status is shown in the System block\n#\1|' \
        "$HN_PAM_SSHD" | hn_atomic_write "$HN_PAM_SSHD" "$mode" ||
        return 1
    new_hash="$(sha256sum "$HN_PAM_SSHD" | cut -d' ' -f1)"
    printf 'file=sshd\noriginal_sha256=%s\nmodified_sha256=%s\n' \
        "$orig_hash" "$new_hash" |
        hn_atomic_write "$dir/manifest" 600 || return 1
    hn_tighten_backup "$dir"
    printf 'Disabled pam_mail in %s (backup: %s).\n' \
        "$HN_PAM_SSHD" "$dir"
    hn_prune_backups pam-mail
}

hn_maybe_disable_pam_mail() {
    if [ -L "$HN_PAM_SSHD" ]; then
        printf 'Note: %s is a symlink; leaving pam_mail alone.\n' \
            "$HN_PAM_SSHD"
        return 0
    fi
    hn_pam_mail_active || return 0
    local rc=0
    hn_ask_yes "hello-node shows the mail status itself. Disable pam_mail's 'You have new mail.' line in $HN_PAM_SSHD?" || rc=$?
    case "$rc" in
        0) hn_disable_pam_mail || true ;;
        1) printf 'Keeping pam_mail mail notice.\n' ;;
        *)
            printf 'Note: pam_mail will keep printing its mail notice\n'
            printf 'before the hello-node render. Re-run interactively\n'
            printf 'or with --yes to disable it (backed up, restorable\n'
            printf 'on uninstall).\n'
            ;;
    esac
}

# Restore the backed-up pam file during uninstall (consent like
# the MOTD restore; --purge forces). Restores only when the
# current file still matches the installer's modified hash;
# a file changed meanwhile is kept and noted, never overwritten.
hn_maybe_restore_pam_mail() {
    local force="${1:-0}" dir modified current mode rc=0
    dir="$(hn_latest_pam_mail_backup)"
    [ -n "$dir" ] || return 0
    [ -f "$dir/sshd" ] && [ ! -L "$dir/sshd" ] || return 0
    modified="$(sed -n 's/^modified_sha256=\([0-9a-f]\{64\}\)$/\1/p' \
        "$dir/manifest" | head -n 1)"
    [ -n "$modified" ] || return 0
    if [ -L "$HN_PAM_SSHD" ] || [ ! -f "$HN_PAM_SSHD" ]; then
        printf 'Note: %s changed since pam_mail was disabled;\n' \
            "$HN_PAM_SSHD"
        printf 'keeping current content, backup kept in %s\n' "$dir"
        return 0
    fi
    current="$(sha256sum "$HN_PAM_SSHD" | cut -d' ' -f1)"
    if [ "$current" != "$modified" ]; then
        printf 'Note: %s changed since pam_mail was disabled;\n' \
            "$HN_PAM_SSHD"
        printf 'keeping current content, backup kept in %s\n' "$dir"
        return 0
    fi
    if [ "$force" != "1" ]; then
        hn_ask_yes "Restore $HN_PAM_SSHD from $dir (re-enables pam_mail)?" || rc=$?
        case "$rc" in
            0) ;;
            1)
                printf 'Keeping pam_mail disabled, backup in %s\n' "$dir"
                return 0
                ;;
            *)
                printf 'Note: pam_mail stays disabled, backup kept in %s\n' \
                    "$dir"
                printf '(restore it manually or re-run uninstall with --yes).\n'
                return 0
                ;;
        esac
    fi
    mode="$(stat -c %a "$dir/sshd" 2>/dev/null || printf '644')"
    case "$mode" in *[!0-9]*|'') mode=644 ;; esac
    if hn_safe_copy_file "$dir/sshd" "$HN_PAM_SSHD" "$mode"; then
        rm -rf "$dir"
        printf 'Restored %s (pam_mail re-enabled).\n' "$HN_PAM_SSHD"
    fi
}
