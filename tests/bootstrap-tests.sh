#!/usr/bin/env bash
# shellcheck disable=SC2016  # grep patterns match literal $vars in the scripts
# Release-channel bootstrap tests (0.5.0): stable resolution via
# the GitHub API (mocked curl), SHA256SUMS verification before
# extraction, fail-closed cases, --version pin, --channel dev
# from a local clone only (pull through origin, no archive
# download; without a clone it fails closed), selection args
# consumed (no recursion), safe extraction, payload scripts
# refuse to download.
# Usage: bash tests/bootstrap-tests.sh
set -u
cd "$(cd "$(dirname "$0")/.." && pwd)" || exit 2

PASS=0 FAIL=0
ok()   { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }
check() { # check <name> <condition...>
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }

REPO="$(pwd)"
VERSION="$(tr -d '[:space:]' < VERSION)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/empty" "$TMP/bin"

# --- Static shape ------------------------------------------------------------
check "bootstrap: exists and is bash" head -1 bootstrap.sh
check "bootstrap: stable is the default channel" \
    grep -Fq 'CHANNEL="${CHANNEL:-stable}"' bootstrap.sh
check "bootstrap: resolves latest via GitHub API" \
    grep -Fq 'releases/latest' bootstrap.sh
check "bootstrap: pin resolves via tags API" \
    grep -Fq 'releases/tags/v$VERSION_PIN' bootstrap.sh
check "bootstrap: dev channel pulls clone origin" \
    grep -Fq 'pull --ff-only origin main' bootstrap.sh
check "bootstrap: no unauthenticated main archive" \
    bash -c '! grep -q "archive/refs/heads" bootstrap.sh'
check "bootstrap: dev without clone fails closed" \
    grep -Fq 'Dev channel needs a local git clone' bootstrap.sh
check "bootstrap: safe extraction flags" \
    grep -Fq 'tar --no-same-owner --no-same-permissions' bootstrap.sh
verify_line="$(grep -n 'actual_sha="$(sha256sum' bootstrap.sh | cut -d: -f1)"
extract_line="$(grep -n -- '--no-same-owner' bootstrap.sh | cut -d: -f1)"
check "bootstrap: checksum verified before extraction" \
    test "$verify_line" -lt "$extract_line"
check "payload: no pinned-commit bootstrap left" \
    bash -c '! grep -q "HELLO_NODE_REF\|HELLO_NODE_TARBALL" install.sh update.sh'
check "payload: install.sh/update.sh download nothing" \
    bash -c '! grep -qE "curl|wget" install.sh update.sh || grep -q "releases/latest/download/bootstrap.sh" install.sh'
check "payload: no download commands" \
    bash -c '! grep -qE "archive/|curl .* -o |wget " install.sh update.sh'

# --- Build real release artifacts from this tree -----------------------------
bash scripts/build-release.sh "v$VERSION" "$TMP/dist" >/dev/null
check "build-release: tarball emitted" \
    test -f "$TMP/dist/hello-node-$VERSION.tar.gz"
check "build-release: bootstrap.sh asset emitted" \
    test -f "$TMP/dist/bootstrap.sh"
check "build-release: install.sh asset emitted" \
    test -f "$TMP/dist/install.sh"
check "build-release: update.sh asset emitted" \
    test -f "$TMP/dist/update.sh"
check "build-release: SHA256SUMS covers tarball" \
    grep -q "hello-node-$VERSION.tar.gz" "$TMP/dist/SHA256SUMS"
check "build-release: SHA256SUMS covers bootstrap.sh" \
    grep -q "bootstrap.sh" "$TMP/dist/SHA256SUMS"
check "build-release: SHA256SUMS covers install.sh" \
    grep -q "install.sh" "$TMP/dist/SHA256SUMS"
check "build-release: SHA256SUMS covers update.sh" \
    grep -q "update.sh" "$TMP/dist/SHA256SUMS"
check "build-release: checksums verify" \
    bash -c "cd '$TMP/dist' && sha256sum -c SHA256SUMS"
check "build-release: tarball contains bootstrap.sh" \
    bash -c "tar -tzf '$TMP/dist/hello-node-$VERSION.tar.gz' | grep -qx 'hello-node-$VERSION/bootstrap.sh'"

# --- Fake curl: mock GitHub API + asset downloads ----------------------------
cat > "$TMP/bin/curl" <<'FAKEEOF'
#!/usr/bin/env bash
# Mock curl for bootstrap tests: serves files from env vars,
# logs every URL to $FAKE_CURL_LOG.
dest="" url=""
while [ $# -gt 0 ]; do
    case "$1" in
        -o) dest="$2"; shift 2 ;;
        -H) shift 2 ;;
        --retry|--connect-timeout) shift 2 ;;
        http://*|https://*) url="$1"; shift ;;
        *) shift ;;
    esac
done
printf '%s\n' "$url" >> "$FAKE_CURL_LOG"
src=""
case "$url" in
    */releases/latest|*/releases/tags/*)
        [ "${FAKE_FAIL_API:-0}" = "1" ] && exit 22
        src="$FAKE_RELEASE_JSON" ;;
    */SHA256SUMS) src="$FAKE_SUMS" ;;
    *.tar.gz) src="$FAKE_TARBALL" ;;
esac
[ -n "$src" ] && [ -f "$src" ] || exit 22
cp "$src" "$dest"
FAKEEOF
chmod +x "$TMP/bin/curl"

make_json() { # make_json <tag> <with-assets:1|0> <dest>
    if [ "$2" = "1" ]; then
        cat > "$3" <<EOF
{"tag_name": "$1", "assets": [
 {"name": "hello-node-${1#v}.tar.gz", "browser_download_url": "https://github.com/maralexofficial/hello-node/releases/download/$1/hello-node-${1#v}.tar.gz"},
 {"name": "SHA256SUMS", "browser_download_url": "https://github.com/maralexofficial/hello-node/releases/download/$1/SHA256SUMS"},
 {"name": "bootstrap.sh", "browser_download_url": "https://github.com/maralexofficial/hello-node/releases/download/$1/bootstrap.sh"}
]}
EOF
    else
        printf '{"tag_name": "%s", "assets": []}\n' "$1" > "$3"
    fi
}
make_json "v$VERSION" 1 "$TMP/release.json"

export FAKE_CURL_LOG="$TMP/curl.log"
export FAKE_RELEASE_JSON="$TMP/release.json"
export FAKE_TARBALL="$TMP/dist/hello-node-$VERSION.tar.gz"
export FAKE_SUMS="$TMP/dist/SHA256SUMS"
# Standalone bootstrap copy outside any clone: the dev channel
# must refuse with it (in CI the checkout itself is a clone, so
# running the in-tree bootstrap.sh would find that clone).
mkdir -p "$TMP/standalone"
cp bootstrap.sh "$TMP/standalone/bootstrap.sh"

run_bootstrap() { # run_bootstrap [args...] (env passes through)
    ( cd "$TMP/empty" && PATH="$TMP/bin:$PATH" bash "$REPO/bootstrap.sh" "$@" )
}

# --- Argument validation ------------------------------------------------------
out="$(run_bootstrap --help 2>&1)"; rc=$?
check "help: exit 0" test "$rc" -eq 0
check "help: documents channels" contains "$out" "--channel dev"
out="$(run_bootstrap 2>&1)"; rc=$?
check "no mode: non-zero exit" test "$rc" -ne 0
out="$(run_bootstrap frobnicate 2>&1)"; rc=$?
check "bad mode: non-zero exit" test "$rc" -ne 0
out="$(DESTDIR="$TMP/x" run_bootstrap install --channel beta 2>&1)"; rc=$?
check "bad channel: non-zero exit" test "$rc" -ne 0
check "bad channel: clear error" contains "$out" "Invalid channel"
out="$(DESTDIR="$TMP/x" run_bootstrap install --channel dev --version "v$VERSION" 2>&1)"; rc=$?
check "dev+version: refused" test "$rc" -ne 0
check "dev+version: clear error" contains "$out" "cannot be combined"
out="$(DESTDIR="$TMP/x" run_bootstrap install --version banana 2>&1)"; rc=$?
check "bad version: refused" test "$rc" -ne 0
out="$(DESTDIR="$TMP/x" HELLO_NODE_TARBALL_URL="https://example.invalid/x.tgz" \
    run_bootstrap install 2>&1)"; rc=$?
check "legacy override env: refused" test "$rc" -ne 0
check "legacy override env: migration message" \
    contains "$out" "no longer supported"

# --- Stable latest install ----------------------------------------------------
: > "$FAKE_CURL_LOG"
export DESTDIR="$TMP/root-stable"
out="$(run_bootstrap install --channel stable --yes 2>&1)"; rc=$?
check "stable install: exit 0" test "$rc" -eq 0
check "stable install: profile snippet" \
    test -f "$DESTDIR/etc/profile.d/hello-node.sh"
check "stable install: config created" \
    test -f "$DESTDIR/etc/hello-node/config"
check "stable install: installed VERSION matches" \
    cmp -s VERSION "$DESTDIR/usr/lib/hello-node/VERSION"
check "stable install: checksum verification reported" \
    contains "$out" "SHA-256 verified against SHA256SUMS (v$VERSION)"
check "stable install: resolved via latest API" \
    grep -q 'releases/latest' "$FAKE_CURL_LOG"
check "stable install: no main archive fetched" \
    bash -c "! grep -q 'refs/heads/main' '$FAKE_CURL_LOG'"

# --- Pinned update via env, config preserved ----------------------------------
printf 'SERVER_ROLE="Pinned"\n' >> "$DESTDIR/etc/hello-node/config"
: > "$FAKE_CURL_LOG"
out="$(HELLO_NODE_VERSION="$VERSION" run_bootstrap update --yes 2>&1)"; rc=$?
check "pinned update: exit 0" test "$rc" -eq 0
check "pinned update: resolved via tags API" \
    grep -q "releases/tags/v$VERSION" "$FAKE_CURL_LOG"
check "pinned update: config preserved" \
    grep -q Pinned "$DESTDIR/etc/hello-node/config"
backup_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
    -type d -name 'update-*' 2>/dev/null | head -n 1)"
check "pinned update: backup created" test -n "$backup_dir"
unset DESTDIR

# Fail-closed bootstrap tests live in their own file.
# shellcheck source=tests/bootstrap-failclosed-tests.sh
. tests/bootstrap-failclosed-tests.sh
# Dev-channel and slug-derivation bootstrap tests live in their own file.
# shellcheck source=tests/bootstrap-dev-tests.sh
. tests/bootstrap-dev-tests.sh
# --- Piped payload refuses and points at the bootstrap ------------------------
out="$(cd "$TMP/empty" && DESTDIR="$TMP/root-piped" bash -s -- --yes \
    < "$REPO/install.sh" 2>&1)"; rc=$?
check "piped payload: non-zero exit" test "$rc" -ne 0
check "piped payload: points at bootstrap" \
    contains "$out" "releases/latest/download/bootstrap.sh"
check "piped payload: nothing installed" test ! -e "$TMP/root-piped"

printf '\nbootstrap: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
