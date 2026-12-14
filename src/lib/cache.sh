#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Cache of expensive checks, written by hello-node-collect (systemd timer).
# The MOTD only reads this file so login stays fast.

CACHE_COLLECTED_AT=""
CACHE_UPDATES_TOTAL=""
CACHE_UPDATES_SECURITY=""
CACHE_REBOOT_REQUIRED=""
CACHE_DOCKER_RUNNING=""
CACHE_DOCKER_TOTAL=""
CACHE_DOCKER_UNHEALTHY=""
CACHE_CERT_MIN_DAYS=""
CACHE_CERT_NAME=""
CACHE_COLLECTED_EPOCH=""
CACHE_FAILED_LOGINS_STATUS=""
CACHE_FAILED_LOGINS_EVENTS=""
CACHE_FAILED_SERVICES_STATUS=""
CACHE_FAILED_SERVICES=""
CACHE_BACKUP_NEWEST_EPOCH=""

HN_CACHE_KEYS=" CACHE_COLLECTED_AT CACHE_UPDATES_TOTAL CACHE_UPDATES_SECURITY \
CACHE_REBOOT_REQUIRED CACHE_DOCKER_RUNNING CACHE_DOCKER_TOTAL \
CACHE_DOCKER_UNHEALTHY CACHE_CERT_MIN_DAYS CACHE_CERT_NAME \
CACHE_COLLECTED_EPOCH CACHE_FAILED_LOGINS_STATUS \
CACHE_FAILED_LOGINS_EVENTS CACHE_FAILED_SERVICES_STATUS \
CACHE_FAILED_SERVICES CACHE_BACKUP_NEWEST_EPOCH "

hn_load_cache() {
    if [ "$HN_DEMO" = "1" ]; then
        CACHE_COLLECTED_AT="demo"
        CACHE_UPDATES_TOTAL="3"
        CACHE_UPDATES_SECURITY="1"
        CACHE_REBOOT_REQUIRED="yes"
        CACHE_DOCKER_RUNNING="12"
        CACHE_DOCKER_TOTAL="13"
        CACHE_DOCKER_UNHEALTHY="0"
        CACHE_CERT_MIN_DAYS="9"
        CACHE_CERT_NAME="example.org"
        CACHE_COLLECTED_EPOCH="9999999999"
        CACHE_FAILED_LOGINS_STATUS="ok"
        CACHE_FAILED_SERVICES_STATUS="ok"
        CACHE_FAILED_SERVICES=""
        return 0
    fi
    # Never trust a symlinked status cache (audit H-03).
    [ -L "$HN_CACHE_FILE" ] && return 0
    hn_parse_file "$HN_CACHE_FILE" "$HN_CACHE_KEYS"
}

hn_cache_available() {
    [ -n "$CACHE_COLLECTED_AT" ]
}

# Cache is fresh when collected within the last 2 hours (timer runs
# every ~20 minutes). Missing/old epoch = not fresh; callers must
# show "unknown" instead of presenting old values as current.
hn_cache_fresh() {
    case "${CACHE_COLLECTED_EPOCH:-}" in ''|*[!0-9]*) return 1 ;; esac
    local now
    now="$(date +%s)"
    [ $((now - CACHE_COLLECTED_EPOCH)) -le 7200 ]
}
