# Demo run log — template

`scripts/demo-run.sh` writes this log for you (`demo/demo-log.md`) and
saves the run transcript (`demo/demo-transcript.txt`). Use this
template only for manual runs. Token counts are judged, so record
them: the count covers all text the agent reads during the run
(transcript + command outputs in apply mode), counted with tiktoken
`cl100k_base` when available (labelled bytes/4 estimate otherwise).

## Run 1 — dry-run (no Flagsmith account needed)

- Date:
- Mode: DRY-RUN
- Commands run: `scripts/demo-run.sh`
- Transcript bytes: (demo/demo-transcript.txt)
- Token count: (method: tiktoken cl100k_base / estimate bytes/4)
- Token efficiency check: full `feature get` object ___ bytes → after
  verify jq filter ___ bytes
- Result: plan shown, nothing written.

## Run 2 — live 10% step (needs Flagsmith account + approval)

- Date:
- Mode: APPLY
- Approval: (who, when, what was approved)
- Output bytes per command:
  - `feature create`: ___
  - `feature variant add new`: ___
  - `rollout.sh 10 --apply`: ___
  - `feature get --json` (verify): ___
- Verify output: new variant pct = 10% — yes / no
- Transcript + outputs token count: ___
- Watch period + result:
- Rollback triggered? yes / no — if yes, what and when:

## Run 3 — 50%, then 100%

- (same shape as Run 2)
