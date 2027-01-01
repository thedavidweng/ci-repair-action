#!/usr/bin/env bash
# save.sh start: remembers the checkout before the model works in it.
# save.sh finish: writes what the model changed since then to fix.patch.
set -euo pipefail

work="$RUNNER_TEMP/ci-repair"
# A separate index, so that the model sees a normal checkout.
export GIT_INDEX_FILE="$work/index"

if [ "$1" = start ]; then
  git read-tree HEAD
  git add --all
  git write-tree >"$work/before"
  exit
fi

before=$(cat "$work/before")
git add --all
# A new binary file is a by-product of a test run, such as a .pyc file.
git diff --cached --numstat --no-renames --diff-filter=A -z "$before" |
  while IFS=$'\t' read -r -d '' added _ path; do
    [ "$added" != - ] || git rm --quiet --cached -- "$path"
  done
git diff --cached --binary "$before" >"$work/out/fix.patch"
git diff --cached --stat "$before"
git rev-parse HEAD >"$work/out/base"
tail -c 3000 "$work/transcript.txt" >"$work/out/summary.txt"
[ ! -s "$work/out/fix.patch" ] || echo "found=true" >>"$GITHUB_OUTPUT"
