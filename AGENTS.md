# free-agent-action

- `action.yml` runs the model. It can only read, unless `edit` is set. `publish/action.yml` can write. Never run repository code or model output in `publish`, and never give the model a token.
- Run `mise run gate` before you push. After a change to the scripts or the model, also run `gh workflow run e2e.yml`.
- A release is a `vX.Y.Z` tag. Move `v2` to it.
