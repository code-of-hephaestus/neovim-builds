#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF' >&2
Usage: check-release-needed.sh [options]

Options:
  --ref <ref>           Upstream tag/ref to build (default: stable)
  --repo <owner/repo>   Target repository to check existing tags (required unless TARGET_TAGS_JSON_FILE is set)
  --upstream <repo>     Upstream repository (default: neovim/neovim)
  --force <true|false>  Build even if the release tag already exists (default: false)
  --dry-run <true|false> Build without publishing a GitHub release (default: false)
  -h, --help            Show this help message

Environment overrides (for testing with fixtures):
  UPSTREAM_RELEASE_JSON_FILE  Read upstream /releases/latest JSON from this file
  TARGET_TAGS_JSON_FILE       Read target repo tag names JSON array from this file
EOF
}

ref="stable"
repo=""
upstream="neovim/neovim"
force="false"
dry_run="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ref)
      [[ $# -ge 2 ]] || { echo "Error: --ref requires a value" >&2; exit 1; }
      ref="$2"
      shift 2
      ;;
    --repo)
      [[ $# -ge 2 ]] || { echo "Error: --repo requires a value" >&2; exit 1; }
      repo="$2"
      shift 2
      ;;
    --upstream)
      [[ $# -ge 2 ]] || { echo "Error: --upstream requires a value" >&2; exit 1; }
      upstream="$2"
      shift 2
      ;;
    --force)
      [[ $# -ge 2 ]] || { echo "Error: --force requires a value" >&2; exit 1; }
      force="$2"
      shift 2
      ;;
    --dry-run)
      [[ $# -ge 2 ]] || { echo "Error: --dry-run requires a value" >&2; exit 1; }
      dry_run="$2"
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

if [[ "$force" != "true" && "$force" != "false" ]]; then
  echo "Error: --force must be 'true' or 'false', got: $force" >&2
  exit 1
fi

if [[ "$dry_run" != "true" && "$dry_run" != "false" ]]; then
  echo "Error: --dry-run must be 'true' or 'false', got: $dry_run" >&2
  exit 1
fi

if [[ -z "$repo" && -z "${TARGET_TAGS_JSON_FILE:-}" ]]; then
  echo "Error: --repo is required unless TARGET_TAGS_JSON_FILE is set" >&2
  exit 1
fi

if [[ "$ref" == "stable" ]]; then
  if [[ -n "${UPSTREAM_RELEASE_JSON_FILE:-}" ]]; then
    if [[ ! -f "$UPSTREAM_RELEASE_JSON_FILE" ]]; then
      echo "Error: UPSTREAM_RELEASE_JSON_FILE not found: $UPSTREAM_RELEASE_JSON_FILE" >&2
      exit 1
    fi
    upstream_json="$(cat "$UPSTREAM_RELEASE_JSON_FILE")"
  else
    upstream_json="$(gh api "repos/${upstream}/releases/latest")"
  fi

  if ! tag_name="$(jq -er '.tag_name // empty' <<< "$upstream_json")"; then
    echo "Error: failed to extract non-empty tag_name from upstream release JSON" >&2
    exit 1
  fi

  version="$tag_name"
  git_ref="$tag_name"
else
  version="$ref"
  git_ref="$ref"
fi

if [[ ! "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Error: invalid version format '$version' (expected vX.Y.Z)" >&2
  exit 1
fi

if [[ -n "${TARGET_TAGS_JSON_FILE:-}" ]]; then
  if [[ ! -f "$TARGET_TAGS_JSON_FILE" ]]; then
    echo "Error: TARGET_TAGS_JSON_FILE not found: $TARGET_TAGS_JSON_FILE" >&2
    exit 1
  fi
  tags_json="$(cat "$TARGET_TAGS_JSON_FILE")"
  if ! jq -e 'type == "array"' <<< "$tags_json" >/dev/null; then
    echo "Error: TARGET_TAGS_JSON_FILE must contain a JSON array of tag strings" >&2
    exit 1
  fi
else
  tag_lines="$(gh api --paginate "repos/${repo}/tags" --jq '.[].name')"
  tags_json="$(jq -R -s 'split("\n") | map(select(length > 0))' <<< "$tag_lines")"
fi

if jq -e --arg v "$version" 'index($v) != null' <<< "$tags_json" >/dev/null; then
  already_exists="true"
else
  already_exists="false"
fi

if [[ "$already_exists" == "false" ]]; then
  should_build="true"
  reason="new release ${version} not yet published"
elif [[ "$force" == "true" ]]; then
  should_build="true"
  reason="forced rebuild of ${version}"
elif [[ "$dry_run" == "true" ]]; then
  should_build="true"
  reason="dry-run build of ${version}"
else
  should_build="false"
  reason="release ${version} already exists"
fi

printf 'version=%s\n' "$version"
printf 'git_ref=%s\n' "$git_ref"
printf 'already_exists=%s\n' "$already_exists"
printf 'should_build=%s\n' "$should_build"
printf 'dry_run=%s\n' "$dry_run"
printf 'reason=%s\n' "$reason"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    printf 'version=%s\n' "$version"
    printf 'git_ref=%s\n' "$git_ref"
    printf 'already_exists=%s\n' "$already_exists"
    printf 'should_build=%s\n' "$should_build"
    printf 'dry_run=%s\n' "$dry_run"
    printf 'reason=%s\n' "$reason"
  } >> "$GITHUB_OUTPUT"
fi
