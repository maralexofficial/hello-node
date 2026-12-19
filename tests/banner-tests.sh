#!/usr/bin/env bash
# Figlet banner tests, sourced by tests/run-tests.sh
# (split out for the code guard, warn 250 / fail 400).

# --- Figlet banner (fake figlet in PATH) --------------------------------------
mkdir -p "$TMP/bin"
cat > "$TMP/bin/figlet" <<FAKEEOF
#!/usr/bin/env bash
printf 'call\n' >> "$TMP/figlet-calls"
font=""
while [ \$# -gt 0 ]; do
    case "\$1" in -f) font="\$2"; shift 2 ;; --) shift; break ;; *) break ;; esac
done
[ "\$font" = "unknownfont" ] && exit 1
printf 'FIGLET[%s]:%s\n' "\$font" "\$*"
FAKEEOF
chmod +x "$TMP/bin/figlet"
cat > "$TMP/figconfig" <<'EOF'
HEADER_TEXT="MARALEX"
HEADER_FONT="slant"
SERVER_NAME=overwrite
SERVER_NAME_OVERWRITE="node1"
EOF
run_collect() {
    PATH="$TMP/bin:$PATH" HELLO_NODE_CONFIG="$TMP/figconfig" \
        HELLO_NODE_CACHE="$TMP/status" \
        HELLO_NODE_BANNER_CACHE="$TMP/banner" \
        bash src/hello-node-collect >/dev/null 2>&1
}
run_motd() {
    HELLO_NODE_CONFIG="$TMP/figconfig" HELLO_NODE_DEMO=1 COLUMNS=120 \
        HELLO_NODE_BANNER_CACHE="$TMP/banner" \
        bash src/hello-node 2>/dev/null
}
run_collect
check "figlet banner cached by collector" grep -q 'FIGLET\[slant\]:MARALEX' "$TMP/banner"
out="$(run_motd)"
case "$out" in *"FIGLET[slant]:MARALEX"*) ok "cached figlet banner shown" ;;
    *) bad "cached figlet banner shown" ;; esac
run_collect
check "banner cache reused (figlet called once)" \
    test "$(grep -c . "$TMP/figlet-calls")" = "1"
sed -i 's/HEADER_TEXT="MARALEX"/HEADER_TEXT="NODE2"/' "$TMP/figconfig"
run_collect
check "fingerprint change regenerates banner" grep -q 'FIGLET\[slant\]:NODE2' "$TMP/banner"
check "figlet called again after change" \
    test "$(grep -c . "$TMP/figlet-calls")" = "2"
sed -i 's/HEADER_TEXT="NODE2"/HEADER_TEXT="MARALEX"/' "$TMP/figconfig"

# HEADER_FILE wins over figlet
printf 'FILEBANNER\n' > "$TMP/banner.txt"
printf 'HEADER_FILE="%s"\n' "$TMP/banner.txt" >> "$TMP/figconfig"
out="$(run_motd)"
case "$out" in *FILEBANNER*) ok "HEADER_FILE wins over figlet" ;;
    *) bad "HEADER_FILE wins over figlet" ;; esac
sed -i '/HEADER_FILE/d' "$TMP/figconfig"

# Invalid font name: ignored, plain text, no injection
cat > "$TMP/figconfig" <<EOF
HEADER_TEXT="MARALEX"
HEADER_FONT="slant;touch $TMP/pwned2"
EOF
run_collect
out="$(run_motd)"
check "invalid font not executed" test ! -e "$TMP/pwned2"
case "$out" in *FIGLET*) bad "invalid font falls back to plain text" ;;
    *MARALEX*) ok "invalid font falls back to plain text" ;;
    *) bad "invalid font falls back to plain text" ;; esac

# Unknown font: figlet fails, stale cache dropped, plain text shown
cat > "$TMP/figconfig" <<'EOF'
HEADER_TEXT="MARALEX"
HEADER_FONT="unknownfont"
EOF
run_collect
check "unknown font drops stale banner cache" test ! -e "$TMP/banner"
out="$(run_motd)"
case "$out" in *MARALEX*) ok "unknown font shows plain text" ;;
    *) bad "unknown font shows plain text" ;; esac

# Figlet missing entirely: silent fallback, no error in MOTD.
# PATH with only the tools the collector needs, and no figlet.
cat > "$TMP/figconfig" <<'EOF'
HEADER_TEXT="MARALEX"
HEADER_FONT="slant"
EOF
mkdir -p "$TMP/nobin"
for tool in bash dirname mkdir mktemp chmod mv rm date grep tail cut \
        basename sha256sum cat sed tr hostname uname stat id chown; do
    ln -sf "$(command -v "$tool")" "$TMP/nobin/$tool"
done
err="$(PATH="$TMP/nobin" HELLO_NODE_CONFIG="$TMP/figconfig" \
    HELLO_NODE_CACHE="$TMP/status" HELLO_NODE_BANNER_CACHE="$TMP/banner" \
    bash src/hello-node-collect 2>&1 >/dev/null)"
if [ -z "$err" ]; then ok "missing figlet: collector silent"
else bad "missing figlet: collector silent"; fi
check "missing figlet: no banner cache" test ! -e "$TMP/banner"
out="$(run_motd)"
case "$out" in *MARALEX*) ok "missing figlet: plain text header" ;;
    *) bad "missing figlet: plain text header" ;; esac

