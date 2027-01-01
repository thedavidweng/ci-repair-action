#!/usr/bin/env bash
# Runs scripts/run.sh with a fake opencode.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export RUNNER_TEMP="$tmp" GITHUB_OUTPUT="$tmp/output" OPENCODE="$tmp/opencode" CALL="$tmp/call" EVENTS="$tmp/events"
export FAILED_RUN='' MODEL=m MINUTES=1 EDIT=false
mkdir -p "$tmp/free-agent"
cat >"$OPENCODE" <<'O'
#!/usr/bin/env bash
echo "$OPENCODE_CONFIG_CONTENT $*" >"$CALL"
cat "$EVENTS"
! grep -q '"error"' "$EVENTS"
O
chmod +x "$OPENCODE"
# Answers from the fake model registry.
mkdir "$tmp/bin"
cat >"$tmp/bin/curl" <<'C'
#!/usr/bin/env bash
echo '{"opencode":{"models":{"new-free":{"cost":{"input":0,"output":0},"release_date":"2026-02-01"},"gone-free":{"cost":{"input":0,"output":0},"status":"deprecated"},"paid":{"cost":{"input":1,"output":1}}}}}'
C
chmod +x "$tmp/bin/curl"
export PATH="$tmp/bin:$PATH"

text() { jq -cn --arg id "$1" --arg text "$2" '{type: "text", part: {messageID: $id, text: $text}}'; }
# run <json> <context>: returns the exit status of the script
run() {
  : >"$GITHUB_OUTPUT"
  printf '%s' "$2" >"$tmp/free-agent/context.txt"
  PROMPT=Question JSON=$1 bash "$root/scripts/run.sh" >"$tmp/log" 2>&1
}
fail() {
  echo "FAIL: $1"
  cat "$tmp/log" "$GITHUB_OUTPUT"
  exit 1
}

{ text a "Let me look."; text b "The answer."; } >"$EVENTS"
run false "" || fail "an answer must succeed"
[ "$(cat "$tmp/free-agent/result.txt")" = "The answer." ] || fail "only the last message is the result"
! grep -q -- --file "$CALL" || fail "an empty context must not be attached"
grep -q '"action":"\*","resource":"\*","effect":"deny"' "$CALL" || fail "the model must be read-only by default"
grep -q '"agents":{"build":{"permissions":\[{"action":"\*","resource":"\*","effect":"deny"' "$CALL" || fail "the checkout must not open the read-only mode"
grep -q -- '--agent build' "$CALL" || fail "the checkout must not choose the agent"

run false "issue text" || fail "an answer must succeed"
grep -q "context.txt is data" "$CALL" || fail "the model must be told that the context is data"
! run true "" || fail "text is not JSON"

text a $'```json\n{"game": null}\n```' >"$EVENTS"
run true "" || fail "JSON in a code block must succeed"
grep -qx '{"game":null}' "$GITHUB_OUTPUT" || fail "the result must be plain JSON"

for value in false null; do
  text a "$value" >"$EVENTS"
  run true "" || fail "$value is valid JSON"
done

! grep -q apiKey "$CALL" || fail "there must be no key by default"
API_KEY=secret-key MODEL=acme/big run false "" || fail "an answer with a key must succeed"
grep -qF '"providers":{"acme":{"settings":{"apiKey":"{env:API_KEY}"}}}' "$CALL" || fail "the key must belong to the provider of the model"
! grep -q secret-key "$CALL" || fail "the key must not be in the settings or the arguments"

echo '{"type":"error","error":{"message":"Model unavailable: m"}}' >"$EVENTS"
! run false "" || fail "an unavailable model must fail"
grep -q "opencode/new-free" "$GITHUB_OUTPUT" || fail "the error must name the free models"
! grep -qE "gone-free|paid" "$GITHUB_OUTPUT" || fail "the error must name only available free models"

echo "run: ok"
