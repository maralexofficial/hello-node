#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# profile.d login snippet + legacy MOTD entry migration tests,
# sourced by tests/installer-tests.sh.

# --- Migration: legacy pam_motd entry removed, backed up --------------
export DESTDIR="$TMP/root-profile"
mkdir -p "$DESTDIR/etc/update-motd.d" "$DESTDIR/etc/hello-node"
printf '#!/bin/sh\n# hello-node MOTD entry point (installed to /etc/update-motd.d/).\nexec /usr/bin/hello-node\n' \
    > "$DESTDIR/etc/update-motd.d/50-hello-node"
chmod 755 "$DESTDIR/etc/update-motd.d/50-hello-node"
out="$(bash install.sh --yes 2>/dev/null)"
check "profile: snippet installed" \
    test -f "$DESTDIR/etc/profile.d/hello-node.sh"
check "profile: snippet mode 644" \
    test "$(stat -c %a "$DESTDIR/etc/profile.d/hello-node.sh")" = "644"
check "profile: manifest written" \
    grep -q '^sha256=[0-9a-f]\{64\}$' \
    "$DESTDIR/etc/hello-node/backups/profile-snippet.manifest"
check "migration: legacy motd entry gone" \
    test ! -e "$DESTDIR/etc/update-motd.d/50-hello-node"
migration_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 \
    -maxdepth 1 -type d -name 'motd-entry-*' | head -n 1)"
check "migration: backup dir created" test -n "$migration_dir"
check "migration: backup holds entry + manifest" \
    test -f "$migration_dir/50-hello-node"
check "migration: manifest records entry" \
    grep -qx '50-hello-node' "$migration_dir/manifest"
case "$out" in *"Legacy MOTD entry moved to"*)
    ok "migration: reported" ;; *) bad "migration: reported" ;; esac
# Update after migration: no legacy entry, snippet stays, no error.
bash update.sh --yes >/dev/null 2>&1
check "migration: update keeps snippet, no legacy entry" \
    test -f "$DESTDIR/etc/profile.d/hello-node.sh"
check "migration: update does not recreate legacy entry" \
    test ! -e "$DESTDIR/etc/update-motd.d/50-hello-node"
backup_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 \
    -maxdepth 1 -type d -name 'update-*' | head -n 1)"
check "migration: update backup holds profile snippet" \
    test -f "$backup_dir/profile-hello-node.sh"
unset DESTDIR

# --- Foreign legacy entry is left alone, noted -------------------------
export DESTDIR="$TMP/root-profile-foreign"
mkdir -p "$DESTDIR/etc/update-motd.d"
printf '#!/bin/sh\necho foreign\n' \
    > "$DESTDIR/etc/update-motd.d/50-hello-node"
chmod 755 "$DESTDIR/etc/update-motd.d/50-hello-node"
out="$(bash install.sh --yes 2>/dev/null)"
check "migration: foreign legacy entry kept" \
    grep -q 'echo foreign' "$DESTDIR/etc/update-motd.d/50-hello-node"
case "$out" in *"not hello-node's entry"*)
    ok "migration: foreign entry noted" ;;
    *) bad "migration: foreign entry noted" ;; esac
check "migration: foreign entry backed up before install" \
    grep -rq 'echo foreign' "$DESTDIR/etc/hello-node/backups"
unset DESTDIR

# --- Uninstall: snippet removed, modified snippet kept -----------------
export DESTDIR="$TMP/root-profile-uninstall"
bash install.sh --yes >/dev/null 2>&1
printf 'REMOVE\n' | bash uninstall.sh --yes >/dev/null 2>&1
check "uninstall: profile snippet removed" \
    test ! -e "$DESTDIR/etc/profile.d/hello-node.sh"
check "uninstall: snippet manifest removed" \
    test ! -e "$DESTDIR/etc/hello-node/backups/profile-snippet.manifest"
bash install.sh --yes >/dev/null 2>&1
printf '# admin addition\n' >> "$DESTDIR/etc/profile.d/hello-node.sh"
out="$(printf 'REMOVE\n' | bash uninstall.sh --yes 2>/dev/null)"
check "uninstall: modified snippet kept" \
    test -f "$DESTDIR/etc/profile.d/hello-node.sh"
case "$out" in *"was modified; keeping it"*)
    ok "uninstall: modified snippet noted" ;;
    *) bad "uninstall: modified snippet noted" ;; esac
unset DESTDIR

# --- Snippet guards ------------------------------------------------------
# Test copy of the snippet with stub binary + config paths.
mkdir -p "$TMP/profile-stub"
cat > "$TMP/profile-stub/hello-node" <<EOF
#!/bin/sh
printf 'rendered\n' >> "$TMP/profile-stub/renders"
EOF
chmod +x "$TMP/profile-stub/hello-node"
printf '' > "$TMP/profile-stub/config"
sed -e "s|/usr/bin/hello-node|$TMP/profile-stub/hello-node|" \
    -e "s|/etc/hello-node/config|$TMP/profile-stub/config|" \
    profile/hello-node.sh > "$TMP/profile-stub/snippet.sh"

renders() {
    if [ -f "$TMP/profile-stub/renders" ]; then
        wc -l < "$TMP/profile-stub/renders" | tr -d ' '
    else
        printf '0'
    fi
}
# Interactive login shell on a real TTY (pty via script(1)).
run_snippet_tty() {
    HOME="$TMP/profile-stub" timeout 10 script -qec \
        "bash -ic '. $TMP/profile-stub/snippet.sh; . $TMP/profile-stub/snippet.sh'" \
        /dev/null </dev/null >/dev/null 2>&1
}
if command -v script >/dev/null 2>&1; then
    run_snippet_tty
    check "snippet: interactive tty renders once (double source)" \
        test "$(renders)" = "1"
    printf 'RENDER_USER="someone-else"\n' > "$TMP/profile-stub/config"
    run_snippet_tty
    check "snippet: wrong RENDER_USER does not render" \
        test "$(renders)" = "1"
    printf 'RENDER_USER="%s"\n' "$(id -un)" > "$TMP/profile-stub/config"
    run_snippet_tty
    check "snippet: matching RENDER_USER renders" \
        test "$(renders)" = "2"
    printf 'MENU_USER="someone-else"\n' > "$TMP/profile-stub/config"
    run_snippet_tty
    check "snippet: wrong MENU_USER alias does not render" \
        test "$(renders)" = "2"
    printf '' > "$TMP/profile-stub/config"
else
    ok "snippet tty tests skipped (no script(1))"
    ok "snippet tty tests skipped (no script(1))"
    ok "snippet tty tests skipped (no script(1))"
    ok "snippet tty tests skipped (no script(1))"
fi
expected_renders="$(renders)"
# Non-interactive (scp/rsync style): never renders.
bash -c ". $TMP/profile-stub/snippet.sh" >/dev/null 2>&1
check "snippet: non-interactive does not render" \
    test "$(renders)" = "$expected_renders"
# Interactive flag but no TTY on stdin: never renders.
HOME="$TMP/profile-stub" bash -ic ". $TMP/profile-stub/snippet.sh" \
    </dev/null >/dev/null 2>&1
check "snippet: interactive without tty does not render" \
    test "$(renders)" = "$expected_renders"
# Guard variable already set: never renders again.
HELLO_NODE_PROFILE_RENDERED=1 bash -ic \
    ". $TMP/profile-stub/snippet.sh" </dev/null >/dev/null 2>&1
check "snippet: guard variable prevents re-render" \
    test "$(renders)" = "$expected_renders"
