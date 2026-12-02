# Flagsmith CLI cheatsheet (verified)

Every command below is from the official Flagsmith docs
(docs.flagsmith.com, checked 28 Nov and 1 Dec 2026) and the installed
CLI v2.0.0 help output (1 Dec 2026). Do not invent other subcommands —
if the CLI refuses one, show the exact error and stop.

## Install

```bash
curl -fsSL https://get.flagsmith.com | sh   # puts it in $HOME/.local/bin
# or: brew install Flagsmith/tap/flagsmith
# fallback only: npm install -g @flagsmith/cli
flagsmith --version   # needs v2 or later
```

## Auth

Interactive (Cloud):

```bash
flagsmith login            # Flagsmith Cloud
flagsmith auth status      # check the login / key works
```

Non-interactive (CI, agents) — static credentials, no browser step:

```bash
export FLAGSMITH_API_KEY=<master-api-key>   # Management API commands
flagsmith auth status
```

- `FLAGSMITH_API_KEY` is a Master API Key (create one in the Flagsmith
  dashboard under your organisation's API keys). Management commands
  (`feature create`, `feature get`, `api`, …) use it directly.
- `FLAGSMITH_ENVIRONMENT_KEY` (client- or server-side environment key)
  is enough only for `flagsmith eval`.
- Self-hosted: `--api-url` or `FLAGSMITH_API_URL`, and host-scoped keys
  (`FLAGSMITH_API_KEY_<host>_<port>`), or load the env file holding the
  organisation API key (`source flagsmith.env`).
- Never print the key. Never commit the env file.

## Project and environment

```bash
flagsmith project list
flagsmith environment list --project <project>
flagsmith init --project <project> --environment <environment key>
```

`flagsmith init` writes `flagsmith.json` (project + environment, no
secrets) in the working directory. Without it, select them per command
with `--project` and `--environment`.

## Flags (verified commands)

The flag's own value is the control (current behaviour); variants are
the alternatives. Every variation needs a key.

```bash
# Create a multivariate flag, control value `old`, enabled:
flagsmith feature create <flag> --value old --enabled

# Add a variation (weight 0 = serves nobody yet):
flagsmith feature variant add <flag> --value new --key new --weight 0

# Read a flag, JSON only — then filter, never dump the whole object:
# (CLI v2.0.0 shape: {id, name, type, default_value, enabled,
#  variants: [{id, value, weight, key}]})
flagsmith feature get <flag> --json
flagsmith feature get <flag> --json --jq '.variants'
```

## Generic API calls

```bash
# Any Flagsmith API path (form: api/v1/…, no leading slash).
# --input - reads a JSON body from stdin; -X sets the method (default GET):
flagsmith api api/v1/organisations/
flagsmith api api/v1/projects/102/ -X DELETE
flagsmith api api/v1/environments/<key>/featurestates/<id>/ -X PUT --input -
```

Agent safety: add `--no-input` to every command — the CLI then fails
instead of prompting or opening a browser.

## Setting rollout percentages (verified live 2 Dec 2026)

Percentage weights go through the **Feature Versioning v2 flow** via
`flagsmith api` — verified live against a real project (10% step,
then 50/100/0/100, each read-back verified):

```
# 1. create a draft version (returns {"uuid": ...})
flagsmith api api/v1/environments/{env_id}/features/{feature_id}/versions/ -X POST --input -
{}

# 2. read the draft's featurestates (draft state id + mv ids)
flagsmith api api/v1/environments/{env_id}/features/{feature_id}/versions/{uuid}/featurestates/

# 3. edit the draft featurestate (typed feature_state_value required)
flagsmith api api/v1/environments/{env_id}/features/{feature_id}/versions/{uuid}/featurestates/{state_id}/ -X PUT --input -
{
  "enabled": true,
  "feature_state_value": {"type": "unicode", "value": "old"},
  "multivariate_feature_state_values": [
    {"id": <mv id>, "multivariate_feature_option": <new option id>, "percentage_allocation": 10}
  ]
}

# 4. publish
flagsmith api api/v1/environments/{env_id}/features/{feature_id}/versions/{uuid}/publish/ -X POST --input -
{}
```

- The `new` option's `percentage_allocation` is the rollout step; the
  control serves the remainder. If an explicit `old` multivariate
  option exists, send its allocation too (both entries, summing to 100).
- Ids: `{env_id}` from `flagsmith api api/v1/environments/{env_key}/`;
  feature id and option ids from `flagsmith feature get <flag>
  --json` (`.variants[]` in CLI v2.0.0); draft state/mv ids from
  step 2. Read them fresh each time — never guess.
- **Legacy fallback (non-v2 environments only):** if the versions
  endpoint is unavailable, the legacy feature-state PUT still works:
  `flagsmith api api/v1/environments/{env_key}/featurestates/{id}/ -X PUT --input -`
  with `{"enabled": true, "multivariate_feature_state_values":
  [{"multivariate_feature_option": <id>, "percentage_allocation": 10}]}`.
  On v2 environments that PUT returns 400 (`This environment uses
  v2 feature versioning`) — use the v2 flow.
- `scripts/rollout.sh` runs the v2 flow first, falls back to the
  legacy PUT when the versions endpoint is unavailable, refuses to
  write if an id cannot be resolved, and asserts the read-back
  percentage (non-zero exit on mismatch).
- Native alternative (CLI v2): `flagsmith feature variant update
  <flag> new --weight 10` only moves the option default, **not** the
  environment allocation — verified by read-back 2 Dec 2026. Do not
  use it for rollout steps; use the v2 flow above.
- If the project has change requests enabled, the write will refuse;
  use the dashboard change-request flow instead.

## Token efficiency

- `--json` + `--jq` (built into the CLI) or a `jq` pipe, narrow filter
  on every read. Measured on the real CLI v2 output in
  `demo/feature-get-sample.json`: 228 bytes full → 54 bytes after
  the narrow filter `{enabled, variants: [.variants[] | {id,
  weight}]}` (76% smaller). The featurestates verify read is 57
  bytes recorded.
- Record `wc -c` of each output in the demo log; the demo run's token
  count is measured from the saved transcript + command outputs
  (count both files and add; tiktoken `cl100k_base`, labelled
  bytes/4 estimate as fallback). Live run: 843 tokens.
- Chain with `git`, `gh`, `grep` and CI instead of re-fetching.
