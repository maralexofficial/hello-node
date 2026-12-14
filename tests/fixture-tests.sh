#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Real-tool fixture tests (audit M-11): fake docker/apt binaries,
# a real openssl certificate, menu interaction through a PTY.

fixture_tmp="$(mktemp -d)"
mkdir -p "$fixture_tmp/bin" "$fixture_tmp/certs/example.test"
cat > "$fixture_tmp/bin/docker" <<'EOS'
#!/usr/bin/env bash
case "$1" in
    info) exit 0 ;;
    ps)
        case "$*" in
            *health=unhealthy*) printf 'c3\n' ;;
            *-a*) printf 'c1\nc2\nc3\n' ;;
            *) printf 'c1\nc2\n' ;;
        esac ;;
esac
EOS
cat > "$fixture_tmp/bin/apt" <<'EOS'
#!/usr/bin/env bash
printf 'Listing...\n'
printf 'openssl/bookworm-security 3.0.1 amd64 [upgradable]\n'
printf 'security-misc/bookworm 1.0 amd64 [upgradable]\n'
printf 'curl/bookworm 7.0 amd64 [upgradable]\n'
EOS
chmod +x "$fixture_tmp/bin/docker" "$fixture_tmp/bin/apt"
openssl req -x509 -newkey rsa:2048 -nodes -days 5 \
    -keyout "$fixture_tmp/key.pem" \
    -out "$fixture_tmp/certs/example.test/cert.pem" \
    -subj "/CN=example.test" >/dev/null 2>&1
cat > "$fixture_tmp/config" <<EOF
CERT_CHECK_ENABLED=1
CERT_DIR="$fixture_tmp/certs"
BACKUP_CHECK_ENABLED=0
EOF
PATH="$fixture_tmp/bin:$PATH" \
    HELLO_NODE_CONFIG="$fixture_tmp/config" \
    HELLO_NODE_CACHE="$fixture_tmp/status" \
    bash src/hello-node-collect >/dev/null 2>&1
fixture_cache="$(cat "$fixture_tmp/status" 2>/dev/null)"
if printf '%s' "$fixture_cache" | grep -q 'CACHE_DOCKER_TOTAL=3' && \
        printf '%s' "$fixture_cache" | grep -q 'CACHE_DOCKER_RUNNING=2' && \
        printf '%s' "$fixture_cache" | grep -q 'CACHE_DOCKER_UNHEALTHY=1' && \
        printf '%s' "$fixture_cache" | grep -q 'CACHE_UPDATES_TOTAL=3' && \
        printf '%s' "$fixture_cache" | grep -q 'CACHE_UPDATES_SECURITY=1' && \
        printf '%s' "$fixture_cache" | grep -q 'CACHE_CERT_NAME=example.test' && \
        printf '%s' "$fixture_cache" | grep -qE 'CACHE_CERT_MIN_DAYS=[0-5]'; then
    ok "fixtures: docker/apt/openssl collector parsing (M-11, L-03, L-04)"
else
    bad "fixtures: docker/apt/openssl collector parsing (M-11, L-03, L-04)"
    printf '%s\n' "$fixture_cache"
fi

# Menu interaction through a real PTY (script), answering q.
if command -v script >/dev/null 2>&1; then
    menu_out="$(printf 'q' | script -qec \
        "bash -c '. src/lib/config.sh; . src/lib/colors.sh; . src/lib/menu.sh; MENU_TIMEOUT=2; hn_menu'" \
        /dev/null 2>/dev/null)"
    if printf '%s' "$menu_out" | grep -q 'Menu'; then
        ok "fixtures: menu prompt via PTY, q quits (M-11)"
    else
        bad "fixtures: menu prompt via PTY, q quits (M-11)"
    fi
fi
rm -rf "$fixture_tmp"
