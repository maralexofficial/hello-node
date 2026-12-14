# Security

- **Config is data, never code.** `/etc/hello-node/config` and the status
  cache are parsed line by line against a key whitelist. They are never
  sourced, `eval`ed or otherwise executed, so a malicious or broken config
  cannot run commands at login time.
- **No secrets.** hello-node needs no credentials and stores none. The
  cache contains only counts and dates and is world-readable by design.
- **No network at login.** Certificate expiry is read from local cert
  files; update/Docker checks run in the collector timer, not at login.
- **Menu safety.** The interactive menu only appears on a real TTY, only
  for `MENU_USER` when configured, and times out after `MENU_TIMEOUT`
  seconds. Automation (cron, Ansible, `ssh host command`) never sees it.
  Menu actions are display-only in v1; nothing destructive runs without an
  explicit confirmation.
- **Installer safety.** Install/update/uninstall only touch the canonical
  paths. Uninstall requires the ownership marker
  (`/etc/hello-node/.hello-node-owned`) plus typed `REMOVE` confirmation,
  and keeps the configuration unless `--purge` is given.
- **Collector privileges.** The collector runs as root via systemd because
  it reads Docker and certificate state. It only writes the status cache
  (atomic temp-file rename) and runs with `Nice=10` / idle I/O scheduling.
- **Failed-login counting** reads the systemd journal (ssh/sshd units) or
  `/var/log/auth.log` when readable; it never modifies logs.
