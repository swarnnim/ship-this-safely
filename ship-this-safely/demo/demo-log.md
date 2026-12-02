# Demo run — ship-this-safely (Track 04)

Date: 2026-12-01T20:09:46Z | Mode: APPLY

## Plan (approved step)
- Flag: `new-checkout` — control value `old` (current behaviour), variant `new` (the change)
- Step: 10% new / 90% control, production
- Rollback rule: checkout errors above 1% for 5 minutes
- Approval: recorded before any --apply run (see safety checklist)

## Commands
$ flagsmith feature create new-checkout --value old --enabled --no-input
  output bytes: 163
  ✓ Created feature new-checkout (312271)
$ flagsmith feature variant add new-checkout --value new --key new --weight 0 --no-input
  output bytes: 46
  ✓ Added variant new (40812) to new-checkout
$ bash scripts/rollout.sh new-checkout 10 --apply
  output bytes: 1355
  [rollout] Flag: new-checkout | step: new=10% control=90% | env: GVAEqqDZRYMzofafNQS2Fd | mode: APPLY
$ flagsmith feature get new-checkout --json --no-input
  output bytes: 228
  {

## Token efficiency (measured)
- Full `feature get --json` object (sample): 1303 bytes
- Same object after the narrow verify jq filter: 83 bytes
- The live run measures the real response the same way.

## Result
- 10% step applied and verified (see verify output above).

## Token count (demo run)
- Definition: tokens of all text the agent reads during the run.
- Transcript (demo/demo-transcript.txt): 993 bytes, 285 tokens
- Command outputs (demo/demo-outputs.txt): 1792 bytes, 558 tokens
- **Total: 843 tokens** (method: tiktoken cl100k_base)
- Reproduce: `python3 -c "import tiktoken;print(len(tiktoken.get_encoding('cl100k_base').encode(open('demo/demo-transcript.txt').read())))"`

## Correction note (post-run, 2 Dec 2026)

The log above is the live run's record, unaltered. Three framing
corrections from a post-run review:

- **Reproduce the 843 by counting BOTH files and adding.** The
  reproduce line above counts only the transcript (285 tokens), not
  the total. Correct reproduce:
  `python3 -c "import tiktoken;e=tiktoken.get_encoding('cl100k_base');print(sum(len(e.encode(open(f).read())) for f in ['demo/demo-transcript.txt','demo/demo-outputs.txt']))"`
  → 285 + 558 = 843.
- **Exclusions.** The 843 covers the demo run only: skill loading
  (SKILL.md + references), one-time setup (CLI install/auth/init),
  and the 50%/100%/0%/100% continuation steps
  (`demo/rollout-continuation.md`) are not in the 843. The transcript
  repeats the first line of each command output, so those truncated
  lines are counted in both files — 843 is a slight overcount of
  unique text, kept as measured.
- **Token-efficiency sample superseded.** The "1303 bytes → 83 bytes"
  measurement above was taken on a synthetic REST-shaped sample that
  does not match CLI v2 output. Re-measured on the real CLI v2
  `feature get --json` output recorded in `demo/demo-outputs.txt`
  (now `demo/feature-get-sample.json`): **228 bytes full → 54 bytes
  after the narrow jq filter `{enabled, variants: [.variants[] |
  {id, weight}]}` (76% smaller)**. The verify read on the
  featurestates endpoint recorded in this run is narrower still:
  57 bytes (enabled + weights only).
