#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "Usage: verify-binary.sh <binary-path> <amd64|arm64>" >&2
  exit 1
fi

binary="$1"
arch="$2"

if [[ ! -f "$binary" ]]; then
  echo "Error: binary file not found: $binary" >&2
  exit 1
fi

case "$arch" in
  amd64)
    expected_token="x86-64"
    ;;
  arm64)
    expected_token="ARM aarch64"
    ;;
  *)
    echo "Error: unsupported architecture '$arch' (expected amd64 or arm64)" >&2
    exit 1
    ;;
esac

file_out="$(file -b "$binary")"
printf '%s\n' "$file_out"

if [[ "$file_out" != *"ELF 64-bit"* || "$file_out" != *"$expected_token"* ]]; then
  echo "Error: expected ELF 64-bit ${expected_token} binary for ${arch}, got: ${file_out}" >&2
  exit 1
fi

printf 'Verified %s binary (%s)\n' "$arch" "$binary"
