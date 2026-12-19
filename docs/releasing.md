# Releasing

Releases are version-checked; the one-liner fetches `bootstrap.sh`
from the latest stable release and installs only checksum-verified
release payloads (audit H-01, release channel since 0.5.0). Publishing a release
needs explicit maintainer approval. Never publish from a workstation
with a long-lived token, and never move a published tag.

## Procedure

1. Bump `VERSION`, add a `CHANGELOG.md` entry with the same version.
2. Run the full local verification:
   ```bash
   bash tests/run-tests.sh
   bash tests/bootstrap-tests.sh
   python3 scripts/guard.py .
   shellcheck -x bootstrap.sh install.sh update.sh uninstall.sh scripts/install-common.sh scripts/install-backup.sh scripts/install-motd.sh scripts/install-sshd.sh scripts/install-profile.sh scripts/install-pam-mail.sh profile/hello-node.sh scripts/build-release.sh src/hello-node src/hello-node-collect src/lib/*.sh tests/run-tests.sh tests/bootstrap-tests.sh tests/collector-tests.sh tests/hardening-tests.sh tests/installer-tests.sh tests/correctness-tests.sh tests/fixture-tests.sh tests/banner-tests.sh tests/identity-tests.sh tests/installer-motd-tests.sh tests/installer-sshd-tests.sh tests/installer-profile-tests.sh tests/layout-tests.sh tests/installer-pam-tests.sh tests/bootstrap-failclosed-tests.sh tests/bootstrap-dev-tests.sh
   ```
3. Push the release tree to `main`. A push never deploys anything:
   production installs only tagged releases through `bootstrap.sh`
   (latest stable by default, `--version vX.Y.Z` to pin/roll back,
   `--channel dev` only as the explicit development opt-in from
   a local clone, pulled through its origin).
4. Build the artifacts and create the GitHub Release for tag
   `vX.Y.Z` (maintainer step, or `release.yml` on the tag push),
   uploading **all five** assets: `hello-node-X.Y.Z.tar.gz`,
   `bootstrap.sh`, `install.sh`, `update.sh` and `SHA256SUMS`
   (which covers every asset). Without the
   `bootstrap.sh` asset the one-liner breaks; without `SHA256SUMS`
   the bootstrap refuses the release (fail closed). Never move a
   published tag.

## Building release artifacts

One build for manual releases and CI alike:

```bash
bash scripts/build-release.sh vX.Y.Z
```

This verifies tag/VERSION/CHANGELOG agreement (fail closed), then
writes `dist/hello-node-X.Y.Z.tar.gz`, `dist/bootstrap.sh` (the
one-liner entry point, shipped as its own asset),
`dist/install.sh`, `dist/update.sh`, `dist/SHA256SUMS`
(covering every asset) and
`dist/RELEASE-NOTES.md` (from the CHANGELOG section). The tarball
uses an explicit runtime allowlist, normalized modes and
reproducible tar metadata, so repeated builds are byte-identical.
For a manual release, upload the tarball, `bootstrap.sh`,
`install.sh`, `update.sh` and `SHA256SUMS` as release assets and use `RELEASE-NOTES.md` as the
release text.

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
