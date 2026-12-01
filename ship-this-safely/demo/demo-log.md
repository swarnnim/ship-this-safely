# Demo run — ship-this-safely (Track 04)

Date: 2026-12-01T15:24:36Z | Mode: DRY-RUN

## Plan (approved step)
- Flag: `new-checkout` — control value `old` (current behaviour), variant `new` (the change)
- Step: 10% new / 90% control, production
- Rollback rule: checkout errors above 1% for 5 minutes
- Approval: recorded before any --apply run (see safety checklist)

## Commands
$ flagsmith feature create new-checkout --value old --enabled --no-input
  (dry-run — not executed)
$ flagsmith feature variant add new-checkout --value new --key new --weight 0 --no-input
  (dry-run — not executed)
$ bash scripts/rollout.sh new-checkout 10
  (dry-run — not executed)
$ flagsmith feature get new-checkout --json --no-input
  (dry-run — not executed)

## Token efficiency (measured)
- Full `feature get --json` object (sample): 1303 bytes
- Same object after the narrow verify jq filter: 83 bytes
- The live run measures the real response the same way.

## Result
- DRY-RUN complete: no writes made. Re-run with --apply after approval.

## Token count (demo run)
- Definition: tokens of all text the agent reads during the run.
- Transcript (demo/demo-transcript.txt): 855 bytes, 214 tokens
- **Total: 214 tokens** (method: estimate bytes/4 (tiktoken not installed))
- Reproduce: `python3 -c "import tiktoken;print(len(tiktoken.get_encoding('cl100k_base').encode(open('demo/demo-transcript.txt').read())))"`
