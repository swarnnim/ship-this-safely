# ship-this-safely — a Flagsmith Agent Skill for safe rollouts

**Toggle Wars 2026 · Track: Flagsmith Agent Skills**

An Agent Skill that takes a coding agent through a whole flagged rollout
with the Flagsmith CLI: **plan → human approval → apply → watch/rollback
→ cleanup**. The flag is the mechanism, not a wrapper: every step is a
Flagsmith CLI command, every percentage change is verified by reading
the flag back, and nothing is written until a human approves the plan.

## The problem

Shipping a change to 100% of users at once is how small bugs become
outages. The safe way is a gradual rollout behind a feature flag — 10%
of users first, watch, then 50%, then 100% — with a rollback decided
*before* anything ships. Agents are good at running commands and bad at
restraint: left alone, an agent will flip a flag to 100%, skip the watch
period, and dump full API responses into its context window.

`ship-this-safely` encodes the restraint. It makes the agent propose a
plan, stop for human approval, apply one step at a time in dry-run-first
fashion, verify each step by reading the flag back, watch against a
pre-agreed rollback rule, and log everything — while keeping every
output it reads as small as possible.

## What the skill does — the 5-step workflow

1. **Plan.** Read the change. Propose, in plain language: flag key,
   control value (current behaviour) and variant (the change), steps
   (10% → 50% → 100%), a concrete rollback rule ("checkout errors above
   1% for 5 minutes"), and what to watch after each step. Then stop.
   No write command runs in this step.
2. **Human approval.** The user approves the plan (typed `yes` or an
   explicit "go"). Approval covers exactly the steps in the plan —
   nothing beyond it. The approval is recorded in the audit log.
3. **Apply, one step at a time.** `scripts/rollout.sh <flag> <pct>`
   defaults to dry-run (prints the exact commands, changes nothing);
   `--apply` writes. It creates the flag and variant once, then sets
   the variant's percentage through the documented feature-state
   endpoint. Ids are resolved from live `feature get --json` output —
   never guessed; if they cannot be resolved, the script stops and
   writes nothing. Each step is verified by reading the flag back.
4. **Watch, then advance or roll back.** After each step, watch for the
   period in the plan. Advance to the next percentage, or roll back
   (`rollout.sh <flag> 0 --apply`) if the rollback rule triggers — and
   say what triggered it. Rolling back is a success of the process.
5. **Clean up.** At 100% with a clean watch period: remove the old code
   path (a separate, approved change), disable the flag, delete it when
   the project no longer needs it, and close the audit log.

## How the Flagsmith CLI is used

Every command below is from the official Flagsmith docs
(docs.flagsmith.com; full list with sources in
`ship-this-safely/references/cli-cheatsheet.md`):

| Job | Command |
| --- | --- |
| Bind repo to project + environment | `flagsmith init --project <project> --environment <key>` |
| Create the flag (control = current behaviour) | `flagsmith feature create new-checkout --value old --enabled` |
| Add the change as a variant, serving nobody yet | `flagsmith feature variant add new-checkout --value new --key new --weight 0` |
| Read the flag's real state (ids, weights) | `flagsmith feature get new-checkout --json` |
| Set the rollout percentage | `flagsmith api api/v1/environments/{env_key}/featurestates/{id}/ -X PUT --input -` with `{"enabled": true, "multivariate_feature_state_values": [{"multivariate_feature_option": <id>, "percentage_allocation": 10}]}` |
| Verify the step applied | `flagsmith feature get new-checkout --json --jq '{enabled, weights}'` (narrow filter) |
| Roll back | same percentage call with `percentage_allocation: 0` |

The flag's own value is the **control**; the variant is the change.
Setting the variant's `percentage_allocation` to 10 serves the change
to 10% of users and the control to the remaining 90%.

### Token efficiency (judged)

- Every read is `--json` plus a narrow filter — the CLI's built-in
  `--jq <expr>` flag, or a `jq` pipe. The agent never reads a full API
  object. Measured on the shipped sample
  (`ship-this-safely/demo/feature-get-sample.json`, in the documented
  response shape): **1303 bytes full → 83 bytes after the verify
  filter** (a 94% reduction), reproduced by `demo-run.sh` on every run.
- The demo run's token count is **measured, not estimated by eye**:
  `demo-run.sh` saves the run transcript and counts its tokens with
  tiktoken (`cl100k_base`); a labelled bytes/4 estimate is the fallback
  when tiktoken is absent. **Dry-run measured: 218 tokens** (824-byte
  transcript). Reproduce it:
  `python3 -c "import tiktoken;print(len(tiktoken.get_encoding('cl100k_base').encode(open('ship-this-safely/demo/demo-transcript.txt').read())))"`
- The plan, approval and audit log live in the repo, so the skill
  chains with `git`/`gh`/`grep` instead of re-fetching state.

## Safety model

- **No write without an approved plan and a rollback rule.** The
  rollback rule is a number and a time window, decided up front.
- **Dry-run first, every time.** `rollout.sh` defaults to dry-run;
  `--apply` is the only way to write.
- **Ids are never guessed.** Feature-state and option ids come from
  live `feature get --json` output. Unresolvable → stop, write nothing.
- **Verify every step.** After each apply, the flag is read back with a
  narrow filter; if the percentage doesn't match, the step is reported
  as not applied.
- **Production needs explicit approval per plan.** A plan approval
  covers the steps in the plan, nothing beyond it.
- **No secrets in the open.** API keys are never printed or committed;
  non-interactive auth uses the `FLAGSMITH_API_KEY` environment
  variable (Master API Key), read by the CLI itself.
- **Everything is logged.** Commands, output byte counts, approvals and
  watch results go into the demo/audit log. If it isn't logged, it
  didn't happen.

## Setup (for judges)

Requirements: Flagsmith CLI v2+, `jq`, bash. Python 3 + tiktoken only
for the exact token count (optional).

```bash
# 1. Install the Flagsmith CLI
curl -fsSL https://get.flagsmith.com | sh
flagsmith --version          # v2 or later

# 2. Authenticate — pick one
flagsmith login              # interactive, Flagsmith Cloud
# …or non-interactive (CI / agents), with a Master API Key:
export FLAGSMITH_API_KEY=<master-api-key>
flagsmith auth status

# 3. Bind this repo to your project + environment
flagsmith project list
flagsmith environment list --project <project>
flagsmith init --project <project> --environment <environment key>
```

## Run the demo

**Dry-run — no Flagsmith account needed.** Prints the plan and every
command, measures the transcript, writes the demo log:

```bash
cd ship-this-safely
bash scripts/demo-run.sh
# → demo/demo-log.md (token count: 218) and demo/demo-transcript.txt
```

**Live run — needs a Flagsmith account + an approved plan.** Creates
the `new-checkout` flag, applies the 10% step, verifies it by reading
the flag back, and records the live token count:

```bash
bash scripts/demo-run.sh --apply
```

Exact live steps (including the 50% / 100% steps and rollback) are in
[`LIVE_RUN.md`](LIVE_RUN.md).

## Worked example — `new-checkout`, 10% → 50% → 100%

Change: a redesigned checkout page. Flag `new-checkout`, control value
`old` (current checkout), variant `new` (redesign).

1. Plan: 10% → 50% → 100% on production; rollback if checkout errors
   exceed 1% for 5 minutes; watch 30 minutes per step. Approved.
2. `flagsmith feature create new-checkout --value old --enabled`
3. `flagsmith feature variant add new-checkout --value new --key new --weight 0`
4. `bash scripts/rollout.sh new-checkout 10 --apply` → verify:
   `feature get` shows the `new` variant at 10%.
5. Watch 30 min, no trigger → `rollout.sh new-checkout 50 --apply`,
   watch → `rollout.sh new-checkout 100 --apply`.
6. Cleanup: remove the old checkout code path, disable the flag, close
   the audit log.

## Dry-run vs live — what's verified, honestly

**Verified by running (this repo, no account):**

- `bash -n` syntax checks pass on both scripts.
- `demo-run.sh` runs end to end in dry-run: plan printed, commands
  printed, demo log + transcript written, token count measured
  (**218 tokens**, tiktoken `cl100k_base`, independently reproduced).
- `rollout.sh`'s id resolution and PUT-body construction were tested
  against a stubbed CLI returning the documented response shape: ids
  resolve, the body is correct with and without an explicit `old`
  option, and the script refuses (exit 1, nothing written) when the
  `new` option id cannot be resolved. Bad percentages are rejected
  (exit 2).
- Every CLI command used is from the official Flagsmith docs (CLI page
  and the "Set Up an Experiment with a Coding Agent" guide, checked
  1 Dec 2026), including non-interactive auth via `FLAGSMITH_API_KEY`.
  The command surface was additionally verified against the installed
  CLI v2.0.0 help output: `feature create --value/--enabled`,
  `feature variant add --value/--key/--weight`, `feature get`,
  `api <path> -X PUT --input -`, `init` (writes `flagsmith.json`),
  `--jq`, and `--no-input` all exist with the flags the skill uses.

**Needs a live Flagsmith account (the `--apply` run):**

- The percentage-setting call (`flagsmith api` on the feature-state
  endpoint) is built from the documented endpoint and body shape; it
  is the one step to confirm against a real project. The script prints
  the exact call in dry-run first, so nothing is hidden, and
  `LIVE_RUN.md` documents the REST fallback if the `api` path form
  differs on the installed CLI version.
- The live token count (transcript + real command outputs) is recorded
  by the same script during the `--apply` run; the submission form
  carries it once the live run is done.

## Repo layout

```
ship-this-safely/                  ← the Agent Skill (name matches SKILL.md)
├── SKILL.md                       ← workflow, safety rules, token rules
├── scripts/
│   ├── rollout.sh                 ← one rollout step (dry-run default)
│   └── demo-run.sh                ← the worked example + token counting
├── references/
│   ├── cli-cheatsheet.md          ← verified CLI commands + auth
│   └── safety-checklist.md        ← pre-apply checks
└── demo/
    ├── demo-log.md                ← recorded dry-run (218 tokens)
    ├── demo-transcript.txt        ← the measured transcript
    ├── demo-outputs.txt           ← command outputs (populated by --apply runs)
    ├── demo-log-template.md       ← template for manual runs
    └── feature-get-sample.json    ← sample response for the byte check
README.md                          ← this file
LIVE_RUN.md                        ← exact live-run commands
SUBMISSION.md                      ← WeMakeDevs submission form text
demo-video.mp4                     ← <3 min demo (dry-run + token count)
```

## License

MIT — see [`LICENSE`](LICENSE).
