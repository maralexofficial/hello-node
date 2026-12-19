#!/usr/bin/env bash
# Login-entry lifecycle for install.sh, update.sh, uninstall.sh:
# the profile.d snippet that renders at shell start, and migration
# of the legacy pam_motd entry. Sourced by install-common.sh; uses
# its paths and safe-write helpers. pam_motd runs before sshd
# allocates the pty (empty environment, no terminal width), so the
# render moved to interactive login shells; the old entry must go
# or hello-node would render twice, once single-column.

# True when the legacy entry is hello-node's own (regular file,
# expected owner, known exec line). Foreign files are never removed.
hn_is_legacy_hello_node_entry() {
    [ -f "$HN_LEGACY_MOTD_ENTRY" ] && [ ! -L "$HN_LEGACY_MOTD_ENTRY" ] \
        || return 1
    hn_path_owner_ok "$HN_LEGACY_MOTD_ENTRY" || return 1
    grep -qx 'exec /usr/bin/hello-node' "$HN_LEGACY_MOTD_ENTRY" \
        2>/dev/null
}

# Remove the legacy /etc/update-motd.d/50-hello-node during
# install/update, backed up with a manifest so the migration is
# reversible by hand. A foreign file at that path is left alone
# and noted instead of deleted.
hn_migrate_legacy_motd_entry() {
    local stamp dir
    if [ ! -e "$HN_LEGACY_MOTD_ENTRY" ] && \
            [ ! -L "$HN_LEGACY_MOTD_ENTRY" ]; then
        return 0
    fi
    if ! hn_is_legacy_hello_node_entry; then
        printf 'Note: %s exists but is not hello-node'\''s entry;\n' \
            "$HN_LEGACY_MOTD_ENTRY"
        printf 'leaving it alone (it may render alongside hello-node).\n'
        return 0
    fi
    hn_ensure_safe_dir "$HN_ETC_DEST" 755 || return 1
    hn_ensure_safe_dir "$HN_BACKUP_ROOT" 700 || return 1
    stamp="$(date +%Y%m%d-%H%M%S)"
    dir="$HN_BACKUP_ROOT/motd-entry-$stamp"
    [ -e "$dir" ] && dir="$dir-$$"
    hn_ensure_safe_dir "$dir" 700 || return 1
    mv "$HN_LEGACY_MOTD_ENTRY" "$dir/50-hello-node"
    printf '50-hello-node\n' | hn_atomic_write "$dir/manifest" 600 \
        || return 1
    hn_tighten_backup "$dir"
    printf 'Legacy MOTD entry moved to %s (render now runs from %s).\n' \
        "$dir" "$HN_PROFILE_SNIPPET"
    hn_prune_backups motd-entry
}

# True when the installed snippet matches the manifest hash the
# installer recorded, or the snippet shipped in this tree.
hn_profile_snippet_is_ours() {
    local recorded
    [ -f "$HN_PROFILE_SNIPPET" ] && [ ! -L "$HN_PROFILE_SNIPPET" ] \
        || return 1
    if cmp -s "$HN_SRC_DIR/profile/hello-node.sh" \
            "$HN_PROFILE_SNIPPET"; then
        return 0
    fi
    [ -f "$HN_PROFILE_MANIFEST" ] && [ ! -L "$HN_PROFILE_MANIFEST" ] \
        || return 1
    recorded="$(sed -n 's/^sha256=\([0-9a-f]\{64\}\)$/\1/p' \
        "$HN_PROFILE_MANIFEST" | head -n 1)"
    [ -n "$recorded" ] || return 1
    [ "$(sha256sum "$HN_PROFILE_SNIPPET" | cut -d' ' -f1)" = "$recorded" ]
}

# Uninstall: remove the profile.d snippet and its manifest. A
# snippet the admin modified is kept and noted, never silently
# deleted. The legacy MOTD entry is not restored: it would render
# without the program files; its migration backup stays for a
# manual rollback (--purge removes it with the other backups).
hn_remove_profile_snippet() {
    if [ -e "$HN_PROFILE_SNIPPET" ] || [ -L "$HN_PROFILE_SNIPPET" ]; then
        if hn_profile_snippet_is_ours; then
            hn_safe_remove_file "$HN_PROFILE_SNIPPET"
        else
            printf 'Note: %s was modified; keeping it.\n' \
                "$HN_PROFILE_SNIPPET"
            printf 'Remove it manually to stop the login render.\n'
        fi
    fi
    hn_safe_remove_file "$HN_PROFILE_MANIFEST"
}

# Uninstall of a pre-migration installation: remove the legacy
# entry too, but only hello-node's own.
hn_remove_legacy_motd_entry() {
    if hn_is_legacy_hello_node_entry; then
        hn_safe_remove_file "$HN_LEGACY_MOTD_ENTRY"
    elif [ -e "$HN_LEGACY_MOTD_ENTRY" ] || \
            [ -L "$HN_LEGACY_MOTD_ENTRY" ]; then
        printf 'Note: %s is not hello-node'\''s entry; keeping it.\n' \
            "$HN_LEGACY_MOTD_ENTRY"
    fi
}

# Config key migration: the interactive menu was removed, so
# SHOW_MENU/MENU_TIMEOUT lines are dropped and MENU_USER (the
# render gate) is renamed to RENDER_USER. Only hello-node's own
# config file, only when something actually changes; when both
# RENDER_USER and MENU_USER exist, RENDER_USER wins and the
# alias line is dropped. The renderer also still reads the
# MENU_USER alias, so a skipped migration keeps working.
hn_migrate_config_keys() {
    local config="$HN_ETC_DEST/config" tmp
    [ -f "$config" ] && [ ! -L "$config" ] || return 0
    hn_path_owner_ok "$config" || return 0
    grep -Eq '^[[:space:]]*(SHOW_MENU|MENU_TIMEOUT|MENU_USER)=' \
        "$config" 2>/dev/null || return 0
    tmp="$(mktemp)" || return 0
    awk '
        /^[[:space:]]*RENDER_USER=/ { has_render = 1 }
        { lines[++n] = $0 }
        END {
            for (i = 1; i <= n; i++) {
                line = lines[i]
                if (line ~ /^[[:space:]]*(SHOW_MENU|MENU_TIMEOUT)=/) continue
                if (line ~ /^[[:space:]]*MENU_USER=/) {
                    if (has_render) continue
                    sub(/MENU_USER=/, "RENDER_USER=", line)
                }
                print line
            }
        }' "$config" > "$tmp" || { rm -f "$tmp"; return 0; }
    if cmp -s "$tmp" "$config"; then
        rm -f "$tmp"
        return 0
    fi
    hn_atomic_write "$config" 644 < "$tmp" || { rm -f "$tmp"; return 0; }
    rm -f "$tmp"
    printf 'Migrated config keys in %s (menu removed, MENU_USER -> RENDER_USER).\n' \
        "$config"
}
