# Installation

## Install

One-liner — the piped script downloads the repo tarball from GitHub
into a temp dir and runs `bash install.sh` from there (no local files
assumed; the repo URL is the `HELLO_NODE_REPO_URL` variable at the top
of the script and can be overridden):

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
- writes the ownership marker `/etc/hello-node/.hello-node-owned`,
- installs and enables `hello-node-collect.timer` and fills the cache once,
- if `HEADER_FONT` is set in the config but figlet is missing, asks
  (interactive terminal only) whether to install figlet via apt.
  `bash install.sh --yes` is explicit consent and installs figlet
  non-interactively; without `--yes` and without a terminal, nothing
  is installed and the plain-text fallback is noted instead,
- generates the cached figlet banner once, so the first login shows it.

Then edit `/etc/hello-node/config` and log in again.

## Update

```bash
curl -fsSL https://raw.githubusercontent.com/maralexofficial/hello-node/main/update.sh | sudo bash
# or, from a clone:
sudo bash update.sh
```

Updates preserve the existing configuration. The ownership marker must
exist; otherwise run the installer first. Before anything is
overwritten, the current configuration and installed files (program,
modules, MOTD entry, systemd units) are backed up to
`/etc/hello-node/backups/update-YYYYMMDD-HHMMSS/` and the backup path
is printed, so a bad update can be rolled back by copying files back.
`bash update.sh --yes` behaves like the installer's `--yes` (consent
to a figlet apt install when a font is configured).

## Uninstall

```bash
sudo bash uninstall.sh           # keeps /etc/hello-node/config
sudo bash uninstall.sh --purge   # removes the configuration too
```

Uninstall refuses to run without the ownership marker and requires typing
`REMOVE`. It never touches anything outside the canonical paths.
Without `--purge`, the configuration and update backups in
`/etc/hello-node/` are kept; `--purge` removes them as well.

All three scripts (`bash install.sh`, `bash update.sh`,
`bash uninstall.sh`) document their flags via `--help` and reject
unknown arguments.

## Packaging / testing

All installer scripts honor `DESTDIR`, so they can be tested or packaged
without touching the real system:

```bash
DESTDIR=/tmp/hello-node-root bash install.sh
```
