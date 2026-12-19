#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Installer/MOTD/SSH-drop-in tests, sourced by tests/run-tests.sh
# (split out for the code guard, audit L-01).

# --- Installer suite in DESTDIR ------------------------------------------------
export DESTDIR="$TMP/root"
bash install.sh >/dev/null 2>&1
check "install: profile snippet" test -f "$DESTDIR/etc/profile.d/hello-node.sh"
check "install: no legacy motd entry" test ! -e "$DESTDIR/etc/update-motd.d/50-hello-node"
check "install: config created" test -f "$DESTDIR/etc/hello-node/config"
check "install: marker" test -f "$DESTDIR/etc/hello-node/.hello-node-owned"
check "install: timer unit" test -f "$DESTDIR/etc/systemd/system/hello-node-collect.timer"
printf 'SERVER_ROLE="KeepMe"\n' >> "$DESTDIR/etc/hello-node/config"
bash update.sh >/dev/null 2>&1
check "update preserves config" grep -q KeepMe "$DESTDIR/etc/hello-node/config"
printf 'nope\n' | bash uninstall.sh >/dev/null 2>&1
check "uninstall aborts without REMOVE" test -e "$DESTDIR/etc/profile.d/hello-node.sh"
printf 'REMOVE\n' | bash uninstall.sh >/dev/null 2>&1
check "uninstall removes profile snippet" test ! -e "$DESTDIR/etc/profile.d/hello-node.sh"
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
check "backup contains profile snippet" test -f "$backup_dir/profile-hello-node.sh"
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

# System MOTD cleanup tests live in their own file.
# shellcheck source=tests/installer-motd-tests.sh
. tests/installer-motd-tests.sh
# profile.d snippet + legacy migration tests live in their own file.
# shellcheck source=tests/installer-profile-tests.sh
. tests/installer-profile-tests.sh
# SSH PrintLastLog drop-in tests live in their own file.
# shellcheck source=tests/installer-sshd-tests.sh
. tests/installer-sshd-tests.sh
# pam_mail + config migration tests live in their own file.
# shellcheck source=tests/installer-pam-tests.sh
. tests/installer-pam-tests.sh
