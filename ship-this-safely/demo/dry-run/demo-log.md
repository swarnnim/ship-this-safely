# Demo run — ship-this-safely (Track 04)

Date: 2026-12-02T17:26:52Z | Mode: DRY-RUN

## Plan (approved step)
- Flag: `new-checkout` — control value `old` (current behaviour), variant `new` (the change)
- Step: 10% new / 90% control, production
- Rollback rule: checkout errors above 1% for 5 minutes
- Approval: recorded in .rollout-approval before any --apply run (see safety checklist)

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
- Full `feature get --json` output (real CLI v2 shape, as recorded): 228 bytes
- Same output after the narrow jq filter `{enabled, variants: [.variants[] | {id, weight}]}`: 54 bytes
- The verify read on the featurestates endpoint is narrower still (57 bytes recorded: enabled + weights only).

## Result
- DRY-RUN complete: no writes made. Re-run with --apply after approval.

## Token count (demo run)
- Definition: tokens of all text the agent reads during the run.
- Transcript (demo/dry-run/demo-transcript.txt): 867 bytes, 231 tokens
- **Total: 231 tokens** (method: tiktoken cl100k_base)
- Reproduce (count BOTH files and add): `python3 -c "import tiktoken;e=tiktoken.get_encoding('cl100k_base');print(sum(len(e.encode(open(f).read())) for f in ['demo/dry-run/demo-transcript.txt','demo/dry-run/demo-outputs.txt']))"`
- Exclusions: skill loading (SKILL.md + references) and one-time setup (CLI install/auth/init) are not counted.
