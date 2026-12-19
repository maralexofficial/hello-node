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
export HELLO_NODE_PTS_DIR=/nonexistent-hello-node-pts
export SSH_TTY=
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

# --- Menu is gone --------------------------------------------------------------
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node </dev/null 2>/dev/null)"
case "$out" in *"Menu"*) bad "no menu in render" ;; *) ok "no menu in render" ;; esac
check "menu module removed" test ! -e src/lib/menu.sh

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

# Figlet banner tests live in their own file.
# shellcheck source=tests/banner-tests.sh
. tests/banner-tests.sh
# Installer/MOTD/SSH tests live in their own file.
# shellcheck source=tests/installer-tests.sh
. tests/installer-tests.sh

# Identity, last-login and failed-login tests live in their own file.
# shellcheck source=tests/identity-tests.sh
. tests/identity-tests.sh
# Root-write hardening tests (H-03, M-05, M-06, M-07).
# shellcheck source=tests/hardening-tests.sh
. tests/hardening-tests.sh

# Correctness-edge tests (M-01, M-03, M-04, M-09, M-10).
# shellcheck source=tests/correctness-tests.sh
. tests/correctness-tests.sh

# Layout/banner/mail tests.
# shellcheck source=tests/layout-tests.sh
. tests/layout-tests.sh

# Real-tool fixture tests (M-11).
# shellcheck source=tests/fixture-tests.sh
. tests/fixture-tests.sh

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
