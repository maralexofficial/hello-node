#!/usr/bin/env bash
# Fail-closed bootstrap tests, sourced by tests/bootstrap-tests.sh
# (split out for the code guard, warn 250 / fail 400).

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

