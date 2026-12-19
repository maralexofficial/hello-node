# hello-node

A generic, reusable interactive MOTD for Linux servers (Debian/Ubuntu focus).

Two columns at login: the main stuff on the left (header, system values,
health checks) and a small **pinboard** on the right (SSH security
including last login, resource thresholds, certificate expiry, backup
status). Narrow
terminals fall back to a single column with the pinboard below.

Everything is configurable per server — branding, server name and role,
accent color, module toggles, thresholds. Nothing is hardcoded; the shipped
example configs (including a Maralex-branded one) are only examples.

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Canonical paths](#canonical-paths)
- [Configuration](#configuration)
- [How it works](#how-it-works)
- [Uninstallation](#uninstallation)
- [Development](#development)
- [Documentation](#documentation)
- [License](#license)

## Features

- **Left column:** optional banner (plain text, figlet ASCII art via
  `HEADER_FONT`, or your own banner file), server name/role, uptime, load, RAM,
  disk, IP addresses, health checks (✓ when good, ⚠/✗ only when something
  is actually pending), Docker status, updates, failed services.
- **Pinboard (right):** last login (date/time and source), failed SSH
  logins since then, active
  sessions and who is logged in, disk/RAM/swap/load threshold status
  (✓ < 80 %, ⚠ ≥ 80 %, ✗ ≥ 90 %, configurable), certificate expiry
  warnings (< 14 days, read from cert files only, no network), backup age.
- **Fast login:** expensive checks (updates, Docker, certificates) run in a
  systemd timer every ~20 minutes into a status cache; the MOTD only reads
  the cache.
- **Mail status** under System ("You have new mail" / "No new mail",
  spool existence/size only, content is never read). The installer
  always disables pam_mail's own notice before the render
  (`--keep-pam-mail` opts out).
- **Content-aware layout:** two columns only when left column +
  pinboard + divider really fit the terminal; otherwise clean
  single column, pinboard below, nothing wraps. A banner wider
  than the terminal falls back to the plain header text.
- **Self-checking modules:** no Docker installed → no Docker block, no
  error, no empty line. Same for certificates and backup.
- `NO_COLOR` respected, color support auto-detected.

## Requirements

- Debian or Ubuntu with `/etc/profile.d/` login snippets (other distros may work)
- Bash, coreutils, `free`, `df`; optional: Docker, systemd, OpenSSL,
  figlet (only for the `HEADER_FONT` banner; the installer offers to
  install it when a font is configured)

## Installation

One-liner — `bootstrap.sh` is a release asset and the one
release-channel mechanism: it resolves the latest stable GitHub
release, verifies the tarball against the release `SHA256SUMS`
before extraction, and installs from the verified tree (see
`docs/security.md`). `--version vX.Y.Z` pins one exact release.
`--channel dev` explicitly selects the unverified `main`
development state, but only from a local git clone: run inside
the clone, the bootstrap pulls it fast-forward through its
origin and installs from the local tree; without a clone it
fails closed with clone instructions. There is no
unauthenticated branch-archive download:

```bash
curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- install
```

Or from a clone:

```bash
git clone https://github.com/maralexofficial/hello-node.git
cd hello-node
sudo bash install.sh
```

Then adjust `/etc/hello-node/config` to your server and log in again.
`bash install.sh --yes` runs non-interactively and consents to
installing figlet via apt when `HEADER_FONT` is configured but figlet
is missing, and to backing up and disabling existing Debian MOTD
entries (`10-uname`, `/etc/motd`, `/etc/motd.static`) so only
hello-node shows, and to disabling SSH's own trailing last-login line
via an sshd drop-in (`/etc/ssh/sshd_config.d/60-hello-node.conf`,
`PrintLastLog no`) since the pinboard shows the last login itself;
without `--yes` these happen only after an interactive prompt, and
without a terminal they are skipped and noted.

Update to the latest stable release (configuration is preserved;
the current config and installed files are backed up to
`/etc/hello-node/backups/update-YYYYMMDD-HHMMSS/` first).
`--version vX.Y.Z` pins/rolls back to one exact release:

```bash
curl -fsSL https://github.com/maralexofficial/hello-node/releases/latest/download/bootstrap.sh | sudo bash -s -- update
# or, from a clone:
sudo bash update.sh
```

All installer scripts document their flags via `--help`.

## Canonical paths

| Path | Purpose |
| --- | --- |
| `/etc/hello-node/config` | Per-server configuration |
| `/usr/lib/hello-node/` | Program and modules |
| `/usr/bin/hello-node` | Login renderer (symlink into `/usr/lib/hello-node/`) |
| `/usr/bin/hello-node-collect` | Status cache collector (symlink) |
| `/etc/profile.d/hello-node.sh` | Login snippet: renders once in interactive login shells (real TTY, `RENDER_USER` gate) |
| `/var/cache/hello-node/status` | Status cache (written by timer) |
| `/var/cache/hello-node/banner` (+ `.fingerprint`) | Cached figlet banner |
| `/etc/hello-node/.hello-node-owned` | Ownership marker (uninstall/update guard) |
| `/etc/systemd/system/hello-node-collect.*` | Collector service + timer |
| `/etc/hello-node/backups/` | Timestamped backups, mode `700`, newest 5 per type kept (update, MOTD cleanup, foreign files) |
| `/etc/ssh/sshd_config.d/60-hello-node.conf` | Optional drop-in disabling SSH's own last-login line (only with consent) |

## Configuration

See [docs/configuration.md](docs/configuration.md) for every key.
Example configs live in `config/` (generic) and `config/examples/`
(Maralex branding as an example only).

Server name modes:

```ini
SERVER_NAME=auto                    # auto = hostname is the server name
                                    # overwrite = manual server name is set
SERVER_NAME_OVERWRITE="myserver"    # the manual name, wins in overwrite mode
```

## How it works

See [docs/architecture.md](docs/architecture.md) and
[docs/security.md](docs/security.md). Short version: small Bash modules,
one responsibility per file; the config is parsed as data and never
executed; the collector timer fills the cache so login stays fast.

## Uninstallation

```bash
sudo bash uninstall.sh           # keeps the configuration
sudo bash uninstall.sh --yes     # also restore MOTD entries, remove SSH drop-in
sudo bash uninstall.sh --purge   # also removes the configuration
```

Uninstall requires the ownership marker and typing `REMOVE`. It
removes the profile.d login snippet (kept and noted instead when
the admin modified it; the legacy `/etc/update-motd.d/` entry is
never restored automatically). If the
installer backed up Debian MOTD entries, uninstall offers to restore
them, and offers to remove the SSH `PrintLastLog` drop-in if it
created one; `--purge` deletes those backups and removes the drop-in.

## Development

```bash
bash tests/run-tests.sh
python3 scripts/guard.py .
shellcheck -x install.sh update.sh uninstall.sh scripts/install-common.sh scripts/install-backup.sh scripts/install-motd.sh scripts/install-sshd.sh scripts/install-profile.sh scripts/install-pam-mail.sh profile/hello-node.sh src/hello-node src/hello-node-collect src/lib/*.sh tests/run-tests.sh tests/bootstrap-tests.sh tests/collector-tests.sh tests/hardening-tests.sh tests/layout-tests.sh tests/installer-pam-tests.sh
```

Demo rendering with fake data:

```bash
HELLO_NODE_DEMO=1 COLUMNS=120 bash src/hello-node
```

## Documentation

- [Architecture](docs/architecture.md)
- [Configuration](docs/configuration.md)
- [Installation](docs/installation.md)
- [Security](docs/security.md)
- [Releasing](docs/releasing.md)

## License

MIT — see [LICENSE](LICENSE).
