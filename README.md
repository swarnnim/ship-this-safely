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
3. **Apply, one step at a time.** The agent first creates the flag
   and variant (`feature create` / `feature variant add` — done by
   the agent, in the worked example by `scripts/demo-run.sh`).
   `scripts/rollout.sh <flag> <pct>` then resolves ids from live
   `feature get --json` output, sets one percentage step, and
   verifies it by reading the flag back. It defaults to dry-run
   (prints the exact commands, changes nothing); `--apply` writes,
   and only against a recorded approval artefact (`.rollout-approval`
   — see Safety model). Percentage weights go through the Feature
   Versioning v2 flow (draft version → edit → publish; the legacy
   feature-state PUT is the fallback on non-v2 environments). Ids
   are never guessed; if they cannot be resolved, the script stops
   and writes nothing. The verify read-back is asserted: if the
   percentage doesn't match, the script exits non-zero.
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
| Set the rollout percentage (Feature Versioning v2) | `flagsmith api api/v1/environments/{env_id}/features/{feature_id}/versions/ -X POST --input -` (draft) → `PUT .../versions/{uuid}/featurestates/{state_id}/` with `{"enabled": true, "feature_state_value": {"type": "unicode", "value": "old"}, "multivariate_feature_state_values": [{"id": <mv id>, "multivariate_feature_option": <id>, "percentage_allocation": 10}]}` → `POST .../versions/{uuid}/publish/` |
| Set the percentage (legacy fallback, non-v2 envs) | `flagsmith api api/v1/environments/{env_key}/featurestates/{id}/ -X PUT --input -` with `{"enabled": true, "multivariate_feature_state_values": [{"multivariate_feature_option": <id>, "percentage_allocation": 10}]}` |
| Verify the step applied | narrow read-back of the featurestates endpoint, filtered to `{enabled, weights}` — asserted against the requested percentage |
| Roll back | same percentage flow with `percentage_allocation: 0` |

The flag's own value is the **control**; the variant is the change.
Setting the variant's `percentage_allocation` to 10 serves the change
to 10% of users and the control to the remaining 90%.

### Token efficiency (judged)

- Every read is `--json` plus a narrow filter — the CLI's built-in
  `--jq <expr>` flag, or a `jq` pipe. The agent never reads a full API
  object. Measured on the real CLI v2 `feature get --json` output
  recorded in the live run
  (`ship-this-safely/demo/feature-get-sample.json`, the recorded
  output shape): **228 bytes full → 54 bytes after the narrow filter
  `{enabled, variants: [.variants[] | {id, weight}]}`** (76%
  smaller), reproduced by `demo-run.sh` on every run. The verify
  read on the featurestates endpoint is narrower still: 57 bytes
  recorded (enabled + weights only).
- The demo run's token count is **measured, not estimated by eye**:
  `demo-run.sh` saves the run transcript (and, in apply mode, every
  command's full output) and counts tokens with tiktoken
  (`cl100k_base`); a labelled bytes/4 estimate is the fallback when
  tiktoken is absent.
  **Live run: 843 tokens = 285 (`ship-this-safely/demo/demo-transcript.txt`,
  993 bytes) + 558 (`ship-this-safely/demo/demo-outputs.txt`, 1792
  bytes)**, tiktoken `cl100k_base`. Reproduce by counting BOTH files
  and adding:
  `python3 -c "import tiktoken;e=tiktoken.get_encoding('cl100k_base');print(sum(len(e.encode(open(f).read())) for f in ['ship-this-safely/demo/demo-transcript.txt','ship-this-safely/demo/demo-outputs.txt']))"`
  Exclusions: skill loading (SKILL.md + references), one-time setup
  (CLI install/auth/init), and the 50%/100%/0%/100% continuation
  steps (`ship-this-safely/demo/rollout-continuation.md`) are not in
  the 843. The transcript repeats the first line of each command
  output, so those truncated lines are counted in both files — 843
  is a slight overcount of unique text, kept as measured.
  **Dry-run measured: 231 tokens** (867-byte transcript, tiktoken
  `cl100k_base`, environment with Flagsmith CLI v2.0.0 and `jq` on
  PATH; without the CLI the transcript's CLI line differs and the
  count reads 232 — CLI/jq presence is the only variance).
- The plan, approval and audit log live in the repo, so the skill
  chains with `git`/`gh`/`grep` instead of re-fetching state.

## Safety model

- **No write without an approved plan and a rollback rule.** The
  rollback rule is a number and a time window, decided up front.
- **Approval is mechanical, not just conversational.** When the user
  approves a plan, the agent records it in `.rollout-approval`
  (flag, approved percentages, who approved, when, rollback rule).
  `rollout.sh --apply` refuses to write unless that artefact exists
  and covers the requested flag and percentage — missing or
  mismatched → exit 1, nothing written.
- **Dry-run first, every time.** `rollout.sh` defaults to dry-run;
  `--apply` is the only way to write.
- **Ids are never guessed.** Feature-state and option ids come from
  live `feature get --json` output. Unresolvable → stop, write nothing.
- **Verify every step — asserted, not eyeballed.** After each apply,
  the flag is read back with a narrow filter and the percentage is
  compared numerically; a mismatch (or an unparseable read-back)
  exits non-zero and the step is reported as not applied.
- **Production needs explicit approval per plan.** A plan approval
  covers the steps in the plan, nothing beyond it.
- **No secrets in the open.** API keys are never printed or committed;
  non-interactive auth uses the `FLAGSMITH_API_KEY` environment
  variable (Master API Key), read by the CLI itself.
- **Everything is logged.** Commands, output byte counts, approvals and
  watch results go into the demo/audit log. If it isn't logged, it
  didn't happen.

## Install the skill

```bash
git clone https://github.com/swarnnim/ship-this-safely
cp -r ship-this-safely/ship-this-safely ~/.claude/skills/ship-this-safely
```

`ship-this-safely/` is an Agent Skill (Agent Skills format,
agentskills.io): copy the `ship-this-safely/` directory into your
agent's skills directory — `~/.claude/skills/ship-this-safely/` for
Claude Code-style agents, or your agent's equivalent — reload the
agent, then ask it to "ship this safely". Prerequisites: Flagsmith
CLI v2+, `jq`, bash (Python 3 + tiktoken only for the exact token
count, optional).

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
command, measures the transcript, writes the demo log under
`demo/dry-run/` (a dry run never touches the live evidence in
`demo/`):

```bash
cd ship-this-safely
bash scripts/demo-run.sh
# → demo/dry-run/demo-log.md (token count: 231) and demo/dry-run/demo-transcript.txt
```

**Tests — no account needed.** A stubbed Flagsmith CLI exercises
`rollout.sh` end to end (approval gate, v2-first publish, legacy
fallback, asserting verify, octal guard, evidence protection):

```bash
bash tests/stub-test.sh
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

## Verified live 2 Dec 2026 — what's proven, honestly

**Verified live (real Flagsmith project, Production environment):**

- The full worked example ran against a real project: flag
  `new-checkout` (312271) and variant `new` (40812) created, the 10%
  step applied and verified by read-back (10.0%), then the
  continuation 50% → 100% → rollback 0% → 100%, each verified by
  read-back. Evidence: `ship-this-safely/demo/demo-log.md`,
  `demo-transcript.txt`, `demo-outputs.txt`,
  `rollout-continuation.md`. The flag was left enabled at 100%.
- **Feature Versioning v2 is the live path.** The legacy
  featurestates PUT returns 400 (`This environment uses v2 feature
  versioning`) on v2 environments; the working flow is draft
  version → edit the draft featurestate (typed `feature_state_value`)
  → publish. `rollout.sh` now runs that flow first and falls back
  to the legacy PUT only when the versions endpoint is unavailable.
  `flagsmith feature variant update --weight` only moves the option
  default, not the environment allocation — verified by read-back.
- **Live token count: 843** (285 transcript + 558 command outputs,
  tiktoken `cl100k_base`; exclusions and the slight double-count of
  truncated first lines are stated in Token efficiency above and in
  the demo log's correction note).

**Verified by running (this repo, no account):**

- `bash -n` syntax checks pass on both scripts and the test suite.
- `demo-run.sh` runs end to end in dry-run: plan printed, commands
  printed, demo log + transcript written under `demo/dry-run/`,
  token count measured (**231 tokens**, tiktoken `cl100k_base`).
- `tests/stub-test.sh` (12 tests, stubbed CLI): dry-run writes
  nothing; unresolvable id refuses; `--apply` without an approval
  artefact refuses; wrong percent / wrong flag in the artefact
  refuses; the v2-first path publishes and verifies; a verify
  mismatch exits non-zero; `08` and `007` percentages work; the
  legacy fallback works when the versions endpoint is unavailable;
  bad percentages are rejected (exit 2); a demo dry-run leaves the
  live evidence in `demo/` byte-identical.
- Every CLI command used is from the official Flagsmith docs (CLI page
  and the "Set Up an Experiment with a Coding Agent" guide, checked
  1 Dec 2026), including non-interactive auth via `FLAGSMITH_API_KEY`.
  The command surface was additionally verified against the installed
  CLI v2.0.0 help output: `feature create --value/--enabled`,
  `feature variant add --value/--key/--weight`, `feature get`,
  `api <path> -X PUT --input -`, `init` (writes `flagsmith.json`),
  `--jq`, and `--no-input` all exist with the flags the skill uses.

**Not verified / honest limits:**

- The legacy-PUT fallback path is covered by the stub tests, not by
  a live non-v2 environment (the live project is v2).
- The 843-token count is the demo run's agent-visible text only —
  see the exclusions in Token efficiency. It is not a whole-session
  cost.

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
├── tests/
│   ├── stub-test.sh               ← stub-CLI test suite (12 tests)
│   └── stub/flagsmith             ← CLI test double
└── demo/
    ├── demo-log.md                ← LIVE run log (843 tokens; correction note appended)
    ├── demo-transcript.txt        ← live-run transcript (285 tokens, evidence)
    ├── demo-outputs.txt           ← live-run command outputs (558 tokens, evidence)
    ├── rollout-continuation.md    ← 50/100/0/100 continuation evidence
    ├── demo-log-template.md       ← template for manual runs
    ├── feature-get-sample.json    ← real CLI v2 feature get output (byte check)
    └── dry-run/                   ← recorded dry-run outputs (231 tokens)
README.md                          ← this file
LIVE_RUN.md                        ← exact live-run commands
SUBMISSION.md                      ← WeMakeDevs submission form text
demo-video.mp4                     ← <3 min demo (dry-run + token count)
```

## License

MIT — see [`LICENSE`](LICENSE).
