#!/usr/bin/env bash
# Update hello-node, preserving the existing configuration.
# Local:    sudo bash update.sh [--yes]
# One-liner: curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/update.sh | sudo bash
# When piped (no local files), this script downloads the pinned
# release tarball, verifies its SHA-256, extracts it safely into a
# temp dir and runs bash update.sh from there.
set -eu

# Pinned release for the one-liner bootstrap (audit H-01): the piped
# script downloads exactly this commit's tarball and verifies its
# SHA-256 before extracting or running anything. Update both values
# together when releasing; see docs/releasing.md.
HELLO_NODE_REF="2d9f26156fa5763c2bb02e0fb6575efc9a2de299"
HELLO_NODE_TARBALL_SHA256="267500494d616eba4362383731443fce1679fb5b687553ab05fd6dfe5e402b20"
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
  --yes, -y   Consent without prompts: figlet apt install when a
              font is configured, MOTD-leftover cleanup, and the
              SSH PrintLastLog drop-in (see docs/installation.md).
              Without --yes these need an interactive prompt and
              are skipped + noted when there is no terminal.
  --help, -h  Show this help.

One-liner (downloads the pinned release, verifies its SHA-256
and updates from there):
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
hn_maybe_disable_ssh_lastlog
hn_generate_banner
hn_enable_timer
printf 'Update done.\n'
