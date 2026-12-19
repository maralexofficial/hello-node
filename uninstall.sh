#!/usr/bin/env bash
# Uninstall hello-node. Requires the ownership marker and typed confirmation.
# Usage: sudo bash uninstall.sh [--yes] [--purge] [--help]
set -eu

HN_PURGE=0
HN_YES=0

hn_uninstall_usage() {
    cat <<'EOF'
Usage: sudo bash uninstall.sh [--yes] [--purge] [--help]

Removes hello-node (profile.d login snippet, collector, systemd
units, program files). A snippet modified by the admin is kept
and noted; the legacy /etc/update-motd.d/50-hello-node entry of
a pre-migration installation is removed as well (hello-node's
own only, never restored). Refuses to run without the ownership marker and requires
typing REMOVE to confirm. If the installer backed up existing Debian
MOTD entries (10-uname, /etc/motd, /etc/motd.static), uninstall
offers to restore them.
The configuration and backups in /etc/hello-node/ are kept unless
--purge is given; --purge also deletes the MOTD backups, removes
the SSH drop-in and restores /etc/pam.d/sshd.

Options:
  --yes, -y   Consent to restoring the backed-up MOTD entries,
              removing the SSH PrintLastLog drop-in and restoring
              /etc/pam.d/sshd (re-enables pam_mail)
              non-interactively (REMOVE must still be typed).
              Without --yes, restoring happens only after an
              interactive prompt; without a terminal the backup
              is kept and noted.
  --purge     Also remove /etc/hello-node/ (configuration and backups).
  --help, -h  Show this help.
EOF
}

for arg in "$@"; do
    case "$arg" in
        --purge) HN_PURGE=1 ;;
        --yes|-y) HN_YES=1 ;;
        --help|-h) hn_uninstall_usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$arg" >&2; hn_uninstall_usage >&2; exit 2 ;;
    esac
done
export HN_YES

hn_script_dir="."
if hn_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"; then
    hn_script_dir="$hn_dir"
fi
# shellcheck source=scripts/install-common.sh
. "$hn_script_dir/scripts/install-common.sh"

hn_require_root
if ! hn_valid_marker; then
    printf 'No valid hello-node ownership marker found; refusing to uninstall.\n' >&2
    exit 1
fi
for hn_path in "$HN_LIB_DEST" "$HN_DEST/var/cache/hello-node" "$HN_ETC_DEST"; do
    if [ -L "$hn_path" ]; then
        printf 'Refusing to remove symlinked path %s\n' "$hn_path" >&2
        exit 1
    fi
done

printf 'This removes hello-node (login snippet, collector, systemd units).\n'
printf 'Type REMOVE to confirm: '
read -r answer || answer=""
if [ "$answer" != "REMOVE" ]; then
    printf 'Aborted.\n'
    exit 1
fi

if [ -z "$HN_DEST" ] && command -v systemctl >/dev/null 2>&1; then
    systemctl disable --now hello-node-collect.timer 2>/dev/null || true
fi
hn_remove_profile_snippet
hn_remove_legacy_motd_entry
hn_safe_remove_file "$HN_SYSTEMD_DEST/hello-node-collect.service"
hn_safe_remove_file "$HN_SYSTEMD_DEST/hello-node-collect.timer"
hn_safe_remove_file "$HN_BIN_DEST/hello-node"
hn_safe_remove_file "$HN_BIN_DEST/hello-node-collect"
hn_safe_remove_tree "$HN_LIB_DEST"
hn_safe_remove_tree "$HN_DEST/var/cache/hello-node"
hn_safe_remove_file "$HN_MARKER"

if [ "$HN_PURGE" -eq 1 ]; then
    hn_maybe_remove_sshd_dropin 1
    hn_maybe_restore_pam_mail 1
else
    hn_maybe_restore_system_motd
    hn_maybe_remove_sshd_dropin 0
    hn_maybe_restore_pam_mail 0
fi

if [ "$HN_PURGE" -eq 1 ]; then
    hn_safe_remove_tree "$HN_ETC_DEST"
    printf 'hello-node removed, including configuration and backups.\n'
else
    printf 'hello-node removed. Configuration kept in %s\n' "$HN_ETC_DEST"
    printf '(use --purge to remove it as well).\n'
fi
