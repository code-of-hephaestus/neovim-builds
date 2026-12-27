#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF' >&2
Usage: prepare-release.sh --dist-dir <dir> --version <vX.Y.Z> --repo <owner/repo> --out-notes <path> [--version-info-file <path>]
EOF
}

dist_dir=""
version=""
repo=""
out_notes=""
version_info_file=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dist-dir)
      [[ $# -ge 2 ]] || { echo "Error: --dist-dir requires a value" >&2; exit 1; }
      dist_dir="$2"
      shift 2
      ;;
    --version)
      [[ $# -ge 2 ]] || { echo "Error: --version requires a value" >&2; exit 1; }
      version="$2"
      shift 2
      ;;
    --repo)
      [[ $# -ge 2 ]] || { echo "Error: --repo requires a value" >&2; exit 1; }
      repo="$2"
      shift 2
      ;;
    --out-notes)
      [[ $# -ge 2 ]] || { echo "Error: --out-notes requires a value" >&2; exit 1; }
      out_notes="$2"
      shift 2
      ;;
    --version-info-file)
      [[ $# -ge 2 ]] || { echo "Error: --version-info-file requires a value" >&2; exit 1; }
      version_info_file="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: unknown argument: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [[ -z "$dist_dir" || -z "$version" || -z "$repo" || -z "$out_notes" ]]; then
  echo "Error: --dist-dir, --version, --repo, and --out-notes are required" >&2
  usage
  exit 1
fi

if [[ ! "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Error: invalid version format '$version' (expected vX.Y.Z)" >&2
  exit 1
fi

if [[ ! -d "$dist_dir" ]]; then
  echo "Error: dist directory not found: $dist_dir" >&2
  exit 1
fi

amd64_deb="nvim-${version}-linux-amd64.deb"
arm64_deb="nvim-${version}-linux-arm64.deb"

if [[ ! -f "${dist_dir}/${amd64_deb}" ]]; then
  echo "Error: missing AMD64 package: ${dist_dir}/${amd64_deb}" >&2
  exit 1
fi

if [[ ! -f "${dist_dir}/${arm64_deb}" ]]; then
  echo "Error: missing ARM64 package: ${dist_dir}/${arm64_deb}" >&2
  exit 1
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"${script_dir}/verify-deb.sh" "${dist_dir}/${amd64_deb}" "$version" amd64
"${script_dir}/verify-deb.sh" "${dist_dir}/${arm64_deb}" "$version" arm64

(
  cd "$dist_dir"
  sha256sum "$amd64_deb" "$arm64_deb" > SHA256SUMS
  sha256sum -c SHA256SUMS
)

banner=""
if [[ -n "$version_info_file" ]]; then
  if [[ ! -f "$version_info_file" ]]; then
    echo "Error: version info file not found: $version_info_file" >&2
    exit 1
  fi
  banner="$(tr -d '\r' < "$version_info_file")"
fi

mkdir -p "$(dirname "$out_notes")"

base_url="https://github.com/${repo}/releases/download/${version}"

{
  cat <<EOF
## Neovim ${version} (.deb Packages)

**Build Details:**
- Upstream release: [${version}](https://github.com/neovim/neovim/releases/tag/${version})
- Target OS: Ubuntu 24.04+ / Debian 13+ (\`glibc >= 2.38\`)
- Architectures: \`amd64\`, \`arm64\` (built natively)
- Build type: \`Release\`
- Distro conflict handling: sets \`Conflicts\` and \`Replaces\` for \`neovim-runtime\`

### Installation

#### AMD64 (\`x86_64\`)
\`\`\`bash
curl -fLO ${base_url}/${amd64_deb}
curl -fLO ${base_url}/SHA256SUMS
sha256sum -c --ignore-missing SHA256SUMS
sudo apt install ./${amd64_deb}
\`\`\`

#### ARM64 (\`aarch64\`)
\`\`\`bash
curl -fLO ${base_url}/${arm64_deb}
curl -fLO ${base_url}/SHA256SUMS
sha256sum -c --ignore-missing SHA256SUMS
sudo apt install ./${arm64_deb}
\`\`\`

### Verification
\`\`\`bash
nvim --version
\`\`\`
EOF

  if [[ -n "$banner" ]]; then
    # Literal Markdown code fence backticks, not shell expansion.
    # shellcheck disable=SC2016
    printf '\n---\n\n```\n%s\n```\n' "$banner"
  fi
} > "$out_notes"

printf 'Prepared release assets in %s and notes in %s\n' "$dist_dir" "$out_notes"
