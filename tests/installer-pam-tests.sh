#!/usr/bin/env bash
# pam_mail disable/restore + config key migration tests, sourced
# by tests/installer-tests.sh.
# shellcheck disable=SC2154

seed_pam() {
    mkdir -p "$1/etc/pam.d"
    printf '# PAM sshd\nsession optional pam_motd.so motd=/run/motd.dynamic\nsession optional pam_mail.so standard noenv # [1]\nsession required pam_limits.so\n' \
        > "$1/etc/pam.d/sshd"
}

# No TTY + no --yes: pam_mail disabled by default, no prompt.
export DESTDIR="$TMP/root-pam1"
seed_pam "$DESTDIR"
out="$(bash install.sh 2>/dev/null)"
case "$out" in *'Disabled pam_mail'*)
    ok "pam_mail: disabled by default without consent" ;;
    *) bad "pam_mail: disabled by default without consent" ;; esac
check "pam_mail: line commented out by default" \
    grep -qFx '#session optional pam_mail.so standard noenv # [1]' \
    "$DESTDIR/etc/pam.d/sshd"
unset DESTDIR

# --yes: pam_mail commented out, backup + manifest, rest untouched.
export DESTDIR="$TMP/root-pam2"
seed_pam "$DESTDIR"
cp "$DESTDIR/etc/pam.d/sshd" "$TMP/pam-original"
out="$(bash install.sh --yes 2>/dev/null)"
case "$out" in *'Disabled pam_mail'*) ok "pam_mail: disabled with --yes" ;;
    *) bad "pam_mail: disabled with --yes" ;; esac
check "pam_mail: line commented out" \
    grep -qFx '#session optional pam_mail.so standard noenv # [1]' \
    "$DESTDIR/etc/pam.d/sshd"
check "pam_mail: other lines untouched" \
    grep -qx 'session required pam_limits.so' "$DESTDIR/etc/pam.d/sshd"
pam_dir="$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 \
    -maxdepth 1 -type d -name 'pam-mail-*' | head -n 1)"
check "pam_mail: backup holds original" \
    cmp -s "$pam_dir/sshd" "$TMP/pam-original"
check "pam_mail: manifest hashes recorded" \
    grep -q '^modified_sha256=[0-9a-f]\{64\}$' "$pam_dir/manifest"
# Idempotent update: no active line, no second backup.
bash update.sh --yes >/dev/null 2>&1
check "pam_mail: update does not re-disable" \
    test "$(find "$DESTDIR/etc/hello-node/backups" -mindepth 1 \
        -maxdepth 1 -type d -name 'pam-mail-*' | wc -l)" = "1"
# Uninstall --yes restores the original byte for byte.
printf 'REMOVE\n' | bash uninstall.sh --yes >/dev/null 2>&1
check "pam_mail: uninstall restores original" \
    cmp -s "$DESTDIR/etc/pam.d/sshd" "$TMP/pam-original"
check "pam_mail: backup consumed on restore" \
    test ! -e "$pam_dir"
unset DESTDIR

# Foreign change after disabling: uninstall keeps + notes, no overwrite.
export DESTDIR="$TMP/root-pam3"
seed_pam "$DESTDIR"
bash install.sh --yes >/dev/null 2>&1
printf '# admin edit\n' >> "$DESTDIR/etc/pam.d/sshd"
out="$(printf 'REMOVE\n' | bash uninstall.sh --yes 2>/dev/null)"
case "$out" in *'changed since pam_mail was disabled'*)
    ok "pam_mail: foreign change noted on uninstall" ;;
    *) bad "pam_mail: foreign change noted on uninstall" ;; esac
check "pam_mail: foreign change kept" \
    grep -qx '# admin edit' "$DESTDIR/etc/pam.d/sshd"
unset DESTDIR

# --keep-pam-mail opt-out: nothing written, noted.
export DESTDIR="$TMP/root-pam4"
seed_pam "$DESTDIR"
out="$(bash install.sh --keep-pam-mail 2>/dev/null)"
case "$out" in *'Keeping pam_mail mail notice (--keep-pam-mail)'*)
    ok "pam_mail: keep opt-out noted" ;;
    *) bad "pam_mail: keep opt-out noted" ;; esac
check "pam_mail: keep opt-out writes nothing" \
    grep -qFx 'session optional pam_mail.so standard noenv # [1]' \
    "$DESTDIR/etc/pam.d/sshd"
unset DESTDIR

# No pam file / already commented: silently skipped.
export DESTDIR="$TMP/root-pam5"
bash install.sh --yes >/dev/null 2>&1
check "pam_mail: skipped without pam file" \
    test ! -e "$DESTDIR/etc/pam.d/sshd"
unset DESTDIR

# --- Config key migration ---------------------------------------------
export DESTDIR="$TMP/root-cfgmig"
mkdir -p "$DESTDIR/etc/hello-node"
printf 'SERVER_ROLE="Production"\nSHOW_MENU=true\nMENU_TIMEOUT=10\nMENU_USER="demo"\nSHOW_PINBOARD=true\n' \
    > "$DESTDIR/etc/hello-node/config"
out="$(bash install.sh --yes 2>/dev/null)"
case "$out" in *'Migrated config keys'*)
    ok "config migration: reported" ;;
    *) bad "config migration: reported" ;; esac
check "config migration: MENU_USER renamed to RENDER_USER" \
    grep -qx 'RENDER_USER="demo"' "$DESTDIR/etc/hello-node/config"
check "config migration: menu keys dropped" \
    bash -c "! grep -Eq '^(SHOW_MENU|MENU_TIMEOUT)=' '$DESTDIR/etc/hello-node/config'"
check "config migration: other keys kept" \
    grep -qx 'SERVER_ROLE="Production"' "$DESTDIR/etc/hello-node/config"
unset DESTDIR

# Both keys present: RENDER_USER wins, alias line dropped.
export DESTDIR="$TMP/root-cfgmig2"
mkdir -p "$DESTDIR/etc/hello-node"
printf 'RENDER_USER="real"\nMENU_USER="alias"\n' \
    > "$DESTDIR/etc/hello-node/config"
bash install.sh --yes >/dev/null 2>&1
check "config migration: RENDER_USER wins over alias" \
    bash -c "grep -qx 'RENDER_USER=\"real\"' '$DESTDIR/etc/hello-node/config' && ! grep -q '^MENU_USER=' '$DESTDIR/etc/hello-node/config'"
unset DESTDIR
