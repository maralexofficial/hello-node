#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR/..
# hello-node test suite. Usage: bash tests/run-tests.sh
# shellcheck disable=SC2030,SC2031  # HN_DEMO set inside test subshells on purpose
set -u
# Tests run as root in CI/VMs; opt in to env overrides (audit M-10).
export HELLO_NODE_ALLOW_OVERRIDES=1
# Width simulation via COLUMNS must not see the runner's real tty.
export HELLO_NODE_TTY_DEVICE=/dev/null
export HELLO_NODE_PROC_DIR=/nonexistent-hello-node-proc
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

# Collector cache tests (M-02/M-08) live in their own file.
# shellcheck source=tests/collector-tests.sh
. tests/collector-tests.sh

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
        basename sha256sum cat sed tr hostname uname stat id chown; do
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

# Installer/MOTD/SSH tests live in their own file.
# shellcheck source=tests/installer-tests.sh
. tests/installer-tests.sh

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
  "demo     pts/1    198.51.100.7   Mon Dec 14 16:40:00 2026   still logged in" \
  "demo     pts/0    203.0.113.5    Sun Dec 13 09:12:34 2026 - 10:00:00  (00:47)" \
  "" \
  "wtmp begins Sun Dec  1 00:00:00 2026"
FAKEEOF
chmod +x "$TMP/idbin/last"
if (
    . src/lib/identity.sh
    HN_DEMO=0
    info="$(PATH="$TMP/idbin:$PATH" hn_last_login_info demo)"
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
    [ -z "$(PATH="$TMP/idbin:$PATH" hn_last_login_info demo)" ]
); then ok "last login: no entry yields empty (first login)"
else bad "last login: no entry yields empty (first login)"; fi

# Local login without host field.
cat > "$TMP/idbin/last" <<'FAKEEOF'
#!/usr/bin/env bash
printf '%s\n' "demo     tty1                    Sun Dec 13 08:00:00 2026 - 09:00:00  (01:00)"
FAKEEOF
chmod +x "$TMP/idbin/last"
if (
    . src/lib/identity.sh
    HN_DEMO=0
    info="$(PATH="$TMP/idbin:$PATH" hn_last_login_info demo)"
    case "$info" in "2026-12-13 08:00||"*) true ;; *) false ;; esac
); then ok "last login: local login without host parsed"
else bad "last login: local login without host parsed"; fi

# --- Failed logins: honest unknown, correct user filtering (from cache) -------
epoch="$(date -d '2026-12-13 09:12:34' +%s)"
if (
    . src/lib/config.sh; . src/lib/cache.sh; . src/lib/colors.sh
    . src/lib/identity.sh; . src/lib/pinboard.sh
    HN_DEMO=0
    CACHE_FAILED_LOGINS_STATUS="ok"
    CACHE_COLLECTED_EPOCH="$(date +%s)"
    CACHE_FAILED_LOGINS_EVENTS="$((epoch+10)):demo,$((epoch+20)):demo,$((epoch+30)):bob,$((epoch-10)):demo"
    [ "$(hn_failed_logins_since_last demo "$epoch")" = "2" ]
); then ok "failed logins: counted for derived user only"
else bad "failed logins: counted for derived user only"; fi

if (
    . src/lib/config.sh; . src/lib/cache.sh; . src/lib/colors.sh
    . src/lib/identity.sh; . src/lib/pinboard.sh
    HN_DEMO=0
    CACHE_FAILED_LOGINS_STATUS="unknown"
    CACHE_COLLECTED_EPOCH="$(date +%s)"
    [ "$(hn_failed_logins_since_last demo "$epoch")" = "unknown" ] &&
    [ "$(hn_failed_logins_since_last demo '')" = "unknown" ] &&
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

# Root-write hardening tests (H-03, M-05, M-06, M-07).
# shellcheck source=tests/hardening-tests.sh
. tests/hardening-tests.sh

# Correctness-edge tests (M-01, M-03, M-04, M-09, M-10).
# shellcheck source=tests/correctness-tests.sh
. tests/correctness-tests.sh

# Real-tool fixture tests (M-11).
# shellcheck source=tests/fixture-tests.sh
. tests/fixture-tests.sh

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
