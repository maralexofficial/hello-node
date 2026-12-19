# Security

- **Release-channel bootstrap (supply chain).** Remote install/update
  goes through `bootstrap.sh`, shipped as a release asset and fetched
  from `releases/latest/download/bootstrap.sh`. It resolves the
  latest stable GitHub release through the API (tarball and
  `SHA256SUMS` always from the same tag), verifies the tarball
  SHA-256 against `SHA256SUMS` **before** extracting or running
  anything, checks the payload `VERSION` against the tag, and aborts
  — installing nothing — on a missing release, a missing asset, a
  checksum mismatch or a missing `sha256sum`. There is never a
  silent fallback to `main` (fail closed). `--version vX.Y.Z` pins
  one exact release (also the rollback path); `--channel dev` is the
  explicit, visibly warned opt-in to the unverified `main`
  development state, and it never downloads an unauthenticated
  branch archive: it only runs inside a local git clone, pulls
  that clone fast-forward through its origin (deploy key / SSH
  alias from the clone, as the clone owner when the bootstrap
  runs as root in someone else's clone) and installs from the
  local tree. Without a clone it fails closed with clone
  instructions. Extraction rejects absolute paths, `..`
  components and link/device entries and runs
  `tar --no-same-owner --no-same-permissions` into a fresh temp
  directory. Selection flags/environment (`HELLO_NODE_CHANNEL`,
  `HELLO_NODE_VERSION`) are consumed by the bootstrap and stripped
  before the payload runs, so it cannot recurse into another
  download.
- **Payload scripts never download.** `bash install.sh` /
  `bash update.sh` run their local tree only; piped without a tree
  they refuse and point at the bootstrap. The pre-0.5.0
  pinned-commit blocks and the `HELLO_NODE_TARBALL_URL` /
  `HELLO_NODE_TARBALL_SHA256_OVERRIDE` operator overrides are gone;
  setting them aborts with a migration message instead of being
  silently ignored.
- **Residual trust.** The release-channel model still trusts GitHub
  and TLS for delivering `bootstrap.sh` itself and the release
  assets (review the bootstrap before piping it into a root shell,
  as with any `curl | bash`). What it removes is the moving target:
  production installs a tagged, checksum-verified release, never
  whatever `main` happens to be. For a stronger guarantee, clone the
  repository, review the tree, and run `sudo bash install.sh` from
  the clone.
- **Config is data, never code.** `/etc/hello-node/config` and the status
  cache are parsed line by line against a key whitelist. They are never
  sourced, `eval`ed or otherwise executed, so a malicious or broken config
  cannot run commands at login time.
- **Terminal escapes.** Control characters are stripped from
  config/cache values, banner files and session data before
  printing, so embedded ANSI/OSC sequences cannot reach the
  terminal of everyone who logs in.
- **Environment overrides.** `HELLO_NODE_CONFIG`, `HELLO_NODE_CACHE`,
  `HELLO_NODE_BANNER_CACHE`, `HELLO_NODE_LIB`, `HELLO_NODE_DEMO` and
  `HELLO_NODE_FORCE_COLOR` are honored for non-root users (own
  session/demo) and with explicit `HELLO_NODE_ALLOW_OVERRIDES=1`
  (tests). A root renderer/collector ignores them, so a stray
  environment cannot redirect paths or fake demo data at login.
  `HELLO_NODE_TTY` only applies in DESTDIR test mode.
- **No secrets.** hello-node needs no credentials and stores none. The
  cache contains only counts and dates and is world-readable by design.
- **No network at login.** Certificate expiry is read from local cert
  files; update/Docker checks run in the collector timer, not at login.
- **Identity.** The login user is derived from the owner of the
  controlling terminal device (utmp/`logname` fallback), never from
  the `USER` environment variable, which is spoofable.
  Last-login and failed-login counting use this derived
  identity; the profile.d snippet gates the render on
  `MENU_USER` (read from the config as data) against `id -un`.
- **Menu safety.** The interactive menu only appears on a real TTY, only
  for `MENU_USER` when configured, and times out after `MENU_TIMEOUT`
  seconds. Automation (cron, Ansible, `ssh host command`) never sees it.
  Menu actions are display-only; the menu runs no destructive action
  at all. The login render itself runs from
  `/etc/profile.d/hello-node.sh` in interactive login shells only
  (real TTY, once per session, `MENU_USER` gate), so scp/rsync
  never render either.
- **Installer safety.** Install/update/uninstall only touch the canonical
  paths. Update/uninstall verify the ownership marker
  (`/etc/hello-node/.hello-node-owned`) by content and owner, not mere
  existence; uninstall additionally requires typed `REMOVE`
  confirmation and keeps the configuration unless `--purge` is given.
  Without a valid marker, pre-existing target files are backed up to
  `/etc/hello-node/backups/foreign-YYYYMMDD-HHMMSS/` before install
  overwrites anything. MOTD restore keeps content that changed since
  the backup (and keeps the backup) instead of overwriting it.
- **Root-write paths.** Managed directories are created with explicit
  owner/mode (`/etc/hello-node`, cache `755`; backups `700`).
  Symlinked or foreign-owned cache/banner/fingerprint/config/marker/
  backup paths are refused, and cache, banner, fingerprint, marker
  and SSH drop-in writes are atomic (temp file in the same directory
  + rename), so a pre-planted symlink is never written through.
  Installed files have explicit modes (libraries, units and config
  `644`, including the profile.d snippet; binaries `755`). The
  snippet's SHA-256 is recorded in
  `/etc/hello-node/backups/profile-snippet.manifest`; uninstall
  removes the snippet only when it still matches (admin-modified
  snippets are kept and noted). The legacy
  `/etc/update-motd.d/50-hello-node` entry is migrated away on
  install/update only when it is hello-node's own (known content
  + owner), backed up with a manifest; foreign files there are
  left alone. Backups are pruned to the newest 5 per type
  (update, MOTD cleanup, legacy-entry migration, foreign files).
- **Collector privileges.** The collector runs as root via systemd because
  it reads the journal, Docker socket, certificate files and a
  configured backup path. It writes only the status cache and the
  cached figlet banner under `/var/cache/hello-node/` (atomic
  temp-file rename) and runs with `Nice=10` / idle I/O scheduling.
  The unit is sandboxed: `ProtectSystem=strict` (filesystem
  read-only except the cache, the Docker/D-Bus sockets and apt
  state), `NoNewPrivileges`, `PrivateTmp`, `PrivateDevices`,
  `ProtectHome=read-only`, kernel/clock/hostname protections and a
  reduced `CapabilityBoundingSet` (DAC read/chown/fowner only).
  Deliberately not set: `PrivateUsers` (would hide root-owned
  certificates), `ProtectHome=true` (`BACKUP_PATH` may live under
  `/home` or `/root`; read-only keeps it readable), and
  `IPAddressDeny` (can fail where BPF firewalling is unavailable;
  the collector makes no network calls).
- **Failed-login counting** happens in the root collector, which
  reads the systemd journal (ssh/sshd units, last 30 days) and caches
  bounded `epoch:user` events (max 1000) in the status cache; it
  never modifies logs. The renderer only counts cached events for
  the derived login user since the previous login — no journal access
  at login. When the cache is missing/stale or the journal was not
  readable, it shows "unknown" instead of claiming no failed logins.
- **SSH drop-in.** Disabling SSH's own last-login line happens only
  with consent (`--yes` or interactive prompt), only into
  `/etc/ssh/sshd_config.d/60-hello-node.conf`, never overwriting a
  foreign file. The result is validated with `sshd -t` and the
  drop-in is removed again if validation fails, so SSH access is
  never broken by it.
