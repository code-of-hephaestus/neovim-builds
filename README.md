# Neovim `.deb` Builds

Automated, native Debian package (`.deb`) builds of upstream [Neovim](https://github.com/neovim/neovim) releases for Linux `amd64` and `arm64`.

Each release publishes a single unified tag (`vX.Y.Z`) containing:
- `nvim-vX.Y.Z-linux-amd64.deb`
- `nvim-vX.Y.Z-linux-arm64.deb`
- `SHA256SUMS`

## Quick Install

Download the latest release assets, verify the checksum, and install with `apt`:

### AMD64 (`x86_64`)

```bash
VERSION="$(gh release view --repo code-of-hephaestus/neovim-builds --json tagName --jq .tagName)"
curl -fLO "https://github.com/code-of-hephaestus/neovim-builds/releases/download/${VERSION}/nvim-${VERSION}-linux-amd64.deb"
curl -fLO "https://github.com/code-of-hephaestus/neovim-builds/releases/download/${VERSION}/SHA256SUMS"
sha256sum -c --ignore-missing SHA256SUMS
sudo apt install "./nvim-${VERSION}-linux-amd64.deb"
nvim --version
```

### ARM64 (`aarch64`)

```bash
VERSION="$(gh release view --repo code-of-hephaestus/neovim-builds --json tagName --jq .tagName)"
curl -fLO "https://github.com/code-of-hephaestus/neovim-builds/releases/download/${VERSION}/nvim-${VERSION}-linux-arm64.deb"
curl -fLO "https://github.com/code-of-hephaestus/neovim-builds/releases/download/${VERSION}/SHA256SUMS"
sha256sum -c --ignore-missing SHA256SUMS
sudo apt install "./nvim-${VERSION}-linux-arm64.deb"
nvim --version
```

## Compatibility

- **Supported OS:** Ubuntu 24.04+ / Debian 13+ (`glibc >= 2.38`). Packages built on Ubuntu 24.04 will not install on Ubuntu 22.04 LTS or Debian 12 (Bookworm).
- **Distro `neovim-runtime`:** Because Neovim's CPack `.deb` bundles runtime files under `/usr/share/nvim/runtime/`, packages explicitly declare `Conflicts: neovim-runtime` and `Replaces: neovim-runtime` so `apt` replaces split distro packages cleanly instead of failing with a file-overwrite error.
- **Uninstall:**
  ```bash
  sudo apt remove neovim
  ```

## How the Build Works

The build and release pipeline lives in [.github/workflows/release-neovim-deb.yml](.github/workflows/release-neovim-deb.yml) and delegates logic to modular scripts under `scripts/`.

### Jobs & Runners

| Job | Runner | Purpose |
| --- | --- | --- |
| `check-version` | `ubuntu-latest` | Resolves upstream Neovim's latest release tag (or validates a requested `ref`), checks whether that tag already exists here, and decides whether to build. |
| `build` (`amd64`) | `blacksmith-8vcpu-ubuntu-2404` | Shallow-clones the pinned Neovim tag, builds `Release`, verifies ELF architecture, extracts & validates the version from `bin/nvim --version`, packages with CPack, and install-tests the `.deb`. |
| `build` (`arm64`) | `blacksmith-8vcpu-ubuntu-2404-arm` | Same pipeline natively on ARM64. |
| `release` | `ubuntu-latest` | Downloads both `.deb` artifacts, re-validates metadata and contents, generates `SHA256SUMS` and release notes, and either uploads a dry-run bundle or publishes the unified GitHub Release via `gh release`. |

### Triggers & Dispatch Inputs

- **Schedule:** Runs daily at `06:00 UTC`. Exits after `check-version` when the latest upstream release tag is already published.
- **Manual (`workflow_dispatch`):**
  - `ref` (default `stable`): Upstream Neovim tag to build. `stable` resolves to upstream's latest GitHub release tag (e.g. `v0.13.0`), pinning both matrix builds to the same immutable tag.
  - `force` (default `false`): Rebuild and update assets/notes even if the tag already exists.
  - `dry_run` (default `false`): Run the full build, verification, checksum, and release-note pipeline and upload `dry-run-release-<version>` as a workflow artifact without creating or editing a GitHub Release.

### Repository Layout

- `.github/workflows/release-neovim-deb.yml` — Unified multi-arch release workflow.
- `.github/workflows/test.yml` — CI workflow running `shellcheck` and fixture-based tests on pushes to `main` and pull requests.
- `.github/dependabot.yml` — Weekly Dependabot checks for SHA-pinned GitHub Actions.
- `scripts/check-release-needed.sh` — Upstream tag resolution and build-skip logic.
- `scripts/verify-binary.sh` — Strict ELF64 architecture check (`x86-64` / `ARM aarch64`).
- `scripts/extract-nvim-version.sh` — Extracts/validates `NVIM vX.Y.Z` and LF-normalized build banner from `bin/nvim --version`.
- `scripts/package-deb.sh` — Runs `cpack -G DEB` with `neovim-runtime` `Conflicts`/`Replaces`.
- `scripts/verify-deb.sh` — Validates `.deb` control fields, contents, and optional `--install` smoke test (`nvim --headless -c 'qa!'`).
- `scripts/prepare-release.sh` — Verifies both architectures, writes `SHA256SUMS`, and renders release notes.
- `tests/fixtures/` — Static JSON/text fixtures and `make-fixtures.sh` generator for binary, `.deb`, and `mock-cpack` fixtures.
- `tests/run-tests.sh` — Zero-dependency test runner covering every script plus syntax, `shellcheck`, and workflow security checks.

## Local Testing & Fixtures

Run the full fixture-based test suite locally (requires `bash`, `jq`, `file`, `dpkg-deb`, `sha256sum`, and `python3`; optionally `shellcheck` and `python3-yaml` for static checks):

```bash
./tests/run-tests.sh
```

To inspect or experiment with generated binary, `fake-nvim`, `.deb`, and `mock-cpack` fixtures directly:

```bash
./tests/fixtures/make-fixtures.sh /tmp/nvim-fixtures

# Example: verify an ELF fixture against the wrong arch (exits non-zero)
./scripts/verify-binary.sh /tmp/nvim-fixtures/binaries/nvim-amd64.elf arm64

# Example: test release decision logic offline against JSON fixtures
UPSTREAM_RELEASE_JSON_FILE=tests/fixtures/github-api/upstream-latest-v0.13.0.json \
TARGET_TAGS_JSON_FILE=tests/fixtures/github-api/target-tags-stale.json \
./scripts/check-release-needed.sh --ref stable
```

### Testing the Full GitHub Actions Pipeline Safely

Trigger **Release Neovim .deb Packages** manually via `workflow_dispatch` (or the CLI) with `dry_run=true`. It compiles and install-tests both architectures and uploads the `.deb` files, `SHA256SUMS`, and rendered `release-notes.md` as an artifact without publishing a release:

```bash
gh workflow run release-neovim-deb.yml --ref <branch> -f ref=stable -f dry_run=true
```

## License

[MIT](LICENSE)
