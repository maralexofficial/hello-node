#!/usr/bin/env bash
# Collector cache tests (audit M-02/M-08), sourced by run-tests.sh.
# Uses $TMP, ok/bad/check from the runner.
# shellcheck disable=SC2154

# --- Collector caches failed logins / services / backup (M-02/M-08) ----------
mkdir -p "$TMP/bin2" "$TMP/backups/sub"
cat > "$TMP/bin2/journalctl" <<'FAKEEOF'
#!/usr/bin/env bash
now="$(date +%s)"
printf '%s.123456 host sshd[1]: Failed password for alex from 1.2.3.4 port 22 ssh2\n' "$((now - 100))"
printf '%s.1 host sshd[1]: Failed publickey for invalid user alex from 1.2.3.4\n' "$((now - 90))"
printf '%s.1 host sshd[1]: Invalid user bob from 1.2.3.4\n' "$((now - 80))"
printf '%s.1 host sshd[1]: Accepted password for alex from 1.2.3.4\n' "$((now - 70))"
printf 'garbage line Failed password for alex\n'
FAKEEOF
cat > "$TMP/bin2/systemctl" <<'FAKEEOF'
#!/usr/bin/env bash
printf 'broken.service loaded failed failed Broken\n'
FAKEEOF
chmod +x "$TMP/bin2/journalctl" "$TMP/bin2/systemctl"
touch -d '3 days ago' "$TMP/backups/sub/backup.tar"
printf 'BACKUP_PATH="%s/backups"\n' "$TMP" > "$TMP/backupconfig"
PATH="$TMP/bin2:$PATH" HELLO_NODE_CONFIG="$TMP/backupconfig" \
    HELLO_NODE_CACHE="$TMP/status2" bash src/hello-node-collect >/dev/null 2>&1
check "collector caches failed-login status ok" \
    grep -q '^CACHE_FAILED_LOGINS_STATUS=ok' "$TMP/status2"
check "collector caches failed-login events" \
    grep -qE '^CACHE_FAILED_LOGINS_EVENTS=[0-9]+:alex,[0-9]+:alex,[0-9]+:bob$' "$TMP/status2"
check "collector caches failed services" \
    grep -q '^CACHE_FAILED_SERVICES=broken.service' "$TMP/status2"
check "collector caches backup newest epoch" \
    grep -qE '^CACHE_BACKUP_NEWEST_EPOCH=[0-9]+$' "$TMP/status2"
check "renderer does not call journalctl" \
    bash -c '! grep -q "journalctl -" src/lib/pinboard.sh src/lib/health.sh'
# shellcheck disable=SC2016  # literal string search, no expansion wanted
if grep -qF 'find "$BACKUP_PATH"' src/lib/pinboard.sh; then
    bad "renderer does not run find for backup"
else ok "renderer does not run find for backup"; fi

# Renderer counting from cache: fresh vs stale vs unknown.
count_failed() { # count_failed <epoch-offset> <status> <collected-offset>
    (
        . src/lib/config.sh; . src/lib/cache.sh; . src/lib/colors.sh
        . src/lib/identity.sh; . src/lib/pinboard.sh
        HN_DEMO=0
        CACHE_FAILED_LOGINS_STATUS="$2"
        CACHE_COLLECTED_EPOCH="$(( $(date +%s) - $3 ))"
        CACHE_FAILED_LOGINS_EVENTS="$(( $(date +%s) - 100 )):alex,$(( $(date +%s) - 50 )):alex,$(( $(date +%s) - 40 )):bob"
        hn_failed_logins_since_last alex "$(( $(date +%s) - $1 ))"
    )
}
if [ "$(count_failed 200 ok 0)" = "2" ]; then
    ok "failed count from cache since last login"
else bad "failed count from cache since last login"; fi
if [ "$(count_failed 60 ok 0)" = "1" ]; then
    ok "failed count excludes older events"
else bad "failed count excludes older events"; fi
if [ "$(count_failed 200 ok 99999)" = "unknown" ]; then
    ok "stale cache gives unknown"
else bad "stale cache gives unknown"; fi
if [ "$(count_failed 200 unknown 0)" = "unknown" ]; then
    ok "collector unknown gives unknown"
else bad "collector unknown gives unknown"; fi


