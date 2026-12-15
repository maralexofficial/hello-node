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

## Building release artifacts

One build for manual releases and CI alike:

```bash
bash scripts/build-release.sh vX.Y.Z
```

This verifies tag/VERSION/CHANGELOG agreement (fail closed), then
writes `dist/hello-node-X.Y.Z.tar.gz`, `dist/SHA256SUMS` and
`dist/RELEASE-NOTES.md` (from the CHANGELOG section). The tarball
uses an explicit runtime allowlist, normalized modes and
reproducible tar metadata, so repeated builds are byte-identical.
For a manual release, upload the tarball and `SHA256SUMS` as
release assets and use `RELEASE-NOTES.md` as the release text.

CI validates syntax, ShellCheck, tests and required files. A green
CI run is not a security certification.

## GitHub workflows

The workflow files live in `.github/workflows/`:

- `ci.yml` — push to `main` and same-repository pull requests:
  test suites (`bash tests/run-tests.sh`,
  `bash tests/bootstrap-tests.sh`), ShellCheck and code guard.
  Fork pull requests never run on the self-hosted runner.
- `ci-guard.yml` — code guard only, same triggers and fork rule.
- `release.yml` — tag push `vX.Y.Z` only: runs
  tests/ShellCheck/guard, then calls
  `bash scripts/build-release.sh vX.Y.Z` (the same build as a
  manual release) and creates the GitHub Release from `dist/`.
  It deploys nothing.

All workflows run on the self-hosted runner
(`runs-on: [self-hosted, linux, mx-runner]`); each file notes how
to switch back to GitHub-hosted runners. The maintainer uploads
workflow files manually (the automation app cannot write
`.github/workflows/`), then tags the release commit `vX.Y.Z` to
trigger `release.yml`.
