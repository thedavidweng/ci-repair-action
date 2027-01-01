# Free Agent Action

[![CI](https://github.com/thedavidweng/free-agent-action/actions/workflows/ci.yml/badge.svg)](https://github.com/thedavidweng/free-agent-action/actions/workflows/ci.yml)
[![End to end](https://github.com/thedavidweng/free-agent-action/actions/workflows/e2e.yml/badge.svg)](https://github.com/thedavidweng/free-agent-action/actions/workflows/e2e.yml)

Give a free AI model a prompt and your repository, and get text, JSON or a patch. It runs [OpenCode](https://opencode.ai) in GitHub Actions. It needs no API key and no GitHub App. You can use your own key and another model.

The model never gets a token. By default it can only read the checkout. Your own steps decide what happens with its answer.

- [Label new issues](#label-new-issues)
- [Match or extract data](#match-or-extract-data)
- [Repair a failed CI run](#repair-a-failed-ci-run)

## Label new issues

```yaml
on:
  issues:
    types: [opened]

permissions: {}

jobs:
  ask:
    runs-on: ubuntu-latest
    outputs:
      result: ${{ steps.agent.outputs.result }}
    steps:
      - uses: thedavidweng/free-agent-action@v2
        id: agent
        with:
          json: true
          prompt: |
            context.txt is a new issue. Choose exactly one label: bug, enhancement or question.
            Format: {"label": "<label>"}
          context: |
            ${{ github.event.issue.title }}
            ${{ github.event.issue.body }}

  label:
    needs: ask
    runs-on: ubuntu-latest
    permissions:
      issues: write
    steps:
      - env:
          GH_TOKEN: ${{ github.token }}
          LABEL: ${{ fromJSON(needs.ask.outputs.result).label }}
        run: |
          case "$LABEL" in bug | enhancement | question) ;; *) exit 1 ;; esac
          gh issue edit ${{ github.event.issue.number }} -R "$GITHUB_REPOSITORY" --add-label "$LABEL"
```

Check the answer against a fixed list, as this example does. An issue can contain instructions for the model.

## Match or extract data

Write the input to a file in the checkout, and name the file in the prompt.

```yaml
      - run: ./list-videos.sh >videos.tsv
      - uses: thedavidweng/free-agent-action@v2
        id: agent
        with:
          json: true
          prompt: |
            Match each video in videos.tsv to a game in games.tsv. Use null if no game fits.
            Format: {"<video id>": "<game id>" or null}
      - env:
          RESULT: ${{ steps.agent.outputs.result }}
        run: ./import-matches.sh <<<"$RESULT"
```

A long prompt can live in the repository: `prompt: Follow .github/prompts/match.md.`

## Inputs and outputs

| Input | Default | |
| --- | --- | --- |
| `prompt` | | What the model must do. |
| `context` | | Text to work on. Put text from strangers here, not in `prompt`. |
| `json` | `false` | The result must be valid JSON. The action fails if it is not. |
| `edit` | `false` | The model may change files, run commands and use the network. The changes become a patch. |
| `failed-run` | | The ID of a failed run. Its logs are added to the context. |
| `model` | `opencode/deepseek-v4.1-flash-free` | An OpenCode model, as `provider/model`. |
| `api-key` | | Your key for the provider of `model`. See [Your own key](#your-own-key). |
| `timeout-minutes` | `45` | How long the model may work. |

| Output | |
| --- | --- |
| `result` | The last answer of the model. |
| `patch` | `true` if the model changed files. The patch is in the `free-agent` artifact. |
| `error` | Why there is no answer. |

It needs a Linux x64 runner.

## Repair a failed CI run

A reusable workflow reads the logs of a failed run, looks for the cause and tests a fix. The fix goes to a branch, and an issue links to it. You review it and open the pull request. It never merges.

```yaml
on:
  schedule:
    - cron: "0 5 * * *"
  workflow_dispatch:

jobs:
  test:
    # ...

  repair:
    needs: [test]
    if: ${{ !cancelled() && github.event_name == 'schedule' && contains(needs.*.result, 'failure') }}
    permissions:
      contents: write # Push the branch.
      actions: write # Read the logs and start the verify workflow.
      issues: write # Report the result.
    uses: thedavidweng/free-agent-action/.github/workflows/repair.yml@v2
    with:
      setup: npm ci
      verify-workflow: ci.yml
```

It is made for runs of the default branch, such as a nightly run. The fix branch starts at the newest commit there. If the patch conflicts with it, the report says where to get the patch. A pull request from a fork has a read-only token, so the fix cannot be pushed.

If the repository has a `mise.toml` or `.tool-versions`, the tools in it are installed first.

| Input | Default | |
| --- | --- | --- |
| `prompt` | [`scripts/repair.md`](scripts/repair.md) | Replaces the instructions for the model. |
| `setup` | | Shell commands that install what the tests need. |
| `verify-workflow` | | A workflow file with a `workflow_dispatch` trigger to run on the fix branch. |
| `issue-title` | `CI fails: <workflow>` | The open issue that gets the report. It is created if there is none. |
| `model` | `opencode/deepseek-v4.1-flash-free` | An OpenCode model, as `provider/model`. |
| `run-id` | the current run | The failed run. |
| `allow-private` | `false` | Also run in a private repository. See [Privacy](#privacy). |

To use your own key, pass it as the secret `api-key`. The model can read it, so read [Your own key](#your-own-key) first.

### Your own jobs

Use the two actions when you need other setup steps or another kind of change. Keep them in separate jobs, so that the job with write access runs no code from the model.

```yaml
  solve:
    needs: [test]
    if: ${{ !cancelled() && contains(needs.*.result, 'failure') }}
    runs-on: ubuntu-latest
    permissions:
      contents: read
      actions: read
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false
      - uses: actions/setup-go@v6
      - uses: thedavidweng/free-agent-action@v2
        with:
          failed-run: ${{ github.run_id }}
          edit: true

  publish:
    needs: solve
    runs-on: ubuntu-latest
    permissions:
      contents: write
      issues: write
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false
      - uses: thedavidweng/free-agent-action/publish@v2
```

`publish` also takes `branch`, `commit-message`, `issue-title` and `verify-workflow`.

### Results

Five real failures from five repositories, with the default model, during development. Each took 3 to 12 minutes.

| Failure | Result |
| --- | --- |
| Go desktop app: a race lost an event | Fixed the race |
| Go app: a download was cancelled while the disk was slow | Fixed in two lines. An earlier version of the prompt led to a 100-line rewrite |
| Go CLI: a concurrency test failed at random | Saw that the test was wrong, not the product |
| TypeScript: a fake process in a test was not ready | The same fix that the maintainer had made |
| Rust: temporary directories collided on macOS | The same fix that the maintainer had made |

Two other free models tried the first failure. Hy4 Flash found the cause in 16 minutes, but its fix had a side effect. MiMo V2.6 Flash had no result after 45 minutes.

## Safety

- The model is not given a token. Run it in a job with a read-only token and no secrets except `api-key`, and write in another job.
- Without `edit`, it has no shell and no network, and it cannot read files outside the checkout. It can read everything in the checkout, so use `persist-credentials: false` and write no secrets there.
- With `edit`, it runs code. Use this only in a job without secrets. It can read `api-key`.
- Do not check out the code of a pull request from a fork. OpenCode loads settings from the checkout. They can start programs and choose the server that gets `api-key`. A link in the checkout can also point to other files.
- `publish` applies a patch and runs none of its code. It refuses a patch that changes `.github`.
- The verify workflow does not start if its file mentions `secrets` or `id-token: write`, because nobody has reviewed the code yet.
- One repair waits for review at a time. Delete its branch to allow the next attempt.

The model is told to treat the context as data, but that is not a guarantee. Check every answer before you use it, and read the whole diff before you merge.

## Privacy

The model's provider sees your prompt, your context and the files that the model reads. The repair workflow stops in a private repository unless you set `allow-private`. The actions do not check this. Some free models train on the data. Check the [privacy list](https://opencode.ai/docs/zen) before you choose another one.

## Free models

Free models come and go. If yours is gone, the action fails and lists the free models that are available, from [models.dev](https://models.dev). The repair workflow also reports this in the issue. The end-to-end workflow of this repository checks the default model every week.

The free service can answer "Free usage limit reached" although the limit is not reached. In our tests it refused some prompts every time and accepted others in the same minute. OpenCode does not document the rule ([reports](https://github.com/anomalyco/opencode/issues/59387)). Try your prompt before you depend on it, or use your own key.

## Your own key

```yaml
      - uses: thedavidweng/free-agent-action@v2
        with:
          model: openrouter/deepseek/deepseek-v4.1-flash
          api-key: ${{ secrets.OPENROUTER_API_KEY }}
          prompt: ...
```

`model` takes any provider and model that OpenCode knows. [models.dev](https://models.dev) lists them.

Without `edit`, the model has no tool that can read the key. With `edit`, it has a shell, and text in the context could make it leak the key. Use a key with a low spending limit, and do not combine `edit` with text from strangers.

## Credits

The split between a read-only job and a publishing job follows the fixers in [models.dev](https://github.com/anomalyco/models.dev). [dceoy/opencode-action](https://github.com/dceoy/opencode-action) runs OpenCode with your own provider and key, and can review pull requests.

## License

[MIT](LICENSE)
