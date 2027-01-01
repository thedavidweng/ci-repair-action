#!/usr/bin/env bash
# Pushes the patch to a branch and reports it in an issue. With ERROR, it only reports the error.
# The patch and the summary come from a model. Treat them as data.
set -euo pipefail

out="$RUNNER_TEMP/free-agent/out"
result="No change was proposed."
base=$(gh api "repos/$GITHUB_REPOSITORY" --jq .default_branch)

push_fix() {
  if [ -n "$(git diff --cached --name-only --no-renames -- .github)" ]; then
    echo "::error::The patch changes .github."
    exit 1
  fi
  "${git[@]}" -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" commit --quiet --message "$COMMIT_MESSAGE"
  "${git[@]}" push --quiet origin "$BRANCH"

  checks="No checks ran on the branch."
  if [ -n "$VERIFY_WORKFLOW" ]; then
    # The run executes code that nobody has reviewed, so it must not reach a secret.
    if grep -qE 'secrets|id-token: write' ".github/workflows/$VERIFY_WORKFLOW"; then
      checks="No checks ran on the branch, because $VERIFY_WORKFLOW uses secrets."
    elif gh workflow run "$VERIFY_WORKFLOW" -R "$GITHUB_REPOSITORY" --ref "$BRANCH"; then
      checks="$VERIFY_WORKFLOW started on the branch."
    else
      checks="No checks ran on the branch, because $VERIFY_WORKFLOW did not start. It needs a \`workflow_dispatch\` trigger."
    fi
  fi
  result="Proposed change: $GITHUB_SERVER_URL/$GITHUB_REPOSITORY/compare/$base...$(jq -rn --arg b "$BRANCH" '$b | @uri')?expand=1

$checks Review the change before you open the pull request."
}

if [ -n "$ERROR" ]; then
  mkdir -p "$out"
  result="The model gave no answer."
  printf '%s\n' "$ERROR" >"$out/summary.txt"
elif [ -s "$out/fix.patch" ]; then
  if [ "$(git rev-parse HEAD)" != "$(cat "$out/base")" ]; then
    echo "::error::Check out the commit that the patch was made for."
    exit 1
  fi
  git=(git -c core.hooksPath=/dev/null -c "credential.helper=!gh auth git-credential")
  # GitHub refuses a push that brings older workflow files, so the branch starts at the newest commit.
  "${git[@]}" fetch --quiet --depth 1 origin "refs/heads/$base"
  git switch --quiet --create "$BRANCH" FETCH_HEAD
  if git apply --3way "$out/fix.patch"; then
    push_fix
  else
    result="The model proposed a change, but it conflicts with newer changes on \`$base\`. Get \`fix.patch\` from the \`free-agent\` artifact of $GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID."
  fi
fi

{
  echo "$result"
  echo
  echo "Run: $GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$RUN_ID"
  echo
  echo "Output, not checked by a person:"
  echo
  sed -E $'s/\x1b\\[[0-9;]*m//g; s/^/    /' "$out/summary.txt"
} >"$RUNNER_TEMP/free-agent/report.md"
cat "$RUNNER_TEMP/free-agent/report.md" >>"$GITHUB_STEP_SUMMARY"

export ISSUE_TITLE
find_issue() {
  gh issue list -R "$GITHUB_REPOSITORY" --state open --limit 1000 --json number,title --jq '[.[] | select(.title == env.ISSUE_TITLE) | .number][0] // empty'
}
# The branch is already pushed, so a short GitHub outage must not lose the report.
issue=$(find_issue || { sleep 10 && find_issue; } || { sleep 30 && find_issue; })
if [ -n "$issue" ]; then
  gh issue comment "$issue" -R "$GITHUB_REPOSITORY" --body-file "$RUNNER_TEMP/free-agent/report.md"
else
  gh issue create -R "$GITHUB_REPOSITORY" --title "$ISSUE_TITLE" --body-file "$RUNNER_TEMP/free-agent/report.md"
fi
