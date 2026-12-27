#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scripts_dir="${repo_root}/scripts"
fixtures_src="${repo_root}/tests/fixtures"

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

fixtures_dir="${work_dir}/fixtures"
chmod +x "${fixtures_src}/make-fixtures.sh"
"${fixtures_src}/make-fixtures.sh" "$fixtures_dir" >/dev/null

pass_count=0
fail_count=0

pass() {
  local name="$1"
  pass_count=$((pass_count + 1))
  printf 'PASS: %s\n' "$name"
}

fail() {
  local name="$1"
  local detail="${2:-}"
  fail_count=$((fail_count + 1))
  printf 'FAIL: %s\n' "$name" >&2
  if [[ -n "$detail" ]]; then
    printf '  %s\n' "$detail" >&2
  fi
}

assert_eq() {
  local name="$1"
  local expected="$2"
  local actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    pass "$name"
  else
    fail "$name" "expected: $(printf '%q' "$expected"), actual: $(printf '%q' "$actual")"
  fi
}

assert_contains() {
  local name="$1"
  local haystack="$2"
  local needle="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    pass "$name"
  else
    fail "$name" "expected output to contain: ${needle}"
  fi
}

assert_not_contains() {
  local name="$1"
  local haystack="$2"
  local needle="$3"
  if [[ "$haystack" != *"$needle"* ]]; then
    pass "$name"
  else
    fail "$name" "expected output NOT to contain: ${needle}"
  fi
}

assert_succeeds() {
  local name="$1"
  shift
  local out
  if out="$("$@" 2>&1)"; then
    pass "$name"
  else
    fail "$name" "command failed: $* | output: ${out}"
  fi
}

assert_fails() {
  local name="$1"
  shift
  local out
  if out="$("$@" 2>&1)"; then
    fail "$name" "expected failure but succeeded: $* | output: ${out}"
  else
    pass "$name"
  fi
}

printf '=== 1. check-release-needed.sh ===\n'

gh_out="${work_dir}/check.out"
: > "$gh_out"
out="$(
  UPSTREAM_RELEASE_JSON_FILE="${fixtures_src}/github-api/upstream-latest-v0.13.0.json" \
  TARGET_TAGS_JSON_FILE="${fixtures_src}/github-api/target-tags-stale.json" \
  GITHUB_OUTPUT="$gh_out" \
  "${scripts_dir}/check-release-needed.sh" --ref stable --repo code-of-hephaestus/neovim-builds
)"
assert_contains "check-release: new version sets version=v0.13.0" "$out" "version=v0.13.0"
assert_contains "check-release: new version pins git_ref=v0.13.0" "$out" "git_ref=v0.13.0"
assert_contains "check-release: new version sets already_exists=false" "$out" "already_exists=false"
assert_contains "check-release: new version sets should_build=true" "$out" "should_build=true"
gh_out_content="$(cat "$gh_out")"
assert_contains "check-release: writes version to GITHUB_OUTPUT" "$gh_out_content" "version=v0.13.0"
assert_contains "check-release: writes should_build to GITHUB_OUTPUT" "$gh_out_content" "should_build=true"

out="$(
  UPSTREAM_RELEASE_JSON_FILE="${fixtures_src}/github-api/upstream-latest-v0.13.0.json" \
  TARGET_TAGS_JSON_FILE="${fixtures_src}/github-api/target-tags-empty.json" \
  "${scripts_dir}/check-release-needed.sh" --ref stable
)"
assert_contains "check-release: empty target tags builds new release" "$out" "should_build=true"

out="$(
  UPSTREAM_RELEASE_JSON_FILE="${fixtures_src}/github-api/upstream-latest-v0.13.0.json" \
  TARGET_TAGS_JSON_FILE="${fixtures_src}/github-api/target-tags-existing.json" \
  "${scripts_dir}/check-release-needed.sh" --ref stable
)"
assert_contains "check-release: existing version sets already_exists=true" "$out" "already_exists=true"
assert_contains "check-release: existing version skips build" "$out" "should_build=false"

out="$(
  UPSTREAM_RELEASE_JSON_FILE="${fixtures_src}/github-api/upstream-latest-v0.13.0.json" \
  TARGET_TAGS_JSON_FILE="${fixtures_src}/github-api/target-tags-existing.json" \
  "${scripts_dir}/check-release-needed.sh" --ref stable --force true
)"
assert_contains "check-release: existing + force=true builds" "$out" "should_build=true"
assert_contains "check-release: existing + force=true reason" "$out" "forced rebuild"

out="$(
  UPSTREAM_RELEASE_JSON_FILE="${fixtures_src}/github-api/upstream-latest-v0.13.0.json" \
  TARGET_TAGS_JSON_FILE="${fixtures_src}/github-api/target-tags-existing.json" \
  "${scripts_dir}/check-release-needed.sh" --ref stable --dry-run true
)"
assert_contains "check-release: existing + dry-run=true builds" "$out" "should_build=true"
assert_contains "check-release: existing + dry-run=true reason" "$out" "dry-run build"

out="$(
  TARGET_TAGS_JSON_FILE="${fixtures_src}/github-api/target-tags-stale.json" \
  "${scripts_dir}/check-release-needed.sh" --ref v0.12.7
)"
assert_contains "check-release: explicit ref sets version=v0.12.7" "$out" "version=v0.12.7"
assert_contains "check-release: explicit ref builds when missing" "$out" "should_build=true"

assert_fails "check-release: invalid --ref injection rejected" \
  env TARGET_TAGS_JSON_FILE="${fixtures_src}/github-api/target-tags-stale.json" \
  "${scripts_dir}/check-release-needed.sh" --ref 'v0.13.0; id'

assert_fails "check-release: rate-limited upstream JSON fails" \
  env UPSTREAM_RELEASE_JSON_FILE="${fixtures_src}/github-api/upstream-rate-limited.json" \
  TARGET_TAGS_JSON_FILE="${fixtures_src}/github-api/target-tags-stale.json" \
  "${scripts_dir}/check-release-needed.sh" --ref stable

assert_fails "check-release: invalid upstream tag_name fails" \
  env UPSTREAM_RELEASE_JSON_FILE="${fixtures_src}/github-api/upstream-invalid-tag.json" \
  TARGET_TAGS_JSON_FILE="${fixtures_src}/github-api/target-tags-stale.json" \
  "${scripts_dir}/check-release-needed.sh" --ref stable

printf '\n=== 2. verify-binary.sh ===\n'

assert_succeeds "verify-binary: amd64 ELF passes as amd64" \
  "${scripts_dir}/verify-binary.sh" "${fixtures_dir}/binaries/nvim-amd64.elf" amd64
assert_succeeds "verify-binary: arm64 ELF passes as arm64" \
  "${scripts_dir}/verify-binary.sh" "${fixtures_dir}/binaries/nvim-arm64.elf" arm64
assert_fails "verify-binary: amd64 ELF fails as arm64" \
  "${scripts_dir}/verify-binary.sh" "${fixtures_dir}/binaries/nvim-amd64.elf" arm64
assert_fails "verify-binary: arm64 ELF fails as amd64" \
  "${scripts_dir}/verify-binary.sh" "${fixtures_dir}/binaries/nvim-arm64.elf" amd64
assert_fails "verify-binary: non-ELF file fails" \
  "${scripts_dir}/verify-binary.sh" "${fixtures_dir}/binaries/not-an-elf.txt" amd64
assert_fails "verify-binary: unknown arch fails" \
  "${scripts_dir}/verify-binary.sh" "${fixtures_dir}/binaries/nvim-amd64.elf" riscv64

printf '\n=== 3. extract-nvim-version.sh ===\n'

banner_lf="${work_dir}/banner-lf.txt"
gh_out="${work_dir}/extract-lf.out"
: > "$gh_out"
out="$(
  GITHUB_OUTPUT="$gh_out" \
  "${scripts_dir}/extract-nvim-version.sh" \
    "${fixtures_dir}/fake-nvim/valid-v0.13.0" \
    --expected-version v0.13.0 \
    --banner-out "$banner_lf"
)"
assert_eq "extract-version: LF fixture returns version=v0.13.0" "version=v0.13.0" "$out"
banner_lf_content="$(cat "$banner_lf")"
assert_contains "extract-version: LF banner contains LuaJIT line" "$banner_lf_content" "LuaJIT 2.1.1795877850"
assert_not_contains "extract-version: LF banner stops at blank line" "$banner_lf_content" 'Run "nvim -V1 -v"'
gh_out_content="$(cat "$gh_out")"
assert_contains "extract-version: writes version_info heredoc" "$gh_out_content" "version_info<<EOF_"

banner_crlf="${work_dir}/banner-crlf.txt"
gh_out="${work_dir}/extract-crlf.out"
: > "$gh_out"
out="$(
  GITHUB_OUTPUT="$gh_out" \
  "${scripts_dir}/extract-nvim-version.sh" \
    "${fixtures_dir}/fake-nvim/valid-crlf" \
    --expected-version v0.13.0 \
    --banner-out "$banner_crlf"
)"
assert_eq "extract-version: CRLF fixture returns version=v0.13.0" "version=v0.13.0" "$out"
if LC_ALL=C grep -q $'\r' "$banner_crlf"; then
  fail "extract-version: CRLF banner stripped CR bytes" "found CR byte in banner"
else
  pass "extract-version: CRLF banner stripped CR bytes"
fi
if LC_ALL=C grep -q $'\r' "$gh_out"; then
  fail "extract-version: CRLF GITHUB_OUTPUT stripped CR bytes" "found CR byte in GITHUB_OUTPUT"
else
  pass "extract-version: CRLF GITHUB_OUTPUT stripped CR bytes"
fi

assert_fails "extract-version: expected version mismatch fails" \
  "${scripts_dir}/extract-nvim-version.sh" "${fixtures_dir}/fake-nvim/wrong-version" --expected-version v0.13.0
assert_fails "extract-version: empty output fails" \
  "${scripts_dir}/extract-nvim-version.sh" "${fixtures_dir}/fake-nvim/empty"
assert_fails "extract-version: malformed injection output fails" \
  "${scripts_dir}/extract-nvim-version.sh" "${fixtures_dir}/fake-nvim/malformed-injection"

printf '\n=== 4. package-deb.sh ===\n'

build_amd64="${work_dir}/build-amd64"
out_pkg_dir="${work_dir}/packaged"
mkdir -p "$build_amd64" "$out_pkg_dir"
cpack_log_amd64="${work_dir}/cpack-amd64.log"
gh_out="${work_dir}/pkg-amd64.out"
: > "$gh_out"
out="$(
  CPACK_BIN="${fixtures_dir}/bin/mock-cpack" \
  MOCK_CPACK_LOG="$cpack_log_amd64" \
  GITHUB_OUTPUT="$gh_out" \
  "${scripts_dir}/package-deb.sh" "$build_amd64" v0.13.0 amd64 "$out_pkg_dir"
)"
cpack_args_amd64="$(cat "$cpack_log_amd64")"
assert_contains "package-deb: amd64 passes -G DEB" "$cpack_args_amd64" "DEB"
assert_contains "package-deb: amd64 sets CPACK_PACKAGE_FILE_NAME" "$cpack_args_amd64" "CPACK_PACKAGE_FILE_NAME=nvim-v0.13.0-linux-amd64"
assert_contains "package-deb: amd64 sets Conflicts=neovim-runtime" "$cpack_args_amd64" "CPACK_DEBIAN_PACKAGE_CONFLICTS=neovim-runtime"
assert_contains "package-deb: amd64 sets Replaces=neovim-runtime" "$cpack_args_amd64" "CPACK_DEBIAN_PACKAGE_REPLACES=neovim-runtime"
assert_contains "package-deb: amd64 emits deb_filename" "$out" "deb_filename=nvim-v0.13.0-linux-amd64.deb"
assert_contains "package-deb: amd64 writes GITHUB_OUTPUT" "$(cat "$gh_out")" "deb_filename=nvim-v0.13.0-linux-amd64.deb"
assert_succeeds "package-deb: amd64 output passes verify-deb.sh" \
  "${scripts_dir}/verify-deb.sh" "${out_pkg_dir}/nvim-v0.13.0-linux-amd64.deb" v0.13.0 amd64

build_arm64="${work_dir}/build-arm64"
mkdir -p "$build_arm64"
cpack_log_arm64="${work_dir}/cpack-arm64.log"
assert_succeeds "package-deb: arm64 packages cleanly" \
  env CPACK_BIN="${fixtures_dir}/bin/mock-cpack" MOCK_CPACK_LOG="$cpack_log_arm64" \
  "${scripts_dir}/package-deb.sh" "$build_arm64" v0.13.0 arm64 "$out_pkg_dir"
assert_contains "package-deb: arm64 sets CPACK_PACKAGE_FILE_NAME" "$(cat "$cpack_log_arm64")" "CPACK_PACKAGE_FILE_NAME=nvim-v0.13.0-linux-arm64"
assert_succeeds "package-deb: arm64 output passes verify-deb.sh" \
  "${scripts_dir}/verify-deb.sh" "${out_pkg_dir}/nvim-v0.13.0-linux-arm64.deb" v0.13.0 arm64

assert_fails "package-deb: invalid version rejected" \
  env CPACK_BIN="${fixtures_dir}/bin/mock-cpack" \
  "${scripts_dir}/package-deb.sh" "$build_amd64" 0.13.0 amd64
assert_fails "package-deb: invalid arch rejected" \
  env CPACK_BIN="${fixtures_dir}/bin/mock-cpack" \
  "${scripts_dir}/package-deb.sh" "$build_amd64" v0.13.0 x86_64

printf '\n=== 5. verify-deb.sh ===\n'

assert_succeeds "verify-deb: valid amd64 fixture passes" \
  "${scripts_dir}/verify-deb.sh" "${fixtures_dir}/debs/nvim-v0.13.0-linux-amd64.deb" v0.13.0 amd64
assert_succeeds "verify-deb: valid arm64 fixture passes" \
  "${scripts_dir}/verify-deb.sh" "${fixtures_dir}/debs/nvim-v0.13.0-linux-arm64.deb" v0.13.0 arm64
assert_fails "verify-deb: wrong arch fails" \
  "${scripts_dir}/verify-deb.sh" "${fixtures_dir}/debs/nvim-v0.13.0-linux-amd64.deb" v0.13.0 arm64
assert_fails "verify-deb: wrong version fails" \
  "${scripts_dir}/verify-deb.sh" "${fixtures_dir}/debs/nvim-v0.13.0-linux-amd64.deb" v0.12.5 amd64
assert_fails "verify-deb: missing conflicts/replaces fails" \
  "${scripts_dir}/verify-deb.sh" "${fixtures_dir}/debs/nvim-missing-conflicts.deb" v0.13.0 amd64
assert_fails "verify-deb: wrong package name fails" \
  "${scripts_dir}/verify-deb.sh" "${fixtures_dir}/debs/nvim-wrong-package.deb" v0.13.0 amd64
assert_fails "verify-deb: missing binary fails" \
  "${scripts_dir}/verify-deb.sh" "${fixtures_dir}/debs/nvim-missing-binary.deb" v0.13.0 amd64

printf '\n=== 6. prepare-release.sh ===\n'

dist_ok="${work_dir}/dist-ok"
mkdir -p "$dist_ok"
cp "${fixtures_dir}/debs/nvim-v0.13.0-linux-amd64.deb" "$dist_ok/"
cp "${fixtures_dir}/debs/nvim-v0.13.0-linux-arm64.deb" "$dist_ok/"
notes_ok="${work_dir}/release-notes.md"
assert_succeeds "prepare-release: dual-arch dist succeeds" \
  "${scripts_dir}/prepare-release.sh" \
    --dist-dir "$dist_ok" \
    --version v0.13.0 \
    --repo code-of-hephaestus/neovim-builds \
    --out-notes "$notes_ok" \
    --version-info-file "${fixtures_src}/nvim-version/valid-crlf.txt"

assert_succeeds "prepare-release: SHA256SUMS verifies cleanly" \
  bash -c "cd $(printf '%q' "$dist_ok") && sha256sum -c SHA256SUMS"
notes_content="$(cat "$notes_ok")"
assert_contains "prepare-release: notes include amd64 download URL" "$notes_content" "https://github.com/code-of-hephaestus/neovim-builds/releases/download/v0.13.0/nvim-v0.13.0-linux-amd64.deb"
assert_contains "prepare-release: notes include arm64 download URL" "$notes_content" "https://github.com/code-of-hephaestus/neovim-builds/releases/download/v0.13.0/nvim-v0.13.0-linux-arm64.deb"
assert_contains "prepare-release: notes include Ubuntu 24.04+ compatibility" "$notes_content" "Ubuntu 24.04+ / Debian 13+"
assert_contains "prepare-release: notes include neovim-runtime note" "$notes_content" "neovim-runtime"
if LC_ALL=C grep -q $'\r' "$notes_ok"; then
  fail "prepare-release: notes contain no CR bytes" "found CR byte in release-notes.md"
else
  pass "prepare-release: notes contain no CR bytes"
fi

dist_missing="${work_dir}/dist-missing"
mkdir -p "$dist_missing"
cp "${fixtures_dir}/debs/nvim-v0.13.0-linux-amd64.deb" "$dist_missing/"
assert_fails "prepare-release: missing arm64 deb fails" \
  "${scripts_dir}/prepare-release.sh" \
    --dist-dir "$dist_missing" \
    --version v0.13.0 \
    --repo code-of-hephaestus/neovim-builds \
    --out-notes "${work_dir}/notes-missing.md"

dist_bad="${work_dir}/dist-bad"
mkdir -p "$dist_bad"
cp "${fixtures_dir}/debs/nvim-missing-conflicts.deb" "${dist_bad}/nvim-v0.13.0-linux-amd64.deb"
cp "${fixtures_dir}/debs/nvim-v0.13.0-linux-arm64.deb" "$dist_bad/"
assert_fails "prepare-release: invalid deb fails validation" \
  "${scripts_dir}/prepare-release.sh" \
    --dist-dir "$dist_bad" \
    --version v0.13.0 \
    --repo code-of-hephaestus/neovim-builds \
    --out-notes "${work_dir}/notes-bad.md"

printf '\n=== 7. Static checks ===\n'

sh_files=("${scripts_dir}"/*.sh "${repo_root}"/tests/*.sh "${fixtures_src}"/*.sh)
assert_succeeds "static: bash -n syntax check" bash -n "${sh_files[@]}"

if command -v shellcheck >/dev/null 2>&1; then
  assert_succeeds "static: shellcheck" shellcheck "${sh_files[@]}"
else
  printf 'SKIP: shellcheck not installed\n'
fi

yaml_python=""
for candidate in python3 /usr/bin/python3; do
  if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c 'import yaml' >/dev/null 2>&1; then
    yaml_python="$candidate"
    break
  fi
done

if [[ -n "$yaml_python" ]]; then
  assert_succeeds "static: workflow YAML & security policy check" \
    "$yaml_python" - "${repo_root}/.github/workflows" <<'PY'
import pathlib
import re
import sys
import yaml

workflows_dir = pathlib.Path(sys.argv[1])
workflow_files = sorted(list(workflows_dir.glob("*.yml")) + list(workflows_dir.glob("*.yaml")))
if not workflow_files:
    raise SystemExit("No workflow files found")

sha_re = re.compile(r"^[^@\s]+@[0-9a-f]{40}$")
interp_re = re.compile(r"\$\{\{\s*(inputs|steps|github\.event)\.")
forbidden_env = {"ACTIONS_RUNNER_DEBUG", "ACTIONS_STEP_DEBUG"}
errors = []

for wf in workflow_files:
    data = yaml.safe_load(wf.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        errors.append(f"{wf.name}: top-level YAML must be a mapping")
        continue

    top_env = data.get("env") or {}
    if isinstance(top_env, dict):
        for key in forbidden_env & set(top_env.keys()):
            errors.append(f"{wf.name}: forbidden env key {key}")

    jobs = data.get("jobs") or {}
    for job_name, job in jobs.items():
        if not isinstance(job, dict):
            continue
        job_env = job.get("env") or {}
        if isinstance(job_env, dict):
            for key in forbidden_env & set(job_env.keys()):
                errors.append(f"{wf.name}:{job_name}: forbidden env key {key}")
        for idx, step in enumerate(job.get("steps") or [], start=1):
            if not isinstance(step, dict):
                continue
            step_env = step.get("env") or {}
            if isinstance(step_env, dict):
                for key in forbidden_env & set(step_env.keys()):
                    errors.append(f"{wf.name}:{job_name}:step#{idx}: forbidden env key {key}")
            uses = step.get("uses")
            if isinstance(uses, str) and not uses.startswith("./"):
                if not sha_re.match(uses):
                    errors.append(f"{wf.name}:{job_name}:step#{idx}: unpinned uses '{uses}'")
            run = step.get("run")
            if isinstance(run, str):
                match = interp_re.search(run)
                if match:
                    errors.append(
                        f"{wf.name}:{job_name}:step#{idx}: raw expression interpolation '{match.group(0)}' in run"
                    )

if errors:
    raise SystemExit("\n".join(errors))
print(f"Validated {len(workflow_files)} workflow file(s)")
PY
else
  printf 'SKIP: PyYAML not installed\n'
fi

printf '\nSummary: %d passed, %d failed\n' "$pass_count" "$fail_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
