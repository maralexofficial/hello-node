# Changelog

All notable changes to hello-node are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/),
and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Removed

- Interactive menu, completely: code, `SHOW_MENU`/`MENU_TIMEOUT`
  config keys, docs and tests. The render no longer blocks the
  login prompt waiting for a menu answer. `MENU_USER` (which had
  become the render gate) is renamed to `RENDER_USER`;
  install/update migrate the config (alias line renamed,
  obsolete menu keys dropped, `RENDER_USER` wins when both are
  set) and the renderer/snippet still read the deprecated
  `MENU_USER` alias when `RENDER_USER` is unset.

### Added

- Mail status under System ("You have new mail (N KiB)" / "No
  new mail", `SHOW_MAIL` toggle, default on): only the spool's
  existence/size is stat'ed (`$MAIL` as a plain absolute path,
  else `/var/mail/<login-user>`), content is never read.
- Installer consent offer to disable pam_mail's "You have new
  mail." line before the render (same pattern as the SSH
  `PrintLastLog` drop-in): with consent the active `pam_mail`
  line(s) in `/etc/pam.d/sshd` are commented out, the original
  is backed up with a hash manifest under
  `/etc/hello-node/backups/pam-mail-*/`, and uninstall restores
  it only when the file still matches what the installer wrote
  (foreign changes are kept and noted, never overwritten).
  Without consent (no terminal, no `--yes`) PAM is left exactly
  as found and noted — the default never touches PAM silently.

### Fixed

- Squeezed two-column layout on narrow-but-wide-enough
  terminals (e.g. ~110 columns with long health/pinboard
  lines): two columns now require `LAYOUT_MIN_WIDTH` **and**
  that left content need (clamped 48–76) + divider + pinboard
  need (clamped 36–52) really fit, otherwise clean
  single-column with the pinboard below. No rendered line
  exceeds the terminal width, so nothing wraps across the
  column boundary.
- Figlet/custom banner wider than the terminal wrapped line by
  line into garbage; it now falls back to the plain
  `HEADER_TEXT` (truncated to fit) instead.

- Two-column layout at login: the render moved from
  `/etc/update-motd.d/` (`pam_motd`) to an
  `/etc/profile.d/hello-node.sh` login snippet. Proven on a live
  host: `pam_motd` runs before sshd allocates the pty and with
  an empty environment, so no terminal width exists there and
  wide terminals fell back to 80 columns (single-column,
  pinboard below) no matter the detection chain. Interactive
  login shells know the width. The snippet renders once per
  session on a real TTY only (scp/rsync and non-interactive
  sessions never render) and only for `RENDER_USER` when
  configured (empty = every login user). Install/update migrate the legacy
  `/etc/update-motd.d/50-hello-node` entry away (hello-node's
  own only, backed up with a manifest under
  `/etc/hello-node/backups/motd-entry-*/`) so nothing renders
  twice; a foreign file there is left alone and noted.
  Uninstall removes the snippet (manifest-hash verified;
  admin-modified snippets are kept and noted) and never
  restores the legacy entry automatically. Width detection
  chain stays: controlling terminal, `SSH_TTY` (strictly
  validated, owner-checked), ancestor fds, `/dev/pts` scan for
  the newest own session, then `COLUMNS`/`tput`/80.
- Banner keeps a one-column margin on the aligned edge so
  figlet glyphs starting in column 0 no longer look clipped
  against the terminal window edge.

### Changed

- Code guard thresholds lowered to warn 250 / fail 400 lines
  (bootstrap/install/update entrypoints allowlisted). Installer
  and test files split by responsibility (`install-backup.sh`,
  `install-sshd.sh`, themed test modules); behavior unchanged.

- Bootstrap `--channel dev` no longer downloads an
  unauthenticated `main` branch archive. It runs inside a local
  git clone, pulls that clone fast-forward through its origin
  (`git pull --ff-only origin main`, deploy key / SSH alias, as
  the clone owner when run as root in someone else's clone) and
  installs from the local tree; without a clone it fails closed
  with clone instructions and installs nothing. The stable
  channel is unchanged (latest/pinned release, SHA-256 verified
  against `SHA256SUMS`); `curl`/`tar`/`sha256sum` are now
  required for stable only, dev needs `git`.

## [0.5.1] - 2026-12-15

### Fixed

- Layout on wide terminals: width is now detected from the
  controlling terminal (`stty size` on `/dev/tty`), then from
  the login pty held by an ancestor process (pam_motd may run
  without a controlling terminal), before `COLUMNS`/`tput`, so
  pam_motd logins no longer fall back to 80 columns and render
  single-column with empty space right. Missing terminals fail
  silently (no redirection error spam).
  The two columns span the full terminal width (left ~55%
  instead of a fixed 58).

### Added

- `HEADER_ALIGN` (`left`|`right`, default `left`): the banner
  is rendered full-width above the columns, aligned to the
  left or right terminal edge.
- Bootstrap repository slug derivation: `bootstrap.sh` resolves
  the `owner/repo` slug from `HELLO_NODE_REPOSITORY` (explicit
  override, wins), else from the surrounding git clone's
  `origin` (HTTPS, `git@github.com:` and SSH-alias forms), else
  the documented default `maralexofficial/hello-node`.

### Changed

- Example/test user renamed to `demo` (demo mode,
  config example, test fixtures). No runtime behavior change.

## [0.5.0] - 2026-12-15

### Changed

- Release-channel bootstrap (`bootstrap.sh`, shipped as a release
  asset) replaces the duplicated pinned-commit download blocks in
  `install.sh`/`update.sh`, following the wireguard-installer
  model. `bash bootstrap.sh install|update` defaults to the
  latest stable GitHub release, verifies the tarball against the
  release `SHA256SUMS` before extraction, checks the payload
  `VERSION` against the tag, and fails closed (no release, no
  asset or a checksum mismatch never falls back to `main`).
  `--version vX.Y.Z` pins one exact release (rollback path);
  `--channel dev` explicitly selects the unverified `main`
  development state with a visible warning. Environment
  equivalents: `HELLO_NODE_CHANNEL`, `HELLO_NODE_VERSION`.
  Selection flags/environment are consumed by the bootstrap and
  never forwarded, so the payload cannot recurse into another
  download. `install.sh`/`update.sh` are local-tree payload
  scripts now and refuse to run without their tree instead of
  downloading code themselves; the former
  `HELLO_NODE_TARBALL_URL`/`HELLO_NODE_TARBALL_SHA256_OVERRIDE`
  operator overrides are removed and rejected with a migration
  message. `scripts/build-release.sh` also emits `bootstrap.sh`
  as a separate asset and covers it in `SHA256SUMS`. Runtime
  change: needs a new release before the one-liner can use it.

## [0.4.5] - 2026-12-15

### Added

- `scripts/build-release.sh`: the single release build for manual
  releases and `release.yml`. Verifies tag/VERSION/CHANGELOG
  agreement, builds `hello-node-X.Y.Z.tar.gz` from an explicit
  runtime allowlist with normalized modes and reproducible tar
  metadata, plus `SHA256SUMS` and `RELEASE-NOTES.md` from the
  CHANGELOG section. Tooling only, no behavior change.

## [0.4.4] - 2026-12-14

### Fixed

- ShellCheck SC2015 in `scripts/install-common.sh`: the backup
  pruning guard used `A && B || return 0`; rewritten as an
  explicit `if` with identical behavior so CI ShellCheck is
  clean. One-liner pin bumped to this release tree (the
  repository is public again, so the pinned archive download
  and checksum verification work unauthenticated).

## [0.4.3] - 2026-12-14

### Fixed

- Tests + polish (audit M-11, L-01–L-08): fixture tests with fake
  docker/apt binaries, a real openssl certificate and menu
  interaction through a PTY; test suite split so no file exceeds
  the guard warning size; dead code removed; security-update
  counting matches the `-security` suite instead of any package
  name containing "security"; docker reachability is checked
  before counting; expired certificates report negative days
  (rounded away from zero, never 0); a backup file with a future
  mtime no longer counts as fresh; figlet installation runs
  `apt-get update` first (still consent-gated); screenshots and
  `__pycache__` are gitignored. Documented limits: certificate
  scan covers `*/cert.pem` under `CERT_DIR` (Let's Encrypt
  layout), GNU `date`/`find` are assumed (Debian/Ubuntu target),
  the IP line shows the first two addresses, `--yes` consents to
  all installer prompts in one go.

## [0.4.2] - 2026-12-14

### Fixed

- Correctness edges (audit M-01, M-03, M-04, M-09, M-10): terminal
  control characters are stripped from config/cache values, banner
  files and session data before printing; a stale status cache is
  flagged in Health and certificate/backup blocks show "unknown
  (stale cache)" instead of presenting old values as current;
  numeric config is strictly validated with range checks and
  defaults (threshold pairs, cert/backup days, layout width, menu
  timeout); layout counts wide glyphs, truncates overlong lines
  with an ellipsis so the pinboard divider stays put, and absurd
  `COLUMNS` values are ignored; environment overrides
  (`HELLO_NODE_CONFIG/CACHE/BANNER_CACHE/LIB/DEMO/FORCE_COLOR`) are
  ignored when running as root unless
  `HELLO_NODE_ALLOW_OVERRIDES=1` is set explicitly (tests/demo),
  and `HELLO_NODE_TTY` only applies in DESTDIR mode.

## [0.4.1] - 2026-12-14

### Security

- Root-write hardening (audit H-03, M-05, M-06, M-07): managed
  directories are created with explicit owner/mode (`/etc/hello-node`
  and cache `755`, backups `700`), symlinked or foreign-owned cache,
  banner, fingerprint, config, marker and backup paths are refused,
  and cache/banner/fingerprint/marker/drop-in writes are atomic
  (temp file + rename) instead of following pre-planted symlinks.
  Installed files get explicit modes (libraries/units/config `644`,
  binaries/MOTD entry `755`). Backups are pruned to the newest 5 per
  type (update, MOTD cleanup, foreign files).
- Collector unit sandboxing (audit M-06): `ProtectSystem=strict`,
  `NoNewPrivileges`, `PrivateTmp`, `PrivateDevices`,
  `ProtectHome=read-only`, kernel/clock/hostname protections and a
  reduced `CapabilityBoundingSet`; only the cache (plus Docker/D-Bus
  sockets and apt state) stays writable. See `docs/security.md` for
  what is deliberately not set and why.
- Installer overwrite protection (audit M-07): without a valid
  ownership marker, pre-existing target files are backed up to
  `/etc/hello-node/backups/foreign-YYYYMMDD-HHMMSS/` before anything
  is overwritten; update/uninstall verify the marker content and
  owner; MOTD restore keeps content that changed since the backup
  (and keeps the backup) instead of overwriting it.

## [0.4.0] - 2026-12-14

### Security

- One-liner bootstrap is pinned and verified (audit H-01): the piped
  `bash install.sh` / `bash update.sh` no longer downloads unpinned
  `main`. Both scripts pin a release commit (`HELLO_NODE_REF`) and the
  SHA-256 of its GitHub archive tarball (`HELLO_NODE_TARBALL_SHA256`)
  and verify the checksum with `sha256sum` before extracting or
  running anything; a mismatch or a missing `sha256sum` aborts and
  installs nothing. Extraction rejects absolute paths, `..`
  components and link/device entries and uses
  `tar --no-same-owner --no-same-permissions` into a fresh temp dir.
  `HELLO_NODE_REPO_URL` is removed; `HELLO_NODE_TARBALL_URL` is only
  accepted together with `HELLO_NODE_TARBALL_SHA256_OVERRIDE`
  (operator-supplied checksum, with a printed warning) — there is no
  way to skip verification. Piped detection now keys off `$0` not
  being a script file, so running the one-liner from a directory that
  happens to contain `scripts/install-common.sh` still bootstraps.

## [0.3.2] - 2026-12-14

### Fixed

- Pinboard distinguishes "Failed logins unknown (no previous
  login)" from "(no fresh collector cache)".

## [0.3.1] - 2026-12-14

### Fixed

- Login stays fast (audit M-08) and failed-login counting is honest
  (audit M-02): the root collector now caches bounded failed-SSH-login
  events (`epoch:user`, last 30 days, max 1000, password/publickey/
  invalid-user patterns), failed systemd services, and the newest
  backup timestamp. The renderer only reads the cache — no
  `journalctl`, `systemctl`, or recursive `find` at login. When the
  cache is missing, stale (older than 2 hours), or the collector
  could not read the journal, the pinboard shows "Failed logins
  unknown" instead of a false "No failed logins". Events after the
  previous login appear at the next collector run (timer ~20 min).

## [0.3.0] - 2026-12-14

### Added

- Last login integrated into the pinboard SSH block ("Last login:
  YYYY-MM-DD HH:MM from <source>", "first login" when there is no
  earlier entry), read from wtmp for the derived login user; the
  current session is skipped. With the pinboard disabled it appears
  in the left column instead. `SHOW_LAST_LOGIN` still toggles it.
- Installer offers to disable SSH's own trailing last-login line via
  `/etc/ssh/sshd_config.d/60-hello-node.conf` (`PrintLastLog no`),
  same consent pattern as the MOTD cleanup (`--yes` or interactive
  prompt; noted and skipped without a terminal). The drop-in is
  recorded in a manifest, validated with `sshd -t` (removed again on
  failure), sshd is reloaded when a unit is active, foreign drop-in
  content is never overwritten, and uninstall offers to remove it
  (`--purge` removes it).

### Fixed

- Login identity no longer comes from `$USER` (unset/root under
  pam_motd, spoofable): the user is derived from the controlling
  terminal's owner with utmp/`logname` fallback. This fixes the
  missing last-login block, failed-login counting for the wrong
  user, and the `MENU_USER` check (audit H-02).
- Failed-login counting filters password/publickey/invalid-user
  failures for the derived user since the previous login and shows
  "unknown" instead of a false "No failed logins" when the journal
  is not readable (audit M-02, renderer part).

## [0.2.1] - 2026-12-14

### Fixed

- System MOTD cleanup also covers a non-empty `/etc/motd.static`
  (pam_motd appends it, e.g. the Debian warranty text, to the dynamic
  MOTD): install/update detect it, back it up into the same
  timestamped `motd-cleanup-*` directory with a manifest entry, and
  empty it; uninstall restore brings its content back.

## [0.2.0] - 2026-12-14

### Added

- System MOTD cleanup: install/update detect known Debian MOTD
  leftovers (`/etc/update-motd.d/10-uname`, non-empty `/etc/motd`) and
  offer to back them up to
  `/etc/hello-node/backups/motd-cleanup-YYYYMMDD-HHMMSS/` (with a
  manifest) and disable them so only hello-node shows. `--yes` is
  consent; without a terminal and without `--yes` nothing is touched
  and the leftovers are noted. Other entries such as
  `92-unattended-upgrades` are never touched. Uninstall offers to
  restore the backed-up entries (`--yes` restores non-interactively);
  `--purge` deletes the MOTD backups as well.

- Installer aligned to the project template: curl one-liners for
  install and update (the piped script downloads the repo tarball
  into a temp dir and runs `bash install.sh` / `bash update.sh` from
  there), a timestamped backup of config and installed files in
  `/etc/hello-node/backups/` before every update, `--yes` for
  non-interactive consent to the figlet apt install, and `--help`
  on all three installer scripts.

- Optional figlet banner: `HEADER_FONT` (e.g. `slant`) renders
  `HEADER_TEXT` as ASCII art. Generated once at install/update time and
  by the collector, cached with a config fingerprint; the MOTD only
  reads the cache. Missing figlet or an invalid/unknown font falls back
  silently to the plain text header. The installer offers to install
  figlet via apt when a font is configured (interactive prompt, or
  `--yes` as non-interactive consent).

## [0.1.0] - 2026-12-14

### Added

- Two-column MOTD: main column (header, system, health, last login) and
  pinboard column (SSH security, resource thresholds, certificate expiry,
  backup status), single-column fallback on narrow terminals.
- Generic configuration in `/etc/hello-node/config`, parsed as data and
  never executed; sensible defaults, config only overrides.
- `SERVER_NAME=auto|overwrite` with `SERVER_NAME_OVERWRITE`.
- Health logic: ✓ when good, ⚠/✗ only when something is pending.
- Status cache filled by `hello-node-collect` via systemd timer
  (updates, reboot, Docker, certificates) so login stays fast.
- Interactive menu only on a real TTY for the configured user, with timeout.
- Installer suite: `bash install.sh`, `bash update.sh` (preserves config),
  `bash uninstall.sh` (ownership marker + typed confirmation).
