#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: verify-deb.sh <deb-path> <expected-version> <amd64|arm64> [--install]" >&2
}

if [[ $# -lt 3 || $# -gt 4 ]]; then
  usage
  exit 1
fi

deb_path="$1"
expected_version="$2"
arch="$3"
install_flag="${4:-}"

if [[ -n "$install_flag" && "$install_flag" != "--install" ]]; then
  echo "Error: unknown option '$install_flag'" >&2
  usage
  exit 1
fi

if [[ ! -f "$deb_path" ]]; then
  echo "Error: .deb file not found: $deb_path" >&2
  exit 1
fi

if [[ ! "$expected_version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Error: invalid expected version '$expected_version' (expected vX.Y.Z)" >&2
  exit 1
fi

case "$arch" in
  amd64|arm64)
    ;;
  *)
    echo "Error: unsupported architecture '$arch' (expected amd64 or arm64)" >&2
    exit 1
    ;;
esac

expected_deb_version="${expected_version#v}"

pkg_name="$(dpkg-deb -f "$deb_path" Package)"
pkg_arch="$(dpkg-deb -f "$deb_path" Architecture)"
pkg_version="$(dpkg-deb -f "$deb_path" Version)"
pkg_conflicts="$(dpkg-deb -f "$deb_path" Conflicts)"
pkg_replaces="$(dpkg-deb -f "$deb_path" Replaces)"

if [[ "$pkg_name" != "neovim" ]]; then
  echo "Error: expected Package 'neovim', got '${pkg_name}'" >&2
  exit 1
fi

if [[ "$pkg_arch" != "$arch" ]]; then
  echo "Error: expected Architecture '${arch}', got '${pkg_arch}'" >&2
  exit 1
fi

if [[ "$pkg_version" != "$expected_deb_version" ]]; then
  echo "Error: expected Version '${expected_deb_version}', got '${pkg_version}'" >&2
  exit 1
fi

runtime_re='(^|,[[:space:]]*)neovim-runtime([[:space:]]|\(|,|$)'
if [[ ! "$pkg_conflicts" =~ $runtime_re ]]; then
  echo "Error: expected Conflicts to include 'neovim-runtime', got '${pkg_conflicts}'" >&2
  exit 1
fi

if [[ ! "$pkg_replaces" =~ $runtime_re ]]; then
  echo "Error: expected Replaces to include 'neovim-runtime', got '${pkg_replaces}'" >&2
  exit 1
fi

contents="$(dpkg-deb -c "$deb_path")"

if ! grep -qE '[[:space:]]\./usr/bin/nvim$' <<< "$contents"; then
  echo "Error: package is missing ./usr/bin/nvim" >&2
  exit 1
fi

if ! grep -qE '[[:space:]]\./usr/share/nvim/runtime/' <<< "$contents"; then
  echo "Error: package is missing ./usr/share/nvim/runtime/" >&2
  exit 1
fi

printf 'Verified .deb metadata and contents: %s (%s %s)\n' "$deb_path" "$pkg_version" "$pkg_arch"

if [[ "$install_flag" == "--install" ]]; then
  abs_deb_path="$(realpath "$deb_path")"
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$abs_deb_path"

  status="$(dpkg-query -W -f='${Status}\n' neovim)"
  if [[ "$status" != "install ok installed" ]]; then
    echo "Error: expected dpkg status 'install ok installed', got '${status}'" >&2
    exit 1
  fi

  nvim_path="$(command -v nvim)"
  if [[ "$nvim_path" != "/usr/bin/nvim" ]]; then
    echo "Error: expected 'command -v nvim' to be '/usr/bin/nvim', got '${nvim_path}'" >&2
    exit 1
  fi

  version_out="$(/usr/bin/nvim --version)"
  version_out="${version_out//$'\r'/}"
  first_line="${version_out%%$'\n'*}"
  if [[ "$first_line" != "NVIM ${expected_version}" ]]; then
    echo "Error: expected installed nvim header 'NVIM ${expected_version}', got '${first_line}'" >&2
    exit 1
  fi

  /usr/bin/nvim --headless -c 'qa!'
  printf 'Verified installed package: %s (%s)\n' "$nvim_path" "$first_line"
fi
