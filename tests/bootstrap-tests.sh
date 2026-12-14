#!/usr/bin/env bash
# shellcheck disable=SC2016  # grep patterns match literal $vars in the scripts
# One-liner bootstrap tests (audit H-01): pinned ref, SHA-256
# verification before extraction, safe extraction, operator override
# rules. Usage: bash tests/bootstrap-tests.sh
# Also invoked from tests/run-tests.sh.
set -u
cd "$(cd "$(dirname "$0")/.." && pwd)" || exit 2

PASS=0 FAIL=0
ok()   { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }
check() { # check <name> <condition...>
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi
}

REPO="$(pwd)"
TMP="$(mktemp -d)"
mkdir -p "$TMP/empty"
trap 'rm -rf "$TMP"' EXIT


# Run a piped one-liner from an empty directory, like curl | sudo bash.
run_piped() { # run_piped <script> [args...]  (env vars pass through)
    local script="$1"; shift
    ( cd "$TMP/empty" && bash -s -- "$@" < "$REPO/$script" )
}

# --- Pin is present, identical in both scripts, and used in the URL --------
pin_install="$(sed -n 's/^HELLO_NODE_REF="\(.*\)"$/\1/p' install.sh)"
pin_update="$(sed -n 's/^HELLO_NODE_REF="\(.*\)"$/\1/p' update.sh)"
sha_install="$(sed -n 's/^HELLO_NODE_TARBALL_SHA256="\(.*\)"$/\1/p' install.sh)"
sha_update="$(sed -n 's/^HELLO_NODE_TARBALL_SHA256="\(.*\)"$/\1/p' update.sh)"
check "bootstrap: pinned ref is a full commit SHA" \
    grep -Eq '^[0-9a-f]{40}$' <<<"$pin_install"
check "bootstrap: same pinned ref in install.sh and update.sh" \
    test "$pin_install" = "$pin_update"
check "bootstrap: pinned SHA-256 is 64 hex chars" \
    grep -Eq '^[0-9a-f]{64}$' <<<"$sha_install"
check "bootstrap: same pinned SHA-256 in install.sh and update.sh" \
    test "$sha_install" = "$sha_update"
check "bootstrap: default URL uses the pinned ref" \
    grep -Fq 'https://github.com/maralexofficial/hello-node/archive/$HELLO_NODE_REF.tar.gz' \
        install.sh
check "bootstrap: default URL uses the pinned ref (update)" \
    grep -Fq 'https://github.com/maralexofficial/hello-node/archive/$HELLO_NODE_REF.tar.gz' \
        update.sh
check "bootstrap: no unpinned main tarball" \
    bash -c '! grep -q "refs/heads/main" install.sh update.sh'
check "bootstrap: HELLO_NODE_REPO_URL override removed" \
    bash -c '! grep -q "HELLO_NODE_REPO_URL" install.sh update.sh'
check "bootstrap: safe extraction flags" \
    grep -Fq 'tar --no-same-owner --no-same-permissions' install.sh
check "bootstrap: safe extraction flags (update)" \
    grep -Fq 'tar --no-same-owner --no-same-permissions' update.sh
# Verification must happen before extraction.
verify_line="$(grep -n 'sha256sum "$hn_tmp/repo.tar.gz"' install.sh | cut -d: -f1)"
extract_line="$(grep -n -- '--no-same-owner' install.sh | cut -d: -f1)"
check "bootstrap: checksum verified before extraction" \
    test "$verify_line" -lt "$extract_line"

# --- Build a local release tarball from this tree ---------------------------
mkdir -p "$TMP/pkg/hello-node-test"
tar --exclude=./screenshots -cf - . | tar -xf - -C "$TMP/pkg/hello-node-test"
tar -czf "$TMP/repo.tar.gz" -C "$TMP/pkg" hello-node-test
repo_sha="$(sha256sum "$TMP/repo.tar.gz" | cut -d' ' -f1)"

# --- One-liner form with file:// tarball + checksum override ----------------
export DESTDIR="$TMP/root1"
out="$(HELLO_NODE_TARBALL_URL="file://$TMP/repo.tar.gz" \
    HELLO_NODE_TARBALL_SHA256_OVERRIDE="$repo_sha" \
    run_piped install.sh --yes 2>&1)"
check "one-liner install: motd entry" \
    test -x "$DESTDIR/etc/update-motd.d/50-hello-node"
check "one-liner install: config created" \
    test -f "$DESTDIR/etc/hello-node/config"
check "one-liner install: ownership marker" \
    test -f "$DESTDIR/etc/hello-node/.hello-node-owned"
check "one-liner install: installed VERSION matches repo" \
    cmp -s VERSION "$DESTDIR/usr/lib/hello-node/VERSION"
case "$out" in *"WARNING: operator override in use"*)
    ok "one-liner install: operator override warning" ;;
    *) bad "one-liner install: operator override warning" ;; esac
case "$out" in *"SHA-256 verified: $repo_sha"*)
    ok "one-liner install: checksum verification reported" ;;
    *) bad "one-liner install: checksum verification reported" ;; esac

printf 'SERVER_ROLE="OneLiner"\n' >> "$DESTDIR/etc/hello-node/config"
HELLO_NODE_TARBALL_URL="file://$TMP/repo.tar.gz" \
    HELLO_NODE_TARBALL_SHA256_OVERRIDE="$repo_sha" \
    run_piped update.sh --yes >/dev/null 2>&1
check "one-liner update preserves config" \
    grep -q OneLiner "$DESTDIR/etc/hello-node/config"
backup_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
    -type d -name 'update-*' 2>/dev/null | head -n 1)"
check "one-liner update creates backup" test -n "$backup_dir"
unset DESTDIR

# --- Checksum mismatch aborts and installs nothing --------------------------
export DESTDIR="$TMP/root2"
out="$(HELLO_NODE_TARBALL_URL="file://$TMP/repo.tar.gz" \
    HELLO_NODE_TARBALL_SHA256_OVERRIDE="$(printf '0%.0s' $(seq 64))" \
    run_piped install.sh --yes 2>&1)"; rc=$?
check "checksum mismatch: non-zero exit" test "$rc" -ne 0
case "$out" in *"SHA-256 mismatch"*"nothing installed"*)
    ok "checksum mismatch: clear error" ;;
    *) bad "checksum mismatch: clear error" ;; esac
check "checksum mismatch: nothing installed" test ! -e "$DESTDIR"
unset DESTDIR

# --- URL override without checksum override aborts --------------------------
export DESTDIR="$TMP/root3"
out="$(HELLO_NODE_TARBALL_URL="file://$TMP/repo.tar.gz" \
    run_piped install.sh --yes 2>&1)"; rc=$?
check "URL override without checksum: non-zero exit" test "$rc" -ne 0
case "$out" in *"only allowed together with HELLO_NODE_TARBALL_SHA256_OVERRIDE"*)
    ok "URL override without checksum: clear error" ;;
    *) bad "URL override without checksum: clear error" ;; esac
check "URL override without checksum: nothing installed" test ! -e "$DESTDIR"
unset DESTDIR

# --- Checksum override without URL override aborts --------------------------
export DESTDIR="$TMP/root4"
out="$(HELLO_NODE_TARBALL_SHA256_OVERRIDE="$repo_sha" \
    run_piped install.sh --yes 2>&1)"; rc=$?
check "checksum override without URL: non-zero exit" test "$rc" -ne 0
check "checksum override without URL: nothing installed" test ! -e "$DESTDIR"
unset DESTDIR

# --- Missing sha256sum aborts -----------------------------------------------
mkdir -p "$TMP/nosha"
ln -sf "$(command -v dirname)" "$TMP/nosha/dirname"
export DESTDIR="$TMP/root5"
out="$(cd "$TMP/empty" && PATH="$TMP/nosha" \
    HELLO_NODE_TARBALL_URL="file://$TMP/repo.tar.gz" \
    HELLO_NODE_TARBALL_SHA256_OVERRIDE="$repo_sha" \
    "$(command -v bash)" -s -- --yes < "$REPO/install.sh" 2>&1)"; rc=$?
check "missing sha256sum: non-zero exit" test "$rc" -ne 0
case "$out" in *"sha256sum is required"*)
    ok "missing sha256sum: clear error" ;;
    *) bad "missing sha256sum: clear error" ;; esac
check "missing sha256sum: nothing installed" test ! -e "$DESTDIR"
unset DESTDIR

# --- Unsafe tarball entries are rejected ------------------------------------
# Craft tarballs with a ../ entry, an absolute entry and a symlink entry.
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
base = [("hello-node-test/install.sh", b"#!/usr/bin/env bash\n", None),
        ("hello-node-test/scripts/install-common.sh", b"# dummy\n", None)]
make("evil-dotdot.tar.gz", base + [("../evil", b"pwned\n", None)])
make("evil-absolute.tar.gz", base + [("/tmp/evil-absolute", b"pwned\n", None)])
make("evil-symlink.tar.gz",
     base + [("hello-node-test/link", b"", "/etc")])
PYEOF

for evil in evil-dotdot evil-absolute evil-symlink; do
    evil_sha="$(sha256sum "$TMP/$evil.tar.gz" | cut -d' ' -f1)"
    export DESTDIR="$TMP/root-$evil"
    out="$(HELLO_NODE_TARBALL_URL="file://$TMP/$evil.tar.gz" \
        HELLO_NODE_TARBALL_SHA256_OVERRIDE="$evil_sha" \
        run_piped install.sh --yes 2>&1)"; rc=$?
    check "$evil: non-zero exit" test "$rc" -ne 0
    check "$evil: nothing installed" test ! -e "$DESTDIR"
    unset DESTDIR
done
check "evil-dotdot: no file escaped the temp dir" test ! -e "$TMP/evil"
check "evil-absolute: no file written to absolute path" \
    test ! -e /tmp/evil-absolute

printf '\nbootstrap: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
