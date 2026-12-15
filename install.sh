#!/usr/bin/env bash
# Install hello-node.
# Local:    sudo bash install.sh [--yes]
# One-liner: curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/install.sh | sudo bash
# When piped (no local files), this script downloads the pinned
# release tarball, verifies its SHA-256, extracts it safely into a
# temp dir and runs bash install.sh from there.
set -eu

# Pinned release for the one-liner bootstrap (audit H-01): the piped
# script downloads exactly this commit's tarball and verifies its
# SHA-256 before extracting or running anything. Update both values
# together when releasing; see docs/releasing.md.
HELLO_NODE_REF="94f312234130c15b24371e03cc83f78e8cf0a68f"
HELLO_NODE_TARBALL_SHA256="29edd24b37ede33304e65bc20429be636852ef53e9dd9d6cbe54b1b2a68c2f59"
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

One-liner (downloads the pinned release, verifies its SHA-256
and installs from there):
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
# download the pinned release tarball, verify its SHA-256, extract it
# safely into a fresh temp dir and re-run from there. This block is
# duplicated verbatim in install.sh and update.sh on purpose: a piped
# script is standalone and cannot source shared code before the
# download is verified. Keep both copies in sync.
# Piped via curl, $0 is not a script file ("bash"), so there are no
# local files; run from a checkout, $0 names this script on disk.
hn_script_dir=""
if [ -f "$0" ] && hn_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"; then
    hn_script_dir="$hn_dir"
fi
if [ -z "$hn_script_dir" ] || \
        [ ! -f "$hn_script_dir/scripts/install-common.sh" ]; then
    hn_url="https://github.com/maralexofficial/hello-node/archive/$HELLO_NODE_REF.tar.gz"
    hn_expected="$HELLO_NODE_TARBALL_SHA256"
    if [ -n "${HELLO_NODE_TARBALL_URL:-}" ] || \
            [ -n "${HELLO_NODE_TARBALL_SHA256_OVERRIDE:-}" ]; then
        if [ -z "${HELLO_NODE_TARBALL_URL:-}" ] || \
                [ -z "${HELLO_NODE_TARBALL_SHA256_OVERRIDE:-}" ]; then
            printf 'HELLO_NODE_TARBALL_URL is only allowed together with HELLO_NODE_TARBALL_SHA256_OVERRIDE (operator-supplied checksum). Aborting, nothing installed.\n' >&2
            exit 1
        fi
        hn_url="$HELLO_NODE_TARBALL_URL"
        hn_expected="$HELLO_NODE_TARBALL_SHA256_OVERRIDE"
        printf 'WARNING: operator override in use: downloading %s and verifying against the operator-supplied checksum, not the pinned release.\n' "$hn_url" >&2
    fi
    case "$hn_expected" in
        *[!0-9a-fA-F]*|'')
            printf 'Invalid SHA-256 checksum (expected 64 hex characters). Aborting, nothing installed.\n' >&2
            exit 1 ;;
    esac
    if [ "${#hn_expected}" -ne 64 ]; then
        printf 'Invalid SHA-256 checksum (expected 64 hex characters). Aborting, nothing installed.\n' >&2
        exit 1
    fi
    command -v sha256sum >/dev/null 2>&1 || {
        printf 'sha256sum is required to verify the download. Aborting, nothing installed.\n' >&2
        exit 1; }
    hn_tmp="$(mktemp -d)"; trap 'rm -rf "$hn_tmp"' EXIT
    printf 'Downloading hello-node from %s ...\n' "$hn_url"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$hn_url" -o "$hn_tmp/repo.tar.gz" || {
            printf 'Download failed: %s\nAborting, nothing installed.\n' "$hn_url" >&2
            exit 1; }
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$hn_tmp/repo.tar.gz" "$hn_url" || {
            printf 'Download failed: %s\nAborting, nothing installed.\n' "$hn_url" >&2
            exit 1; }
    else
        printf 'curl or wget is required for the one-liner. Aborting, nothing installed.\n' >&2
        exit 1
    fi
    hn_actual="$(sha256sum "$hn_tmp/repo.tar.gz" | cut -d' ' -f1)"
    hn_expected="$(printf '%s' "$hn_expected" | tr 'A-F' 'a-f')"
    if [ "$hn_actual" != "$hn_expected" ]; then
        printf 'SHA-256 mismatch for %s\n  expected: %s\n  actual:   %s\nAborting, nothing installed.\n' \
            "$hn_url" "$hn_expected" "$hn_actual" >&2
        exit 1
    fi
    printf 'SHA-256 verified: %s\n' "$hn_actual"
    # Reject absolute paths, .. components and link/device entries
    # before extracting anything.
    if ! tar -tzf "$hn_tmp/repo.tar.gz" > "$hn_tmp/entries.txt"; then
        printf 'Downloaded file is not a readable gzip tarball. Aborting, nothing installed.\n' >&2
        exit 1
    fi
    while IFS= read -r hn_entry; do
        case "$hn_entry" in
            /*|..|../*|*/..|*/../*)
                printf 'Unsafe path in tarball: %s\nAborting, nothing installed.\n' "$hn_entry" >&2
                exit 1 ;;
        esac
    done < "$hn_tmp/entries.txt"
    if tar -tvzf "$hn_tmp/repo.tar.gz" | grep -q '^[lhcbp]'; then
        printf 'Tarball contains link or device entries, refusing to extract. Aborting, nothing installed.\n' >&2
        exit 1
    fi
    mkdir "$hn_tmp/extract"
    tar --no-same-owner --no-same-permissions \
        -xzf "$hn_tmp/repo.tar.gz" -C "$hn_tmp/extract" || {
        printf 'Extraction failed. Aborting, nothing installed.\n' >&2
        exit 1; }
    hn_extracted=""
    for hn_candidate in "$hn_tmp/extract"/*/; do
        if [ -f "${hn_candidate}scripts/install-common.sh" ] && \
                [ -f "${hn_candidate}$HN_SELF" ]; then
            hn_extracted="${hn_candidate%/}"
            break
        fi
    done
    if [ -z "$hn_extracted" ]; then
        printf 'Tarball does not contain a hello-node tree. Aborting, nothing installed.\n' >&2
        exit 1
    fi
    bash "$hn_extracted/$HN_SELF" "$@"; exit $?
fi

# shellcheck source=scripts/install-common.sh
. "$hn_script_dir/scripts/install-common.sh"

hn_require_root
hn_backup_foreign_install_files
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
