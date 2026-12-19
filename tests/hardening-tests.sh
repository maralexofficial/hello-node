#!/usr/bin/env bash
# Root-write hardening tests (audit H-03, M-05, M-06, M-07),
# sourced by run-tests.sh. Uses $TMP, ok/bad/check from the runner.
# shellcheck disable=SC2154

mode_of() { stat -c %a "$1"; }

# --- Explicit modes on install (M-05) ---------------------------------------
export DESTDIR="$TMP/hard1"
bash install.sh --yes >/dev/null 2>&1
check "modes: etc dir 755" test "$(mode_of "$DESTDIR/etc/hello-node")" = "755"
check "modes: backups dir 700" \
    test "$(mode_of "$DESTDIR/etc/hello-node/backups")" = "700"
check "modes: cache dir 755" \
    test "$(mode_of "$DESTDIR/var/cache/hello-node")" = "755"
check "modes: config 644" \
    test "$(mode_of "$DESTDIR/etc/hello-node/config")" = "644"
check "modes: library file 644" \
    test "$(mode_of "$DESTDIR/usr/lib/hello-node/lib/config.sh")" = "644"
check "modes: paths library installed" \
    test -f "$DESTDIR/usr/lib/hello-node/lib/paths.sh"
check "modes: binary 755" \
    test "$(mode_of "$DESTDIR/usr/lib/hello-node/hello-node")" = "755"
check "modes: systemd unit 644" \
    test "$(mode_of "$DESTDIR/etc/systemd/system/hello-node-collect.service")" = "644"
check "modes: marker 644 with valid content" \
    bash -c "test \"\$(stat -c %a '$DESTDIR/etc/hello-node/.hello-node-owned')\" = 644 && grep -qx hello-node '$DESTDIR/etc/hello-node/.hello-node-owned'"
unset DESTDIR

# --- Symlinked cache/banner paths are refused, targets untouched (H-03) -----
mkdir -p "$TMP/victim"
printf 'victim\n' > "$TMP/victim/status"
mkdir -p "$TMP/linkcache"
ln -s "$TMP/victim/status" "$TMP/linkcache/status"
HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_CACHE="$TMP/linkcache/status" \
    bash src/hello-node-collect >/dev/null 2>&1
check "symlink: status cache target untouched" \
    grep -qx victim "$TMP/victim/status"
check "symlink: status cache link kept" test -L "$TMP/linkcache/status"

printf 'victim2\n' > "$TMP/victim/fingerprint"
ln -s "$TMP/victim/fingerprint" "$TMP/banner.fingerprint"
cat > "$TMP/figconfig" <<'EOF'
HEADER_TEXT="MARALEX"
HEADER_FONT="slant"
EOF
PATH="$TMP/bin:$PATH" HELLO_NODE_CONFIG="$TMP/figconfig" \
    HELLO_NODE_CACHE="$TMP/status" HELLO_NODE_BANNER_CACHE="$TMP/banner" \
    bash src/hello-node-collect >/dev/null 2>&1
check "symlink: fingerprint target untouched" \
    grep -qx victim2 "$TMP/victim/fingerprint"
rm -f "$TMP/banner.fingerprint"

# Symlinked cache directory: collector must not write into the target.
mkdir -p "$TMP/realcache"
ln -s "$TMP/realcache" "$TMP/cachelink"
HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_CACHE="$TMP/cachelink/status" \
    bash src/hello-node-collect >/dev/null 2>&1
check "symlink: cache dir target gets no status file" \
    test ! -e "$TMP/realcache/status"

# --- Foreign files are backed up on install, marker verified (M-07) ----------
export DESTDIR="$TMP/hard2"
mkdir -p "$DESTDIR/usr/bin" "$DESTDIR/etc/update-motd.d" \
    "$DESTDIR/etc/profile.d" "$DESTDIR/etc/systemd/system" \
    "$DESTDIR/etc/hello-node"
printf 'foreign-binary\n' > "$DESTDIR/usr/bin/hello-node"
printf 'foreign-motd\n' > "$DESTDIR/etc/update-motd.d/50-hello-node"
printf 'foreign-profile\n' > "$DESTDIR/etc/profile.d/hello-node.sh"
printf 'foreign-unit\n' > "$DESTDIR/etc/systemd/system/hello-node-collect.service"
printf 'not-hello-node\n' > "$DESTDIR/etc/hello-node/.hello-node-owned"
out="$(bash install.sh --yes 2>/dev/null)"
case "$out" in *"Pre-existing files backed up to "*"foreign-"*)
    ok "foreign: install backs up pre-existing files" ;;
    *) bad "foreign: install backs up pre-existing files" ;; esac
foreign_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
    -type d -name 'foreign-*' | head -n 1)"
check "foreign: backup dir mode 700" \
    test "$(mode_of "$foreign_dir")" = "700"
check "foreign: binary content preserved in backup" \
    grep -rq 'foreign-binary' "$foreign_dir"
check "foreign: motd content preserved in backup" \
    grep -rq 'foreign-motd' "$foreign_dir"
check "foreign: profile content preserved in backup" \
    grep -rq 'foreign-profile' "$foreign_dir"
check "foreign: profile snippet replaced by ours" \
    grep -q 'HELLO_NODE_PROFILE_RENDERED' \
    "$DESTDIR/etc/profile.d/hello-node.sh"
check "foreign: invalid marker preserved in backup" \
    grep -rq 'not-hello-node' "$foreign_dir"
check "foreign: installed marker now valid" \
    grep -qx hello-node "$DESTDIR/etc/hello-node/.hello-node-owned"
unset DESTDIR

# Invalid marker: update and uninstall refuse.
export DESTDIR="$TMP/hard3"
bash install.sh --yes >/dev/null 2>&1
printf 'tampered\n' > "$DESTDIR/etc/hello-node/.hello-node-owned"
if bash update.sh --yes >/dev/null 2>&1; then
    bad "marker: update refuses invalid marker"
else
    ok "marker: update refuses invalid marker"
fi
if printf 'REMOVE\n' | bash uninstall.sh --yes >/dev/null 2>&1; then
    bad "marker: uninstall refuses invalid marker"
else
    ok "marker: uninstall refuses invalid marker"
fi
check "marker: files kept after refused uninstall" \
    test -e "$DESTDIR/etc/profile.d/hello-node.sh"
unset DESTDIR

# --- Restore keeps changed MOTD content (M-07) --------------------------------
export DESTDIR="$TMP/hard4"
seed_leftovers "$DESTDIR"
bash install.sh --yes >/dev/null 2>&1
printf 'Admin changed this meanwhile\n' > "$DESTDIR/etc/motd"
out="$(printf 'REMOVE\n' | bash uninstall.sh --yes 2>/dev/null)"
check "restore: changed /etc/motd kept" \
    grep -q 'Admin changed this meanwhile' "$DESTDIR/etc/motd"
case "$out" in *"changed since backup"*)
    ok "restore: changed content reported" ;;
    *) bad "restore: changed content reported" ;; esac
check "restore: backup retained when skipped" \
    test -n "$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 \
        -maxdepth 1 -type d -name 'motd-cleanup-*' 2>/dev/null)"
check "restore: unchanged motd.static still restored" \
    grep -q 'Debian warranty text' "$DESTDIR/etc/motd.static"
unset DESTDIR

# --- Backup pruning keeps newest 5 per type (M-05) ----------------------------
export DESTDIR="$TMP/hard5"
bash install.sh --yes >/dev/null 2>&1
for i in 1 2 3 4 5 6 7; do
    mkdir -p "$DESTDIR/etc/hello-node/backups/update-2026010$i-000000"
done
bash update.sh --yes >/dev/null 2>&1
check "prune: update backups capped at 5" \
    test "$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
        -type d -name 'update-*' | grep -c .)" = "5"
check "prune: oldest update backups removed" \
    test ! -e "$DESTDIR/etc/hello-node/backups/update-20260101-000000"
for i in 1 2 3 4 5 6; do
    mkdir -p "$DESTDIR/etc/hello-node/backups/motd-cleanup-2026010$i-000000"
    printf 'motd\n' > \
        "$DESTDIR/etc/hello-node/backups/motd-cleanup-2026010$i-000000/manifest"
done
printf 'Debian standard MOTD\n' > "$DESTDIR/etc/motd"
bash update.sh --yes >/dev/null 2>&1
check "prune: motd-cleanup backups capped at 5" \
    test "$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
        -type d -name 'motd-cleanup-*' | grep -c .)" = "5"
unset DESTDIR

# --- Collector unit sandboxing (M-06) ------------------------------------------
for directive in 'NoNewPrivileges=true' 'ProtectSystem=strict' \
        'PrivateTmp=true' 'ProtectHome=read-only' \
        'ReadWritePaths=/var/cache/hello-node' \
        'CapabilityBoundingSet=CAP_DAC_OVERRIDE'; do
    check "unit sandbox: $directive" \
        grep -qF "$directive" systemd/hello-node-collect.service
done
