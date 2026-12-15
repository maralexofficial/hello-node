#!/usr/bin/env bash
# shellcheck disable=SC2016  # grep patterns match literal $vars in the scripts
# Release-channel bootstrap tests (0.5.0): stable resolution via
# the GitHub API (mocked curl), SHA256SUMS verification before
# extraction, fail-closed cases, --version pin, --channel dev
# warning, selection args consumed (no recursion), safe
# extraction, payload scripts refuse to download.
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
check "bootstrap: dev channel is main archive" \
    grep -Fq 'archive/refs/heads/main.tar.gz' bootstrap.sh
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
    */archive/refs/heads/main.tar.gz) src="$FAKE_DEV_TARBALL" ;;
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
# Dev tarball: main-archive shape (hello-node-main/ root).
mkdir -p "$TMP/devpkg"
tar --exclude=./screenshots --exclude=./dist --exclude=./release-0.4.3 \
    --exclude=./release-0.4.4 --exclude=./.github -cf - . \
    | tar -xf - -C "$TMP/devpkg" --transform 's,^\./,hello-node-main/,'
tar -czf "$TMP/dev.tar.gz" -C "$TMP/devpkg" hello-node-main
export FAKE_DEV_TARBALL="$TMP/dev.tar.gz"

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
check "stable install: motd entry" \
    test -x "$DESTDIR/etc/update-motd.d/50-hello-node"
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

# --- Fail closed: API failure, no main fallback -------------------------------
: > "$FAKE_CURL_LOG"
export DESTDIR="$TMP/root-apifail"
out="$(FAKE_FAIL_API=1 run_bootstrap install --yes 2>&1)"; rc=$?
check "api failure: non-zero exit" test "$rc" -ne 0
check "api failure: fail-closed message" \
    contains "$out" "Refusing to fall back to main"
check "api failure: nothing installed" test ! -e "$DESTDIR"
check "api failure: main never fetched" \
    bash -c "! grep -q 'refs/heads/main' '$FAKE_CURL_LOG'"
unset DESTDIR

# --- Fail closed: missing assets ----------------------------------------------
make_json "v$VERSION" 0 "$TMP/release-noassets.json"
export DESTDIR="$TMP/root-noassets"
out="$(FAKE_RELEASE_JSON="$TMP/release-noassets.json" \
    run_bootstrap install --yes 2>&1)"; rc=$?
check "missing assets: non-zero exit" test "$rc" -ne 0
check "missing assets: unverified refused" \
    contains "$out" "Refusing to install an unverified payload"
check "missing assets: nothing installed" test ! -e "$DESTDIR"
unset DESTDIR

# --- Fail closed: checksum mismatch -------------------------------------------
printf '%064d  hello-node-%s.tar.gz\n' 0 "$VERSION" > "$TMP/SHA256SUMS.bad"
export DESTDIR="$TMP/root-badsum"
out="$(FAKE_SUMS="$TMP/SHA256SUMS.bad" run_bootstrap install --yes 2>&1)"; rc=$?
check "checksum mismatch: non-zero exit" test "$rc" -ne 0
check "checksum mismatch: clear error" contains "$out" "SHA-256 mismatch"
check "checksum mismatch: nothing installed" test ! -e "$DESTDIR"
unset DESTDIR

# --- Fail closed: payload VERSION does not match tag --------------------------
mkdir -p "$TMP/mismatch/hello-node-$VERSION/scripts"
printf '0.0.1\n' > "$TMP/mismatch/hello-node-$VERSION/VERSION"
printf '#!/usr/bin/env bash\n' > "$TMP/mismatch/hello-node-$VERSION/install.sh"
printf '# dummy\n' > "$TMP/mismatch/hello-node-$VERSION/scripts/install-common.sh"
tar -czf "$TMP/mismatch.tar.gz" -C "$TMP/mismatch" "hello-node-$VERSION"
( cd "$TMP" && sha256sum mismatch.tar.gz \
    | sed "s|mismatch.tar.gz|hello-node-$VERSION.tar.gz|" > SHA256SUMS.mismatch )
export DESTDIR="$TMP/root-mismatch"
out="$(FAKE_TARBALL="$TMP/mismatch.tar.gz" FAKE_SUMS="$TMP/SHA256SUMS.mismatch" \
    run_bootstrap install --yes 2>&1)"; rc=$?
check "version mismatch: non-zero exit" test "$rc" -ne 0
check "version mismatch: clear error" \
    contains "$out" "contains VERSION 0.0.1"
check "version mismatch: nothing installed" test ! -e "$DESTDIR"
unset DESTDIR

# --- Selection consumed, no recursion -----------------------------------------
# Payload that reports its environment and arguments.
mkdir -p "$TMP/echo/hello-node-$VERSION/scripts"
printf '%s\n' "$VERSION" > "$TMP/echo/hello-node-$VERSION/VERSION"
printf '# dummy\n' > "$TMP/echo/hello-node-$VERSION/scripts/install-common.sh"
cat > "$TMP/echo/hello-node-$VERSION/install.sh" <<'EOF'
#!/usr/bin/env bash
printf 'channel=[%s] version=[%s] args=[%s]\n' \
    "${HELLO_NODE_CHANNEL:-}" "${HELLO_NODE_VERSION:-}" "$*"
EOF
tar -czf "$TMP/echo.tar.gz" -C "$TMP/echo" "hello-node-$VERSION"
( cd "$TMP" && sha256sum echo.tar.gz \
    | sed "s|echo.tar.gz|hello-node-$VERSION.tar.gz|" > SHA256SUMS.echo )
out="$(DESTDIR="$TMP/root-echo" HELLO_NODE_CHANNEL=stable \
    FAKE_TARBALL="$TMP/echo.tar.gz" FAKE_SUMS="$TMP/SHA256SUMS.echo" \
    run_bootstrap install --yes 2>&1)"; rc=$?
check "no recursion: exit 0" test "$rc" -eq 0
check "no recursion: selection env stripped, --yes forwarded" \
    contains "$out" "channel=[] version=[] args=[--yes]"

# --- Dev channel: warning, unverified, installs -------------------------------
: > "$FAKE_CURL_LOG"
export DESTDIR="$TMP/root-dev"
out="$(run_bootstrap install --channel dev --yes 2>&1)"; rc=$?
check "dev install: exit 0" test "$rc" -eq 0
check "dev install: unverified warning" \
    contains "$out" "Dev channel: downloading the main branch, unverified"
check "dev install: motd entry" \
    test -x "$DESTDIR/etc/update-motd.d/50-hello-node"
check "dev install: main archive fetched" \
    grep -q 'refs/heads/main' "$FAKE_CURL_LOG"
check "dev install: no SHA256SUMS fetched" \
    bash -c "! grep -q 'SHA256SUMS' '$FAKE_CURL_LOG'"
unset DESTDIR

# --- Unsafe tarball entries rejected (dev path, safe extraction) --------------
python3 - "$TMP" <<'PYEOF'
import io, sys, tarfile
tmp = sys.argv[1]
def make(name, entries):
    with tarfile.open(f"{tmp}/{name}", "w:gz") as tar:
        for arcname, data, link in entries:
            info = tarfile.TarInfo(arcname)
            if link is not None:
                info.type = tarfile.SYMTYPE
                info.linkname = link
                tar.addfile(info)
            else:
                info.size = len(data)
                tar.addfile(info, io.BytesIO(data))
base = [("hello-node-main/install.sh", b"#!/usr/bin/env bash\n", None),
        ("hello-node-main/VERSION", b"0.5.0\n", None),
        ("hello-node-main/scripts/install-common.sh", b"# dummy\n", None)]
make("evil-dotdot.tar.gz", base + [("../evil", b"pwned\n", None)])
make("evil-absolute.tar.gz", base + [("/tmp/evil-absolute", b"pwned\n", None)])
make("evil-symlink.tar.gz", base + [("hello-node-main/link", b"", "/etc")])
PYEOF
for evil in evil-dotdot evil-absolute evil-symlink; do
    export DESTDIR="$TMP/root-$evil"
    out="$(FAKE_DEV_TARBALL="$TMP/$evil.tar.gz" \
        run_bootstrap install --channel dev --yes 2>&1)"; rc=$?
    check "$evil: non-zero exit" test "$rc" -ne 0
    check "$evil: nothing installed" test ! -e "$DESTDIR"
    unset DESTDIR
done
check "evil-dotdot: no file escaped the temp dir" test ! -e "$TMP/evil"
check "evil-absolute: no file written to absolute path" \
    test ! -e /tmp/evil-absolute

# --- Repository slug derivation (clone origin / env / default) ---------------
# Dev channel is used so the fetched archive URL shows the slug.
make_clone() { # make_clone <dir> <origin-url>
    mkdir -p "$1/sub"
    git -C "$1" init -q
    git -C "$1" remote add origin "$2"
}
run_bootstrap_in() { # run_bootstrap_in <dir> [args...]
    local dir="$1"; shift
    ( cd "$dir" && PATH="$TMP/bin:$PATH" bash "$REPO/bootstrap.sh" "$@" )
}
slug_case() { # slug_case <name> <dir> <expected-slug> [env...]
    local name="$1" dir="$2" expected="$3"; shift 3
    : > "$FAKE_CURL_LOG"
    out="$(env DESTDIR="$TMP/root-slug-$name" "$@" \
        bash -c 'cd "$1" && shift && PATH="'"$TMP"'/bin:$PATH" bash "$@"' \
        _ "$dir" "$REPO/bootstrap.sh" install --channel dev --yes 2>&1)"; rc=$?
    check "slug $name: exit 0" test "$rc" -eq 0
    check "slug $name: archive from $expected" \
        grep -q "https://github.com/$expected/archive/refs/heads/main.tar.gz" \
        "$FAKE_CURL_LOG"
}
make_clone "$TMP/clone-https" "https://github.com/somefork/hello-node.git"
slug_case https "$TMP/clone-https" "somefork/hello-node"
make_clone "$TMP/clone-ssh" "git@github.com:otherfork/hello-node.git"
slug_case ssh "$TMP/clone-ssh/sub" "otherfork/hello-node"
make_clone "$TMP/clone-alias" "git@github-work:aliasfork/hello-node"
slug_case alias "$TMP/clone-alias" "aliasfork/hello-node"
slug_case env-wins "$TMP/clone-https" "envfork/hello-node" \
    HELLO_NODE_REPOSITORY="envfork/hello-node"
slug_case no-clone "$TMP/empty" "maralexofficial/hello-node"
make_clone "$TMP/clone-garbage" "https://example.invalid/not/a/repo"
slug_case garbage "$TMP/clone-garbage" "maralexofficial/hello-node"
out="$(DESTDIR="$TMP/root-slug-badenv" HELLO_NODE_REPOSITORY="not a slug" \
    run_bootstrap install --channel dev --yes 2>&1)"; rc=$?
check "slug bad env: refused" test "$rc" -ne 0
check "slug bad env: clear error" contains "$out" "Invalid HELLO_NODE_REPOSITORY"
check "slug bad env: nothing installed" test ! -e "$TMP/root-slug-badenv"

# --- Piped payload refuses and points at the bootstrap ------------------------
out="$(cd "$TMP/empty" && DESTDIR="$TMP/root-piped" bash -s -- --yes \
    < "$REPO/install.sh" 2>&1)"; rc=$?
check "piped payload: non-zero exit" test "$rc" -ne 0
check "piped payload: points at bootstrap" \
    contains "$out" "releases/latest/download/bootstrap.sh"
check "piped payload: nothing installed" test ! -e "$TMP/root-piped"

printf '\nbootstrap: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
