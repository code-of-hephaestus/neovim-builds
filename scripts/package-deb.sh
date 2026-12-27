#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 3 || $# -gt 4 ]]; then
  echo "Usage: package-deb.sh <build-dir> <version> <amd64|arm64> [output-dir]" >&2
  exit 1
fi

build_dir="$1"
version="$2"
arch="$3"
output_dir="${4:-}"

if [[ ! -d "$build_dir" ]]; then
  echo "Error: build directory not found: $build_dir" >&2
  exit 1
fi

if [[ ! "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Error: invalid version format '$version' (expected vX.Y.Z)" >&2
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

package_base="nvim-${version}-linux-${arch}"
deb_filename="${package_base}.deb"
cpack_bin="${CPACK_BIN:-cpack}"

(
  cd "$build_dir"
  "$cpack_bin" -G DEB \
    -D CPACK_PACKAGE_FILE_NAME="$package_base" \
    -D CPACK_DEBIAN_PACKAGE_CONFLICTS="neovim-runtime" \
    -D CPACK_DEBIAN_PACKAGE_REPLACES="neovim-runtime"
)

source_path="${build_dir}/${deb_filename}"
if [[ ! -f "$source_path" ]]; then
  echo "Error: expected package was not created: $source_path" >&2
  exit 1
fi

if [[ -n "$output_dir" ]]; then
  mkdir -p "$output_dir"
  target_path="${output_dir}/${deb_filename}"
  mv "$source_path" "$target_path"
else
  target_path="$source_path"
fi

deb_file="$(realpath "$target_path")"

printf 'deb_file=%s\n' "$deb_file"
printf 'deb_filename=%s\n' "$deb_filename"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    printf 'deb_file=%s\n' "$deb_file"
    printf 'deb_filename=%s\n' "$deb_filename"
  } >> "$GITHUB_OUTPUT"
fi
