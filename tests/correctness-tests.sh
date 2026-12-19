#!/usr/bin/env bash
# Correctness-edge tests (audit M-01, M-03, M-04, M-09, M-10),
# sourced by run-tests.sh. Uses $TMP, ok/bad/check from the runner.
# shellcheck disable=SC2154

# --- M-01: terminal escape injection is stripped ------------------------------
printf 'HEADER_TEXT="EVIL\\033[31mRED\\033]8;;http://x\\aLINK"\nSERVER_ROLE="role\\033[2J"\n' \
    > "$TMP/evilconfig"
# The config file contains literal backslash escapes; write real ones:
printf 'HEADER_TEXT="EVIL\033[31mRED"\nSERVER_ROLE="role\033[2J"\n' \
    > "$TMP/evilconfig"
out="$(HELLO_NODE_CONFIG="$TMP/evilconfig" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node 2>/dev/null)"
case "$out" in *$'\033[31mRED'*|*$'\033[2J'*)
    bad "escape injection: config escapes stripped" ;;
    *EVIL*) ok "escape injection: config escapes stripped" ;;
    *) bad "escape injection: config escapes stripped" ;; esac

printf 'BANNER\033[31mRED\033[0m\n' > "$TMP/evilbanner.txt"
printf 'HEADER_FILE="%s"\n' "$TMP/evilbanner.txt" > "$TMP/evilconfig2"
out="$(HELLO_NODE_CONFIG="$TMP/evilconfig2" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node 2>/dev/null)"
case "$out" in *$'\033[31m'*) bad "escape injection: banner file stripped" ;;
    *BANNER*) ok "escape injection: banner file stripped" ;;
    *) bad "escape injection: banner file stripped" ;; esac

# Cache values (cert name, failed services) are sanitized at parse.
printf 'CACHE_CERT_NAME="evil\033[31m.example"\nCACHE_CERT_MIN_DAYS=3\nCACHE_COLLECTED_AT=x\nCACHE_COLLECTED_EPOCH=%s\n' \
    "$(date +%s)" > "$TMP/evilcache"
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_CACHE="$TMP/evilcache" \
    COLUMNS=120 bash src/hello-node 2>/dev/null)"
case "$out" in *$'\033[31m'*) bad "escape injection: cache values stripped" ;;
    *) ok "escape injection: cache values stripped" ;; esac

# --- M-03: stale cache is flagged, cert/backup unknown -------------------------
printf 'CACHE_COLLECTED_AT=old\nCACHE_COLLECTED_EPOCH=%s\nCACHE_REBOOT_REQUIRED=no\nCACHE_UPDATES_TOTAL=0\nCACHE_UPDATES_SECURITY=0\nCACHE_CERT_MIN_DAYS=90\nCACHE_CERT_NAME=example.org\nCACHE_BACKUP_NEWEST_EPOCH=%s\n' \
    "$(( $(date +%s) - 99999 ))" "$(date +%s)" > "$TMP/stalecache"
printf 'BACKUP_PATH="%s"\n' "$TMP" > "$TMP/backupcfg"
out="$(HELLO_NODE_CONFIG="$TMP/backupcfg" HELLO_NODE_CACHE="$TMP/stalecache" \
    COLUMNS=120 bash src/hello-node 2>/dev/null)"
case "$out" in *"Status cache is stale"*)
    ok "stale cache: health warning shown" ;;
    *) bad "stale cache: health warning shown" ;; esac
case "$out" in *"Certificate status unknown (stale cache)"*)
    ok "stale cache: certs unknown instead of current" ;;
    *) bad "stale cache: certs unknown instead of current" ;; esac
case "$out" in *"Backup status unknown (stale cache)"*)
    ok "stale cache: backup unknown instead of current" ;;
    *) bad "stale cache: backup unknown instead of current" ;; esac

# --- M-04: numeric validation ---------------------------------------------------
if (
    . src/lib/config.sh
    [ "$(hn_num -5 80)" = "80" ] &&
    [ "$(hn_num - 80)" = "80" ] &&
    [ "$(hn_num 9999999999 80)" = "80" ] &&
    [ "$(hn_num 42 80)" = "42" ] &&
    [ "$(hn_signed_num -3 9999)" = "-3" ] &&
    [ "$(hn_signed_num - 9999)" = "9999" ]
); then ok "numeric: strict unsigned/signed parsing"
else bad "numeric: strict unsigned/signed parsing"; fi

cat > "$TMP/numconfig" <<'EOF'
DISK_WARN_PERCENT=95
DISK_CRIT_PERCENT=90
CERT_WARN_DAYS=-5
LAYOUT_MIN_WIDTH=1
BACKUP_MAX_AGE_DAYS=99999
EOF
if (
    . src/lib/config.sh
    HN_CONFIG_FILE="$TMP/numconfig"
    hn_load_config
    [ "$DISK_WARN_PERCENT" = "80" ] && [ "$DISK_CRIT_PERCENT" = "90" ] &&
    [ "$CERT_WARN_DAYS" = "14" ] && [ "$LAYOUT_MIN_WIDTH" = "100" ] &&
    [ "$BACKUP_MAX_AGE_DAYS" = "7" ]
); then ok "numeric: out-of-range config falls back to defaults"
else bad "numeric: out-of-range config falls back to defaults"; fi

# --- M-09: layout width, truncation, COLUMNS sanity ------------------------------
if (
    . src/lib/config.sh; . src/lib/colors.sh; . src/lib/width.sh; . src/lib/layout.sh
    [ "$(hn_visible_len '📌 Pinboard')" = "11" ] &&
    [ "$(hn_truncate_visible 'abcdefghijklmnopqrstuvwxyz' 10)" = "abcdefghi…" ] &&
    hn_tty_width() { return 1; }
    [ "$(COLUMNS=99999 hn_terminal_width)" = "80" ] &&
    [ "$(COLUMNS=abc hn_terminal_width)" -ge 20 ]
); then ok "layout: wide glyphs, truncation, COLUMNS sanity"
else bad "layout: wide glyphs, truncation, COLUMNS sanity"; fi

# Long left lines do not push the pinboard divider right.
printf 'HEADER_TEXT="%s"\n' \
    "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA" \
    > "$TMP/longconfig"
out="$(HELLO_NODE_CONFIG="$TMP/longconfig" HELLO_NODE_DEMO=1 COLUMNS=160 \
    bash src/hello-node 2>/dev/null)"
divider_line="$(printf '%s\n' "$out" | grep '│' | head -n 1)"
divider_pos="$(printf '%s' "${divider_line%%│*}" | wc -m)"
check "layout: divider stays at proportional column" \
    test "$divider_pos" -le 95

# --- Width detection order: tty > COLUMNS > tput > 80 ---------------------------
mkdir -p "$TMP/fakebin"
printf '#!/bin/sh\necho 140\n' > "$TMP/fakebin/tput"
chmod +x "$TMP/fakebin/tput"
if (
    . src/lib/config.sh; . src/lib/colors.sh; . src/lib/width.sh; . src/lib/layout.sh
    hn_tty_width() { printf '200'; }
    [ "$(COLUMNS=120 hn_terminal_width)" = "200" ] &&
    hn_tty_width() { return 1; }
    [ "$(COLUMNS=120 hn_terminal_width)" = "120" ] &&
    [ "$(COLUMNS= PATH="$TMP/fakebin:$PATH" hn_terminal_width)" = "140" ] &&
    [ "$(COLUMNS=99999 PATH="$TMP/fakebin:$PATH" hn_terminal_width)" = "140" ] &&
    [ "$(hn_left_width 200)" = "110" ] &&
    [ "$(hn_left_width 120)" = "66" ] &&
    [ "$(hn_left_width 100)" = "55" ]
); then ok "layout: width order tty/COLUMNS/tput, proportional left"
else bad "layout: width order tty/COLUMNS/tput, proportional left"; fi

# --- Ancestor pty: pam_motd without controlling terminal -----------------------
# Fake proc tree like real sshd under pam_motd: $$ -> 4242 -> 1,
# ancestor stdio is not a tty, pty master on fd/3 (/dev/pts/ptmx),
# slave on fd/7 (/dev/pts/99). stty stubbed at hn_stty_width seam;
# the walk itself is real. Regression: probing only fd 0/1/2
# missed the pty and fell back to 80 (single column).
mkdir -p "$TMP/proc/$$" "$TMP/proc/4242/fd"
printf 'Name:\ttest\nPPid:\t4242\n' > "$TMP/proc/$$/status"
printf 'Name:\tsshd\nPPid:\t1\n' > "$TMP/proc/4242/status"
ln -s /dev/null "$TMP/proc/4242/fd/0"
ln -s /dev/null "$TMP/proc/4242/fd/1"
ln -s /dev/pts/ptmx "$TMP/proc/4242/fd/3"
ln -s /dev/pts/99 "$TMP/proc/4242/fd/7"
if (
    . src/lib/config.sh; . src/lib/colors.sh; . src/lib/width.sh; . src/lib/layout.sh
    export HELLO_NODE_PROC_DIR="$TMP/proc"
    hn_stty_width() { [ "$1" = "/dev/pts/99" ] && printf '200' || return 1; }
    [ "$(hn_ancestor_tty_width)" = "200" ] &&
    hn_tty_width() { return 1; }
    [ "$(COLUMNS=80 hn_terminal_width)" = "200" ]
); then ok "layout: ancestor pty width beats COLUMNS (pam_motd)"
else bad "layout: ancestor pty width beats COLUMNS (pam_motd)"; fi

# --- SSH_TTY: sshd session device, strictly validated -------------------------
# Live case: SSH_TTY=/dev/pts/0 at 237 cols, no COLUMNS, ancestor
# walk finds nothing under pam_motd. Foreign/malformed devices
# must never be probed.
if (
    . src/lib/config.sh; . src/lib/colors.sh; . src/lib/width.sh; . src/lib/layout.sh
    hn_stty_width() { [ "$1" = "/dev/pts/0" ] && printf '237' || return 1; }
    hn_device_owner_uid() { id -u; }
    hn_tty_width() { return 1; }
    [ "$(SSH_TTY=/dev/pts/0 COLUMNS=80 hn_terminal_width)" = "237" ] &&
    [ "$(SSH_TTY=/etc/passwd COLUMNS=80 hn_terminal_width)" = "80" ] &&
    [ "$(SSH_TTY=/dev/pts/abc COLUMNS=80 hn_terminal_width)" = "80" ] &&
    [ "$(SSH_TTY=/dev/pts/0/../../etc/passwd COLUMNS=80 hn_terminal_width)" = "80" ] &&
    hn_device_owner_uid() { printf '424242'; }
    [ "$(SSH_TTY=/dev/pts/0 COLUMNS=80 hn_terminal_width)" = "80" ]
); then ok "layout: SSH_TTY width, malformed/foreign rejected"
else bad "layout: SSH_TTY width, malformed/foreign rejected"; fi

# --- pts scan: newest own session wins, foreign skipped -----------------------
mkdir -p "$TMP/pts"
: > "$TMP/pts/3"; : > "$TMP/pts/5"; : > "$TMP/pts/9"; : > "$TMP/pts/ptmx"
ln -s "$TMP/pts/3" "$TMP/pts/7"
touch -d '2026-12-19 10:00' "$TMP/pts/3"
touch -d '2026-12-19 11:00' "$TMP/pts/5"
touch -d '2026-12-19 12:00' "$TMP/pts/9"
if (
    . src/lib/config.sh; . src/lib/colors.sh; . src/lib/width.sh; . src/lib/layout.sh
    export HELLO_NODE_PTS_DIR="$TMP/pts"
    hn_stty_width() {
        case "$1" in */3) printf '120' ;; */5) printf '160' ;;
            */9) printf '237' ;; *) return 1 ;; esac
    }
    # 9 is newest but foreign-owned; 5 is newest own session.
    hn_device_owner_uid() {
        case "$1" in */9) printf '424242' ;; *) id -u ;; esac
    }
    hn_tty_width() { return 1; }
    [ "$(COLUMNS=80 hn_terminal_width)" = "160" ]
); then ok "layout: pts scan newest own, foreign/ptmx/symlink skipped"
else bad "layout: pts scan newest own, foreign/ptmx/symlink skipped"; fi

# No terminal anywhere: silent fallback, empty stderr.
if (
    . src/lib/config.sh; . src/lib/colors.sh; . src/lib/width.sh; . src/lib/layout.sh
    export HELLO_NODE_PROC_DIR="$TMP/no-proc"
    err="$TMP/width-stderr"; : > "$err"
    printf '#!/bin/sh\nexit 1\n' > "$TMP/fakebin/tput"
    [ "$(COLUMNS= PATH="$TMP/fakebin:$PATH" hn_terminal_width 2>"$err")" = "80" ] && [ ! -s "$err" ] &&
    ! hn_stty_width /dev/pts/does-not-exist-hello-node 2>"$err" && [ ! -s "$err" ]
); then ok "layout: no tty falls back silently, stderr empty"
else bad "layout: no tty falls back silently, stderr empty"; fi

# --- HEADER_ALIGN: banner full-width above columns ------------------------------
printf 'HEADER_TEXT="BRAND"\nHEADER_ALIGN=right\n' > "$TMP/alignconfig"
out="$(HELLO_NODE_CONFIG="$TMP/alignconfig" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node 2>/dev/null)"
banner_line="$(printf '%s\n' "$out" | grep 'BRAND' | head -n 1)"
case "$banner_line" in *' BRAND') ok "HEADER_ALIGN=right aligns banner right" ;;
    *) bad "HEADER_ALIGN=right aligns banner right" ;; esac
printf 'HEADER_TEXT="BRAND"\nHEADER_ALIGN=sideways\n' > "$TMP/alignconfig"
out="$(HELLO_NODE_CONFIG="$TMP/alignconfig" HELLO_NODE_DEMO=1 COLUMNS=120 \
    bash src/hello-node 2>/dev/null)"
banner_line="$(printf '%s\n' "$out" | grep 'BRAND' | head -n 1)"
case "$banner_line" in ' BRAND'*) ok "HEADER_ALIGN invalid falls back to left, 1-col margin" ;;
    *) bad "HEADER_ALIGN invalid falls back to left" ;; esac

# --- Wide (200) two columns span width; narrow (80) single column ---------------
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_DEMO=1 COLUMNS=200 \
    bash src/hello-node 2>/dev/null)"
divider_line="$(printf '%s\n' "$out" | grep '│' | head -n 1)"
divider_pos="$(printf '%s' "${divider_line%%│*}" | wc -m)"
check "layout: wide terminal divider near 55%" \
    test "$divider_pos" -gt 100
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_DEMO=1 COLUMNS=80 \
    bash src/hello-node 2>/dev/null)"
case "$out" in *│*) bad "layout: 80 cols single column" ;;
    *) ok "layout: 80 cols single column" ;; esac

# --- M-10: root ignores environment overrides unless explicitly allowed ----------
if [ "$(id -u)" -eq 0 ]; then
    out="$(env -u HELLO_NODE_ALLOW_OVERRIDES HELLO_NODE_DEMO=1 \
        HELLO_NODE_CONFIG="$TMP/evilconfig" COLUMNS=120 \
        bash src/hello-node 2>/dev/null)"
    case "$out" in *EVIL*|*"expires in 9"*)
        bad "overrides: root ignores demo/config env" ;;
        *) ok "overrides: root ignores demo/config env" ;; esac
    out="$(HELLO_NODE_ALLOW_OVERRIDES=1 HELLO_NODE_DEMO=1 COLUMNS=120 \
        bash src/hello-node 2>/dev/null)"
    case "$out" in *Pinboard*)
        ok "overrides: explicit allow enables demo" ;;
        *) bad "overrides: explicit allow enables demo" ;; esac
else
    ok "overrides: root check skipped (non-root test run)"
    ok "overrides: explicit allow check skipped (non-root test run)"
fi
