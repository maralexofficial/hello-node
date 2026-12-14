#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Interactive menu: only in a real TTY, only for the configured user,
# with timeout. Display/confirm only; nothing destructive without asking.

hn_menu() {
    local choice
    printf '%sMenu%s [d]ocker [l]ogs [u]pdates [s]ervices [r]eboot-info [q]uit: ' \
        "$C_BOLD" "$C_RESET"
    if ! read -r -t "$MENU_TIMEOUT" -n 1 choice; then
        printf '\n'
        return 0
    fi
    printf '\n'
    case "$choice" in
        d) hn_menu_docker ;;
        l) hn_menu_logs ;;
        u) hn_menu_updates ;;
        s) hn_menu_services ;;
        r) hn_menu_reboot_info ;;
        q|'') ;;
        *) printf 'Unknown choice.\n' ;;
    esac
}

hn_menu_docker() {
    if command -v docker >/dev/null 2>&1; then
        docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Image}}' 2>/dev/null \
            || printf 'Docker not reachable.\n'
    else
        printf 'Docker is not installed.\n'
    fi
}

hn_menu_logs() {
    if command -v journalctl >/dev/null 2>&1; then
        journalctl -n 30 --no-pager 2>/dev/null || printf 'No journal access.\n'
    else
        printf 'journalctl not available.\n'
    fi
}

hn_menu_updates() {
    if command -v apt >/dev/null 2>&1; then
        apt list --upgradable 2>/dev/null | head -n 50
    else
        printf 'apt not available on this system.\n'
    fi
}

hn_menu_services() {
    if command -v systemctl >/dev/null 2>&1; then
        systemctl --failed --no-pager 2>/dev/null
    else
        printf 'systemctl not available.\n'
    fi
}

hn_menu_reboot_info() {
    if [ -r /var/run/reboot-required.pkgs ]; then
        printf 'Reboot required by:\n'
        cat /var/run/reboot-required.pkgs
    elif [ -e /var/run/reboot-required ]; then
        printf 'Reboot required (no package list available).\n'
    else
        printf 'No reboot required.\n'
    fi
}
