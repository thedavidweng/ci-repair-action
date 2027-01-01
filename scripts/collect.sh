#!/usr/bin/env bash
# Writes the relevant parts of the failed jobs' logs to context.txt.
set -euo pipefail

work="$RUNNER_TEMP/free-agent"

if [ "$EDIT" = true ]; then
  branches=$(gh api "repos/$GITHUB_REPOSITORY/git/matching-refs/heads/fix/ci-" --jq '.[].ref | select(test("^refs/heads/fix/ci-[0-9]+$"))')
  if [ -n "$branches" ]; then
    echo "::error::$branches is waiting for review. Delete the branch to allow a new attempt."
    exit 1
  fi
fi

gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs/$RUN_ID/jobs?per_page=100" --jq '.jobs[] | select(.conclusion == "failure") | "\(.id) \(.name)"' >"$work/jobs"
[ -s "$work/jobs" ] || {
  echo "::error::Run $RUN_ID has no failed job."
  exit 1
}

while read -r id name; do
  printf '## Job: %s\n\n' "$name"
  gh api --allow-escape-sequences "repos/$GITHUB_REPOSITORY/actions/jobs/$id/logs" |
    sed -E $'s/\x1b\\[[0-9;]*[A-Za-z]//g; s/^[0-9T:.-]+Z //' |
    sed -E '/^##\[(group|endgroup)\]/d' >"$work/job.log"
  grep -nE -- '--- FAIL|FAIL|[Ee]rror|panic|assert' "$work/job.log" | tail -60 || true
  printf '\n### Last lines\n\n'
  tail -250 "$work/job.log"
done <"$work/jobs" >>"$work/context.txt"
