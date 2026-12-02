# Toggle Wars 2026 — submission form text (late submission)

Paste-ready text for the WeMakeDevs submission form. One `{{…}}`
placeholder remains: the demo video URL. (The public GitHub repo URL
and the live demo-run token count — 843, from
`ship-this-safely/demo/demo-log.md` — are filled in.)

---

**Project title**

ship-this-safely — a Flagsmith Agent Skill for safe, gradual rollouts

**Track**

Flagsmith Agent Skills

**GitHub repo (public)**

https://github.com/swarnnim/ship-this-safely

**Demo video (<3 min)**

https://youtu.be/9_dfaREspnM

**Token count of the demo run** (Flagsmith Agent Skills track)

843 tokens = 285 (transcript, 993 bytes) + 558
(command outputs, 1792 bytes) — measured by the skill itself with
tiktoken (`cl100k_base`) over all text the agent read during the
live run; count both saved files and add to reproduce
(`ship-this-safely/demo/demo-log.md` carries the method, the
exclusions — skill loading and one-time setup are not counted —
and the note that truncated first lines are counted in both files,
so 843 slightly overcounts unique text, kept as measured).
Dry-run baseline: 231 tokens.

---

**Description**

**The problem.** Shipping a change to 100% of users at once is how
small bugs become outages. The safe way is a gradual rollout behind a
feature flag — 10% first, watch, then 50%, then 100% — with a rollback
rule decided before anything ships. Coding agents are good at running
commands and bad at restraint: left alone, an agent flips a flag to
100%, skips the watch period, and dumps full API responses into its
context window. I built an Agent Skill that encodes the restraint.

**What I built.** `ship-this-safely` is an Agent Skill (SKILL.md +
scripts + references) that takes a coding agent through a whole flagged
rollout with the Flagsmith CLI, in five steps: (1) plan — flag key,
control value, variant, 10% → 50% → 100% steps, a concrete rollback
rule, and what to watch; (2) human approval — nothing is written until
the user approves the plan; (3) apply — one step at a time via
`scripts/rollout.sh`, dry-run by default, `--apply` to write; (4) watch,
then advance or roll back against the pre-agreed rule; (5) clean up —
remove the old code path, disable the flag, close the audit log. The
worked example ships a new checkout page behind the `new-checkout`
flag: control `old`, variant `new`, 10% → 50% → 100%.

**Flagsmith's role.** The flag is the mechanism, not a wrapper — every
step is a Flagsmith CLI command. The skill binds the repo with
`flagsmith init`, creates the flag and variant (`feature create`,
`feature variant add`), sets the rollout percentage through the
Feature Versioning v2 flow via `flagsmith api` (draft version →
edit the draft featurestate → publish; the legacy feature-state PUT
is the fallback on non-v2 environments), and verifies each step by
an asserted read-back. Rollback is the same flow at 0%. The whole
example ran live on a real project: 10% → 50% → 100% → rollback 0%
→ 100%, each step read-back verified. Authentication works interactively
(`flagsmith login`) and non-interactively for agents/CI via the
`FLAGSMITH_API_KEY` environment variable (Master API Key) — no browser
step, no key ever printed or committed. The CLI chains naturally with
git/gh/CI, and the plan, approval and audit log live in the repo.

**Safety.** No write without an approved plan and a rollback rule
(a number and a time window, decided up front). The approval is
recorded in a `.rollout-approval` artefact (flag, percentages, who,
when, rollback rule), and `rollout.sh --apply` refuses to write
without a matching one — the gate is mechanical, not just
conversational. Dry-run first, every time. Feature-state and option
ids are resolved from live `feature get --json` output — never
guessed; if they can't be resolved, the script stops and writes
nothing. Every apply is verified by an asserted read-back: a
percentage mismatch exits non-zero and the step is reported as not
applied. Production changes need explicit approval, and a plan
approval covers only the steps in the plan. A 12-test stub-CLI suite
(`tests/stub-test.sh`) proves these behaviours without an account.

**Token efficiency.** Every read is `--json` plus a narrow filter (the
CLI's built-in `--jq`, or a jq pipe) — the agent never reads a full
API object. Measured on the real CLI v2 `feature get --json` output
recorded in the live run: 228 bytes full → 54 bytes after the narrow
filter (76% smaller); the verify read is 57 bytes. The demo run's
token count is measured by the skill itself from the saved
transcript and command outputs (tiktoken `cl100k_base`): 843 tokens
live (285 + 558), 231 tokens in dry-run. The count is reproducible
from the repo: count `demo/demo-transcript.txt` +
`demo/demo-outputs.txt` and add.

**How to try it.** `bash ship-this-safely/scripts/demo-run.sh` runs the
whole worked example in dry-run — no Flagsmith account needed — and
writes the demo log with its token count. With a free Flagsmith
account, `bash ship-this-safely/scripts/demo-run.sh --apply` runs it
live. Full steps are in the repo README and LIVE_RUN.md.

---

**Built with**

Flagsmith CLI v2, Flagsmith Management API (`flagsmith api`), bash,
jq, tiktoken (token counting), Agent Skills format (agentskills.io)

**What to check first (for judges)**

1. `ship-this-safely/SKILL.md` — the 5-step workflow, safety rules and
   token rules.
2. `bash ship-this-safely/scripts/demo-run.sh` — dry-run + measured
   token count (231) in under a minute, no account needed;
   `bash ship-this-safely/tests/stub-test.sh` — the 12-test stub-CLI
   suite (approval gate, v2 publish, asserting verify).
3. The demo video — plan, approval gate, dry-run, token count, and the
   live 10% step with read-back verification.
4. `ship-this-safely/references/cli-cheatsheet.md` — every CLI command
   verified against docs.flagsmith.com.
