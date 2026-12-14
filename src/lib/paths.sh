#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are used across modules
# Safe root-write paths (audit H-03): directories we write to as root
# must not be symlinks or foreign-owned, and files are replaced
# atomically (temp file in the same directory + rename), never
# written through a pre-planted symlink.

# UID that must own managed paths: root for the real installer /
# collector, the invoking user in DESTDIR/test mode.
hn_expected_uid() {
    id -u
}

hn_path_owner_ok() {
    local owner
    owner="$(stat -c %u "$1" 2>/dev/null)" || return 1
    [ "$owner" = "$(hn_expected_uid)" ]
}

# hn_ensure_safe_dir <dir> <mode>: create if missing, refuse
# symlinks, non-directories and foreign-owned directories, then
# enforce owner (root when running as root) and mode.
hn_ensure_safe_dir() {
    local dir="$1" mode="$2"
    [ -L "$dir" ] && return 1
    if [ -e "$dir" ] && [ ! -d "$dir" ]; then
        return 1
    fi
    mkdir -p "$dir" 2>/dev/null || return 1
    [ -L "$dir" ] && return 1
    [ -d "$dir" ] || return 1
    hn_path_owner_ok "$dir" || return 1
    if [ "$(id -u)" -eq 0 ]; then
        chown root:root "$dir" 2>/dev/null || return 1
    fi
    chmod "$mode" "$dir" 2>/dev/null || return 1
}

# hn_atomic_write <target> <mode>: stdin becomes the new content.
# Refuses a symlinked target or directory; the rename replaces the
# directory entry itself, so a symlink is never followed.
hn_atomic_write() {
    local target="$1" mode="$2" dir tmp
    dir="$(dirname "$target")"
    [ -L "$dir" ] && return 1
    [ -d "$dir" ] || return 1
    hn_path_owner_ok "$dir" || return 1
    [ -L "$target" ] && return 1
    if [ -e "$target" ] && [ ! -f "$target" ]; then
        return 1
    fi
    tmp="$(mktemp "$dir/.hello-node.XXXXXX")" || return 1
    if ! cat > "$tmp"; then
        rm -f "$tmp"
        return 1
    fi
    chmod "$mode" "$tmp" || { rm -f "$tmp"; return 1; }
    if [ "$(id -u)" -eq 0 ]; then
        chown root:root "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
    fi
    mv -f "$tmp" "$target"
}

# hn_safe_copy_file <src> <dest> <mode>: atomic copy, no symlink
# following on either side.
hn_safe_copy_file() {
    local src="$1" dest="$2" mode="$3"
    [ -L "$src" ] && return 1
    [ -f "$src" ] || return 1
    hn_atomic_write "$dest" "$mode" < "$src"
}

# Remove a regular file or symlink (the link itself); refuse dirs.
hn_safe_remove_file() {
    local target="$1"
    [ -e "$target" ] || [ -L "$target" ] || return 0
    if [ -d "$target" ] && [ ! -L "$target" ]; then
        return 1
    fi
    rm -f "$target"
}

# Refuse recursive removal through a symlinked directory.
hn_safe_remove_tree() {
    local target="$1"
    [ -e "$target" ] || [ -L "$target" ] || return 0
    [ -L "$target" ] && return 1
    rm -rf "$target"
}
