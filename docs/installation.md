# Installation

## Install

One-liner — the piped script downloads the **pinned release** tarball
from GitHub into a temp dir, verifies its SHA-256 against the checksum
pinned in the script (`HELLO_NODE_REF` / `HELLO_NODE_TARBALL_SHA256`
at the top of `bash install.sh`), extracts it safely and runs
`bash install.sh` from there. It installs exactly that verified
release tree, never whatever `main` currently is; a checksum mismatch
aborts and installs nothing. See `docs/security.md` for the trust
model and the operator-override rules
(`HELLO_NODE_TARBALL_URL` + `HELLO_NODE_TARBALL_SHA256_OVERRIDE`):

```bash
curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/install.sh | sudo bash
# non-interactive, consenting to a figlet apt install if needed:
curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/install.sh | sudo bash -s -- --yes
```

Or from a clone:

```bash
git clone https://github.com/maralexofficial/hello-node.git
cd hello-node
sudo bash install.sh
```

The installer:

- copies program and modules to `/usr/lib/hello-node/`,
- links `/usr/bin/hello-node` and `/usr/bin/hello-node-collect`,
- installs `/etc/update-motd.d/50-hello-node`,
- creates `/etc/hello-node/config` from the generic example (only if missing),
- writes the ownership marker `/etc/hello-node/.hello-node-owned`
  (verified by content and owner on update/uninstall),
- backs up pre-existing target files to
  `/etc/hello-node/backups/foreign-YYYYMMDD-HHMMSS/` first when there
  is no valid ownership marker, so foreign files are never silently
  overwritten,
- installs and enables `hello-node-collect.timer` and fills the cache once,
- if `HEADER_FONT` is set in an already existing config but figlet is
  missing, asks (a fresh install creates the generic config without a
  font, so set `HEADER_FONT` first and re-run, or install figlet
  yourself),
  (interactive terminal only) whether to install figlet via apt.
  `bash install.sh --yes` is explicit consent and installs figlet
  non-interactively; without `--yes` and without a terminal, nothing
  is installed and the plain-text fallback is noted instead,
- generates the cached figlet banner once, so the first login shows it,
- detects known Debian MOTD leftovers (`/etc/update-motd.d/10-uname`,
  a non-empty `/etc/motd` and/or a non-empty `/etc/motd.static` —
  pam_motd appends the latter, e.g. the Debian warranty text, to the
  dynamic MOTD) and asks whether to back them up and
  disable them so only hello-node shows at login. The originals are
  moved/copied to `/etc/hello-node/backups/motd-cleanup-YYYYMMDD-HHMMSS/`
  with a manifest recording what was cleaned; `/etc/motd` and
  `/etc/motd.static` are emptied but kept, and other entries such as
  `92-unattended-upgrades` are
  never touched. `bash install.sh --yes` consents non-interactively;
  without `--yes` and without a terminal, nothing is touched and the
  leftovers are noted instead,
- offers to disable SSH's own trailing last-login line, since the
  pinboard shows the last login itself: with consent it writes
  `/etc/ssh/sshd_config.d/60-hello-node.conf` containing
  `PrintLastLog no`, records it in
  `/etc/hello-node/backups/sshd-dropin.manifest`, validates the result
  with `sshd -t` (removing the drop-in again if validation fails, so
  SSH access is never broken) and reloads the `ssh`/`sshd` unit when
  one is active. A pre-existing drop-in with other content is never
  overwritten. `--yes` consents non-interactively; without a terminal
  and without `--yes` nothing is written and it is noted instead.
  Only offered where `sshd_config.d` exists.

Then edit `/etc/hello-node/config` and log in again.

## Update

```bash
curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/update.sh | sudo bash
# or, from a clone:
sudo bash update.sh
```

The update one-liner uses the same pinned, SHA-256-verified bootstrap
as the installer and updates to exactly the pinned release.

Updates preserve the existing configuration. The ownership marker must
exist; otherwise run the installer first. Before anything is
overwritten, the current configuration and installed files (program,
modules, MOTD entry, systemd units) are backed up to
`/etc/hello-node/backups/update-YYYYMMDD-HHMMSS/` and the backup path
is printed, so a bad update can be rolled back by copying files back.
Backups (update, MOTD cleanup, foreign files) are pruned to the
newest 5 per type; backup directories are mode `700`.
`bash update.sh --yes` behaves like the installer's `--yes` (consent
to a figlet apt install when a font is configured, to backing up
and disabling Debian MOTD leftovers if they reappeared, and to the
SSH `PrintLastLog` drop-in).

## Uninstall

```bash
sudo bash uninstall.sh           # keeps /etc/hello-node/config
sudo bash uninstall.sh --yes     # also restore MOTD entries, remove SSH drop-in
sudo bash uninstall.sh --purge   # removes the configuration too
```

Uninstall refuses to run without the ownership marker and requires typing
`REMOVE`. If the installer backed up Debian MOTD entries, uninstall
asks whether to restore them (`10-uname` back with its original
permissions, `/etc/motd` and `/etc/motd.static` content back).
Content that changed since the backup is kept as-is (and the backup
is retained) instead of being overwritten;
`bash uninstall.sh --yes`
restores non-interactively, and without a terminal and without
`--yes` the backup is kept and noted. If the installer created the
SSH `PrintLastLog` drop-in, uninstall likewise offers to remove it
(re-enabling SSH's own last-login line) and reloads sshd. Without
`--purge`, the configuration and backups in `/etc/hello-node/` are
kept; `--purge` removes them as well, including the MOTD backups,
and removes the SSH drop-in.

All three scripts (`bash install.sh`, `bash update.sh`,
`bash uninstall.sh`) document their flags via `--help` and reject
unknown arguments.

## Packaging / testing

All installer scripts honor `DESTDIR`, so they can be tested or packaged
without touching the real system (the root check is skipped in DESTDIR
mode; never point `DESTDIR` at a real system root):

```bash
DESTDIR=/tmp/hello-node-root bash install.sh
```
