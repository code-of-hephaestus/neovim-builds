#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: make-fixtures.sh <output-dir>" >&2
  exit 1
fi

out_dir="$1"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
version_fixtures_dir="${script_dir}/nvim-version"

mkdir -p \
  "${out_dir}/binaries" \
  "${out_dir}/fake-nvim" \
  "${out_dir}/debs" \
  "${out_dir}/bin"

# 1. Generate minimal valid ELF64 headers (amd64 & arm64) and a non-ELF file
python3 - "$out_dir/binaries" <<'PY'
import pathlib
import struct
import sys

bin_dir = pathlib.Path(sys.argv[1])
for name, e_machine in [("nvim-amd64.elf", 62), ("nvim-arm64.elf", 183)]:
    header = struct.pack(
        "<4sBBBBB7xHHIQQQIHHHHHH",
        b"\x7fELF",  # magic
        2,          # ELFCLASS64
        1,          # ELFDATA2LSB
        1,          # EV_CURRENT
        0,          # ELFOSABI_NONE
        0,          # ABI version
        2,          # ET_EXEC
        e_machine,  # EM_X86_64 (62) or EM_AARCH64 (183)
        1,          # EV_CURRENT
        0, 0, 0, 0,
        64,         # ehsize
        0, 0, 0, 0, 0,
    )
    (bin_dir / name).write_bytes(header)
PY
printf 'not an elf binary\n' > "${out_dir}/binaries/not-an-elf.txt"

# 2. Generate executable fake-nvim wrapper scripts for every version fixture
for fixture_file in "${version_fixtures_dir}"/*.txt; do
  name="$(basename "$fixture_file" .txt)"
  wrapper="${out_dir}/fake-nvim/${name}"
  cat > "$wrapper" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "--version" ]]; then
  cat $(printf '%q' "$fixture_file")
  exit 0
fi
exit 0
EOF
  chmod 0755 "$wrapper"
done

# 3. Helper to build deterministic .deb fixtures with real dpkg-deb
build_deb_fixture() {
  local deb_file="$1"
  local pkg_name="$2"
  local version="$3"
  local arch="$4"
  local extra_control="$5"
  local include_binary="$6"

  local stage_dir
  stage_dir="$(mktemp -d "${out_dir}/stage.XXXXXX")"
  mkdir -p "${stage_dir}/DEBIAN" "${stage_dir}/usr/share/nvim/runtime/doc"
  chmod 0755 "${stage_dir}/DEBIAN"

  if [[ "$include_binary" == "true" ]]; then
    mkdir -p "${stage_dir}/usr/bin"
    printf '#!/bin/sh\necho "NVIM v%s"\n' "$version" > "${stage_dir}/usr/bin/nvim"
    chmod 0755 "${stage_dir}/usr/bin/nvim"
  fi

  printf 'help fixture\n' > "${stage_dir}/usr/share/nvim/runtime/doc/help.txt"

  {
    printf 'Package: %s\n' "$pkg_name"
    printf 'Version: %s\n' "$version"
    printf 'Section: devel\n'
    printf 'Priority: optional\n'
    printf 'Architecture: %s\n' "$arch"
    printf 'Maintainer: fixture@example.com\n'
    if [[ -n "$extra_control" ]]; then
      printf '%s\n' "$extra_control"
    fi
    printf 'Description: Fixture package for testing\n'
  } > "${stage_dir}/DEBIAN/control"

  dpkg-deb --build --root-owner-group "$stage_dir" "$deb_file" >/dev/null
  rm -rf "$stage_dir"
}

runtime_headers=$'Conflicts: neovim-runtime\nReplaces: neovim-runtime'

build_deb_fixture "${out_dir}/debs/nvim-v0.13.0-linux-amd64.deb" "neovim" "0.13.0" "amd64" "$runtime_headers" "true"
build_deb_fixture "${out_dir}/debs/nvim-v0.13.0-linux-arm64.deb" "neovim" "0.13.0" "arm64" "$runtime_headers" "true"
build_deb_fixture "${out_dir}/debs/nvim-missing-conflicts.deb" "neovim" "0.13.0" "amd64" "" "true"
build_deb_fixture "${out_dir}/debs/nvim-wrong-package.deb" "neovim-custom" "0.13.0" "amd64" "$runtime_headers" "true"
build_deb_fixture "${out_dir}/debs/nvim-missing-binary.deb" "neovim" "0.13.0" "amd64" "$runtime_headers" "false"

# 4. Generate mock-cpack that logs invocations and builds a real .deb from -D flags
cat > "${out_dir}/bin/mock-cpack" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ -n "${MOCK_CPACK_LOG:-}" ]]; then
  printf '%s\n' "$@" > "$MOCK_CPACK_LOG"
fi

generator=""
pkg_file_name=""
conflicts=""
replaces=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -G)
      generator="$2"
      shift 2
      ;;
    -D)
      kv="$2"
      shift 2
      key="${kv%%=*}"
      val="${kv#*=}"
      case "$key" in
        CPACK_PACKAGE_FILE_NAME) pkg_file_name="$val" ;;
        CPACK_DEBIAN_PACKAGE_CONFLICTS) conflicts="$val" ;;
        CPACK_DEBIAN_PACKAGE_REPLACES) replaces="$val" ;;
      esac
      ;;
    *)
      shift
      ;;
  esac
done

if [[ "$generator" != "DEB" ]]; then
  echo "mock-cpack: expected -G DEB, got '$generator'" >&2
  exit 1
fi

if [[ -z "$pkg_file_name" ]]; then
  echo "mock-cpack: CPACK_PACKAGE_FILE_NAME is required" >&2
  exit 1
fi

if [[ "$pkg_file_name" =~ ^nvim-v([0-9]+\.[0-9]+\.[0-9]+)-linux-(amd64|arm64)$ ]]; then
  version="${BASH_REMATCH[1]}"
  arch="${BASH_REMATCH[2]}"
else
  version="0.0.0"
  arch="amd64"
fi

stage_dir="$(mktemp -d)"
trap 'rm -rf "$stage_dir"' EXIT

mkdir -p "${stage_dir}/DEBIAN" "${stage_dir}/usr/bin" "${stage_dir}/usr/share/nvim/runtime/doc"
chmod 0755 "${stage_dir}/DEBIAN"
printf '#!/bin/sh\necho "NVIM v%s"\n' "$version" > "${stage_dir}/usr/bin/nvim"
chmod 0755 "${stage_dir}/usr/bin/nvim"
printf 'runtime fixture\n' > "${stage_dir}/usr/share/nvim/runtime/doc/help.txt"

{
  printf 'Package: neovim\n'
  printf 'Version: %s\n' "$version"
  printf 'Section: devel\n'
  printf 'Priority: optional\n'
  printf 'Architecture: %s\n' "$arch"
  printf 'Maintainer: mock-cpack@example.com\n'
  if [[ -n "$conflicts" ]]; then
    printf 'Conflicts: %s\n' "$conflicts"
  fi
  if [[ -n "$replaces" ]]; then
    printf 'Replaces: %s\n' "$replaces"
  fi
  printf 'Description: Mock CPack Neovim package\n'
} > "${stage_dir}/DEBIAN/control"

dpkg-deb --build --root-owner-group "$stage_dir" "${PWD}/${pkg_file_name}.deb" >/dev/null
EOF
chmod 0755 "${out_dir}/bin/mock-cpack"

printf 'Generated fixtures in %s\n' "$out_dir"
