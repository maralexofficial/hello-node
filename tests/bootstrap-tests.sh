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

# --- Dev channel: local clone, pull through origin, local tree ---------------
# Origin repo with this tree, cloned; a later origin commit must
# arrive via the bootstrap's own pull and be what gets installed.
git_test() { git -c user.name=test -c user.email=test@example.invalid "$@"; }
mkdir -p "$TMP/dev-origin"
tar --exclude=./screenshots --exclude=./dist --exclude=./release-0.4.3 \
    --exclude=./release-0.4.4 --exclude=./preview --exclude=./.github \
    -cf - . | tar -xf - -C "$TMP/dev-origin"
git_test -C "$TMP/dev-origin" init -q -b main
git_test -C "$TMP/dev-origin" add -A
git_test -C "$TMP/dev-origin" commit -qm initial
git_test clone -q "$TMP/dev-origin" "$TMP/dev-clone"
printf '# dev-pull-marker-1\n' >> "$TMP/dev-origin/motd/50-hello-node"
git_test -C "$TMP/dev-origin" commit -qam marker-1

: > "$FAKE_CURL_LOG"
export DESTDIR="$TMP/root-dev"
out="$(cd "$TMP/empty" && PATH="$TMP/bin:$PATH" \
    bash "$TMP/dev-clone/bootstrap.sh" install --channel dev --yes 2>&1)"; rc=$?
check "dev clone install: exit 0" test "$rc" -eq 0
check "dev clone install: unverified warning" \
    contains "$out" "Dev channel: unverified development state"
check "dev clone install: pulled through origin" \
    contains "$out" "Updating local clone $TMP/dev-clone through its origin"
check "dev clone install: pulled commit in clone" \
    grep -q dev-pull-marker-1 "$TMP/dev-clone/motd/50-hello-node"
check "dev clone install: installed from pulled tree" \
    grep -q dev-pull-marker-1 "$DESTDIR/etc/update-motd.d/50-hello-node"
check "dev clone install: nothing downloaded" test ! -s "$FAKE_CURL_LOG"
unset DESTDIR

# Piped bootstrap inside a clone subdir finds the clone via cwd.
printf '# dev-pull-marker-2\n' >> "$TMP/dev-origin/motd/50-hello-node"
git_test -C "$TMP/dev-origin" commit -qam marker-2
mkdir -p "$TMP/dev-clone/sub"
export DESTDIR="$TMP/root-dev-piped"
out="$(cd "$TMP/dev-clone/sub" && PATH="$TMP/bin:$PATH" \
    bash -s -- install --channel dev --yes \
    < "$TMP/standalone/bootstrap.sh" 2>&1)"; rc=$?
check "dev piped in clone: exit 0" test "$rc" -eq 0
check "dev piped in clone: installed from pulled tree" \
    grep -q dev-pull-marker-2 "$DESTDIR/etc/update-motd.d/50-hello-node"
check "dev piped in clone: nothing downloaded" test ! -s "$FAKE_CURL_LOG"
unset DESTDIR

# Root bootstrap in a clone owned by another user pulls as that
# owner (their keys, no root-owned files in their .git).
if [ "$(id -u)" -eq 0 ] && command -v runuser >/dev/null 2>&1 \
        && id nobody >/dev/null 2>&1; then
    chmod 755 "$TMP"
    # The local-path origin is owned by the clone owner too, as
    # a real SSH origin would not be a local repository at all.
    chown -R nobody "$TMP/dev-clone" "$TMP/dev-origin"
    printf '# dev-pull-marker-3\n' >> "$TMP/dev-origin/motd/50-hello-node"
    runuser -u nobody -- env HOME="$TMP/dev-origin" \
        git -c user.name=test -c user.email=test@example.invalid \
        -C "$TMP/dev-origin" commit -qam marker-3
    rm -f "$TMP/dev-clone/.git/FETCH_HEAD"
    export DESTDIR="$TMP/root-dev-owner"
    out="$(cd "$TMP/empty" && PATH="$TMP/bin:$PATH" \
        bash "$TMP/dev-clone/bootstrap.sh" install --channel dev --yes 2>&1)"; rc=$?
    check "dev owner pull: exit 0" test "$rc" -eq 0
    check "dev owner pull: installed from pulled tree" \
        grep -q dev-pull-marker-3 "$DESTDIR/etc/update-motd.d/50-hello-node"
    check "dev owner pull: FETCH_HEAD owned by clone owner" \
        test "$(stat -c %U "$TMP/dev-clone/.git/FETCH_HEAD")" = "nobody"
    unset DESTDIR
else
    ok "dev owner pull: skipped (needs root + runuser + nobody)"
fi

# --- Dev channel without a clone: fail closed, clone instructions -------------
: > "$FAKE_CURL_LOG"
export DESTDIR="$TMP/root-dev-noclone"
out="$(cd "$TMP/empty" && PATH="$TMP/bin:$PATH" \
    bash "$TMP/standalone/bootstrap.sh" install --channel dev --yes 2>&1)"; rc=$?
check "dev no clone: non-zero exit" test "$rc" -ne 0
check "dev no clone: clear error" \
    contains "$out" "Dev channel needs a local git clone"
check "dev no clone: clone instructions" \
    contains "$out" "git clone git@github.com:maralexofficial/hello-node.git"
check "dev no clone: bootstrap rerun shown" \
    contains "$out" "sudo bash bootstrap.sh install --channel dev"
check "dev no clone: nothing installed" test ! -e "$DESTDIR"
check "dev no clone: nothing downloaded" test ! -s "$FAKE_CURL_LOG"
unset DESTDIR

# --- Unsafe tarball entries rejected (stable path, safe extraction) -----------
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
    ( cd "$TMP" && sha256sum "$evil.tar.gz" \
        | sed "s|$evil.tar.gz|hello-node-$VERSION.tar.gz|" \
        > "SHA256SUMS.$evil" )
    export DESTDIR="$TMP/root-$evil"
    out="$(FAKE_TARBALL="$TMP/$evil.tar.gz" FAKE_SUMS="$TMP/SHA256SUMS.$evil" \
        run_bootstrap install --yes 2>&1)"; rc=$?
    check "$evil: non-zero exit" test "$rc" -ne 0
    check "$evil: nothing installed" test ! -e "$DESTDIR"
    unset DESTDIR
done
check "evil-dotdot: no file escaped the temp dir" test ! -e "$TMP/evil"
check "evil-absolute: no file written to absolute path" \
    test ! -e /tmp/evil-absolute

# --- Repository slug derivation (clone origin / env / default) ---------------
# Stable channel with mocked curl: the API URL shows the slug.
# The standalone bootstrap copy keeps the checkout's own origin
# (CI) out of the picture; only cwd / env decide.
make_clone() { # make_clone <dir> <origin-url>
    mkdir -p "$1/sub"
    git -C "$1" init -q
    git -C "$1" remote add origin "$2"
}
slug_case() { # slug_case <name> <dir> <expected-slug> [env...]
    local name="$1" dir="$2" expected="$3"; shift 3
    : > "$FAKE_CURL_LOG"
    out="$(env DESTDIR="$TMP/root-slug-$name" "$@" \
        bash -c 'cd "$1" && shift && PATH="'"$TMP"'/bin:$PATH" bash "$@"' \
        _ "$dir" "$TMP/standalone/bootstrap.sh" install --yes 2>&1)"; rc=$?
    check "slug $name: exit 0" test "$rc" -eq 0
    check "slug $name: release resolved from $expected" \
        grep -q "https://api.github.com/repos/$expected/releases/latest" \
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
    run_bootstrap install --yes 2>&1)"; rc=$?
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
