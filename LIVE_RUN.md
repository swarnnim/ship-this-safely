# Live run — ship-this-safely on a real Flagsmith project

Everything below runs the moment a Flagsmith account and a Master API
Key exist. Free tier is enough (1 project, unlimited flags, API access,
no card). Total live time: ~10 minutes plus the watch periods.

Auth finding (docs.flagsmith.com, CLI page, checked 1 Dec 2026): the
CLI supports **non-interactive auth** — export `FLAGSMITH_API_KEY`
(a Master API Key) and Management commands (`feature create`,
`feature get`, `api`, …) work with no browser step. No REST-only
workaround is needed; a REST fallback is documented at the end anyway.

## 0. Prerequisites (one-time, ~5 min)

1. Create a free Flagsmith Cloud account at flagsmith.com and one
   project (e.g. `toggle-wars-demo`). The default project already has
   Development and Production environments — either works for the demo;
   the steps below use Production to match the worked example.
2. Create a Master API Key: dashboard → your organisation → Settings →
   API Keys → create a Master API key. It is shown once. Put it in
   your shell environment only — never in the repo, never in chat:

   ```bash
   export FLAGSMITH_API_KEY=<master-api-key>
   ```

3. Install the CLI and jq:

   ```bash
   curl -fsSL https://get.flagsmith.com | sh
   flagsmith --version        # v2 or later
   jq --version
   ```

## 1. Authenticate and bind the repo (~2 min)

```bash
flagsmith auth status        # must pass with FLAGSMITH_API_KEY set

flagsmith project list
flagsmith environment list --project <project>

cd ship-this-safely
flagsmith init --project <project> --environment <environment key>
cat flagsmith.json           # project + environment, no secrets
```

Sanity-check auth and the `api` path form (CLI v2.0.0 examples use
`api/v1/…` with no leading slash):

```bash
flagsmith api api/v1/projects/ --json --jq '.results[] | {id, name}'
```

If that returns your project, auth and the API path form are good.

## 2. Dry-run first (records the dry-run token count)

```bash
bash scripts/demo-run.sh
# → demo/dry-run/demo-log.md — expect "Token count: 231 tokens"
#   (867-byte transcript; 232 if the Flagsmith CLI is not on PATH —
#   the CLI/jq presence lines are the only variance. A dry run never
#   touches the live evidence in demo/.)
```

## 3. Approve the plan, then apply the 10% step

> **Feature Versioning v2 (verified live 2 Dec 2026).** Current
> Flagsmith environments use v2 feature versioning: the legacy
> featurestates PUT returns 400 `This environment uses v2 feature
> versioning`. Percentage steps go through the version flow — POST
> `environments/{env_id}/features/{feature_id}/versions/` (draft) →
> PUT the draft featurestate with a typed `feature_state_value`
> (`{"type":"unicode","value":...}`) → POST
> `.../versions/{uuid}/publish/`. `rollout.sh` runs this flow first
> and falls back to the legacy PUT only when the versions endpoint
> is unavailable. Note: `flagsmith feature variant update --weight`
> only moves the option default, not the environment allocation —
> verified by read-back.

Plan (from the skill's worked example): flag `new-checkout`, control
`old`, variant `new`; steps 10% → 50% → 100%; rollback if checkout
errors exceed 1% for 5 minutes; watch 30 minutes per step. The human
approves this plan before the next command — that approval is the
skill's safety gate, not a formality. `demo-run.sh --apply` records
the approval in `.rollout-approval` (flag, percents 10,50,100,0,
approved_by, date, rollback_rule); `rollout.sh --apply` refuses to
write without a matching artefact.

```bash
bash scripts/demo-run.sh --apply
```

This runs, in order:

```bash
flagsmith feature create new-checkout --value old --enabled
flagsmith feature variant add new-checkout --value new --key new --weight 0
bash scripts/rollout.sh new-checkout 10 --apply   # resolves ids, applies 10% via the v2 flow, asserts the read-back
flagsmith feature get new-checkout --json          # final verify read
```

Expected: `rollout.sh` prints the exact `flagsmith api` call, applies
it, then verifies — the narrow read must show the `new` variant at
10%. `demo/demo-log.md` now carries the **live token count**
(transcript + real command outputs). That number goes into
`SUBMISSION.md` and the demo video.

Re-runs are safe: if the flag/variant already exist, those two commands
error (recorded in the log) and the rollout step still applies.

## 4. Advance 50% → 100% (with watch periods)

```bash
bash scripts/rollout.sh new-checkout 50 --apply
# watch 30 min against the rollback rule, then:
bash scripts/rollout.sh new-checkout 100 --apply
```

Rollback at any point (also a good video beat — it proves the safety
story):

```bash
bash scripts/rollout.sh new-checkout 0 --apply
# verify read must show the new variant at 0% (control serves everyone)
```

## 5. Capture the token count

```bash
grep -A8 "Token count" demo/demo-log.md
# reproduce the total exactly — count BOTH files and add
# (the transcript alone is only part of the count):
python3 -c "import tiktoken;e=tiktoken.get_encoding('cl100k_base');print(sum(len(e.encode(open(f).read())) for f in ['demo/demo-transcript.txt','demo/demo-outputs.txt']))"
```

In apply mode the log totals `demo/demo-transcript.txt` +
`demo/demo-outputs.txt` (every command's full output) — transcript
tokens + output tokens = the reported live count (843 on 2 Dec
2026: 285 + 558). Exclusions: skill loading and one-time setup are
not counted; the transcript repeats each output's first line, so
the total slightly overcounts unique text, kept as measured. Paste
that total into `SUBMISSION.md` where marked, and say it in the
video.

## 6. Cleanup (after the demo)

Disable the flag. On v2 environments (the verified-live case),
draft-edit the featurestate with `enabled: false` and publish —
the same version flow as a percentage step:

```bash
ENV_ID=<numeric environment id>   # flagsmith api api/v1/environments/<key>/ | jq .id
FID=<feature id>                  # flagsmith feature get new-checkout --json | jq .id
# draft version
flagsmith api api/v1/environments/$ENV_ID/features/$FID/versions/ -X POST --input - <<'JSON'
{}
JSON
# → {"uuid": "..."}; read the draft featurestates for the state id,
# then PUT the draft state with enabled:false + the typed control
# value, and POST .../versions/<uuid>/publish/
```

Legacy environments only: the featurestates PUT with
`{"enabled": false}` (state id from
`api/v1/environments/<key>/featurestates/?feature=<feature id>`).

Then delete the flag in the dashboard when the demo project no longer
needs it, and revoke the Master API Key if it was created only for
this demo.

## Troubleshooting

- **`flagsmith api` 404s on the featurestates path.** CLI v2.0.0's own
  examples use `api/v1/…` (no leading slash) — `rollout.sh` already
  uses that form. If it still 404s, try the leading-slash form
  `/api/v1/environments/…`. `rollout.sh` prints the exact call before
  applying — edit the path in the script once, re-run dry-run, then apply.
- **Native alternative for weights — do not use for steps.**
  `flagsmith feature variant update new-checkout new --weight 10`
  only moves the option default, not the environment allocation
  (verified by read-back 2 Dec 2026). Use the v2 version flow in
  `rollout.sh`.
- **The PUT is rejected (allocations must sum to 100).** Create the
  explicit control option and re-run — `rollout.sh` detects it and
  sends both allocations automatically:
  `flagsmith feature variant add new-checkout --value old --key old --weight 0`
- **Verify read shows no weights.** Inspect the real response shape
  once (`flagsmith feature get new-checkout --json | jq 'keys'`) and
  adjust the verify filter in `rollout.sh` to the field your CLI
  returns. The step is only "applied" when the read-back shows 10%.
- **Change requests are enabled on the project.** The API write will
  refuse. Use the dashboard change-request flow for the demo, or use a
  project without change requests.
- **`auth status` fails with the env var set.** Confirm the key is a
  Master API Key (not an environment key — those only cover
  `flagsmith eval`), and that it belongs to the organisation that owns
  the project.


## REST fallback (no CLI)

Same demo with curl. Base: `https://api.flagsmith.com/api/v1`.
Auth header for a Master API Key: `Authorization: Api-Key <key>`
(if you get a 401, check the header form in the Flagsmith API
reference for your key type). If you logged in interactively,
`flagsmith auth token` prints the active Admin API credential for
curl use — run it in your own terminal; never paste the output
anywhere shared.

```bash
export FLAGSMITH_API_KEY=<master-api-key>
API=https://api.flagsmith.com/api/v1
AUTH="Authorization: Api-Key $FLAGSMITH_API_KEY"

# 1. project id
curl -s -H "$AUTH" $API/projects/ | jq '.results[] | {id, name}'
PID=<project id>

# 2. create the flag with its variant (or create both in the dashboard)
curl -s -X POST -H "$AUTH" -H "Content-Type: application/json" \
  $API/projects/$PID/features/ \
  -d '{"name":"new-checkout","type":"MULTIVARIATE","initial_value":"old","default_enabled":true,"multivariate_options":[{"value":"new","key":"new","default_percentage_allocation":0}]}' \
  | tee demo/demo-outputs.txt | jq '{id, multivariate_options}'

# 3. feature-state id for the environment
ENV=<environment key>
FID=<feature id from step 2>
curl -s -H "$AUTH" "$API/environments/$ENV/featurestates/?feature=$FID" \
  | jq '.results[0].id'
SID=<feature-state id>; NEW=<new option id from step 2>

# 4. apply the 10% step — Feature Versioning v2 flow (verified live)
EID=<numeric environment id>   # GET $API/environments/$ENV/ → .id
UUID=$(curl -s -X POST -H "$AUTH" -H "Content-Type: application/json" \
  $API/environments/$EID/features/$FID/versions/ -d '{}' | jq -r .uuid)
DSID=<draft state id>; MV=<draft mv id for option $NEW>
#   (both from GET $API/environments/$EID/features/$FID/versions/$UUID/featurestates/)
curl -s -X PUT -H "$AUTH" -H "Content-Type: application/json" \
  $API/environments/$EID/features/$FID/versions/$UUID/featurestates/$DSID/ \
  -d "{\"enabled\":true,\"feature_state_value\":{\"type\":\"unicode\",\"value\":\"old\"},\"multivariate_feature_state_values\":[{\"id\":$MV,\"multivariate_feature_option\":$NEW,\"percentage_allocation\":10}]}" \
  | tee -a demo/demo-outputs.txt
curl -s -X POST -H "$AUTH" -H "Content-Type: application/json" \
  $API/environments/$EID/features/$FID/versions/$UUID/publish/ -d '{}' \
  | tee -a demo/demo-outputs.txt

# Legacy fallback (non-v2 environments only): the featurestates PUT
# curl -s -X PUT -H "$AUTH" -H "Content-Type: application/json" \
#   $API/environments/$ENV/featurestates/$SID/ \
#   -d "{\"enabled\":true,\"multivariate_feature_state_values\":[{\"multivariate_feature_option\":$NEW,\"percentage_allocation\":10}]}"

# 5. verify + token count (same method as the CLI path)
curl -s -H "$AUTH" "$API/environments/$ENV/featurestates/$SID/" \
  | jq '{enabled, multivariate_feature_state_values}'
wc -c demo/demo-outputs.txt
python3 -c "import tiktoken;print(len(tiktoken.get_encoding('cl100k_base').encode(open('demo/demo-outputs.txt').read())))"
```

50% / 100% / rollback: repeat step 4 with `percentage_allocation`
50, 100, or 0.
