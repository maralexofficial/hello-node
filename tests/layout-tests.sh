#!/usr/bin/env bash
# Layout/banner/mail tests, sourced by tests/run-tests.sh.
# shellcheck disable=SC2154

# --- Content-aware columns: squeezed widths fall back to single -----
# Realistic long content (failed-services line left, failed-login
# line right): 62 + divider + 46 needs 111 columns, so 100/110
# must stack, 130/160/237 render side by side, and no rendered
# line ever exceeds the terminal width (no wrap).
printf 'Health\n  x Failed services: cloudflared-update.service logrotate.service\n' \
    > "$TMP/layout-left"
printf 'Pinboard\n  ? Failed logins unknown (no previous login)\n' \
    > "$TMP/layout-right"
render_at() {
    (
        . src/lib/config.sh; . src/lib/colors.sh
        . src/lib/width.sh; . src/lib/layout.sh
        hn_load_config
        COLUMNS="$1" hn_render_columns "$TMP/layout-left" "$TMP/layout-right"
    )
}
max_line_len() {
    # Character count (not bytes): status glyphs are multibyte.
    local line plain len max=0
    while IFS= read -r line; do
        plain="$(printf '%s' "$line" | sed 's/\x1b\[[0-9;]*m//g')"
        len="$(printf '%s' "$plain" | LC_ALL=C.utf8 wc -m | tr -d ' ')"
        [ "$len" -gt "$max" ] && max="$len"
    done <<EOF
$1
EOF
    printf '%s' "$max"
}
for w in 100 110; do
    out="$(render_at "$w")"
    case "$out" in *'│'*) bad "layout: $w cols single column (content needs more)" ;;
        *) ok "layout: $w cols single column (content needs more)" ;; esac
    check "layout: $w cols no line wraps" \
        test "$(max_line_len "$out")" -le "$w"
done
for w in 130 160 237; do
    out="$(render_at "$w")"
    case "$out" in *'│'*) ok "layout: $w cols two columns" ;;
        *) bad "layout: $w cols two columns" ;; esac
    check "layout: $w cols no line wraps" \
        test "$(max_line_len "$out")" -le "$w"
done
# Short content still fits two columns at the minimum width.
printf 'System\n  Uptime up 1 day\n' > "$TMP/layout-left-short"
printf 'Pinboard\n  Sessions: 1\n' > "$TMP/layout-right-short"
out="$(
    . src/lib/config.sh; . src/lib/colors.sh
    . src/lib/width.sh; . src/lib/layout.sh
    hn_load_config
    COLUMNS=100 hn_render_columns \
        "$TMP/layout-left-short" "$TMP/layout-right-short"
)"
case "$out" in *'│'*) ok "layout: short content two columns at 100" ;;
    *) bad "layout: short content two columns at 100" ;; esac

# --- Banner wider than the terminal: plain-text fallback ------------
printf '%s\n' \
    '    ___  ___  ___  ___  ___  ___  ___  ___  ___  ___  ___  ___  ___  ___  ___  ___  ___  ___' \
    '   / _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )/ _ )' \
    > "$TMP/wide-banner.txt"
printf 'HEADER_TEXT="BRAND"\nHEADER_FILE="%s"\n' "$TMP/wide-banner.txt" \
    > "$TMP/bannerconfig"
for w in 40 60 80; do
    out="$(HELLO_NODE_CONFIG="$TMP/bannerconfig" HELLO_NODE_DEMO=1 \
        COLUMNS="$w" bash src/hello-node 2>/dev/null)"
    case "$out" in *'/ _ )'*) bad "banner: $w cols falls back to plain text" ;;
        *BRAND*) ok "banner: $w cols falls back to plain text" ;;
        *) bad "banner: $w cols falls back to plain text" ;; esac
    check "banner: $w cols no line wraps" \
        test "$(max_line_len "$out")" -le "$w"
done
# Wide enough: the banner itself shows, no fallback.
out="$(HELLO_NODE_CONFIG="$TMP/bannerconfig" HELLO_NODE_DEMO=1 \
    COLUMNS=160 bash src/hello-node 2>/dev/null)"
case "$out" in *'/ _ )'*) ok "banner: 160 cols shows banner" ;;
    *) bad "banner: 160 cols shows banner" ;; esac

# --- Mail status under System -----------------------------------------
printf 'From: someone\n\nbody\n' > "$TMP/mailspool"
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_MAIL_FILE="$TMP/mailspool" \
    COLUMNS=160 bash src/hello-node 2>/dev/null)"
case "$out" in *'You have new mail'*) ok "mail: new mail shown under System" ;;
    *) bad "mail: new mail shown under System" ;; esac
: > "$TMP/mailspool"
out="$(HELLO_NODE_CONFIG="$TMP/none" HELLO_NODE_MAIL_FILE="$TMP/mailspool" \
    COLUMNS=160 bash src/hello-node 2>/dev/null)"
case "$out" in *'No new mail'*) ok "mail: empty spool shows no new mail" ;;
    *) bad "mail: empty spool shows no new mail" ;; esac
printf 'SHOW_MAIL=false\n' > "$TMP/nomailconfig"
printf 'x\n' > "$TMP/mailspool"
out="$(HELLO_NODE_CONFIG="$TMP/nomailconfig" \
    HELLO_NODE_MAIL_FILE="$TMP/mailspool" \
    COLUMNS=160 bash src/hello-node 2>/dev/null)"
case "$out" in *'new mail'*) bad "mail: SHOW_MAIL=false hides mail line" ;;
    *) ok "mail: SHOW_MAIL=false hides mail line" ;; esac

# --- RENDER_USER + deprecated MENU_USER alias --------------------------
printf 'MENU_USER="aliasuser"\n' > "$TMP/aliasconfig"
if (
    . src/lib/config.sh
    HN_CONFIG_FILE="$TMP/aliasconfig"
    hn_load_config
    [ "$RENDER_USER" = "aliasuser" ]
); then ok "config: MENU_USER alias fills RENDER_USER"
else bad "config: MENU_USER alias fills RENDER_USER"; fi
printf 'RENDER_USER="realuser"\nMENU_USER="aliasuser"\n' > "$TMP/aliasconfig2"
if (
    . src/lib/config.sh
    HN_CONFIG_FILE="$TMP/aliasconfig2"
    hn_load_config
    [ "$RENDER_USER" = "realuser" ]
); then ok "config: RENDER_USER wins over MENU_USER alias"
else bad "config: RENDER_USER wins over MENU_USER alias"; fi
