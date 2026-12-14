#!/usr/bin/env bash
# Update hello-node, preserving the existing configuration.
# Local:    sudo bash update.sh [--yes]
# One-liner: curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/update.sh | sudo bash
# When piped (no local files), this script downloads the repo tarball
# into a temp dir and runs bash update.sh from there.
set -eu

HELLO_NODE_REPO_URL="${HELLO_NODE_REPO_URL:-https://github.com/maralexofficial/hello-node}"
HN_SELF="update.sh"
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
  --yes, -y   Non-interactive consent: install figlet via apt when
              HEADER_FONT is configured but figlet is missing, and
              back up + disable existing Debian MOTD entries
              (10-uname, /etc/motd, /etc/motd.static) so only
              hello-node shows.
              Without --yes, both happen only after an interactive
              prompt; without a terminal they are skipped and noted.
  --help, -h  Show this help.

One-liner (downloads the repo and updates from there):
  curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/update.sh | sudo bash
  curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/update.sh | sudo bash -s -- --yes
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

# Bootstrap: piped via curl, there are no local files next to us, so
# download the repo tarball to a temp dir and re-run from there.
hn_script_dir="."
if hn_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"; then
    hn_script_dir="$hn_dir"
fi
if [ ! -f "$hn_script_dir/scripts/install-common.sh" ]; then
    hn_tmp="$(mktemp -d)"; trap 'rm -rf "$hn_tmp"' EXIT
    hn_tarball="${HELLO_NODE_TARBALL_URL:-$HELLO_NODE_REPO_URL/archive/refs/heads/main.tar.gz}"
    printf 'Downloading hello-node from %s ...\n' "$hn_tarball"
    command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || \
        { printf 'curl or wget is required for the one-liner update.\n' >&2; exit 1; }
    curl -fsSL "$hn_tarball" -o "$hn_tmp/repo.tar.gz" 2>/dev/null || \
        wget -qO "$hn_tmp/repo.tar.gz" "$hn_tarball"
    tar -xzf "$hn_tmp/repo.tar.gz" -C "$hn_tmp"
    hn_extracted="$(find "$hn_tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
    bash "$hn_extracted/$HN_SELF" "$@"; exit $?
fi

# shellcheck source=scripts/install-common.sh
. "$hn_script_dir/scripts/install-common.sh"

hn_require_root
if [ ! -e "$HN_MARKER" ]; then
    printf 'hello-node is not installed (no ownership marker). Run: sudo bash install.sh\n' >&2
    exit 1
fi
printf 'Updating hello-node to %s (config is preserved)...\n' \
    "$(cat "$HN_SRC_DIR/VERSION")"
hn_backup_before_update
hn_install_files
hn_install_config_if_missing
hn_maybe_install_figlet
hn_maybe_cleanup_system_motd
hn_generate_banner
hn_enable_timer
printf 'Update done.\n'
