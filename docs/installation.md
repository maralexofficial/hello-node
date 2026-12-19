# Installation

## Install

One-liner — `bootstrap.sh` is a release asset and the one
release-channel mechanism. It resolves the **latest stable GitHub
release** through the API (tarball and `SHA256SUMS` always from the
same tag), verifies the tarball SHA-256 against `SHA256SUMS` before
extraction, checks the payload `VERSION` against the tag, extracts
safely and runs `bash install.sh` from the verified tree. A missing
release, a missing asset or a checksum mismatch aborts and installs
nothing — there is never a silent fallback to `main` (fail closed).
`--version vX.Y.Z` pins one exact release. `--channel dev`
explicitly selects the unverified `main` development state with a
visible warning, but only from a local git clone (see below).
Environment equivalents: `HELLO_NODE_CHANNEL`,
`HELLO_NODE_VERSION`. Selection flags/environment are consumed by
the bootstrap and never forwarded. See `docs/security.md`:

The repository slug (`owner/repo`) is resolved in this order:
`HELLO_NODE_REPOSITORY` (explicit slug override) wins; otherwise,
when the bootstrap runs inside or near a git clone, the slug is
derived from that clone's `origin` (`git remote get-url origin`;
HTTPS, `git@github.com:` and SSH-alias `git@<alias>:` forms), so
forks work without editing the script; with no clone or an
unparseable origin it falls back to the documented default
`maralexofficial/hello-node`. An invalid explicit override aborts.

```bash
curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- install
# non-interactive, consenting to a figlet apt install if needed:
curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- install --yes
```

Or from a clone:

```bash
git clone https://github.com/maralexofficial/hello-node.git
cd hello-node
sudo bash install.sh
```

The dev channel is the clone path through the bootstrap: inside
a clone, `sudo bash bootstrap.sh install --channel dev` (or
`update`) pulls the clone fast-forward through its origin
(`git pull --ff-only origin main`, so a deploy key or SSH alias
bound to the clone keeps working) and then installs from the
local tree. Dev never downloads an unauthenticated branch
archive; without a surrounding clone it aborts with clone
instructions and installs nothing. The download tools (`curl`,
`tar`, `sha256sum`) are required for the stable channel only;
dev needs `git`.

The installer:

- copies program and modules to `/usr/lib/hello-node/`,
- links `/usr/bin/hello-node` and `/usr/bin/hello-node-collect`,
- installs `/etc/profile.d/hello-node.sh`, the login snippet that
  renders hello-node once in interactive login shells on a real
  TTY (only for `RENDER_USER` when configured; empty = every login
  user; scp/rsync and non-interactive sessions never render).
  The render deliberately does not live in `/etc/update-motd.d/`:
  `pam_motd` runs before sshd allocates the pty and with an empty
  environment, so the terminal width cannot be detected there,
- migrates a legacy `/etc/update-motd.d/50-hello-node` entry from
  an older installation away: hello-node's own entry is moved to
  `/etc/hello-node/backups/motd-entry-YYYYMMDD-HHMMSS/` with a
  manifest (pruned to the newest 5), so nothing renders twice. A
  foreign file at that path is left alone and noted instead,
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
  Only offered where `sshd_config.d` exists,
- offers to disable pam_mail's "You have new mail." line, since
  hello-node shows the mail status in the System block: with
  consent it comments the active `pam_mail` line(s) in
  `/etc/pam.d/sshd` out, backing the original up to
  `/etc/hello-node/backups/pam-mail-YYYYMMDD-HHMMSS/` with a
  manifest (hashes of original and modified content). Everything
  else in the file stays byte-equal; a symlinked pam file is
  left alone. `--yes` consents non-interactively; without a
  terminal and without `--yes` pam_mail is kept exactly as found
  and noted instead (the default never touches PAM silently).
- migrates obsolete config keys: `MENU_USER` is renamed to
  `RENDER_USER` (when both exist, `RENDER_USER` wins and the
  alias line is dropped) and `SHOW_MENU`/`MENU_TIMEOUT` lines
  are removed. The renderer also still reads the `MENU_USER`
  alias, so an unmigrated config keeps working.

Then edit `/etc/hello-node/config` and log in again.

## Update

```bash
curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- update
# or, from a clone:
sudo bash update.sh
```

The update one-liner uses the same release-channel bootstrap as the
installer and updates to the latest stable release.
`bash bootstrap.sh update --version vX.Y.Z` pins one exact release —
that is also the rollback path. Inside a clone,
`sudo bash bootstrap.sh update --channel dev` pulls the clone
through its origin first and updates from the local tree (the
development state, not for production). `bash install.sh`/`bash update.sh`
themselves are local-tree payload scripts: they never download
anything and refuse to run without their tree.

Updates preserve the existing configuration. The ownership marker must
exist; otherwise run the installer first. Before anything is
overwritten, the current configuration and installed files (program,
modules, profile.d snippet, legacy MOTD entry if present,
 systemd units) are backed up to
`/etc/hello-node/backups/update-YYYYMMDD-HHMMSS/` and the backup path
is printed, so a bad update can be rolled back by copying files back.
Backups (update, MOTD cleanup, foreign files) are pruned to the
newest 5 per type; backup directories are mode `700`.
`bash update.sh --yes` behaves like the installer's `--yes` (consent
to a figlet apt install when a font is configured, to backing up
and disabling Debian MOTD leftovers if they reappeared, to the
SSH `PrintLastLog` drop-in and to disabling pam_mail).

## Uninstall

```bash
sudo bash uninstall.sh           # keeps /etc/hello-node/config
sudo bash uninstall.sh --yes     # also restore MOTD entries + pam file, remove SSH drop-in
sudo bash uninstall.sh --purge   # removes the configuration too
```

Uninstall refuses to run without the ownership marker and requires typing
`REMOVE`. It removes the `/etc/profile.d/hello-node.sh` snippet
(verified against the manifest hash recorded at install time; a
snippet the admin modified is kept and noted instead of silently
deleted) and, for a pre-migration installation, hello-node's own
legacy `/etc/update-motd.d/50-hello-node` entry. The legacy entry
is never restored automatically — it would render without the
program files; its migration backup under
`/etc/hello-node/backups/motd-entry-*/` stays for a manual
rollback and is removed by `--purge` with the other backups. If the installer backed up Debian MOTD entries, uninstall
asks whether to restore them (`10-uname` back with its original
permissions, `/etc/motd` and `/etc/motd.static` content back).
Content that changed since the backup is kept as-is (and the backup
is retained) instead of being overwritten;
`bash uninstall.sh --yes`
restores non-interactively, and without a terminal and without
`--yes` the backup is kept and noted. If the installer created the
SSH `PrintLastLog` drop-in, uninstall likewise offers to remove it
(re-enabling SSH's own last-login line) and reloads sshd. If the
installer disabled pam_mail, uninstall offers to restore
`/etc/pam.d/sshd` from its backup — only when the file still
matches what the installer wrote; a file changed meanwhile is
kept and noted, never overwritten. Without `--purge`, the
configuration and backups in `/etc/hello-node/` are kept;
`--purge` removes them as well, including the MOTD backups,
removes the SSH drop-in and restores the pam file.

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
