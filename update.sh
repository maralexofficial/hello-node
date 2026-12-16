#!/usr/bin/env bash
# Update hello-node from this local tree.
# Local:    sudo bash update.sh [--yes]
# Remote:   use bootstrap.sh, the one release-channel mechanism:
#   curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- update
# This script is payload only: it never downloads anything. Run
# without its tree (e.g. piped), it refuses and points at the
# bootstrap instead of fetching code itself.
set -eu

HN_YES=0

hn_update_usage() {
    cat <<'EOF'
Usage: sudo bash update.sh [--yes] [--help]

Updates an existing hello-node installation. The configuration in
/etc/hello-node/config is preserved. Before anything is overwritten,
the current config and installed files are backed up to
/etc/hello-node/backups/update-YYYYMMDD-HHMMSS/ and the backup path
is printed.

Options:
  --yes, -y   Consent without prompts: figlet apt install when a
              font is configured, MOTD-leftover cleanup, and the
              SSH PrintLastLog drop-in (see docs/installation.md).
              Without --yes these need an interactive prompt and
              are skipped + noted when there is no terminal.
  --help, -h  Show this help.

Remote install/update goes through bootstrap.sh (latest stable
release, SHA-256 verified; --version vX.Y.Z pins a release;
--channel dev selects the development state from a local clone
only, pulled through its origin):
  curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- update
  curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- update --yes
EOF
}

for arg in "$@"; do
    case "$arg" in
        --yes|-y) HN_YES=1 ;;
        --help|-h) hn_update_usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$arg" >&2; hn_update_usage >&2; exit 2 ;;
    esac
done
export HN_YES

# Local-tree guard: without scripts/install-common.sh next to us
# there is nothing safe to run. Downloading is bootstrap.sh's job
# (release channel, checksum-verified), never this script's.
hn_script_dir=""
if [ -f "$0" ] && hn_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"; then
    hn_script_dir="$hn_dir"
fi
if [ -z "$hn_script_dir" ] || \
        [ ! -f "$hn_script_dir/scripts/install-common.sh" ]; then
    printf '%s\n' \
        "ERROR: $0 has no hello-node tree next to it; refusing to download anything." \
        "Use the release bootstrap instead:" \
        "  curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- update" >&2
    exit 1
fi

# shellcheck source=scripts/install-common.sh
. "$hn_script_dir/scripts/install-common.sh"

hn_require_root
hn_require_valid_marker
printf 'Updating hello-node to %s (config is preserved)...\n' \
    "$(cat "$HN_SRC_DIR/VERSION")"
hn_backup_before_update
hn_install_files
hn_install_config_if_missing
hn_maybe_install_figlet
hn_maybe_cleanup_system_motd
hn_maybe_disable_ssh_lastlog
hn_generate_banner
hn_enable_timer
printf 'Update done.\n'
