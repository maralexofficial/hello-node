#!/usr/bin/env bash
# SSH PrintLastLog drop-in tests, sourced by tests/installer-tests.sh
# (split out for the code guard, warn 250 / fail 400).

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


