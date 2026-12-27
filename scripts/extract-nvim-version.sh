#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF' >&2
Usage: extract-nvim-version.sh <nvim-bin> [--expected-version <vX.Y.Z>] [--banner-out <path>]
EOF
}

if [[ $# -lt 1 ]]; then
  usage
  exit 1
fi

nvim_bin="$1"
shift

expected_version=""
banner_out=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --expected-version)
      [[ $# -ge 2 ]] || { echo "Error: --expected-version requires a value" >&2; exit 1; }
      expected_version="$2"
      shift 2
      ;;
    --banner-out)
      [[ $# -ge 2 ]] || { echo "Error: --banner-out requires a value" >&2; exit 1; }
      banner_out="$2"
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

if [[ ! -x "$nvim_bin" ]]; then
  echo "Error: nvim binary not found or not executable: $nvim_bin" >&2
  exit 1
fi

raw_output="$("$nvim_bin" --version)"
raw_output="${raw_output//$'\r'/}"

if [[ -z "$raw_output" ]]; then
  echo "Error: '${nvim_bin} --version' produced empty output" >&2
  exit 1
fi

first_line="${raw_output%%$'\n'*}"
if [[ ! "$first_line" =~ ^NVIM\ (v[0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
  echo "Error: unexpected version header '${first_line}' (expected 'NVIM vX.Y.Z')" >&2
  exit 1
fi

version="${BASH_REMATCH[1]}"

if [[ -n "$expected_version" && "$version" != "$expected_version" ]]; then
  echo "Error: extracted version '${version}' does not match expected version '${expected_version}'" >&2
  exit 1
fi

banner=""
while IFS= read -r line || [[ -n "$line" ]]; do
  if [[ -z "$line" ]]; then
    break
  fi
  if [[ -z "$banner" ]]; then
    banner="$line"
  else
    banner+=$'\n'"$line"
  fi
done <<< "$raw_output"

if [[ -n "$banner_out" ]]; then
  mkdir -p "$(dirname "$banner_out")"
  printf '%s\n' "$banner" > "$banner_out"
fi

printf 'version=%s\n' "$version"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  delimiter="EOF_$(od -An -tx1 -N8 /dev/urandom | tr -d ' \n')"
  {
    printf 'version=%s\n' "$version"
    printf 'version_info<<%s\n' "$delimiter"
    printf '%s\n' "$banner"
    printf '%s\n' "$delimiter"
  } >> "$GITHUB_OUTPUT"
fi
