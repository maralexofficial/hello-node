#!/usr/bin/env bash
# Install hello-node from this local tree.
# Local:    sudo bash install.sh [--yes]
# Remote:   use bootstrap.sh, the one release-channel mechanism:
#   curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- install
# This script is payload only: it never downloads anything. Run
# without its tree (e.g. piped), it refuses and points at the
# bootstrap instead of fetching code itself.
set -eu

HN_YES=0
HN_KEEP_PAM_MAIL=0

hn_install_usage() {
    cat <<'EOF'
Usage: sudo bash install.sh [--yes] [--keep-pam-mail] [--help]

Installs hello-node (profile.d login snippet, collector, systemd
timer) and creates
/etc/hello-node/config if missing. An existing configuration is kept.

Options:
  --yes, -y   Non-interactive consent: install figlet via apt when
              HEADER_FONT is configured but figlet is missing, and
              back up + disable existing Debian MOTD entries
              (10-uname, /etc/motd, /etc/motd.static) so only
              hello-node shows, and disable SSH's own last-login
              line via an sshd drop-in (PrintLastLog no), since
              hello-node shows the last login in the pinboard.
              Without --yes, these happen only after an
              interactive prompt; without a terminal they are
              skipped and noted.
  --keep-pam-mail
              Keep pam_mail's "You have new mail." line. By
              default the installer always comments pam_mail
              out of /etc/pam.d/sshd (backed up with a manifest,
              restored on uninstall), since hello-node shows
              the mail status in the System block.
  --help, -h  Show this help.

Remote install/update goes through bootstrap.sh (latest stable
release, SHA-256 verified; --version vX.Y.Z pins a release;
--channel dev selects the development state from a local clone
only, pulled through its origin):
  curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- install
  curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- install --yes
EOF
}

for arg in "$@"; do
    case "$arg" in
        --yes|-y) HN_YES=1 ;;
        --keep-pam-mail) HN_KEEP_PAM_MAIL=1 ;;
        --help|-h) hn_install_usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$arg" >&2; hn_install_usage >&2; exit 2 ;;
    esac
done
export HN_YES HN_KEEP_PAM_MAIL

# Local-tree guard: without scripts/install-common.sh next to us
# there is nothing safe to run. Downloading is bootstrap.sh's job
# (release channel, checksum-verified), never this script's.
hn_script_dir=""
[ -f "$0" ] && hn_script_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd)" || true
if [ -z "$hn_script_dir" ] || [ ! -f "$hn_script_dir/scripts/install-common.sh" ]; then
    printf 'ERROR: %s has no hello-node tree next to it; refusing to download anything.\n' "$0" >&2
    printf 'Use the release bootstrap instead:\n  curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- install\n' >&2
    exit 1
fi

# shellcheck source=scripts/install-common.sh
. "$hn_script_dir/scripts/install-common.sh"

hn_require_root
hn_backup_foreign_install_files
printf 'Installing hello-node %s...\n' "$(cat "$HN_SRC_DIR/VERSION")"
hn_install_payload
printf 'Done. Log in again to see your new MOTD.\n'
printf 'Configuration: %s\n' "$HN_ETC_DEST/config"
