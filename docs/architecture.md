# Architecture

hello-node is plain Bash (4+), split into small modules with one
responsibility per file. There is no build step. Beyond Bash and
coreutils it uses common Debian/Ubuntu tools when present (`free`,
`df`, `last`, `who`, `systemctl`, `journalctl`, `tput`) and optional
ones only for their feature (figlet, Docker, OpenSSL, apt). GNU
coreutils/util-linux specifics are assumed (e.g. `date -d`,
`find -printf`, `last -F`); other distros may work but are untested.

## Components

| Component | Responsibility |
| --- | --- |
| `src/hello-node` | Renderer: loads config/cache, assembles the two columns, starts the menu on a real TTY |
| `src/hello-node-collect` | Collector: expensive checks (updates, reboot, Docker, certificates) into the status cache |
| `src/lib/config.sh` | Defaults + config parser (data only, whitelist) |
| `src/lib/colors.sh` | Colors, `NO_COLOR`, threshold status |
| `src/lib/layout.sh` | Two-column layout, single-column fallback |
| `src/lib/cache.sh` | Cache defaults and loading |
| `src/lib/header.sh` | Banner (file / cached figlet / text), server name/role |
| `src/lib/banner.sh` | figlet banner cache + fingerprint (collector/installer only) |
| `src/lib/system.sh` | Uptime, load, RAM, disk, IPs; resource percentages |
| `src/lib/health.sh` | Health checks, updates, Docker, services |
| `src/lib/identity.sh` | Login user from TTY owner, previous login from wtmp |
| `src/lib/pinboard.sh` | Pinboard: SSH security, thresholds, certificates, backup |
| `src/lib/menu.sh` | Interactive TTY menu |
| `motd/50-hello-node` | `/etc/update-motd.d/` entry point |
| `systemd/hello-node-collect.*` | Collector service + timer (~20 min) |

## Data flow

1. The systemd timer runs `hello-node-collect`, which writes
   `/var/cache/hello-node/status` atomically (temp file + rename).
2. At login, `/etc/update-motd.d/50-hello-node` runs the renderer.
3. The renderer reads config + cache, collects live values
   (uptime, load, memory, disk, sessions, failed services, last login,
   failed-login count from the journal, backup age) and prints left column and
   pinboard side by side — or stacked when the terminal is narrower than
   `LAYOUT_MIN_WIDTH`.
4. On a real TTY (and only for `MENU_USER` when set), the menu is offered
   with `MENU_TIMEOUT` seconds to answer.

## Design rules

- Generic first: no hardcoded host, user, IP, domain or provider.
- Config is parsed as data, never executed (see security.md).
- Every module self-checks relevance and stays silent when not applicable.
- Health logic: ✓ when good, ⚠/✗ only when something is pending.
- Login must stay fast: nothing expensive runs at login time.
