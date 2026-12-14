#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR/..
# hello-node test suite. Usage: bash tests/run-tests.sh
# shellcheck disable=SC2030,SC2031  # HN_DEMO set inside test subshells on purpose
set -u
cd "$(cd "$(dirname "$0")/.." && pwd)" || exit 2

PASS=0 FAIL=0
ok()   { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }
check() { # check <name> <condition...>
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# --- Config parsing: data only, never executed ------------------------------
cat > "$TMP/config" <<EOF
SERVER_NAME=overwrite
SERVER_NAME_OVERWRITE="myserver"
HEADER_TEXT=\$(touch $TMP/pwned)
EVIL_KEY=whatever
ACCENT_COLOR=violet
EOF
out="$(HELLO_NODE_CONFIG="$TMP/config" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node 2>/dev/null)"
check "config values are not executed" test ! -e "$TMP/pwned"
case "$out" in *myserver*) ok "SERVER_NAME=overwrite wins" ;;
    *) bad "SERVER_NAME=overwrite wins" ;; esac

cat > "$TMP/config2" <<'EOF'
SERVER_NAME=auto
SERVER_NAME_OVERWRITE="should-not-show"
EOF
out="$(HELLO_NODE_CONFIG="$TMP/config2" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node 2>/dev/null)"
case "$out" in *should-not-show*) bad "SERVER_NAME=auto uses hostname" ;;
    *) ok "SERVER_NAME=auto uses hostname" ;; esac
case "$out" in *"$(hostname -s)"*) ok "hostname shown in auto mode" ;;
    *) bad "hostname shown in auto mode" ;; esac

# --- Two-column layout + pinboard -------------------------------------------
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node 2>/dev/null)"
case "$out" in *"Pinboard"*) ok "pinboard rendered" ;; *) bad "pinboard rendered" ;; esac
case "$out" in *"SSH security"*) ok "ssh block in pinboard" ;; *) bad "ssh block in pinboard" ;; esac
case "$out" in *"failed login"*) ok "failed logins shown" ;; *) bad "failed logins shown" ;; esac
case "$out" in *"expires in 9"*) ok "cert warning shown" ;; *) bad "cert warning shown" ;; esac
case "$out" in *"Last backup 2"*) ok "backup status shown" ;; *) bad "backup status shown" ;; esac
case "$out" in *"│"*) ok "two columns with divider" ;; *) bad "two columns with divider" ;; esac
case "$out" in *"Reboot required"*) ok "health warning shown" ;; *) bad "health warning shown" ;; esac

# --- Narrow terminal: single column, pinboard below --------------------------
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_DEMO=1 COLUMNS=70 \
    bash src/hello-node 2>/dev/null)"
case "$out" in *"│"*) bad "narrow terminal single column" ;;
    *) ok "narrow terminal single column" ;; esac
case "$out" in *"Pinboard"*) ok "pinboard below on narrow terminal" ;;
    *) bad "pinboard below on narrow terminal" ;; esac

# --- Thresholds ---------------------------------------------------------------
if (
    # shellcheck source=src/lib/config.sh
    . src/lib/config.sh
    # shellcheck source=src/lib/colors.sh
    . src/lib/colors.sh
    [ "$(hn_threshold_status 79 80 90)" = "ok" ] &&
    [ "$(hn_threshold_status 80 80 90)" = "warn" ] &&
    [ "$(hn_threshold_status 90 80 90)" = "crit" ]
); then ok "thresholds 79/80/90"; else bad "thresholds 79/80/90"; fi

# --- Menu never appears without TTY ------------------------------------------
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node </dev/null 2>/dev/null)"
case "$out" in *"Menu"*) bad "no menu without TTY" ;; *) ok "no menu without TTY" ;; esac

# --- NO_COLOR ------------------------------------------------------------------
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_DEMO=1 COLUMNS=120 NO_COLOR=1 \
    HELLO_NODE_FORCE_COLOR=1 bash src/hello-node 2>/dev/null)"
# NO_COLOR + force: force wins only for demo; without force there are no codes.
out2="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_DEMO=1 COLUMNS=120 NO_COLOR=1 \
    bash src/hello-node 2>/dev/null)"
case "$out2" in *$'\033'*) bad "NO_COLOR strips colors" ;; *) ok "NO_COLOR strips colors" ;; esac
if [ -n "$out" ]; then ok "render with NO_COLOR does not crash"; else bad "render with NO_COLOR does not crash"; fi

# --- Collector writes a parseable cache ---------------------------------------
HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_CACHE="$TMP/status" \
    bash src/hello-node-collect >/dev/null 2>&1
check "collector writes cache" test -s "$TMP/status"
check "cache has collected-at" grep -q '^CACHE_COLLECTED_AT=' "$TMP/status"

# --- Figlet banner (fake figlet in PATH) --------------------------------------
mkdir -p "$TMP/bin"
cat > "$TMP/bin/figlet" <<FAKEEOF
#!/usr/bin/env bash
printf 'call\n' >> "$TMP/figlet-calls"
font=""
while [ \$# -gt 0 ]; do
    case "\$1" in -f) font="\$2"; shift 2 ;; --) shift; break ;; *) break ;; esac
done
[ "\$font" = "unknownfont" ] && exit 1
printf 'FIGLET[%s]:%s\n' "\$font" "\$*"
FAKEEOF
chmod +x "$TMP/bin/figlet"
cat > "$TMP/figconfig" <<'EOF'
HEADER_TEXT="MARALEX"
HEADER_FONT="slant"
SERVER_NAME=overwrite
SERVER_NAME_OVERWRITE="node1"
EOF
run_collect() {
    PATH="$TMP/bin:$PATH" HELLO_NODE_CONFIG="$TMP/figconfig" \
        HELLO_NODE_CACHE="$TMP/status" \
        HELLO_NODE_BANNER_CACHE="$TMP/banner" \
        bash src/hello-node-collect >/dev/null 2>&1
}
run_motd() {
    HELLO_NODE_CONFIG="$TMP/figconfig" HELLO_NODE_DEMO=1 COLUMNS=120 \
        HELLO_NODE_BANNER_CACHE="$TMP/banner" \
        bash src/hello-node 2>/dev/null
}
run_collect
check "figlet banner cached by collector" grep -q 'FIGLET\[slant\]:MARALEX' "$TMP/banner"
out="$(run_motd)"
case "$out" in *"FIGLET[slant]:MARALEX"*) ok "cached figlet banner shown" ;;
    *) bad "cached figlet banner shown" ;; esac
run_collect
check "banner cache reused (figlet called once)" \
    test "$(grep -c . "$TMP/figlet-calls")" = "1"
sed -i 's/HEADER_TEXT="MARALEX"/HEADER_TEXT="NODE2"/' "$TMP/figconfig"
run_collect
check "fingerprint change regenerates banner" grep -q 'FIGLET\[slant\]:NODE2' "$TMP/banner"
check "figlet called again after change" \
    test "$(grep -c . "$TMP/figlet-calls")" = "2"
sed -i 's/HEADER_TEXT="NODE2"/HEADER_TEXT="MARALEX"/' "$TMP/figconfig"

# HEADER_FILE wins over figlet
printf 'FILEBANNER\n' > "$TMP/banner.txt"
printf 'HEADER_FILE="%s"\n' "$TMP/banner.txt" >> "$TMP/figconfig"
out="$(run_motd)"
case "$out" in *FILEBANNER*) ok "HEADER_FILE wins over figlet" ;;
    *) bad "HEADER_FILE wins over figlet" ;; esac
sed -i '/HEADER_FILE/d' "$TMP/figconfig"

# Invalid font name: ignored, plain text, no injection
cat > "$TMP/figconfig" <<EOF
HEADER_TEXT="MARALEX"
HEADER_FONT="slant;touch $TMP/pwned2"
EOF
run_collect
out="$(run_motd)"
check "invalid font not executed" test ! -e "$TMP/pwned2"
case "$out" in *FIGLET*) bad "invalid font falls back to plain text" ;;
    *MARALEX*) ok "invalid font falls back to plain text" ;;
    *) bad "invalid font falls back to plain text" ;; esac

# Unknown font: figlet fails, stale cache dropped, plain text shown
cat > "$TMP/figconfig" <<'EOF'
HEADER_TEXT="MARALEX"
HEADER_FONT="unknownfont"
EOF
run_collect
check "unknown font drops stale banner cache" test ! -e "$TMP/banner"
out="$(run_motd)"
case "$out" in *MARALEX*) ok "unknown font shows plain text" ;;
    *) bad "unknown font shows plain text" ;; esac

# Figlet missing entirely: silent fallback, no error in MOTD.
# PATH with only the tools the collector needs, and no figlet.
cat > "$TMP/figconfig" <<'EOF'
HEADER_TEXT="MARALEX"
HEADER_FONT="slant"
EOF
mkdir -p "$TMP/nobin"
for tool in bash dirname mkdir mktemp chmod mv rm date grep tail cut \
        basename sha256sum cat sed tr hostname uname; do
    ln -sf "$(command -v "$tool")" "$TMP/nobin/$tool"
done
err="$(PATH="$TMP/nobin" HELLO_NODE_CONFIG="$TMP/figconfig" \
    HELLO_NODE_CACHE="$TMP/status" HELLO_NODE_BANNER_CACHE="$TMP/banner" \
    bash src/hello-node-collect 2>&1 >/dev/null)"
if [ -z "$err" ]; then ok "missing figlet: collector silent"
else bad "missing figlet: collector silent"; fi
check "missing figlet: no banner cache" test ! -e "$TMP/banner"
out="$(run_motd)"
case "$out" in *MARALEX*) ok "missing figlet: plain text header" ;;
    *) bad "missing figlet: plain text header" ;; esac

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
        basename sha256sum cat sed tr hostname uname find head tar id; do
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

# --- One-liner bootstrap: piped script downloads tarball and installs ---------
mkdir -p "$TMP/pkg/hello-node-main"
cp -a . "$TMP/pkg/hello-node-main/" 2>/dev/null || true
tar -czf "$TMP/repo.tar.gz" -C "$TMP/pkg" hello-node-main
export DESTDIR="$TMP/root4"
HELLO_NODE_TARBALL_URL="file://$TMP/repo.tar.gz" \
    bash -s -- --yes < install.sh >/dev/null 2>&1
check "one-liner install: motd entry" \
    test -x "$DESTDIR/etc/update-motd.d/50-hello-node"
check "one-liner install: config created" \
    test -f "$DESTDIR/etc/hello-node/config"
printf 'SERVER_ROLE="OneLiner"\n' >> "$DESTDIR/etc/hello-node/config"
HELLO_NODE_TARBALL_URL="file://$TMP/repo.tar.gz" \
    bash -s -- --yes < update.sh >/dev/null 2>&1
check "one-liner update preserves config" \
    grep -q OneLiner "$DESTDIR/etc/hello-node/config"
backup_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 -maxdepth 1 \
    -type d -name 'update-*' 2>/dev/null | head -n 1)"
check "one-liner update creates backup" test -n "$backup_dir"
unset DESTDIR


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


# --- Identity: TTY owner, never $USER -----------------------------------------
# A file owned by the current user stands in for the pts device.
touch "$TMP/fake-tty"
me="$(id -un)"
if (
    . src/lib/identity.sh
    HN_DEMO=0
    [ "$(hn_tty_owner "$TMP/fake-tty")" = "$me" ] &&
    [ -z "$(hn_tty_owner "$TMP/does-not-exist")" ] &&
    ! hn_valid_username 'bad;name' &&
    ! hn_valid_username '-root'
); then ok "identity: tty owner derived, bad names rejected"
else bad "identity: tty owner derived, bad names rejected"; fi

# USER env spoofing must not change the derived identity.
if (
    . src/lib/identity.sh
    HN_DEMO=0
    hn_tty_path() { printf '%s' "$TMP/fake-tty"; }
    [ "$(USER=root hn_login_user)" = "$me" ] &&
    [ "$(USER=someoneelse hn_login_user)" = "$me" ]
); then ok "identity: \$USER spoofing ignored"
else bad "identity: \$USER spoofing ignored"; fi

# --- Last login parsing (fake last) --------------------------------------------
mkdir -p "$TMP/idbin"
cat > "$TMP/idbin/last" <<'FAKEEOF'
#!/usr/bin/env bash
printf '%s\n' \
  "alex     pts/1    198.51.100.7   Mon Dec 14 16:40:00 2026   still logged in" \
  "alex     pts/0    203.0.113.5    Sun Dec 13 09:12:34 2026 - 10:00:00  (00:47)" \
  "" \
  "wtmp begins Sun Dec  1 00:00:00 2026"
FAKEEOF
chmod +x "$TMP/idbin/last"
if (
    . src/lib/identity.sh
    HN_DEMO=0
    info="$(PATH="$TMP/idbin:$PATH" hn_last_login_info alex)"
    case "$info" in "2026-12-13 09:12|203.0.113.5|"*) true ;; *) false ;; esac
); then ok "last login: previous session parsed, current skipped"
else bad "last login: previous session parsed, current skipped"; fi

cat > "$TMP/idbin/last" <<'FAKEEOF'
#!/usr/bin/env bash
printf '%s\n' "wtmp begins Sun Dec  1 00:00:00 2026"
FAKEEOF
chmod +x "$TMP/idbin/last"
if (
    . src/lib/identity.sh
    HN_DEMO=0
    [ -z "$(PATH="$TMP/idbin:$PATH" hn_last_login_info alex)" ]
); then ok "last login: no entry yields empty (first login)"
else bad "last login: no entry yields empty (first login)"; fi

# Local login without host field.
cat > "$TMP/idbin/last" <<'FAKEEOF'
#!/usr/bin/env bash
printf '%s\n' "alex     tty1                    Sun Dec 13 08:00:00 2026 - 09:00:00  (01:00)"
FAKEEOF
chmod +x "$TMP/idbin/last"
if (
    . src/lib/identity.sh
    HN_DEMO=0
    info="$(PATH="$TMP/idbin:$PATH" hn_last_login_info alex)"
    case "$info" in "2026-12-13 08:00||"*) true ;; *) false ;; esac
); then ok "last login: local login without host parsed"
else bad "last login: local login without host parsed"; fi

# --- Failed logins: honest unknown, correct user filtering ---------------------
cat > "$TMP/idbin/journalctl" <<'FAKEEOF'
#!/usr/bin/env bash
printf '%s\n' \
  "sshd[1]: Failed password for alex from 203.0.113.9 port 22 ssh2" \
  "sshd[1]: Failed publickey for invalid user alex from 203.0.113.9 port 22 ssh2" \
  "sshd[1]: Failed password for bob from 203.0.113.9 port 22 ssh2" \
  "sshd[1]: Accepted publickey for alex from 203.0.113.5 port 22 ssh2"
FAKEEOF
chmod +x "$TMP/idbin/journalctl"
epoch="$(date -d '2026-12-13 09:12:34' +%s)"
if (
    . src/lib/config.sh; . src/lib/colors.sh; . src/lib/identity.sh
    . src/lib/pinboard.sh
    HN_DEMO=0
    [ "$(PATH="$TMP/idbin:$PATH" hn_failed_logins_since_last alex "$epoch")" = "2" ]
); then ok "failed logins: counted for derived user only"
else bad "failed logins: counted for derived user only"; fi

cat > "$TMP/idbin/journalctl" <<'FAKEEOF'
#!/usr/bin/env bash
exit 1
FAKEEOF
chmod +x "$TMP/idbin/journalctl"
if (
    . src/lib/config.sh; . src/lib/colors.sh; . src/lib/identity.sh
    . src/lib/pinboard.sh
    HN_DEMO=0
    [ "$(PATH="$TMP/idbin:$PATH" hn_failed_logins_since_last alex "$epoch")" = "unknown" ] &&
    [ "$(hn_failed_logins_since_last alex '')" = "unknown" ] &&
    [ "$(hn_failed_logins_since_last '' "$epoch")" = "unknown" ]
); then ok "failed logins: unknown instead of false zero"
else bad "failed logins: unknown instead of false zero"; fi

# Demo render: last login in pinboard, SHOW_LAST_LOGIN respected.
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node 2>/dev/null)"
case "$out" in *"Last login: 2026-12-14 09:12 from 203.0.113.5"*)
    ok "pinboard shows integrated last login" ;;
    *) bad "pinboard shows integrated last login" ;; esac
printf 'SHOW_LAST_LOGIN=false\n' > "$TMP/nolastconfig"
out="$(HELLO_NODE_CONFIG="$TMP/nolastconfig" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node 2>/dev/null)"
case "$out" in *"Last login:"*) bad "SHOW_LAST_LOGIN=false hides last login" ;;
    *) ok "SHOW_LAST_LOGIN=false hides last login" ;; esac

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


printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
