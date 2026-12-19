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
| `src/hello-node` | Renderer: loads config/cache, assembles the two columns |
| `src/hello-node-collect` | Collector: expensive/privileged checks (updates, reboot, Docker, certificates, failed services, backup age, failed-login events) into the status cache |
| `src/lib/config.sh` | Defaults + config parser (data only, whitelist) |
| `src/lib/colors.sh` | Colors, `NO_COLOR`, threshold status |
| `src/lib/layout.sh` | Content-aware two-column layout, single-column fallback |
| `src/lib/cache.sh` | Cache defaults and loading |
| `src/lib/header.sh` | Banner (file / cached figlet / text), server name/role |
| `src/lib/banner.sh` | figlet banner cache + fingerprint (collector/installer only) |
| `src/lib/paths.sh` | Safe root-write paths: owner/mode enforcement, symlink refusal, atomic writes |
| `src/lib/system.sh` | Uptime, load, RAM, disk, IPs, mail status; resource percentages |
| `src/lib/health.sh` | Health checks, updates, Docker, services |
| `src/lib/identity.sh` | Login user from TTY owner, previous login from wtmp |
| `src/lib/pinboard.sh` | Pinboard: SSH security, thresholds, certificates, backup |
| `src/lib/width.sh` | Terminal width detection (own terminals only) |
| `profile/hello-node.sh` | `/etc/profile.d/` login snippet: renders once in interactive login shells (real TTY, `RENDER_USER` gate) |
| `systemd/hello-node-collect.*` | Collector service + timer (~20 min) |

## Data flow

1. The systemd timer runs `hello-node-collect` as root, which writes
   `/var/cache/hello-node/status` atomically (temp file + rename).
   Expensive or privileged checks live here: updates, reboot flag,
   Docker, certificates, failed systemd services, newest backup
   timestamp (recursive `find` over `BACKUP_PATH`), and failed SSH
   logins. For the latter the collector caches bounded events
   (`epoch:user`, last 30 days, max 1000) plus a status flag, because
   only root can reliably read the ssh journal.
2. At login, the `/etc/profile.d/hello-node.sh` snippet runs the
   renderer in interactive login shells on a real TTY (once per
   session, only for `RENDER_USER` when configured; scp/rsync and
   other non-interactive sessions never render). The render used
   to live in `/etc/update-motd.d/`, but `pam_motd` runs before
   sshd allocates the pty and with an empty environment, so the
   terminal width is unknowable there and wide terminals fell
   back to 80 columns (single-column layout). In the login shell
   the width is known. Install/update migrate the legacy
   `/etc/update-motd.d/50-hello-node` entry away (backed up with
   a manifest) so nothing renders twice.
3. The renderer reads config + cache and collects only cheap live
   values (uptime, load, memory, disk, sessions, previous login from
   wtmp). It never runs `journalctl`, `systemctl`, or `find`; the
   failed-login count "since last login" is computed from the cached
   events. If the cache is missing, stale (older than 2 hours), or
   the collector could not read the journal, the pinboard shows
   "Failed logins unknown" instead of a false zero. Trade-off:
   failures since the previous login appear at the next collector
   run (timer ~20 minutes), not instantly.
4. The renderer prints left column and pinboard side by side when
   the terminal is at least `LAYOUT_MIN_WIDTH` wide and both
   columns' content needs plus the divider fit; otherwise stacked
   (pinboard below). A banner wider than the terminal falls back
   to the plain header text. There is no interactive menu: the
   render never blocks the login prompt.

## Design rules

- Generic first: no hardcoded host, user, IP, domain or provider.
- Config is parsed as data, never executed (see security.md).
- Every module self-checks relevance and stays silent when not applicable.
- Health logic: ✓ when good, ⚠/✗ only when something is pending.
- Login must stay fast: nothing expensive runs at login time.
