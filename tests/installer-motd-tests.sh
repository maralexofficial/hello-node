#!/usr/bin/env bash
# System MOTD cleanup tests, sourced by tests/installer-tests.sh
# (split out for the code guard, warn 250 / fail 400).

# --- System MOTD cleanup: detection, consent, backup, restore -----------------
seed_leftovers() { # seed_leftovers <destdir>
    mkdir -p "$1/etc/update-motd.d"
    printf '#!/bin/sh\nuname -a\n' > "$1/etc/update-motd.d/10-uname"
    chmod 755 "$1/etc/update-motd.d/10-uname"
    printf '#!/bin/sh\nexit 0\n' > "$1/etc/update-motd.d/92-unattended-upgrades"
    chmod 755 "$1/etc/update-motd.d/92-unattended-upgrades"
    printf 'Debian standard MOTD\n' > "$1/etc/motd"
    printf 'Debian warranty text\n' > "$1/etc/motd.static"
}

# No TTY + no --yes: leftovers noted, nothing touched.
export DESTDIR="$TMP/root5"
seed_leftovers "$DESTDIR"
out="$(bash install.sh 2>/dev/null)"
case "$out" in *"existing MOTD entries found (10-uname, /etc/motd, /etc/motd.static)"*)
    ok "cleanup: leftovers detected and noted" ;;
    *) bad "cleanup: leftovers detected and noted" ;; esac
check "cleanup: 10-uname untouched without consent" \
    test -e "$DESTDIR/etc/update-motd.d/10-uname"
check "cleanup: /etc/motd untouched without consent" \
    grep -q 'Debian standard MOTD' "$DESTDIR/etc/motd"
check "cleanup: motd.static untouched without consent" \
    grep -q 'Debian warranty text' "$DESTDIR/etc/motd.static"

# --yes: back up + disable, 92-unattended-upgrades untouched.
out="$(bash install.sh --yes 2>/dev/null)"
case "$out" in *"backed up to "*"motd-cleanup-"*)
    ok "cleanup: --yes prints backup path" ;;
    *) bad "cleanup: --yes prints backup path" ;; esac
check "cleanup: 10-uname disabled" \
    test ! -e "$DESTDIR/etc/update-motd.d/10-uname"
check "cleanup: /etc/motd emptied but kept" \
    test -f "$DESTDIR/etc/motd" -a ! -s "$DESTDIR/etc/motd"
check "cleanup: motd.static emptied but kept" \
    test -f "$DESTDIR/etc/motd.static" -a ! -s "$DESTDIR/etc/motd.static"
check "cleanup: 92-unattended-upgrades untouched" \
    test -x "$DESTDIR/etc/update-motd.d/92-unattended-upgrades"
cleanup_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
    -type d -name 'motd-cleanup-*' | head -n 1)"
check "cleanup: backup dir created" test -n "$cleanup_dir"
check "cleanup: backup holds 10-uname" test -x "$cleanup_dir/10-uname"
check "cleanup: backup holds motd content" \
    grep -q 'Debian standard MOTD' "$cleanup_dir/motd"
check "cleanup: manifest records both" \
    grep -qx '10-uname' "$cleanup_dir/manifest"
check "cleanup: manifest records motd" grep -qx 'motd' "$cleanup_dir/manifest"
check "cleanup: backup holds motd.static content" \
    grep -q 'Debian warranty text' "$cleanup_dir/motd.static"
check "cleanup: manifest records motd.static" \
    grep -qx 'motd.static' "$cleanup_dir/manifest"

# Leftovers reappear: update --yes cleans them again (second backup).
printf '#!/bin/sh\nuname -a\n' > "$DESTDIR/etc/update-motd.d/10-uname"
bash update.sh --yes >/dev/null 2>&1
check "cleanup: update cleans reappeared 10-uname" \
    test ! -e "$DESTDIR/etc/update-motd.d/10-uname"
check "cleanup: second backup created" \
    test "$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
        -type d -name 'motd-cleanup-*' | grep -c .)" = "2"

# Uninstall without TTY/--yes: backup kept and noted.
out="$(printf 'REMOVE\n' | bash uninstall.sh 2>/dev/null)"
case "$out" in *"MOTD backup kept in"*)
    ok "restore: no TTY keeps backup and notes it" ;;
    *) bad "restore: no TTY keeps backup and notes it" ;; esac
check "restore: backup still there" \
    test -d "$cleanup_dir"
unset DESTDIR

# Full cycle: install --yes, uninstall REMOVE --yes restores everything.
export DESTDIR="$TMP/root6"
seed_leftovers "$DESTDIR"
bash install.sh --yes >/dev/null 2>&1
printf 'REMOVE\n' | bash uninstall.sh --yes >/dev/null 2>&1
check "restore: 10-uname back and executable" \
    test -x "$DESTDIR/etc/update-motd.d/10-uname"
check "restore: /etc/motd content back" \
    grep -q 'Debian standard MOTD' "$DESTDIR/etc/motd"
check "restore: motd.static content back" \
    grep -q 'Debian warranty text' "$DESTDIR/etc/motd.static"
check "restore: 92-unattended-upgrades still untouched" \
    test -x "$DESTDIR/etc/update-motd.d/92-unattended-upgrades"
check "restore: backup consumed" \
    test -z "$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 \
        -maxdepth 1 -type d -name 'motd-cleanup-*' 2>/dev/null)"
unset DESTDIR

# Interactive consent via HELLO_NODE_TTY: yes cleans, prompt lists found.
export DESTDIR="$TMP/root7"
seed_leftovers "$DESTDIR"
printf 'y\n' > "$TMP/tty-yes"
HELLO_NODE_TTY="$TMP/tty-yes" bash install.sh >/dev/null 2>&1
check "cleanup: interactive yes cleans" \
    test ! -e "$DESTDIR/etc/update-motd.d/10-uname"
check "cleanup: prompt lists what was found" \
    grep -q 'Found existing MOTD entries (10-uname, /etc/motd, /etc/motd.static)' "$TMP/tty-yes"
unset DESTDIR

# Interactive consent: no keeps everything.
export DESTDIR="$TMP/root8"
seed_leftovers "$DESTDIR"
printf 'n\n' > "$TMP/tty-no"
out="$(HELLO_NODE_TTY="$TMP/tty-no" bash install.sh 2>/dev/null)"
check "cleanup: interactive no keeps 10-uname" \
    test -e "$DESTDIR/etc/update-motd.d/10-uname"
case "$out" in *"Keeping existing MOTD entries"*)
    ok "cleanup: interactive no noted" ;;
    *) bad "cleanup: interactive no noted" ;; esac
unset DESTDIR

# Interactive restore on uninstall.
export DESTDIR="$TMP/root9"
seed_leftovers "$DESTDIR"
bash install.sh --yes >/dev/null 2>&1
printf 'y\n' > "$TMP/tty-restore"
printf 'REMOVE\n' | HELLO_NODE_TTY="$TMP/tty-restore" \
    bash uninstall.sh >/dev/null 2>&1
check "restore: interactive yes restores 10-uname" \
    test -x "$DESTDIR/etc/update-motd.d/10-uname"
check "restore: interactive yes restores motd" \
    grep -q 'Debian standard MOTD' "$DESTDIR/etc/motd"
check "restore: interactive yes restores motd.static" \
    grep -q 'Debian warranty text' "$DESTDIR/etc/motd.static"
unset DESTDIR

# --purge deletes MOTD backups too, restores nothing.
export DESTDIR="$TMP/root10"
seed_leftovers "$DESTDIR"
bash install.sh --yes >/dev/null 2>&1
printf 'REMOVE\n' | bash uninstall.sh --purge >/dev/null 2>&1
check "purge: /etc/hello-node incl. MOTD backups removed" \
    test ! -e "$DESTDIR/etc/hello-node"
check "purge: 10-uname not restored" \
    test ! -e "$DESTDIR/etc/update-motd.d/10-uname"
check "purge: motd.static not restored" \
    test ! -s "$DESTDIR/etc/motd.static"
unset DESTDIR

# Only /etc/motd present: detection and manifest name only that.
export DESTDIR="$TMP/root11"
mkdir -p "$DESTDIR/etc"
printf 'Only motd here\n' > "$DESTDIR/etc/motd"
bash install.sh --yes >/dev/null 2>&1
cleanup_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
    -type d -name 'motd-cleanup-*' | head -n 1)"
check "cleanup: motd-only backup created" test -n "$cleanup_dir"
check "cleanup: motd-only manifest" grep -qx 'motd' "$cleanup_dir/manifest"
if grep -qx '10-uname' "$cleanup_dir/manifest"; then
    bad "cleanup: motd-only manifest has no 10-uname"
else
    ok "cleanup: motd-only manifest has no 10-uname"
fi
unset DESTDIR


# Only /etc/motd.static present: detection, cleanup, restore.
export DESTDIR="$TMP/root12"
mkdir -p "$DESTDIR/etc"
printf 'Only static here\n' > "$DESTDIR/etc/motd.static"
out="$(bash install.sh --yes 2>/dev/null)"
case "$out" in *"backed up to "*"motd-cleanup-"*)
    ok "cleanup: motd.static-only backup printed" ;;
    *) bad "cleanup: motd.static-only backup printed" ;; esac
check "cleanup: motd.static-only emptied but kept" \
    test -f "$DESTDIR/etc/motd.static" -a ! -s "$DESTDIR/etc/motd.static"
cleanup_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
    -type d -name 'motd-cleanup-*' | head -n 1)"
check "cleanup: motd.static-only manifest" \
    grep -qx 'motd.static' "$cleanup_dir/manifest"
check "cleanup: motd.static-only backup content" \
    grep -q 'Only static here' "$cleanup_dir/motd.static"
printf 'REMOVE\n' | bash uninstall.sh --yes >/dev/null 2>&1
check "restore: motd.static-only content back" \
    grep -q 'Only static here' "$DESTDIR/etc/motd.static"
unset DESTDIR


