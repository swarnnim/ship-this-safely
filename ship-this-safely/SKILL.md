---
name: ship-this-safely
description: Ship a code change behind a flagged, gradual rollout with rollback ready, using the Flagsmith CLI. Use when a user asks to roll out a change safely, put a feature behind a flag, raise a rollout percentage, or roll back a flagged release.
license: MIT
compatibility: Flagsmith CLI v2+ and jq; git and gh for chaining. No Flagsmith account needed to read this skill — one is needed to run it.
metadata:
  author: Swarnnim Agnihotri
  version: "0.1.0"
---

# Ship This Safely

Take a code change from "ready to merge" to "live for everyone" through a
flagged, gradual rollout — with a human approval gate, a rollback rule decided
up front, and every step logged. Nothing is applied until the user approves
the plan, and nothing is applied without a rollback rule.

## When to use this skill

- "Ship this safely" / "roll this out gradually" / "put this behind a flag"
- Raising a rollout percentage (10% → 50% → 100%)
- Rolling back a flagged release, or retiring a flag after a full rollout
- Any change to a production environment's flags

## When NOT to use it

- A flag that only needs creating with no rollout — use `flagsmith feature
  create` directly (see `references/cli-cheatsheet.md`).
- Experiments / A/B tests with metrics — that is Flagsmith Experimentation,
  a different workflow; say so and stop.
- A change the user has not approved yet — propose the plan and stop.

## Setup (once)

1. Install the Flagsmith CLI v2 or later:
   `curl -fsSL https://get.flagsmith.com | sh`
   (fallback: `brew install Flagsmith/tap/flagsmith`, or
   `npm install -g @flagsmith/cli`). Check with `flagsmith --version`.
2. Cloud, interactive: `flagsmith login`. Non-interactive (CI, agents):
   export `FLAGSMITH_API_KEY` with a Master API Key — the CLI uses it
   for Management commands with no browser step. Self-hosted: load the
   env file holding the organisation API key, then `flagsmith auth status`.
   Check either way with `flagsmith auth status`.
3. Bind the repo to a project and environment:
   `flagsmith init --project <project> --environment <environment key>`
   List them first with `flagsmith project list` and
   `flagsmith environment list --project <project>`.
4. Pass `--no-input` on every command: the CLI then fails instead of
   prompting or opening a browser — the only safe mode for an agent.
5. Never print an API key. Never commit credentials. The CLI reads its own
   config; this skill never asks for a key in chat.

## The workflow

### 1. Read the change, propose the plan — do nothing yet

Read the diff (or the description). Propose, in plain language:

- **Flag key** (kebab-case, e.g. `new-checkout`) and what it gates.
- **Control + variant**: the flag's own value is the control (current
  behaviour, e.g. `old`); the variant `new` is the change.
- **Steps**: 10% → 50% → 100%, or a segment first (e.g. internal users).
- **Rollback rule**: a concrete trigger, e.g. "error rate above 1% for
  5 minutes, or checkout conversion down 10% vs the old variant".
- **Watch**: what to check after each step, and for how long.

Show the plan. Stop. Do not run any write command.

### 2. Human approves

The user approves the plan — typed `yes`, or an explicit "go". Approval of
the plan is approval of every step in it, including the rollback rule.
If the user changes a step, re-show the plan and get approval again.
Record the approval in the audit log (who, when, what was approved) —
and write the approval artefact `.rollout-approval` in the skill
directory, so the gate is mechanical, not just conversational:

```
flag=<flag>
percents=10,50,100,0
approved_by=<who approved>
date=<when>
rollback_rule=<the concrete trigger>
```

`scripts/rollout.sh --apply` refuses to write unless this file
exists and covers the requested flag and percentage.

### 3. Apply, one step at a time

First step only, the agent creates the flag and variant (skip if the
flag exists):

1. `flagsmith feature create <flag> --value old --enabled` — the
   flag's own value is the control, current behaviour.
2. `flagsmith feature variant add <flag> --value new --key new --weight 0`
   — the variant is the change; weight 0 serves nobody.

Then run `scripts/rollout.sh <flag> <percent>` for each step. It
defaults to dry-run: it prints the exact commands and stops. Pass
`--apply` to run them (the approval artefact from step 2 must exist).

What `rollout.sh` does per step — it resolves ids from live
`feature get --json`, sets one percentage step, and verifies by
read-back. It does not create the flag or variant; creation is the
agent's job (in the worked example, `scripts/demo-run.sh` runs the
create commands before the first step).

3. Set the `new` variant's percentage with `flagsmith api` via the
   Feature Versioning v2 flow (draft version → edit the draft
   featurestate with a typed `feature_state_value` → publish; see
   `references/cli-cheatsheet.md` for the exact calls). On
   environments without v2 versioning, the script falls back to the
   legacy featurestates PUT. The feature-state id and option ids
   come from `flagsmith feature get <flag> --json`, never from
   memory. The control serves the remainder.
4. Verify with a narrow read-back of the featurestates endpoint. The
   script asserts the read-back percentage numerically and exits
   non-zero on a mismatch — if it does not match, stop: the step did
   not apply.

If any command fails, stop at that step. Do not guess, retry with different
flags, or work around it — show the exact error.

### 4. Watch, then advance or roll back

After each step, watch for the period in the plan. Then either:

- **Advance** to the next percentage (repeat step 3), or
- **Roll back** if the rollback rule triggers: set the `new` weight to 0
  (`scripts/rollout.sh <flag> 0 --apply`), verify with `feature get`,
  and tell the user what triggered it and what the flag serves now.

Rolling back is a success of the process, not a failure — say so.

### 5. Clean up

When the rollout reaches 100% and the watch period passes with no rollback
trigger:

1. Remove the old path in code (the branch behind the flag) — a separate
   code change, approved like any other.
2. Disable the flag: on v2 environments, draft-edit the featurestate
   with `enabled: false` and publish (same flow as a percentage
   step); on legacy environments, the featurestates PUT with
   `enabled: false`.
3. Delete the flag in the dashboard when the project no longer needs it.
4. Write the final entry in the audit log: flag, steps, percentages,
   watch results, cleanup done.

## Safety rules (judged explicitly)

- No write without an approved plan and a rollback rule.
- The approval is recorded in `.rollout-approval` (flag, percentages,
  who, when, rollback rule); `rollout.sh --apply` refuses to write
  without a matching artefact.
- Dry-run first, every time. The script defaults to dry-run; `--apply` is
  the only way to write.
- Every apply is verified by an asserted read-back: a percentage
  mismatch exits non-zero — never report a step as applied on
  anything less.
- Production changes need the user's explicit approval for that step — a
  plan approval covers the steps in the plan, nothing beyond it.
- Never print API keys or tokens. Never commit them.
- Every command and its result goes in the audit log (`demo/demo-log.md`
  template). If it is not logged, it did not happen.

## Token efficiency (judged explicitly)

- Always fetch with `--json` and filter before reading — the CLI's own
  `--jq <expr>` flag, or a `jq` pipe. Never print a full API response.
  Example: `flagsmith feature get new-checkout --json --jq '.variants'`.
  Measured on the real CLI v2 `feature get --json` output recorded
  in the live run: 228 bytes full → 54 bytes after the narrow filter
  `{enabled, variants: [.variants[] | {id, weight}]}` (76% smaller).
  The verify read on the featurestates endpoint is 57 bytes recorded.
- Record the byte count of each command's output (`wc -c`) in the demo
  log. Small output is the point: fetch only what the next step needs.
- The demo run's token count is measured, not estimated by eye:
  `scripts/demo-run.sh` saves the run transcript (and, in apply
  mode, every command's full output) and counts tokens (tiktoken
  `cl100k_base` when available; a labelled bytes/4 estimate
  otherwise). Live run: 843 tokens = 285 (demo/demo-transcript.txt,
  993 bytes) + 558 (demo/demo-outputs.txt, 1792 bytes) — count BOTH
  files and add to reproduce. Exclusions: skill loading and one-time
  setup are not counted; the transcript repeats each output's first
  line, so 843 slightly overcounts unique text, kept as measured.
  Dry-run measured: 231 tokens.
- Chain with `git`, `gh`, `grep` and CI instead of re-fetching: the
  plan, the approval and the log live in the repo.

## Worked example

Change: new checkout page. Flag `new-checkout`, control value `old`,
variant `new`.

1. Plan: 10% → 50% → 100% on production; rollback if checkout errors
   exceed 1% for 5 minutes. Approved.
2. `flagsmith feature create new-checkout --value old --enabled`
3. `flagsmith feature variant add new-checkout --value new --key new --weight 0`
4. `scripts/rollout.sh new-checkout 10 --apply` → verify with `feature get`.
5. Watch 30 min. No trigger. `rollout.sh new-checkout 50 --apply`, watch,
   then `100 --apply`.
6. Cleanup: remove old checkout code, disable flag, log it.

## Edge cases

- **Flag already exists**: skip creation; check its variants with
  `feature get` before adding any.
- **CLI not installed / not logged in**: stop and say which step is
  missing — do not install or log in on the user's behalf.
- **Change requests enabled on the project**: the API weight call will
  refuse. Say so, and use the dashboard change-request flow instead.
- **No `jq`**: install it, or use `flagsmith feature get <flag> --json`
  and read the one field needed — do not dump the whole object.
