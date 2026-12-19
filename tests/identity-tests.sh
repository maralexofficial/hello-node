#!/usr/bin/env bash
# Identity, last-login and failed-login tests, sourced by tests/run-tests.sh
# (split out for the code guard, warn 250 / fail 400).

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

