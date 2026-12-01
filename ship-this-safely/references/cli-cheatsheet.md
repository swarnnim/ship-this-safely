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
flagsmith feature get <flag> --json
flagsmith feature get <flag> --json --jq '.multivariate_options'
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

## Setting rollout percentages (the one step to verify live)

Weights go through the documented feature-state endpoint, via `flagsmith api`:

```
flagsmith api api/v1/environments/{environment_key}/featurestates/{feature_state_id}/ -X PUT --input -
{
  "enabled": true,
  "multivariate_feature_state_values": [
    {"multivariate_feature_option": <new option id>, "percentage_allocation": 10}
  ]
}
```

- The `new` option's `percentage_allocation` is the rollout step; the
  control serves the remainder. If an explicit `old` multivariate
  option exists, send its allocation too (both entries, summing to 100).
- The feature-state id and the option ids come from
  `flagsmith feature get <flag> --json` — read them fresh each time.
- `scripts/rollout.sh` builds exactly this call and refuses to write if
  the `new` option id cannot be resolved. Verify the percentage
  afterwards with `flagsmith feature get <flag> --json --jq` — if it
  does not match, the step did not apply.
- Native alternative (CLI v2): `flagsmith feature variant update
  <flag> new --weight 10` sets a variant's weight. Whether it moves
  the environment allocation or only the option default is unverified —
  if you use it, verify by read-back (and the dashboard) that the
  environment percentage actually moved; otherwise use the api PUT.
- If the project has change requests enabled, the write will refuse;
  use the dashboard change-request flow instead.

## Token efficiency

- `--json` + `--jq` (built into the CLI) or a `jq` pipe, narrow filter
  on every read. Measured on `demo/feature-get-sample.json`: 1303
  bytes full → 83 bytes after the verify filter.
- Record `wc -c` of each output in the demo log; the demo run's token
  count is measured from the saved transcript (tiktoken `cl100k_base`,
  labelled bytes/4 estimate as fallback).
- Chain with `git`, `gh`, `grep` and CI instead of re-fetching.
