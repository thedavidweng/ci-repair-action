#!/usr/bin/env bash
# Runs scripts/publish.sh against a local remote and a fake gh.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "$*" >>"$CALLS"
case "$*" in
  "api repos/o/r "*) echo trunk ;;
  "workflow run no-dispatch.yml "*) exit 1 ;;
esac
GH
chmod +x "$tmp/bin/gh"

export PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" RUN_ID=7 ISSUE_TITLE="CI fails: CI" BRANCH=fix/ci-7 COMMIT_MESSAGE="fix: repair" ERROR=
export GITHUB_RUN_ID=8 GITHUB_REPOSITORY=o/r GITHUB_SERVER_URL=https://github.com GITHUB_STEP_SUMMARY="$tmp/step-summary"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

# publish <file to change> <verify workflow> [newer content of code on the default branch]: returns the exit status of the script
publish() {
  rm -rf "$tmp/repo" "$tmp/remote" "$tmp/runner" "$CALLS"
  mkdir -p "$tmp/repo/.github/workflows" "$tmp/runner/free-agent/out"
  git init -q --bare "$tmp/remote"
  cd "$tmp/repo"
  git init -q -b main
  echo old >code
  echo "on: workflow_dispatch" >.github/workflows/plain.yml
  echo "on: push" >.github/workflows/no-dispatch.yml
  # shellcheck disable=SC2016
  echo 'token: ${{ secrets.TOKEN }}' >.github/workflows/secret.yml
  git add --all && git commit -qm base && git remote add origin "$tmp/remote"
  git rev-parse HEAD >"$tmp/runner/free-agent/out/base"
  echo "# newer" >>.github/workflows/plain.yml
  echo "${3:-old}" >code
  git commit -qam newer && git push -q origin HEAD:trunk
  git checkout -q --detach HEAD~1
  echo new >"$1"
  git add --all && git diff --cached --binary >"$tmp/runner/free-agent/out/fix.patch"
  git reset -q --hard
  echo cause >"$tmp/runner/free-agent/out/summary.txt"
  RUNNER_TEMP="$tmp/runner" VERIFY_WORKFLOW=$2 bash "$root/scripts/publish.sh" >"$tmp/log" 2>&1
}
fail() {
  echo "FAIL: $1"
  cat "$tmp/log"
  exit 1
}

publish code plain.yml || fail "a valid patch must be published"
[ "$(git -C "$tmp/remote" show fix/ci-7:code)" = new ] || fail "the branch must hold the fix"
grep -q newer <<<"$(git -C "$tmp/remote" show fix/ci-7:.github/workflows/plain.yml)" || fail "the branch must start at the newest commit"
grep -q "workflow run plain.yml" "$CALLS" || fail "the verify workflow must start"

grep -q "compare/trunk...fix%2Fci-7" "$tmp/runner/free-agent/report.md" || fail "the report must link to the comparison with the default branch"

publish code no-dispatch.yml || fail "a verify workflow that does not start must not stop the report"
grep -q "issue create" "$CALLS" || fail "the report must be posted"

publish code secret.yml || fail "a valid patch must be published"
! grep -q "workflow run" "$CALLS" || fail "a workflow with secrets must not run unreviewed code"

publish code "" conflicting || fail "a conflict must be reported, not fail"
grep -q "conflicts with newer changes" "$tmp/runner/free-agent/report.md" || fail "the report must name the conflict"
[ "$(git -C "$tmp/remote" branch --format='%(refname:short)')" = trunk ] || fail "a conflicting patch must not be pushed"

ERROR="Model unavailable" publish code "" || fail "an error must be reported"
grep -q "Model unavailable" "$tmp/runner/free-agent/report.md" || fail "the report must name the error"
[ "$(git -C "$tmp/remote" branch --format='%(refname:short)')" = trunk ] || fail "an error must not push a branch"

! publish .github/workflows/no-dispatch.yml "" || fail "a patch to .github must be refused"
[ "$(git -C "$tmp/remote" branch --format='%(refname:short)')" = trunk ] || fail "a refused patch must not be pushed"

echo "publish: ok"
