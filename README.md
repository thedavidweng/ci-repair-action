# CI Repair Action

[![CI](https://github.com/thedavidweng/ci-repair-action/actions/workflows/ci.yml/badge.svg)](https://github.com/thedavidweng/ci-repair-action/actions/workflows/ci.yml)
[![End to end](https://github.com/thedavidweng/ci-repair-action/actions/workflows/e2e.yml/badge.svg)](https://github.com/thedavidweng/ci-repair-action/actions/workflows/e2e.yml)

When a CI run fails, a free [OpenCode](https://opencode.ai) model reads the logs, looks for the cause and tests a fix. The fix goes to a branch, and an issue links to it. You review it and open the pull request.

It needs no API key, no GitHub App and no secrets. It never merges.

## Quick start

Add a job to the workflow that can fail. Name the jobs to watch in `needs`.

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
    uses: thedavidweng/ci-repair-action/.github/workflows/repair.yml@v1
    with:
      setup: npm ci
      verify-workflow: ci.yml
```

It is made for runs of the default branch, such as a nightly run. The fix branch starts at the newest commit there. If the patch conflicts with it, the report says where to get the patch. A pull request from a fork has a read-only token, so the fix cannot be pushed.

If the repository has a `mise.toml` or `.tool-versions`, the tools in it are installed first.

| Input | Default | |
| --- | --- | --- |
| `setup` | | Shell commands that install what the tests need. |
| `verify-workflow` | | A workflow file with a `workflow_dispatch` trigger to run on the fix branch. |
| `issue-title` | `CI fails: <workflow>` | The open issue that gets the report. It is created if there is none. |
| `model` | `opencode/deepseek-v4.1-flash-free` | An OpenCode model that works without a key. |
| `run-id` | the current run | The failed run. |
| `allow-private` | `false` | Also run in a private repository. See [Privacy](#privacy). |

## Your own jobs

Use the two actions when you need other setup steps. Keep them in separate jobs, so that the job with write access runs no code from the model.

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
      - uses: thedavidweng/ci-repair-action@v1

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
      - uses: thedavidweng/ci-repair-action/publish@v1
```

`action.yml` needs a Linux x64 runner.

## Safety

- The model runs in a job with a read-only token and no secrets. It is not given the token.
- It passes on only a patch and a summary. A second job with write access applies the patch and runs none of the code.
- A patch that changes `.github` is refused.
- The verify workflow does not start if its file mentions `secrets` or `id-token: write`, because nobody has reviewed the code yet.
- One fix waits for review at a time. Delete its branch to allow the next attempt.

Logs can contain text from strangers. The model is told to treat them as data, but that is not a guarantee. Read the whole diff before you merge.

## Privacy

The model's provider sees your code and logs, so the workflow stops in a private repository unless you set `allow-private`. The two actions do not check this. Some free models train on the data. Check the [privacy list](https://opencode.ai/docs/zen) before you choose another one.

Free models change without notice. The end-to-end workflow repairs a small example every week to show whether the default still works.

## Results

Five real failures from five repositories, with the default model, during development. Each took 3 to 12 minutes.

| Failure | Result |
| --- | --- |
| Go desktop app: a race lost an event | Fixed the race |
| Go app: a download was cancelled while the disk was slow | Fixed in two lines. An earlier version of the prompt led to a 100-line rewrite |
| Go CLI: a concurrency test failed at random | Saw that the test was wrong, not the product |
| TypeScript: a fake process in a test was not ready | The same fix that the maintainer had made |
| Rust: temporary directories collided on macOS | The same fix that the maintainer had made |

Two other free models tried the first failure. Hy4 Flash found the cause in 16 minutes, but its fix had a side effect. MiMo V2.6 Flash had no result after 45 minutes.

## Credits

The split between a read-only job and a publishing job follows the fixers in [models.dev](https://github.com/anomalyco/models.dev).

## License

[MIT](LICENSE)
