#!/usr/bin/env bash
# Installs a pinned OpenCode and lets the model work in the checkout.
set -euo pipefail

version=2.7.0
sha256=da3079ad0a80fa2c4c751ac5a14e1d6f7877f2529cbc417a039fe563e7171c60
work="$RUNNER_TEMP/ci-repair"

if [ "$RUNNER_OS-$RUNNER_ARCH" != Linux-X64 ]; then
  echo "::error::CI Repair needs a Linux x64 runner."
  exit 1
fi

curl -fsSL --retry 3 -o "$work/opencode.tar.gz" "https://github.com/anomalyco/opencode/releases/download/v$version/opencode-linux-x64.tar.gz"
echo "$sha256  $work/opencode.tar.gz" | sha256sum --check --quiet
mkdir "$work/opencode"
tar -xzf "$work/opencode.tar.gz" -C "$work/opencode"

# Web search asks which provider to use. Nobody can answer, and OpenCode then fails the whole run.
export OPENCODE_CONFIG_CONTENT='{"permissions":[{"action":"websearch","resource":"*","effect":"deny"}]}'
timeout "${MINUTES}m" "$work/opencode/opencode" run --standalone --auto --model "$MODEL" \
  --file "$work/failure.log" "$(cat "$work/scripts/prompt.md")" | tee "$work/transcript.txt"
