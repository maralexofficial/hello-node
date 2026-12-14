#!/usr/bin/env bash
# Uninstall hello-node. Requires the ownership marker and typed confirmation.
# Usage: sudo bash uninstall.sh [--purge] [--help]
set -eu

HN_PURGE=0

hn_uninstall_usage() {
    cat <<'EOF'
Usage: sudo bash uninstall.sh [--purge] [--help]

Removes hello-node (MOTD entry, collector, systemd units, program
files). Refuses to run without the ownership marker and requires
typing REMOVE to confirm. The configuration and update backups in
/etc/hello-node/ are kept unless --purge is given.

Options:
  --purge     Also remove /etc/hello-node/ (configuration and backups).
  --help, -h  Show this help.
EOF
}

for arg in "$@"; do
    case "$arg" in
        --purge) HN_PURGE=1 ;;
        --help|-h) hn_uninstall_usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$arg" >&2; hn_uninstall_usage >&2; exit 2 ;;
    esac
done

hn_script_dir="."
if hn_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"; then
    hn_script_dir="$hn_dir"
fi
# shellcheck source=scripts/install-common.sh
. "$hn_script_dir/scripts/install-common.sh"

hn_require_root
if [ ! -e "$HN_MARKER" ]; then
    printf 'No hello-node ownership marker found; refusing to uninstall.\n' >&2
    exit 1
fi

printf 'This removes hello-node (MOTD, collector, systemd units).\n'
printf 'Type REMOVE to confirm: '
read -r answer || answer=""
if [ "$answer" != "REMOVE" ]; then
    printf 'Aborted.\n'
    exit 1
fi

if [ -z "$HN_DEST" ] && command -v systemctl >/dev/null 2>&1; then
    systemctl disable --now hello-node-collect.timer 2>/dev/null || true
fi
rm -f "$HN_MOTD_DEST/50-hello-node"
rm -f "$HN_SYSTEMD_DEST/hello-node-collect.service" \
      "$HN_SYSTEMD_DEST/hello-node-collect.timer"
rm -f "$HN_BIN_DEST/hello-node" "$HN_BIN_DEST/hello-node-collect"
rm -rf "$HN_LIB_DEST"
rm -rf "$HN_DEST/var/cache/hello-node"
rm -f "$HN_MARKER"

if [ "$HN_PURGE" -eq 1 ]; then
    rm -rf "$HN_ETC_DEST"
    printf 'hello-node removed, including configuration and backups.\n'
else
    printf 'hello-node removed. Configuration kept in %s\n' "$HN_ETC_DEST"
    printf '(use --purge to remove it as well).\n'
fi
