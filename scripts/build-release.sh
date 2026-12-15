#!/usr/bin/env bash
# build-release.sh — build the hello-node release artifacts.
#
# Usage:
#   bash scripts/build-release.sh [vX.Y.Z] [output-dir]
#
# Builds hello-node-X.Y.Z.tar.gz, bootstrap.sh (separate release
# asset, the one-liner entry point), install.sh and update.sh as
# their own assets, SHA256SUMS covering every asset, and
# RELEASE-NOTES.md
# into the output directory (default: dist/). This is the single
# release build: release.yml runs the tests and calls this script,
# and a manual release uses exactly the same command.
#
# Checks (fail closed):
#   - VERSION is a plain X.Y.Z version.
#   - If a tag argument is given, it must equal v<VERSION>.
#   - CHANGELOG.md has a non-empty "## [X.Y.Z]" section; that
#     section becomes RELEASE-NOTES.md.
#   - Every allowlisted path exists.
#
# The tarball uses an explicit runtime allowlist (never the whole
# tree), normalized modes (dirs 755, scripts 755, files 644),
# sorted names, owner/group 0 and a fixed mtime
# (SOURCE_DATE_EPOCH, else the CHANGELOG date at 00:00 UTC), so
# repeated builds are byte-identical.
set -euo pipefail

cd "$(dirname "$0")/.."

tag="${1:-}"
out_dir="${2:-dist}"

version="$(tr -d '[:space:]' < VERSION)"
if ! printf '%s' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "VERSION is not X.Y.Z: $version" >&2
    exit 1
fi
if [ -n "$tag" ] && [ "$tag" != "v$version" ]; then
    echo "Tag $tag does not match VERSION file ($version)." >&2
    exit 1
fi

notes="$(awk -v ver="$version" '
    $0 ~ "^## \\[" ver "\\]" { found=1; next }
    found && /^## \[/ { exit }
    found { print }
' CHANGELOG.md)"
if [ -z "$(printf '%s' "$notes" | tr -d '[:space:]')" ]; then
    echo "No non-empty CHANGELOG section for $version." >&2
    exit 1
fi

# Explicit runtime allowlist: only these paths ship.
allowlist=(
    bootstrap.sh install.sh update.sh uninstall.sh
    VERSION CHANGELOG.md README.md LICENSE guard.json .gitignore
    config docs motd scripts src systemd tests
)
for path in "${allowlist[@]}"; do
    if [ ! -e "$path" ]; then
        echo "Allowlisted path missing: $path" >&2
        exit 1
    fi
done

epoch="${SOURCE_DATE_EPOCH:-}"
if [ -z "$epoch" ]; then
    date_line="$(grep -m1 "^## \[$version\]" CHANGELOG.md || true)"
    changelog_date="$(printf '%s' "$date_line" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' || true)"
    if [ -n "$changelog_date" ]; then
        epoch="$(date -u -d "$changelog_date 00:00:00" +%s)"
    else
        epoch=0
    fi
fi

root="hello-node-$version"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/$root"
for path in "${allowlist[@]}"; do
    cp -a "$path" "$stage/$root/"
done
# Never ship build output or VCS data, even inside allowlisted dirs.
rm -rf "$stage/$root/scripts/__pycache__" "$stage/$root/dist"

# Normalize modes: dirs 755, files 644, executable scripts 755.
find "$stage/$root" -type d -exec chmod 755 {} +
find "$stage/$root" -type f -exec chmod 644 {} +
for script in bootstrap.sh install.sh update.sh uninstall.sh \
    motd/50-hello-node src/hello-node src/hello-node-collect \
    scripts/build-release.sh; do
    chmod 755 "$stage/$root/$script"
done
find "$stage/$root/tests" -type f -name '*.sh' -exec chmod 755 {} +

mkdir -p "$out_dir"
tar --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime="@$epoch" -cf - -C "$stage" "$root" \
    | gzip -n > "$out_dir/$root.tar.gz"

printf '# hello-node %s\n%s\n' "$version" "$notes" \
    > "$out_dir/RELEASE-NOTES.md"
# bootstrap.sh ships as its own asset so the one-liner can fetch it
# from releases/latest/download/bootstrap.sh; install.sh and
# update.sh ship as their own assets too. SHA256SUMS covers every
# downloadable artifact.
for asset in bootstrap.sh install.sh update.sh; do
    cp "$asset" "$out_dir/$asset"
    chmod 755 "$out_dir/$asset"
done
(cd "$out_dir" && sha256sum "$root.tar.gz" bootstrap.sh \
    install.sh update.sh > SHA256SUMS)

echo "Built $out_dir/$root.tar.gz, bootstrap.sh, install.sh, update.sh"
cat "$out_dir/SHA256SUMS"
