# Audit — hello-node 0.2.1 (2026-12-14)

Complete audit requested by the maintainer: security, code structure,
tests, dependencies, correctness, plus a documentation check against
the code. Analysis only — no code behavior was changed and nothing was
pushed. Documentation errors found were corrected locally (listed at
the end).

**Status update (0.4.3, 2026-12-14):** Phase 5 complete: M-11
fixture tests (fake docker/apt, real openssl cert, PTY menu) and
L-01–L-08 fixed or documented as accepted limits in 0.4.3. All
audit phases done; remaining verification is the real-login
screenshot (pam_motd context) and CI once quota/runner allows.
Phase 4 complete (0.4.2): M-01,
M-03, M-04, M-09 and M-10 fixed in 0.4.2 (escape stripping, stale
cache flagging, numeric validation, layout truncation/width,
root env-override rules). Remaining after phase 4: M-11, L-01–L-08. Phase 3 complete (0.4.1): H-03,
M-05, M-06 and M-07 fixed in 0.4.1 (safe root-write paths with
owner/mode enforcement and atomic writes, explicit installed-file
modes, backup pruning to the newest 5 per type, collector systemd
sandboxing, foreign-file backup on install, marker content/owner
verification, restore keeps changed MOTD content). Remaining after phase 3:
M-01, M-03, M-04, M-09–M-11, L-01–L-08 (0 High, 6 Medium, 8 Low).
Phase 1 complete. H-02 fixed
in 0.3.0 (identity from TTY owner, last login integrated into the
pinboard, SSH `PrintLastLog` drop-in with consent). M-02 and M-08
fixed in 0.3.1: the root collector caches bounded failed-login
events, failed services, and backup age; the renderer only reads
the cache and shows "unknown" for missing/stale cache. Phase 2
complete: H-01 fixed in 0.4.0 (pinned release commit + SHA-256
verification before extraction, safe tar extraction, override only
with operator-supplied checksum; see the H-01 entry below).
Phase 2 remaining at that point: H-03, M-01, M-03–M-07,
M-09–M-11, L-01–L-08 (1 High, 9 Medium, 8 Low).

## Summary

| Severity | Count |
| --- | --- |
| Critical | 0 |
| High | 3 |
| Medium | 11 |
| Low | 8 |

Verified state at audit time: **105 tests passed, 0 failed**
(`bash tests/run-tests.sh`); **guard OK** with 2 warnings
(`tests/run-tests.sh` 471 lines over the 400 warn threshold, 5
duplicated blocks from the install/update pipe bootstrap). ShellCheck
was **not** run in this audit environment (not installed there); the
last recorded clean ShellCheck run was during the 0.2.1 build.

The core design holds up: config and cache are parsed as data against
a whitelist and never executed, the figlet font is validated and
passed as an argument, uninstall requires marker + typed `REMOVE`,
MOTD cleanup backs up before disabling, and modules stay silent when
not applicable. The findings below are mostly about execution
context, supply chain, and edge-case correctness — not about the
basic architecture.

## High

### H-01 — One-liner installs unpinned `main` as root without integrity check

**Fixed in 0.4.0 (2026-12-14):** `bash install.sh` and
`bash update.sh` pin `HELLO_NODE_REF` (release commit) and
`HELLO_NODE_TARBALL_SHA256` (SHA-256 of that commit's GitHub
archive tarball), verify the checksum before extraction
(mismatch or missing `sha256sum` aborts, installs nothing),
reject absolute/`..`/link tar entries, and extract with
`tar --no-same-owner --no-same-permissions` into a fresh temp
dir. `HELLO_NODE_REPO_URL` was removed;
`HELLO_NODE_TARBALL_URL` requires
`HELLO_NODE_TARBALL_SHA256_OVERRIDE` and prints an operator-
override warning. Residual GitHub/TLS trust is documented in
`docs/security.md`; the release/pin-bump procedure is in
`docs/releasing.md`. The original finding follows.

- Location: `install.sh` / `update.sh` bootstrap (lines ~41–58).
- Evidence: the piped script downloads
  `$HELLO_NODE_REPO_URL/archive/refs/heads/main.tar.gz` (both URL parts
  overridable via environment), extracts with `tar -xzf` as root
  (no `--no-same-owner` / `--no-same-permissions`), and runs the
  extracted `install.sh` as root. No checksum, no signature, no
  version pin.
- Impact: anyone who can influence the tarball (compromised repo or
  account, malicious `HELLO_NODE_TARBALL_URL` in a sudo environment
  that preserves variables) gets root code execution on every server
  that runs the one-liner. This is the standard curl|bash risk, but
  for a public repo it should be a conscious, documented decision.
- Suggested fix: pin the one-liner to a release tag, publish a
  SHA-256 of the tarball and verify it in the bootstrap, extract with
  `--no-same-owner --no-same-permissions`, and document the residual
  trust in GitHub/TLS in `docs/security.md`.

### H-02 — Renderer identity comes from `$USER`, which is wrong under pam_motd and spoofable

- Location: `src/hello-node` (menu user check),
  `src/lib/health.sh` `hn_module_last_login`,
  `src/lib/pinboard.sh` `hn_failed_logins_since_last` — all use
  `${USER:-$(id -un)}`.
- Evidence: on node1 and node2 the "Last login" block never appeared
  at real login (observed 2026-12-14), while demo rendering shows it.
  `pam_motd` runs `/etc/update-motd.d/` scripts in a context where
  `USER` is unset or `root`, so `last -1 root` is empty, the
  failed-login count is computed for the wrong user, and the
  `MENU_USER` check compares against an unreliable value. Separately,
  any user can set `USER=<menu-user>` in their environment and pass
  the menu check.
- Impact: last-login and SSH-security pinboard silently wrong/absent
  in the real login path; menu user restriction is cosmetic, not a
  control (menu is display-only, so impact is limited, but the docs
  present it as a restriction).
- Suggested fix: determine the login user from the TTY owner
  (`stat -c %U "$(tty)"` / `who am i`) with `id -un` fallback, never
  from `$USER`; verify on a real server what pam_motd provides
  (`PAM_USER` is not exported to update-motd scripts on Debian).

### H-03 — Root-written cache/banner/backup paths: no ownership/mode enforcement, symlink-following write

**Fixed in 0.4.1:** `src/lib/paths.sh` provides safe-dir creation
(owner/mode enforcement, symlink/foreign-owner refusal) and atomic
writes; installer, collector and banner cache use it throughout.

- Location: `src/lib/banner.sh` `hn_banner_refresh`
  (`hn_banner_fingerprint > "$HN_BANNER_FINGERPRINT"` follows
  symlinks), `src/hello-node-collect` `hn_write_cache`,
  `scripts/install-common.sh` (`mkdir -p` for cache, etc, backups).
- Evidence: directories are created with `mkdir -p` and never
  `chown`/`chmod`ed; if `/var/cache/hello-node` (or the fingerprint
  file inside it) is pre-planted by a local user as a symlink or
  writable directory before install/first collector run, the root
  collector truncates/writes through the symlink. The status cache
  itself uses temp-file + rename (safe), the fingerprint does not.
- Impact: local user → root file truncation (fingerprint content is
  a hex hash, so overwrite content is limited) and cache/banner
  spoofing shown to every login user.
- Suggested fix: installer creates `/var/cache/hello-node`,
  `/etc/hello-node` and `backups/` with explicit `install -d -o root
  -g root -m 755` (backups `700`), collector refuses symlinked cache
  dir/files, fingerprint written via temp-file + rename like the
  cache.

## Medium

### M-01 — Terminal escape injection through displayed strings

**Fixed in 0.4.2:** control characters stripped at parse/print time.

Config values (`HEADER_TEXT`, `SERVER_ROLE`, `SERVER_NAME_OVERWRITE`),
`HEADER_FILE` content, cache values (`CACHE_CERT_NAME` from a
directory name), failed-service names, `who` user names and the
`last` line are printed raw. Embedded ANSI/OSC escapes in any of
them reach the terminal of everyone who logs in. Fix: strip control
characters from all externally sourced strings before printing.

### M-02 — Failed-login counting is unreliable

`src/lib/pinboard.sh`: (a) an unprivileged login user usually cannot
read the ssh/sshd journal, so the count is silently `0` and the
pinboard claims "No failed logins"; (b) the `/var/log/auth.log`
fallback never runs when `journalctl` exists, because `grep -c`
always prints a number (including `0`), so `count` is never empty;
(c) if it did run, it would count the whole file, not "since last
login"; (d) only `Failed password` is counted — publickey failures
and invalid-user attempts are missed; (e) the `last -F` timestamp is
parsed by fixed field positions, which shift with host/session
formats. Fix: count in the root collector into the cache (it can
read the journal), or document the limitation and show "unknown"
instead of a false ✓.

### M-03 — Stale cache is presented as current

**Fixed in 0.4.2:** stale cache flagged; cert/backup show unknown.

`CACHE_COLLECTED_AT` is written but never checked. If the timer dies
or the collector fails, reboot/update/Docker/cert lines keep showing
old values indefinitely with no age hint. Fix: warn when the cache
is older than e.g. 2× the timer interval.

### M-04 — Numeric validation gaps

**Fixed in 0.4.2:** strict unsigned/signed parsing + range checks.

`hn_num` accepts `-5` and a lone `-` (the latter makes `[ -ge ]`
print errors at login); warn > crit thresholds, negative
`CERT_WARN_DAYS`/`LAYOUT_MIN_WIDTH`, and huge or `0` `MENU_TIMEOUT`
are not validated. Fix: strict `^[0-9]+$` plus range checks in
`hn_load_config`.

### M-05 — Installed file modes and backup hygiene

**Fixed in 0.4.1:** explicit modes everywhere, backups `700` and
pruned to the newest 5 per type.

Only the two binaries and the MOTD entry get an explicit `chmod 755`.
Library files, systemd units, the config and all backups inherit
source mode + umask; config and backups are world-readable by
default, and update/MOTD backups accumulate without rotation. Fix:
explicit modes in `hn_install_files` (config `644` or `600`,
backups dir `700`), document or implement backup pruning.

### M-06 — Collector unit has no systemd sandboxing

**Fixed in 0.4.1:** sandboxing directives added (see
`docs/security.md` for the deliberate exceptions); not yet verified
against a real Docker/journal host.

`hello-node-collect.service` runs as root with only `Nice` and idle
I/O scheduling. It executes `apt`, `docker`, `openssl`, `figlet` and
reads config-controlled paths (`CERT_DIR`, `BACKUP_PATH` is
renderer-side). Fix: add `NoNewPrivileges`, `ProtectSystem`,
`PrivateTmp`, `CapabilityBoundingSet=` etc. after checking what
Docker/apt access needs; consider a dedicated user + docker group
instead of root.

### M-07 — Installer overwrites pre-existing files; marker content unverified; restore overwrites changed MOTD content

**Fixed in 0.4.1:** foreign files are backed up before install,
marker content/owner is verified, restore keeps changed content.

`hn_install_files` unconditionally replaces `/usr/bin/hello-node*`
symlinks, the MOTD entry and the units (install has no backup, only
update does). The ownership marker is checked for existence only,
not content. MOTD restore keeps a reappeared `10-uname` but
overwrites `/etc/motd`/`motd.static` content that changed since the
backup, contrary to the code comment. Fix: refuse or back up on
install when foreign files exist, verify marker content, apply the
keep-if-changed rule to all three entries.

### M-08 — Login-time work contradicts the "fast login" claim

The renderer runs `journalctl --since <last login>` (unbounded on
busy servers), `systemctl --failed`, `last`, `who`, and a recursive
`find` over `BACKUP_PATH` at every login. Fix: move failed-login
counting (and optionally backup age) into the collector cache.

### M-09 — Layout width calculation

**Fixed in 0.4.2:** wide-glyph counting, truncation, COLUMNS sanity.

`hn_visible_len` counts characters, not terminal cells: `📌`/`✓`/`⚠`
and other wide glyphs misalign the divider; left-column lines wider
than the fixed 58 columns (long banner, long failed-service list)
push the pinboard right; `COLUMNS` from the environment is trusted
as-is. Fix: cap/wrap left lines, compute width conservatively, or
accept and document.

### M-10 — Environment override surface

**Fixed in 0.4.2:** root ignores overrides unless explicitly allowed; documented.

`HELLO_NODE_CONFIG/CACHE/BANNER_CACHE/LIB/DEMO/FORCE_COLOR` (renderer
+ collector) and `HELLO_NODE_REPO_URL/TARBALL_URL/TTY` (installer)
are undocumented. `HELLO_NODE_DEMO=1` renders fake health data;
`HELLO_NODE_FORCE_COLOR=1` overrides `NO_COLOR`. Harmless for the
user's own session, but surprising in a root collector/installer
context. Fix: honor overrides only when not running as root (except
DESTDIR test mode), document them.

### M-11 — Test coverage gaps

105 tests cover config parsing/injection, layout, thresholds, figlet
(fake binary), installer flags, one-liner bootstrap (local tarball),
MOTD cleanup/restore/purge in DESTDIR. Untested: real journal/auth.log
parsing, Docker collector, OpenSSL cert parsing, menu interaction on
a TTY, last-login/sessions/failed-services against real tools, cache
staleness, symlink/permission cases, invalid numeric config, malicious
tarball, pam_motd execution context (H-02 would have been caught by a
real-login test). Fix: add fixture-based collector tests (fake
`docker`/`openssl`/`journalctl` in PATH, like the existing fake
figlet/apt) and a documented manual real-server checklist.

## Low

- L-01: Guard warnings — `tests/run-tests.sh` 471 lines (split by
  area), 5 duplicated blocks = the install/update pipe bootstrap
  (extract or accept with allowlist reason + expiry).
  Update 0.4.0: the verified bootstrap (H-01) is duplicated verbatim
  in `bash install.sh` / `bash update.sh` on purpose — a piped script
  is standalone and cannot source shared code before the download is
  verified, so extraction is not possible. Accepted via `guard.json`
  allowlist entries (reason + expiry 2027-06-14) with
  `duplicate_fail_blocks` capped at the exact current count (71), so
  any new duplication still fails the guard.
- L-02: Dead/unused code — `HN_SWAP_USED/TOTAL` collected, never
  shown; duplicated `# shellcheck source=lib/header.sh` comment in
  `src/hello-node`; empty trailing argument in the header role line.
- L-03: Update counting heuristic — `grep -ci security` matches
  package names containing "security"; phased updates counted as
  available; `apt list` without a prior `apt-get update` reflects
  possibly stale lists.
- L-04: Docker collector counts containers before checking
  `docker info` (race, wasted calls); "unhealthy" only covers
  containers with healthchecks.
- L-05: Certificate days use integer division truncating toward
  zero (expired <1 day shows `0`, not negative); only `*/cert.pem`
  is considered; `date -d` is GNU-only.
- L-06: Backup age with future mtime shows negative age as ✓;
  `find -printf` is GNU-only; IP line shows the first two
  `hostname -I` addresses (may be Docker/private); session count
  counts every utmp entry (tmux/screen duplicates).
- L-07: figlet install runs `apt-get install -y` without
  `apt-get update` (fails on stale lists); `--yes` bundles two
  consents (figlet apt install + MOTD cleanup) into one flag.
- L-08: `screenshots/` lives in the working tree but not in the repo
  (binary); decide whether it belongs in git or `.gitignore`.

## Dependencies and platform assumptions

Bash 4+ (`mapfile`, `printf -v`, arrays), GNU coreutils/util-linux
(`date -d/-Is`, `stat -c`, `find -printf`, `df -P`, `last -F/-w`,
`hostname -I`), procps (`free`, `uptime -p`), `tput`. Optional:
figlet (silent plain-text fallback), Docker, OpenSSL, apt,
systemd/journalctl. Debian/Ubuntu focus is honest; other distros are
untested. No vendored code, no network at login.

## Documentation check

Checked README + `docs/*` + CHANGELOG against code and config:
every config key is documented with the correct default; installer
flags (`--yes`/`--help`/`--purge`), one-liners, cleanup/restore
including `motd.static`, canonical paths, timer interval (~20 min +
randomized delay), menu behavior and thresholds all match the code.
All docs invoke scripts as `bash script.sh`; English only; README is
an entry point with contents and links; no stale test-count claims;
`VERSION` (0.2.1) and CHANGELOG are consistent.

Corrections made locally (docs only, not pushed):

1. `README.md`, `docs/releasing.md`: ShellCheck command now includes
   `-x` and `scripts/install-common.sh` (was missing).
2. `README.md`: canonical paths completed (banner cache +
   fingerprint, ownership marker; `/usr/bin/*` noted as symlinks).
3. `docs/architecture.md`: removed the false "no dependency beyond
   coreutils" claim; documented Bash 4+/GNU assumptions; renderer
   live-value list completed (journal, failed services, backup age).
4. `docs/security.md`: menu has no destructive actions at all (was:
   "nothing destructive without confirmation"); collector also
   writes the banner cache (was: "only writes the status cache");
   noted missing systemd sandboxing with a pointer to this audit.
5. `docs/configuration.md`: `magenta`/`purple` accent aliases and
   unknown-color fallback; accepted boolean values
   (`true/yes/1/on`); full `HEADER_FONT` validation rule.
6. `docs/installation.md`: figlet prompt only fires when
   `HEADER_FONT` is set in an already existing config (fresh installs
   get the generic config without a font); DESTDIR root-check note.
7. `CHANGELOG.md`: 0.2.0 figlet entry said "(interactive only)" —
   corrected to prompt or `--yes` consent.

## Proposed fix phases (after maintainer approval)

1. **Identity + pinboard truth** (H-02, M-02, M-08): login user from
   TTY owner; failed-login counting into the root collector cache;
   show "unknown" instead of false ✓; verify last-login on a real
   server.
2. **Supply chain** (H-01): pin one-liner to a tag, checksum
   verification, safe tar extraction, document trust model.
3. **Root-write hardening** (H-03, M-05, M-06, M-07): explicit
   ownership/modes for cache/etc/backups, symlink-safe fingerprint,
   systemd sandboxing, install-time overwrite protection, marker
   content check, restore keep-if-changed for all entries.
4. **Correctness edges** (M-01, M-03, M-04, M-09, M-10): strip
   control characters, cache-age warning, numeric validation,
   layout width, env-override rules.
5. **Tests + polish** (M-11, L-01…L-08): fixture-based collector
   tests, split test file, guard allowlist for bootstrap duplicates,
   dead-code removal, backup rotation.

## Not verified in this audit

- Real pam_motd execution context on node1/node2 (H-02 root cause is
  strongly indicated by the missing last-login block but not proven
  on the server).
- Journal/auth.log counting, Docker collector and cert parsing
  against real server data; menu on a real TTY.
- ShellCheck (not installed in the audit environment).
- Behavior on non-Debian/Ubuntu systems.
