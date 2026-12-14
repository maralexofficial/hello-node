# Security

- **Config is data, never code.** `/etc/hello-node/config` and the status
  cache are parsed line by line against a key whitelist. They are never
  sourced, `eval`ed or otherwise executed, so a malicious or broken config
  cannot run commands at login time.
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
  paths. Uninstall requires the ownership marker
  (`/etc/hello-node/.hello-node-owned`) plus typed `REMOVE` confirmation,
  and keeps the configuration unless `--purge` is given.
- **Collector privileges.** The collector runs as root via systemd because
  it reads Docker and certificate state. It writes only the status
  cache and the cached figlet banner under `/var/cache/hello-node/`
  (atomic temp-file rename) and runs with `Nice=10` / idle I/O
  scheduling. The unit currently has no additional systemd sandboxing
  options (see docs/AUDIT.md).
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
