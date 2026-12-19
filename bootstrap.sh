#!/usr/bin/env bash
# bootstrap.sh - the one release-channel mechanism for remote
# install/update (development/production standard, 0.5.0).
#
#   bash bootstrap.sh install [--channel stable|dev]
#                             [--version vX.Y.Z] [--yes]
#   bash bootstrap.sh update  [--channel stable|dev]
#                             [--version vX.Y.Z] [--yes]
#
# One-liner (bootstrap.sh is a release asset):
#   curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- install
#   curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- update
#
# Default channel is stable: the latest non-prerelease GitHub
# release, resolved through the GitHub API so the tarball and
# SHA256SUMS always come from the same tag. The tarball checksum
# is verified before extraction and the payload VERSION must match
# the tag; a missing release, a missing asset or a checksum
# mismatch aborts (fail closed) and never falls back to main.
# --version pins one exact release (also the rollback path).
# --channel dev is the explicit opt-in to the development state on
# main; it has no published SHA256SUMS and is labelled unverified.
# Dev never downloads an unauthenticated branch archive (the same
# pattern in every project, public or private repository): run
# inside a git clone, it pulls that clone fast-forward through
# its origin (deploy key / SSH alias) and installs from the local
# clone tree. Without a clone it fails closed with clone
# instructions and installs nothing.
#
# Selection flags/environment (HELLO_NODE_CHANNEL,
# HELLO_NODE_VERSION) are consumed here and never forwarded, so
# the payload install.sh/update.sh run their local tree and
# cannot recurse into another download. Those scripts are
# local-tree only; from a clone, run them directly.
#
# Repository slug (owner/repo) resolution, in order:
#   1. HELLO_NODE_REPOSITORY (explicit override, slug form)
#   2. origin of the git clone this runs in/near (working
#      directory first, then the script's directory), so forks
#      and SSH-alias remotes (git@<alias>:owner/repo) work
#   3. the documented default maralexofficial/hello-node
# An unparseable origin falls back to the default; an invalid
# explicit override fails closed instead of being guessed.
set -Eeuo pipefail
umask 077

DEFAULT_REPOSITORY_SLUG="maralexofficial/hello-node"
MODE=""
CHANNEL="${HELLO_NODE_CHANNEL:-}"
VERSION_PIN="${HELLO_NODE_VERSION:-}"
TEMP_DIR=""
declare -a FORWARD_ARGS=()

usage() {
    cat <<'EOF'
Usage:
  bash bootstrap.sh install [--channel stable|dev] [--version vX.Y.Z] [--yes] [--keep-pam-mail]
  bash bootstrap.sh update  [--channel stable|dev] [--version vX.Y.Z] [--yes] [--keep-pam-mail]

Install/update hello-node through the release channel: stable
runs its installer/updater from the verified release tree, dev
from the pulled local clone tree.

Source selection:
  (default)        Latest stable GitHub release, SHA-256 verified
                   against the release SHA256SUMS before extraction.
                   No stable release fails closed; there is never a
                   silent fallback to main.
  --version vX.Y.Z Exactly that stable release (pin/rollback),
                   SHA-256 verified the same way.
  --channel dev    Development state on main, unverified, not
                   for production. Run inside a git clone: the
                   clone is pulled fast-forward through its
                   origin (deploy key / SSH alias) and installed
                   from the local tree. Without a clone this
                   fails closed; there is no unauthenticated
                   archive download.
  --yes, -y        Forwarded to the installer/updater: consent
                   without prompts (figlet apt install, MOTD
                   cleanup, SSH PrintLastLog drop-in).
  --keep-pam-mail  Forwarded: keep pam_mail's mail notice
                   (default: always disabled, mail status is
                   shown in the System block).
Environment: HELLO_NODE_CHANNEL, HELLO_NODE_VERSION,
HELLO_NODE_REPOSITORY (owner/repo slug override; default: the
origin slug of the surrounding git clone, else
maralexofficial/hello-node).
Selection flags/environment are consumed by bootstrap.sh and are
not forwarded; remaining arguments are forwarded to the payload
script, which validates them.
EOF
}

fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
info() { printf '%s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }

# --- repository slug resolution -------------------------------------
# Valid slug: owner/repo with GitHub-legal characters, no dot
# segments. Anything else is not a slug we will build URLs from.
valid_slug() {
    [[ "$1" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?/[A-Za-z0-9._-]+$ ]] \
        && [[ "$1" != *".."* ]]
}

# slug_from_origin <url>: print owner/repo for the origin forms
# https://github.com/owner/repo(.git), git@github.com:owner/repo
# and SSH aliases git@<alias>:owner/repo (plus ssh://git@host/...).
# Prints nothing for anything unparseable.
slug_from_origin() {
    local url="${1%/}" slug=""
    url="${url%.git}"
    if [[ "$url" =~ ^https?://github\.com/([^/]+)/([^/]+)$ ]]; then
        slug="${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
    elif [[ "$url" =~ ^ssh://git@[^/]+/([^/]+)/([^/]+)$ ]]; then
        slug="${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
    elif [[ "$url" =~ ^git@[^:/]+:([^/]+)/([^/]+)$ ]]; then
        slug="${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
    fi
    if [[ -n "$slug" ]] && valid_slug "$slug"; then
        printf '%s' "$slug"
    fi
}

# origin_slug_in <dir>: slug of that directory's clone origin
# (git walks up to the clone root), empty when there is none.
origin_slug_in() {
    local dir="$1" origin=""
    [[ -n "$dir" && -d "$dir" ]] || return 0
    command -v git >/dev/null 2>&1 || return 0
    origin="$(git -c safe.directory='*' -C "$dir" \
        remote get-url origin 2>/dev/null)" || return 0
    slug_from_origin "$origin"
}

# clone_root_in <dir>: top level of the git clone containing
# <dir>, but only when that tree really is this project (payload
# script, shared installer library and VERSION present) and has
# an origin remote to pull through. Empty otherwise.
clone_root_in() {
    local dir="$1" root=""
    [[ -n "$dir" && -d "$dir" ]] || return 0
    command -v git >/dev/null 2>&1 || return 0
    # safe.directory: the payload of this tree runs as root
    # anyway when the operator invokes it from their clone.
    root="$(git -c safe.directory='*' -C "$dir" \
        rev-parse --show-toplevel 2>/dev/null)" || return 0
    [[ -n "$root" ]] || return 0
    git -c safe.directory="$root" -C "$root" \
        remote get-url origin >/dev/null 2>&1 || return 0
    if [[ -f "$root/$MODE.sh" && -f "$root/scripts/install-common.sh" \
            && -f "$root/VERSION" ]]; then
        printf '%s' "$root"
    fi
}

# find_local_clone: the clone this bootstrap runs in - its own
# directory first (the documented `cd <clone>` case), then the
# working directory (piped bootstrap inside a clone).
find_local_clone() {
    local root="" script_dir=""
    if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
        script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
        root="$(clone_root_in "$script_dir")"
    fi
    [[ -n "$root" ]] || root="$(clone_root_in "$PWD")"
    printf '%s' "$root"
}

# pull_local_clone <root>: fast-forward the clone through its
# origin (never a guessed remote, so SSH aliases and deploy keys
# from the clone keep working). When the bootstrap runs as root
# in a clone owned by another user, the pull runs as that owner:
# their SSH config/keys apply and no root-owned files land in
# their .git. Otherwise the pull runs directly.
pull_local_clone() {
    local root="$1" owner_uid="" owner_name="" owner_home=""
    if [[ $EUID -eq 0 ]] && command -v runuser >/dev/null 2>&1; then
        owner_uid="$(stat -c %u "$root" 2>/dev/null || true)"
        if [[ -n "$owner_uid" && "$owner_uid" != "0" ]]; then
            owner_name="$(id -un "$owner_uid" 2>/dev/null || true)"
            owner_home="$(getent passwd "$owner_uid" 2>/dev/null \
                | cut -d: -f6)"
            [[ -d "$owner_home" ]] || owner_home="$root"
            if [[ -n "$owner_name" ]]; then
                runuser -u "$owner_name" -- \
                    env HOME="$owner_home" \
                        USER="$owner_name" LOGNAME="$owner_name" \
                    git -c safe.directory="$root" -C "$root" \
                        pull --ff-only origin main
                return $?
            fi
        fi
    fi
    git -c safe.directory="$root" -C "$root" \
        pull --ff-only origin main
}

resolve_repository_slug() {
    if [[ -n "${HELLO_NODE_REPOSITORY:-}" ]]; then
        valid_slug "$HELLO_NODE_REPOSITORY" \
            || fail "Invalid HELLO_NODE_REPOSITORY: $HELLO_NODE_REPOSITORY (expected owner/repo slug)."
        printf '%s' "$HELLO_NODE_REPOSITORY"
        return 0
    fi
    local slug script_dir=""
    slug="$(origin_slug_in "$PWD")"
    if [[ -z "$slug" && -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
        script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
        slug="$(origin_slug_in "$script_dir")"
    fi
    printf '%s' "${slug:-$DEFAULT_REPOSITORY_SLUG}"
}

REPOSITORY_SLUG="$(resolve_repository_slug)" || exit 1
API_REPOSITORY="https://api.github.com/repos/$REPOSITORY_SLUG"

# shellcheck disable=SC2317 # invoked via the EXIT trap below
cleanup_temp() {
    [[ -n "$TEMP_DIR" ]] && rm -rf -- "$TEMP_DIR"
    return 0
}
trap cleanup_temp EXIT

# --- argument + environment selection ------------------------------

[[ $# -ge 1 ]] || { usage >&2; exit 2; }
case "$1" in
    install|update) MODE="$1"; shift ;;
    --help|-h) usage; exit 0 ;;
    *) printf 'ERROR: Unknown mode: %s (expected install or update).\n' "$1" >&2
       usage >&2; exit 2 ;;
esac

# The pre-0.5.0 pinned-commit bootstrap accepted operator download
# overrides in install.sh/update.sh. They are removed, not silently
# ignored: fail with the migration path.
for _legacy in HELLO_NODE_TARBALL_URL HELLO_NODE_TARBALL_SHA256_OVERRIDE \
        HELLO_NODE_REPO_URL; do
    if [[ -n "${!_legacy:-}" ]]; then
        fail "$_legacy is no longer supported. Use --channel stable (default), --channel dev for main, or --version vX.Y.Z to pin a release."
    fi
done

while [[ $# -gt 0 ]]; do
    case "$1" in
        --channel)
            [[ -n "${2:-}" ]] || fail "--channel needs a value (stable or dev)."
            CHANNEL="$2"; shift 2 ;;
        --channel=*)
            CHANNEL="${1#--channel=}"; shift ;;
        --version)
            [[ -n "${2:-}" ]] || fail "--version needs a value (vX.Y.Z)."
            VERSION_PIN="$2"; shift 2 ;;
        --version=*)
            VERSION_PIN="${1#--version=}"; shift ;;
        --help|-h)
            usage; exit 0 ;;
        --)
            shift
            while [[ $# -gt 0 ]]; do FORWARD_ARGS+=("$1"); shift; done ;;
        *)
            FORWARD_ARGS+=("$1"); shift ;;
    esac
done

# Normalize + validate the selection. A version pin always means
# that exact release; combining it with the dev channel is a
# contradiction and refused instead of guessed.
if [[ -n "$VERSION_PIN" ]]; then
    [[ "$VERSION_PIN" =~ ^v?([0-9]+\.[0-9]+\.[0-9]+)$ ]] \
        || fail "Invalid version: $VERSION_PIN (expected vX.Y.Z)."
    VERSION_PIN="${BASH_REMATCH[1]}"
    if [[ -n "$CHANNEL" && "$CHANNEL" != "stable" ]]; then
        fail "--version pins a release and cannot be combined with --channel $CHANNEL."
    fi
    CHANNEL="stable"
fi
CHANNEL="${CHANNEL:-stable}"
case "$CHANNEL" in
    stable|dev) ;;
    *) fail "Invalid channel: $CHANNEL (expected stable or dev)." ;;
esac

# Root is required before anything is fetched, mirroring
# install.sh/update.sh. DESTDIR (packaging/tests) skips it, exactly
# like the payload scripts.
if [[ $EUID -ne 0 && -z "${DESTDIR:-}" ]]; then
    fail "Run as root: sudo bash bootstrap.sh $MODE"
fi

# Download tools are a stable-channel requirement only; the dev
# channel pulls a local clone and needs git instead.
if [[ "$CHANNEL" == "stable" ]]; then
    command -v curl >/dev/null 2>&1 || fail "curl is required for the release bootstrap."
    command -v tar >/dev/null 2>&1 || fail "tar is required for the release bootstrap."
    command -v sha256sum >/dev/null 2>&1 \
        || fail "sha256sum is required to verify the release download. Aborting, nothing installed."
else
    command -v git >/dev/null 2>&1 \
        || fail "git is required for the dev channel (main is pulled into a local clone, not downloaded as an archive). Aborting, nothing installed."
fi

# download <url> <dest>: HTTPS only, redirects pinned to HTTPS.
download() {
    curl --fail --silent --show-error --location \
        --proto '=https' --proto-redir '=https' \
        --retry 3 --connect-timeout 15 \
        -H 'User-Agent: hello-node-bootstrap' \
        "$1" -o "$2"
}

# --- resolve the source ----------------------------------------------
# Stable downloads the verified release tarball; dev pulls the
# local clone and installs from its tree. No other source exists.

ARCHIVE=""
TAG=""
SOURCE_LABEL=""
SOURCE_ROOT=""

if [[ "$CHANNEL" == "dev" ]]; then
    SOURCE_LABEL="dev channel (main, development state - not a release)"
    warn "Dev channel: unverified development state (no published SHA256SUMS), not a release; do not use it in production."
    # No unauthenticated branch archive, ever: dev only runs
    # from a local clone, pulled through its origin (deploy key
    # / SSH alias from the clone, never a guessed remote).
    SOURCE_ROOT="$(find_local_clone)"
    if [[ -z "$SOURCE_ROOT" ]]; then
        fail "Dev channel needs a local git clone: there is no unauthenticated archive download. Clone the repository, then run the bootstrap inside the clone:
  git clone git@github.com:$REPOSITORY_SLUG.git
  cd ${REPOSITORY_SLUG##*/}
  sudo bash bootstrap.sh $MODE --channel dev
(Use your SSH alias instead of github.com when the deploy key is bound to one; for a public repository an HTTPS clone works too.) Aborting, nothing installed."
    fi
    info "Updating local clone $SOURCE_ROOT through its origin (dev channel)..."
    pull_local_clone "$SOURCE_ROOT" \
        || fail "git pull in $SOURCE_ROOT failed (deploy key, network or local changes). Aborting, nothing installed."
    info "Installing from the local clone tree ($SOURCE_LABEL)."
else
    TEMP_DIR="$(mktemp -d)"
    mkdir -p "$TEMP_DIR/extract"
    ARCHIVE="$TEMP_DIR/hello-node.tar.gz"
    # Resolve the release through the API so tarball and SHA256SUMS
    # always come from the same tag. Any failure is fatal: no
    # release means fail closed, never main.
    if [[ -n "$VERSION_PIN" ]]; then
        api_url="$API_REPOSITORY/releases/tags/v$VERSION_PIN"
        SOURCE_LABEL="pinned release v$VERSION_PIN"
    else
        api_url="$API_REPOSITORY/releases/latest"
        SOURCE_LABEL="latest stable release"
    fi
    info "Resolving hello-node release from GitHub ($SOURCE_LABEL)..."
    download "$api_url" "$TEMP_DIR/release.json" \
        || fail "Could not resolve the $SOURCE_LABEL from GitHub. Refusing to fall back to main; check the network or pin a release with --version vX.Y.Z."
    TAG="$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
        "$TEMP_DIR/release.json" | head -n 1)"
    [[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] \
        || fail "GitHub returned no usable release tag. Refusing to fall back to main."
    if [[ -n "$VERSION_PIN" && "$TAG" != "v$VERSION_PIN" ]]; then
        fail "GitHub returned release $TAG instead of the pinned v$VERSION_PIN. Refusing to continue."
    fi
    SOURCE_LABEL="$SOURCE_LABEL $TAG"
    asset="hello-node-${TAG#v}.tar.gz"
    tarball_url="$(grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*"' \
        "$TEMP_DIR/release.json" | sed 's/.*"\([^"]*\)"$/\1/' \
        | grep -F "/$asset" | head -n 1 || true)"
    sums_url="$(grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*"' \
        "$TEMP_DIR/release.json" | sed 's/.*"\([^"]*\)"$/\1/' \
        | grep -F '/SHA256SUMS' | head -n 1 || true)"
    if [[ "$tarball_url" != https://* || "$sums_url" != https://* ]]; then
        fail "Release $TAG does not provide both $asset and SHA256SUMS assets. Refusing to install an unverified payload; nothing was changed."
    fi
    info "Downloading hello-node $TAG (stable release)..."
    download "$tarball_url" "$ARCHIVE" \
        || fail "Could not download $asset from release $TAG. Aborting, nothing installed."
    download "$sums_url" "$TEMP_DIR/SHA256SUMS" \
        || fail "Could not download SHA256SUMS for $TAG. Refusing to install an unverified release."
    published_sha="$(awk -v asset="$asset" \
        '$2 == asset || $2 == "*" asset { print tolower($1); exit }' \
        "$TEMP_DIR/SHA256SUMS")"
    [[ "$published_sha" =~ ^[0-9a-f]{64}$ ]] \
        || fail "SHA256SUMS for $TAG has no usable entry for $asset. Refusing to install an unverified release."
    actual_sha="$(sha256sum "$ARCHIVE" | cut -d' ' -f1)"
    [[ "$actual_sha" == "$published_sha" ]] \
        || fail "SHA-256 mismatch for $asset (expected $published_sha, got $actual_sha). Aborting before extraction, nothing installed."
    info "SHA-256 verified against SHA256SUMS ($TAG): $actual_sha"
fi

if [[ "$CHANNEL" == "stable" ]]; then
# --- safe extraction (audit H-01 rules, unchanged) -------------------
# Reject absolute paths, .. components and link/device entries
# before extracting anything.
tar -tzf "$ARCHIVE" > "$TEMP_DIR/entries.txt" \
    || fail "Downloaded file is not a readable gzip tarball. Aborting, nothing installed."
while IFS= read -r entry; do
    case "$entry" in
        /*|..|../*|*/..|*/../*)
            fail "Unsafe path in tarball: $entry. Aborting, nothing installed." ;;
    esac
done < "$TEMP_DIR/entries.txt"
if tar -tvzf "$ARCHIVE" | grep -q '^[lhcbp]'; then
    fail "Tarball contains link or device entries, refusing to extract. Aborting, nothing installed."
fi
tar --no-same-owner --no-same-permissions \
    -xzf "$ARCHIVE" -C "$TEMP_DIR/extract" \
    || fail "Extraction failed. Aborting, nothing installed."

SOURCE_ROOT=""
for candidate in "$TEMP_DIR/extract"/*/; do
    if [[ -f "${candidate}scripts/install-common.sh" && \
            -f "${candidate}$MODE.sh" && -f "${candidate}VERSION" ]]; then
        SOURCE_ROOT="${candidate%/}"
        break
    fi
done
[[ -n "$SOURCE_ROOT" ]] \
    || fail "Tarball does not contain a hello-node tree. Aborting, nothing installed."
fi
SOURCE_VERSION="$(tr -d '[:space:]' < "$SOURCE_ROOT/VERSION")"
# Dev trees may carry a -dev suffix; stable payloads must match
# the release tag exactly (checked below).
[[ "$SOURCE_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-dev)?$ ]] \
    || fail "Source tree has no usable VERSION. Aborting, nothing installed."
if [[ "$CHANNEL" == "stable" && "v$SOURCE_VERSION" != "$TAG" ]]; then
    fail "Release $TAG contains VERSION $SOURCE_VERSION. Refusing the mismatched release."
fi
info "Source: hello-node $SOURCE_VERSION ($SOURCE_LABEL)."

# The payload scripts must run their local tree: strip every
# selection variable so they cannot recurse into a new download.
unset HELLO_NODE_CHANNEL HELLO_NODE_VERSION HELLO_NODE_REPOSITORY \
    HELLO_NODE_TARBALL_URL HELLO_NODE_TARBALL_SHA256_OVERRIDE \
    HELLO_NODE_REPO_URL

# Payload prompts read /dev/tty, so a piped bootstrap still prompts
# on the terminal; stdin is passed through untouched.
bash "$SOURCE_ROOT/$MODE.sh" "${FORWARD_ARGS[@]}"
exit $?
