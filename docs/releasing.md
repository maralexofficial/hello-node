# Releasing

Releases are tag-driven and version-checked:

1. Bump `VERSION`, add a `CHANGELOG.md` entry with the same version.
2. Run the full local verification:
   ```bash
   bash tests/run-tests.sh
   python3 scripts/guard.py .
   shellcheck -x install.sh update.sh uninstall.sh scripts/install-common.sh src/hello-node src/hello-node-collect src/lib/*.sh tests/run-tests.sh
   ```
3. Commit on `main`, then tag `vX.Y.Z` (never move a published tag).
4. Publishing a release needs explicit maintainer approval.
   Never publish from a workstation with a long-lived token.

CI (when available) validates syntax, ShellCheck, tests and required files.
A green CI run is not a security certification.
