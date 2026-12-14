# Changelog

All notable changes to hello-node are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/),
and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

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
  figlet via apt when a font is configured (interactive only).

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
