#!/usr/bin/env bash
# Dev-channel and slug-derivation bootstrap tests, sourced by tests/bootstrap-tests.sh
# (split out for the code guard, warn 250 / fail 400).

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

