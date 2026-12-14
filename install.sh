#!/usr/bin/env bash
# Install hello-node.
# Local:    sudo bash install.sh [--yes]
# One-liner: curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/install.sh | sudo bash
# When piped (no local files), this script downloads the repo tarball
# into a temp dir and runs bash install.sh from there.
set -eu

HELLO_NODE_REPO_URL="${HELLO_NODE_REPO_URL:-https://github.com/maralexofficial/hello-node}"
HN_SELF="install.sh"
HN_YES=0

hn_install_usage() {
    cat <<'EOF'
Usage: sudo bash install.sh [--yes] [--help]

Installs hello-node (MOTD, collector, systemd timer) and creates
/etc/hello-node/config if missing. An existing configuration is kept.

Options:
  --yes, -y   Non-interactive consent: install figlet via apt when
              HEADER_FONT is configured but figlet is missing, and
              back up + disable existing Debian MOTD entries
              (10-uname, /etc/motd, /etc/motd.static) so only
              hello-node shows, and disable SSH's own last-login
              line via an sshd drop-in (PrintLastLog no), since
              hello-node shows the last login in the pinboard.
              Without --yes, both happen only after an interactive
              prompt; without a terminal they are skipped and noted.
  --help, -h  Show this help.

One-liner (downloads the repo and installs from there):
  curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/install.sh | sudo bash
  curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/install.sh | sudo bash -s -- --yes
EOF
}

for arg in "$@"; do
    case "$arg" in
        --yes|-y) HN_YES=1 ;;
        --help|-h) hn_install_usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$arg" >&2; hn_install_usage >&2; exit 2 ;;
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
        { printf 'curl or wget is required for the one-liner install.\n' >&2; exit 1; }
    curl -fsSL "$hn_tarball" -o "$hn_tmp/repo.tar.gz" 2>/dev/null || \
        wget -qO "$hn_tmp/repo.tar.gz" "$hn_tarball"
    tar -xzf "$hn_tmp/repo.tar.gz" -C "$hn_tmp"
    hn_extracted="$(find "$hn_tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
    bash "$hn_extracted/$HN_SELF" "$@"; exit $?
fi

# shellcheck source=scripts/install-common.sh
. "$hn_script_dir/scripts/install-common.sh"

hn_require_root
printf 'Installing hello-node %s...\n' "$(cat "$HN_SRC_DIR/VERSION")"
hn_install_files
hn_install_config_if_missing
hn_maybe_install_figlet
hn_maybe_cleanup_system_motd
hn_maybe_disable_ssh_lastlog
hn_generate_banner
hn_enable_timer
printf 'Done. Log in again to see your new MOTD.\n'
printf 'Configuration: %s\n' "$HN_ETC_DEST/config"
