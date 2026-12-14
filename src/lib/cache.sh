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

HN_CACHE_KEYS=" CACHE_COLLECTED_AT CACHE_UPDATES_TOTAL CACHE_UPDATES_SECURITY \
CACHE_REBOOT_REQUIRED CACHE_DOCKER_RUNNING CACHE_DOCKER_TOTAL \
CACHE_DOCKER_UNHEALTHY CACHE_CERT_MIN_DAYS CACHE_CERT_NAME "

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
        return 0
    fi
    hn_parse_file "$HN_CACHE_FILE" "$HN_CACHE_KEYS"
}

hn_cache_available() {
    [ -n "$CACHE_COLLECTED_AT" ]
}
