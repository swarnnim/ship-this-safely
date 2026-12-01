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
