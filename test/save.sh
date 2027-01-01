#!/usr/bin/env bash
# The patch must hold the model's change, and nothing that setup or a test run left behind.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export RUNNER_TEMP="$tmp/runner" GITHUB_OUTPUT="$tmp/output" GIT_CONFIG_GLOBAL=/dev/null

mkdir -p "$tmp/repo" "$RUNNER_TEMP/ci-repair/out"
echo cause >"$RUNNER_TEMP/ci-repair/transcript.txt"
cd "$tmp/repo"
git init -q
echo old >code
git add --all && git -c user.name=t -c user.email=t@example.com commit -qm base
expect() {
  : >"$GITHUB_OUTPUT"
  bash "$root/scripts/save.sh" finish >/dev/null
  changed=$(git apply --numstat --allow-empty "$RUNNER_TEMP/ci-repair/out/fix.patch" | cut -f3 | tr '\n' ' ')
  [ "$changed" = "$1" ] || { echo "FAIL: the patch changes '$changed', not '$1'"; exit 1; }
}

echo installed >from-setup
bash "$root/scripts/save.sh" start
printf '\0\1' >cache.pyc
expect ""
[ ! -s "$GITHUB_OUTPUT" ] || { echo "FAIL: a by-product is not a fix"; exit 1; }

echo new >code
echo case >"new test"
expect "code new test "
grep -qx found=true "$GITHUB_OUTPUT"

echo "save: ok"
