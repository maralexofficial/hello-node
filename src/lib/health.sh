#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Health module: ✓ when good, ⚠/✗ only when something is pending.
# Covers reboot, updates, docker, failed services, last login (left column).

hn_module_health() {
    hn_is_true "$SHOW_HEALTH" || return 0
    printf '\n%sHealth%s\n' "$C_BOLD" "$C_RESET"

    if hn_cache_available; then
        if [ "$CACHE_REBOOT_REQUIRED" = "yes" ]; then
            printf '  %s Reboot required\n' "$(hn_symbol warn)"
        else
            printf '  %s No reboot required\n' "$(hn_symbol ok)"
        fi
    fi

    if hn_is_true "$SHOW_UPDATES" && hn_cache_available; then
        local total security
        total="$(hn_num "$CACHE_UPDATES_TOTAL" 0)"
        security="$(hn_num "$CACHE_UPDATES_SECURITY" 0)"
        if [ "$security" -gt 0 ]; then
            printf '  %s %s security update(s), %s total\n' \
                "$(hn_symbol warn)" "$security" "$total"
        elif [ "$total" -gt 0 ]; then
            printf '  %s %s update(s) available\n' "$(hn_symbol ok)" "$total"
        else
            printf '  %s System up to date\n' "$(hn_symbol ok)"
        fi
    fi

    if hn_is_true "$SHOW_DOCKER" && [ -n "$CACHE_DOCKER_TOTAL" ]; then
        local unhealthy
        unhealthy="$(hn_num "$CACHE_DOCKER_UNHEALTHY" 0)"
        if [ "$unhealthy" -gt 0 ]; then
            printf '  %s Docker: %s/%s running, %s unhealthy\n' \
                "$(hn_symbol crit)" "$CACHE_DOCKER_RUNNING" \
                "$CACHE_DOCKER_TOTAL" "$unhealthy"
        else
            printf '  %s Docker: %s/%s containers running\n' \
                "$(hn_symbol ok)" "$CACHE_DOCKER_RUNNING" "$CACHE_DOCKER_TOTAL"
        fi
    fi

    if hn_is_true "$SHOW_SERVICES"; then
        hn_failed_services_line
    fi
}

hn_failed_services_line() {
    if [ "$HN_DEMO" = "1" ]; then
        printf '  %s No failed services\n' "$(hn_symbol ok)"
        return 0
    fi
    command -v systemctl >/dev/null 2>&1 || return 0
    local failed count
    failed="$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}')"
    count="$(printf '%s' "$failed" | grep -c . || true)"
    if [ "$count" -gt 0 ]; then
        printf '  %s Failed services: %s\n' "$(hn_symbol crit)" \
            "$(printf '%s' "$failed" | tr '\n' ' ')"
    else
        printf '  %s No failed services\n' "$(hn_symbol ok)"
    fi
}

# Fallback when the pinboard is disabled: last login in the left
# column. With the pinboard on, it lives under "SSH security" there.
hn_module_last_login() {
    hn_is_true "$SHOW_LAST_LOGIN" || return 0
    hn_is_true "$SHOW_PINBOARD" && return 0
    local user info formatted host
    user="$(hn_login_user)"
    [ -n "$user" ] || return 0
    info="$(hn_last_login_info "$user")"
    formatted="$(printf '%s' "$info" | cut -d'|' -f1)"
    host="$(printf '%s' "$info" | cut -d'|' -f2)"
    printf '\n%sLast login%s\n' "$C_BOLD" "$C_RESET"
    if [ -n "$formatted" ]; then
        printf '  %s' "$formatted"
        [ -n "$host" ] && printf ' from %s' "$host"
        printf '\n'
    else
        printf '  first login\n'
    fi
}
