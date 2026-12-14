# Security

- **Pinned, verified one-liner (supply chain).** The piped
  `bash install.sh` / `bash update.sh` bootstrap does not install
  whatever `main` happens to be. Both scripts pin a release commit
  (`HELLO_NODE_REF`) and the SHA-256 of that commit's GitHub archive
  tarball (`HELLO_NODE_TARBALL_SHA256`) at the top of the script. The
  bootstrap downloads
  `https://github.com/maralexofficial/hello-node/archive/<pinned-ref>.tar.gz`,
  verifies it with `sha256sum` **before** extracting or running
  anything, and aborts — installing nothing — on a checksum mismatch
  or when `sha256sum` is missing. Extraction rejects absolute paths,
  `..` components and link/device entries and runs
  `tar --no-same-owner --no-same-permissions` into a fresh temp
  directory.
- **Residual trust.** The pin + checksum model still trusts GitHub and
  TLS for two things: delivering the bootstrap script itself
  (`raw.githubusercontent.com/.../main/install.sh` — review it before
  piping it into a root shell, as with any `curl | bash`), and
  generating the archive tarball for the pinned commit. What it
  removes is the moving target: a later push to `main`, a compromised
  branch, or a substituted tarball no longer changes what the
  one-liner installs, because anything that does not match the pinned
  SHA-256 is refused. The checksum lives in the script you fetched,
  so whoever can alter that script in transit can alter the pin too —
  that is the documented residual risk of the one-liner form. For a
  stronger guarantee, clone the repository, review the tree, and run
  `sudo bash install.sh` from the clone.
- **Operator override.** `HELLO_NODE_TARBALL_URL` is only accepted
  together with `HELLO_NODE_TARBALL_SHA256_OVERRIDE` (a checksum the
  operator supplies and is responsible for); the bootstrap then
  prints a warning that the operator override, not the pinned
  release, is in use. A URL override without a checksum override (or
  vice versa) aborts. There is no way to skip verification, and the
  former `HELLO_NODE_REPO_URL` override was removed.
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
  the `USER` environment variable, which is unset or `root` under
  pam_motd and spoofable. `MENU_USER`, last-login and failed-login
  counting all use this derived identity.
- **Menu safety.** The interactive menu only appears on a real TTY, only
  for `MENU_USER` when configured, and times out after `MENU_TIMEOUT`
  seconds. Automation (cron, Ansible, `ssh host command`) never sees it.
  Menu actions are display-only; the menu runs no destructive action
  at all.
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
  `644`; binaries and MOTD entry `755`). Backups are pruned to the
  newest 5 per type (update, MOTD cleanup, foreign files).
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
