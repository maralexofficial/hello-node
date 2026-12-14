# Releasing

Releases are version-checked and the one-liner is pinned to a release
commit with a verified checksum (audit H-01). Publishing a release
needs explicit maintainer approval. Never publish from a workstation
with a long-lived token, and never move a published tag.

## Procedure

1. Bump `VERSION`, add a `CHANGELOG.md` entry with the same version.
2. Run the full local verification:
   ```bash
   bash tests/run-tests.sh
   python3 scripts/guard.py .
   shellcheck -x install.sh update.sh uninstall.sh scripts/install-common.sh scripts/install-motd.sh src/hello-node src/hello-node-collect src/lib/*.sh tests/run-tests.sh tests/bootstrap-tests.sh tests/collector-tests.sh tests/hardening-tests.sh
   ```
3. Push the release tree to `main`. At this point the pin in
   `bash install.sh` / `bash update.sh` still points at the previous
   release — that is expected (see step 5).
4. Download the GitHub archive of the release commit twice and confirm
   both downloads are byte-identical:
   ```bash
   curl -fsSL https://github.com/maralexofficial/hello-node/archive/<release-commit>.tar.gz -o /tmp/hello-node-a.tar.gz
   curl -fsSL https://github.com/maralexofficial/hello-node/archive/<release-commit>.tar.gz -o /tmp/hello-node-b.tar.gz
   sha256sum /tmp/hello-node-a.tar.gz /tmp/hello-node-b.tar.gz
   ```
   If the two checksums differ, stop: the archive is not stable and
   must not be pinned.
5. Update `HELLO_NODE_REF` (the release commit) and
   `HELLO_NODE_TARBALL_SHA256` (the verified checksum) in both
   `bash install.sh` and `bash update.sh`, re-run the tests, and push
   that pin-bump commit. Note the chicken-and-egg: the pin-bump commit
   itself is not the pinned tree — the one-liner fetched from `main`
   downloads and verifies exactly the pinned release tree from
   step 3. The only difference between the pinned tree and `main` is
   the pin values themselves.
6. Optionally tag the release commit `vX.Y.Z` (the maintainer creates
   the tag manually when wanted). The pin can then move to the tag
   archive (`.../archive/refs/tags/vX.Y.Z.tar.gz`) by repeating
   steps 4–5 with the tag's archive checksum. Never move a published
   tag.

CI (when available) validates syntax, ShellCheck, tests and required
files. A green CI run is not a security certification.
