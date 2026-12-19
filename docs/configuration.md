# Configuration

Configuration file: `/etc/hello-node/config`
Format: `KEY=value` per line, `#` comments, optional double quotes.
The file is parsed as data and never executed; unknown keys are ignored.
Every key is optional — sensible defaults apply, config only overrides.

## Branding

| Key | Default | Meaning |
| --- | --- | --- |
| `HEADER_TEXT` | empty | Banner text shown at the top |
| `HEADER_FONT` | empty | figlet font (e.g. `slant`) rendering `HEADER_TEXT` as ASCII art; empty = plain text |
| `HEADER_FILE` | empty | Path to an ASCII banner file (wins over figlet and `HEADER_TEXT`) |
| `HEADER_ALIGN` | `left` | Banner alignment above the columns: `left` or `right` (anything else = `left`) |
| `SERVER_NAME` | `auto` | `auto` = hostname is the server name; `overwrite` = manual name |
| `SERVER_NAME_OVERWRITE` | empty | Manual server name, wins in `overwrite` mode |
| `SERVER_ROLE` | empty | Role shown next to the name, e.g. `Production` |
| `ACCENT_COLOR` | `cyan` | `black red green yellow blue violet cyan white` (`magenta`/`purple` = violet; unknown = cyan) |

`NO_COLOR` is respected and color support is auto-detected.

With `HEADER_FONT` set, the banner is rendered by
[figlet](https://www.figlet.org/) **once** — at install/update time and
by the collector timer — and cached in `/var/cache/hello-node/banner`
(with a fingerprint of font + text next to it, so changing either
regenerates it). The login render itself only reads the cache and never runs
figlet at login. If figlet is not installed or the font is unknown, the
header silently falls back to the plain `HEADER_TEXT`. Invalid font
names (anything outside `A-Za-z0-9_-`, a leading `-`/`_`, or longer
than 64 characters) are ignored the same way.

Boolean keys accept `true`, `yes`, `1` or `on`; anything else is false.

## Modules

| Key | Default | Meaning |
| --- | --- | --- |
| `SHOW_SYSTEM` | `true` | Uptime, load, RAM, disk, IPs |
| `SHOW_HEALTH` | `true` | Health block (reboot, updates, Docker, services) |
| `SHOW_DOCKER` | `true` | Docker line inside health (silent without Docker) |
| `SHOW_UPDATES` | `true` | Update line inside health |
| `SHOW_SERVICES` | `true` | Failed-services line inside health |
| `SHOW_LAST_LOGIN` | `true` | Previous login (date/time + source) in the pinboard SSH block |
| `SHOW_PINBOARD` | `true` | Right-hand pinboard column |
| `SHOW_MAIL` | `true` | Mail status line under System (spool existence/size only) |
| `RENDER_USER` | empty | Login render only for this user (empty = every interactive login user) |

`MENU_USER` is the deprecated alias of `RENDER_USER` (from before
the interactive menu was removed): it is still read when
`RENDER_USER` is unset, `RENDER_USER` wins when both are set, and
install/update migrate the config (`MENU_USER` renamed to
`RENDER_USER`, obsolete `SHOW_MENU`/`MENU_TIMEOUT` lines dropped).
The mail spool is `$MAIL` when it is a plain absolute path, else
`/var/mail/<login-user>`; only existence and size are checked,
mail content is never read.

## Thresholds (percent)

`DISK_WARN_PERCENT`/`DISK_CRIT_PERCENT`, `RAM_*`, `SWAP_*`, `LOAD_*`
(each `80`/`90` by default). Load percent is the 1-minute load average
relative to the CPU count. Status: ✓ below warn, ⚠ at/above warn,
✗ at/above crit.

## Certificates and backup

| Key | Default | Meaning |
| --- | --- | --- |
| `CERT_DIR` | `/etc/letsencrypt/live` | Directory with `*/cert.pem` files |
| `CERT_WARN_DAYS` | `14` | Warn when a certificate expires in fewer days |
| `BACKUP_PATH` | empty | Backup file or directory (empty = no backup block) |
| `BACKUP_MAX_AGE_DAYS` | `7` | Warn when the newest backup is older |

Certificate expiry is read from the cert files by the collector;
no network access is involved.

## Layout

| Key | Default | Meaning |
| --- | --- | --- |
| `LAYOUT_MIN_WIDTH` | `100` | Below this terminal width: single column |

The banner is rendered full-width above the two columns; the
columns span the whole terminal width (left column ~55%, pinboard
right). Two columns are used only when the terminal is at least
`LAYOUT_MIN_WIDTH` wide **and** the content really fits: left
column need (content width, clamped 48–76) + divider + pinboard
need (clamped 36–52) must not exceed the terminal width,
otherwise the render is single-column with the pinboard below.
No rendered line ever exceeds the terminal width, so nothing
wraps across the column boundary. A banner wider than the
terminal falls back to the plain `HEADER_TEXT` instead of
wrapping line by line (without a text, banner lines truncate). The render runs from the `/etc/profile.d/hello-node.sh`
login snippet in interactive login shells, where the terminal
size is known (`pam_motd` runs before sshd allocates the pty and
with an empty environment, so no width exists there). Terminal
width is detected from the controlling terminal (`stty size` on
`/dev/tty`), then `SSH_TTY`, then the login pty held by an
ancestor process, then a scan of `/dev/pts` for the newest own
session, then `COLUMNS`, then `tput cols`, falling back to 80.

## Identity and last login

The login user is derived from the owner of the controlling terminal
device (falling back to `who am i` / `logname` from utmp, then the real
uid) — never from the `USER` environment variable, which is
spoofable. The profile.d snippet gates the render on `RENDER_USER`
by reading it from the config as data and comparing it with
`id -un`. The previous login (the current
session is skipped) is read from wtmp via `last`; with no earlier entry
the pinboard shows "first login". Failed SSH logins since then are
counted from collector-cached journal events for that user (the
collector runs as root every ~20 minutes; failures appear at the
next collector run). When the cache is missing/stale or the journal
was not readable, the pinboard honestly shows "unknown" instead of a
false "No failed logins". If the pinboard is disabled, the last login moves
to the left column.

## Environment overrides (development/testing)

`HELLO_NODE_CONFIG`, `HELLO_NODE_CACHE`, `HELLO_NODE_BANNER_CACHE`,
`HELLO_NODE_LIB`, `HELLO_NODE_DEMO=1` (fake data) and
`HELLO_NODE_FORCE_COLOR=1` are honored for non-root users and when
`HELLO_NODE_ALLOW_OVERRIDES=1` is set explicitly. Running as root
(root login render, collector timer) they are ignored unless
explicitly allowed, so login output cannot be redirected or faked
through the environment. Numeric values are range-checked;
out-of-range values fall back to the documented defaults.
