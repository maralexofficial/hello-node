# shellcheck shell=sh
# hello-node login render (installed to /etc/profile.d/hello-node.sh).
# Sourced by interactive login shells, where the terminal size is
# known. pam_motd runs before sshd allocates the pty and with an
# empty environment, so it can never detect the width; that is why
# the render lives here and not in /etc/update-motd.d/.
# POSIX sh, sourced: never exit, never break the login.
_hello_node_profile() {
    # Once per session tree, interactive shells on a real TTY only:
    # scp/rsync and other non-interactive sessions never render.
    [ -n "${HELLO_NODE_PROFILE_RENDERED:-}" ] && return 0
    case "$-" in
        *i*) ;;
        *) return 0 ;;
    esac
    [ -t 0 ] && [ -t 1 ] || return 0
    [ -x /usr/bin/hello-node ] || return 0
    # RENDER_USER (config parsed as data, never executed): when
    # set, only that user renders; empty/missing means every
    # login user. MENU_USER is the deprecated alias, read only
    # when RENDER_USER is unset (installer migrates the key).
    _hn_render_user=""
    if [ -r /etc/hello-node/config ]; then
        _hn_render_user="$(sed -n \
            's/^[[:space:]]*RENDER_USER=[[:space:]]*"\{0,1\}\([A-Za-z0-9._-]*\)"\{0,1\}[[:space:]]*$/\1/p' \
            /etc/hello-node/config 2>/dev/null | tail -n 1)"
        if [ -z "$_hn_render_user" ]; then
            _hn_render_user="$(sed -n \
                's/^[[:space:]]*MENU_USER=[[:space:]]*"\{0,1\}\([A-Za-z0-9._-]*\)"\{0,1\}[[:space:]]*$/\1/p' \
                /etc/hello-node/config 2>/dev/null | tail -n 1)"
        fi
    fi
    if [ -n "$_hn_render_user" ] && \
            [ "$(id -un 2>/dev/null)" != "$_hn_render_user" ]; then
        unset _hn_render_user
        return 0
    fi
    unset _hn_render_user
    HELLO_NODE_PROFILE_RENDERED=1
    export HELLO_NODE_PROFILE_RENDERED
    /usr/bin/hello-node || true
    return 0
}
_hello_node_profile
unset -f _hello_node_profile
