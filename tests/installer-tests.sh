#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Installer/MOTD/SSH-drop-in tests, sourced by tests/run-tests.sh
# (split out for the code guard, audit L-01).

# --- Installer suite in DESTDIR ------------------------------------------------
export DESTDIR="$TMP/root"
bash install.sh >/dev/null 2>&1
check "install: motd entry" test -x "$DESTDIR/etc/update-motd.d/50-hello-node"
check "install: config created" test -f "$DESTDIR/etc/hello-node/config"
check "install: marker" test -f "$DESTDIR/etc/hello-node/.hello-node-owned"
check "install: timer unit" test -f "$DESTDIR/etc/systemd/system/hello-node-collect.timer"
printf 'SERVER_ROLE="KeepMe"\n' >> "$DESTDIR/etc/hello-node/config"
bash update.sh >/dev/null 2>&1
check "update preserves config" grep -q KeepMe "$DESTDIR/etc/hello-node/config"
printf 'nope\n' | bash uninstall.sh >/dev/null 2>&1
check "uninstall aborts without REMOVE" test -e "$DESTDIR/etc/update-motd.d/50-hello-node"
printf 'REMOVE\n' | bash uninstall.sh >/dev/null 2>&1
check "uninstall removes motd" test ! -e "$DESTDIR/etc/update-motd.d/50-hello-node"
check "uninstall keeps config" test -f "$DESTDIR/etc/hello-node/config"
unset DESTDIR


# --- Installer flags: --help and unknown arguments -----------------------------
for script in install.sh update.sh uninstall.sh; do
    out="$(bash "$script" --help 2>/dev/null)"
    case "$out" in *"Usage:"*) ok "$script --help shows usage" ;;
        *) bad "$script --help shows usage" ;; esac
    if bash "$script" --bogus >/dev/null 2>&1; then
        bad "$script rejects unknown argument"
    else
        ok "$script rejects unknown argument"
    fi
done
out="$(bash install.sh --help 2>/dev/null)"
case "$out" in *"--yes"*) ok "install --help documents --yes" ;;
    *) bad "install --help documents --yes" ;; esac
out="$(bash uninstall.sh --help 2>/dev/null)"
case "$out" in *"--purge"*) ok "uninstall --help documents --purge" ;;
    *) bad "uninstall --help documents --purge" ;; esac

# --- Update creates a timestamped backup ---------------------------------------
export DESTDIR="$TMP/root2"
bash install.sh >/dev/null 2>&1
printf 'SERVER_ROLE="BackupMe"\n' >> "$DESTDIR/etc/hello-node/config"
out="$(bash update.sh 2>/dev/null)"
case "$out" in *"Backup of current installation:"*)
    ok "update prints backup path" ;;
    *) bad "update prints backup path" ;; esac
backup_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
    -type d -name 'update-*' | head -n 1)"
check "update backup dir created" test -n "$backup_dir"
check "backup contains previous config" grep -q BackupMe "$backup_dir/config"
check "backup contains installed lib" test -f "$backup_dir/lib/VERSION"
check "backup contains motd entry" test -f "$backup_dir/50-hello-node"
check "backup contains systemd unit" \
    test -f "$backup_dir/systemd/hello-node-collect.timer"
check "update still preserves config" \
    grep -q BackupMe "$DESTDIR/etc/hello-node/config"
unset DESTDIR

# --- --yes consents to figlet install; without it, no apt call -----------------
mkdir -p "$TMP/fakebin"
cat > "$TMP/fakebin/apt-get" <<FAKEEOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$TMP/apt-calls"
FAKEEOF
chmod +x "$TMP/fakebin/apt-get"
# PATH with the tools the installer needs, fake apt-get, but no figlet.
for tool in bash dirname mkdir mktemp chmod mv rm cp ln date grep tail cut \
        basename sha256sum cat sed tr hostname uname find head tar id stat chown; do
    ln -sf "$(command -v "$tool")" "$TMP/fakebin/$tool"
done
export DESTDIR="$TMP/root3"
mkdir -p "$DESTDIR/etc/hello-node"
printf 'HEADER_TEXT="MARALEX"\nHEADER_FONT="slant"\n' \
    > "$DESTDIR/etc/hello-node/config"
out="$(PATH="$TMP/fakebin" bash install.sh 2>/dev/null)"
check "no --yes, no TTY: apt not called" test ! -e "$TMP/apt-calls"
case "$out" in *"falls back to plain text"*)
    ok "no --yes: fallback noted" ;;
    *) bad "no --yes: fallback noted" ;; esac
PATH="$TMP/fakebin" bash install.sh --yes >/dev/null 2>&1
check "--yes installs figlet via apt" grep -q 'install -y figlet' "$TMP/apt-calls"
unset DESTDIR

# --- One-liner bootstrap (pinned + verified, audit H-01) --------------------
# Full bootstrap suite lives in tests/bootstrap-tests.sh.
if bash tests/bootstrap-tests.sh > "$TMP/bootstrap.out" 2>&1; then
    ok "one-liner bootstrap suite"
else
    bad "one-liner bootstrap suite"
fi
cat "$TMP/bootstrap.out"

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


# --- SSH PrintLastLog drop-in ---------------------------------------------------
seed_sshd() { mkdir -p "$1/etc/ssh/sshd_config.d"; }

# No TTY + no --yes: noted, nothing written.
export DESTDIR="$TMP/root13"
seed_sshd "$DESTDIR"
out="$(bash install.sh 2>/dev/null)"
case "$out" in *"keep printing its own last-login line"*)
    ok "sshd drop-in: no consent noted" ;;
    *) bad "sshd drop-in: no consent noted" ;; esac
check "sshd drop-in: not created without consent" \
    test ! -e "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"

# --yes: drop-in + manifest created.
out="$(bash install.sh --yes 2>/dev/null)"
check "sshd drop-in: created with --yes" \
    grep -qx 'PrintLastLog no' "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"
check "sshd drop-in: manifest recorded" \
    grep -qx '60-hello-node.conf' "$DESTDIR/etc/hello-node/backups/sshd-dropin.manifest"
# Idempotent: second --yes run keeps it, no error.
bash update.sh --yes >/dev/null 2>&1
check "sshd drop-in: update keeps it" \
    grep -qx 'PrintLastLog no' "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"

# Uninstall without TTY/--yes: drop-in kept and noted.
out="$(printf 'REMOVE\n' | bash uninstall.sh 2>/dev/null)"
case "$out" in *"SSH drop-in kept"*) ok "sshd drop-in: uninstall no TTY keeps + notes" ;;
    *) bad "sshd drop-in: uninstall no TTY keeps + notes" ;; esac
check "sshd drop-in: still there after uninstall" \
    test -e "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"
unset DESTDIR

# Full cycle: install --yes, uninstall --yes removes drop-in.
export DESTDIR="$TMP/root14"
seed_sshd "$DESTDIR"
bash install.sh --yes >/dev/null 2>&1
printf 'REMOVE\n' | bash uninstall.sh --yes >/dev/null 2>&1
check "sshd drop-in: uninstall --yes removes it" \
    test ! -e "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"
check "sshd drop-in: manifest removed" \
    test ! -e "$DESTDIR/etc/hello-node/backups/sshd-dropin.manifest"
unset DESTDIR

# Interactive consent via HELLO_NODE_TTY.
export DESTDIR="$TMP/root15"
seed_sshd "$DESTDIR"
printf 'y\n' > "$TMP/tty-sshd"
HELLO_NODE_TTY="$TMP/tty-sshd" bash install.sh >/dev/null 2>&1
check "sshd drop-in: interactive yes creates it" \
    grep -qx 'PrintLastLog no' "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"
check "sshd drop-in: prompt mentions PrintLastLog" \
    grep -q 'PrintLastLog no' "$TMP/tty-sshd"
unset DESTDIR

# Interactive no: nothing written.
export DESTDIR="$TMP/root16"
seed_sshd "$DESTDIR"
printf 'n\n' > "$TMP/tty-sshd-no"
out="$(HELLO_NODE_TTY="$TMP/tty-sshd-no" bash install.sh 2>/dev/null)"
check "sshd drop-in: interactive no writes nothing" \
    test ! -e "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"
unset DESTDIR

# Foreign drop-in content is never overwritten.
export DESTDIR="$TMP/root17"
seed_sshd "$DESTDIR"
printf 'PrintLastLog yes\n' > "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"
bash install.sh --yes >/dev/null 2>&1
check "sshd drop-in: foreign content untouched" \
    grep -qx 'PrintLastLog yes' "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"
unset DESTDIR

# No sshd_config.d in DESTDIR: silently skipped.
export DESTDIR="$TMP/root18"
bash install.sh --yes >/dev/null 2>&1
check "sshd drop-in: skipped without sshd_config.d" \
    test ! -e "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"
unset DESTDIR

# --purge removes the drop-in too.
export DESTDIR="$TMP/root19"
seed_sshd "$DESTDIR"
bash install.sh --yes >/dev/null 2>&1
printf 'REMOVE\n' | bash uninstall.sh --purge >/dev/null 2>&1
check "sshd drop-in: purge removes it" \
    test ! -e "$DESTDIR/etc/ssh/sshd_config.d/60-hello-node.conf"
unset DESTDIR


