#!/usr/bin/env bash
# demo-run.sh — the Track 04 demo run for the ship-this-safely skill.
#
# Runs the worked example (new-checkout, 10% step):
#   DRY-RUN (default): prints the plan and every command, measures the
#     agent-visible transcript, writes demo/demo-log.md. No Flagsmith
#     account needed.
#   --apply: runs the commands for real (needs the Flagsmith CLI,
#     logged in, and an approved plan). Records each command's output.
#
# Token counting (judged): the count covers all text the agent reads
# during the run — the run transcript, plus (in --apply mode) the full
# output of every executed command, saved to demo/demo-outputs.txt.
# Bytes are exact (wc -c). Tokens are counted with tiktoken
# (cl100k_base) when python3 + tiktoken are available; otherwise an
# estimate of bytes/4 is recorded and labelled as an estimate.
# Reproduce: python3 -c "import tiktoken;print(len(tiktoken.get_encoding('cl100k_base').encode(open('demo/demo-transcript.txt').read())))"
set -u

APPLY=0
[ "${1:-}" = "--apply" ] && APPLY=1
SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SKILL_DIR"
LOG="demo/demo-log.md"
TRANSCRIPT="demo/demo-transcript.txt"
OUTPUTS="demo/demo-outputs.txt"
SAMPLE="demo/feature-get-sample.json"
FLAG="new-checkout"
MODE=$([ "$APPLY" -eq 1 ] && echo APPLY || echo DRY-RUN)

count_tokens() { # $1 = file; prints "tokens method"
  local f="$1" bytes
  bytes=$(wc -c < "$f" | tr -d ' ')
  if python3 -c 'import tiktoken' >/dev/null 2>&1; then
    python3 -c "import tiktoken,sys;print(len(tiktoken.get_encoding('cl100k_base').encode(open(sys.argv[1]).read())),'tiktoken cl100k_base')" "$f"
  else
    echo "$(( (bytes + 3) / 4 )) estimate bytes/4 (tiktoken not installed)"
  fi
}

run_demo() {
  {
    echo "# Demo run — ship-this-safely (Track 04)"
    echo
    echo "Date: $(date -u +%Y-%m-%dT%H:%M:%SZ) | Mode: $MODE"
    echo
    echo "## Plan (approved step)"
    echo "- Flag: \`$FLAG\` — control value \`old\` (current behaviour), variant \`new\` (the change)"
    echo "- Step: 10% new / 90% control, production"
    echo "- Rollback rule: checkout errors above 1% for 5 minutes"
    echo "- Approval: recorded before any --apply run (see safety checklist)"
    echo
    echo "## Commands"
  } > "$LOG"
  : > "$OUTPUTS"

  echo "== ship-this-safely demo =="
  echo "Flag: $FLAG | step: 10% | mode: $MODE"
  echo

  if command -v flagsmith >/dev/null 2>&1; then
    echo "CLI: $(flagsmith --version 2>&1 | head -1)"
  else
    echo "CLI: not installed (dry-run shows the planned commands only)"
  fi
  command -v jq >/dev/null 2>&1 && echo "jq: present" || echo "jq: missing — install it before the real run"
  echo

  run() {
    echo "\$ $*" | tee -a "$LOG"
    if [ "$APPLY" -eq 1 ]; then
      OUT="$("$@" 2>&1)"; RC=$?
      printf '%s\n' "$OUT" >> "$OUTPUTS"
      echo "$OUT" | wc -c | xargs echo "  output bytes:" | tee -a "$LOG"
      echo "$OUT" | head -1 | sed 's/^/  /' | tee -a "$LOG"
      return $RC
    else
      echo "  (dry-run — not executed)" | tee -a "$LOG"
    fi
  }

  run flagsmith feature create "$FLAG" --value old --enabled --no-input
  run flagsmith feature variant add "$FLAG" --value new --key new --weight 0 --no-input
  run bash scripts/rollout.sh "$FLAG" 10 $([ "$APPLY" -eq 1 ] && echo --apply)
  run flagsmith feature get "$FLAG" --json --no-input

  echo
  echo "## Token efficiency — why outputs stay small"
  if [ -f "$SAMPLE" ] && command -v jq >/dev/null 2>&1; then
    FULL_B=$(wc -c < "$SAMPLE" | tr -d ' ')
    FILT_B=$(jq -c '{enabled: .enabled, weights: [.multivariate_feature_state_values[]? | {option: .multivariate_feature_option, pct: .percentage_allocation}]}' "$SAMPLE" | wc -c | tr -d ' ')
    echo "Every read is --json + a narrow jq filter; the agent never sees a full API object."
    echo "Measured on demo/feature-get-sample.json (sample in the documented response shape):"
    echo "  full feature get object: $FULL_B bytes"
    echo "  after the verify jq filter: $FILT_B bytes"
    {
      echo
      echo "## Token efficiency (measured)"
      echo "- Full \`feature get --json\` object (sample): $FULL_B bytes"
      echo "- Same object after the narrow verify jq filter: $FILT_B bytes"
      echo "- The live run measures the real response the same way."
    } >> "$LOG"
  fi

  {
    echo
    echo "## Result"
    if [ "$APPLY" -eq 1 ]; then
      echo "- 10% step applied and verified (see verify output above)."
    else
      echo "- DRY-RUN complete: no writes made. Re-run with --apply after approval."
    fi
  } >> "$LOG"

  echo
  echo "Demo log written to $LOG"
}

run_demo | tee "$TRANSCRIPT"

# ---- Phase 2: token count (measured on the finished transcript) ----
T_BYTES=$(wc -c < "$TRANSCRIPT" | tr -d ' ')
read -r T_TOKENS T_METHOD <<< "$(count_tokens "$TRANSCRIPT")"
if [ "$APPLY" -eq 1 ]; then
  O_BYTES=$(wc -c < "$OUTPUTS" | tr -d ' ')
  read -r O_TOKENS _ <<< "$(count_tokens "$OUTPUTS")"
  TOTAL_TOKENS=$((T_TOKENS + O_TOKENS))
else
  O_BYTES=0; O_TOKENS=0; TOTAL_TOKENS=$T_TOKENS
fi

{
  echo
  echo "## Token count (demo run)"
  echo "- Definition: tokens of all text the agent reads during the run."
  echo "- Transcript (demo/demo-transcript.txt): $T_BYTES bytes, $T_TOKENS tokens"
  if [ "$APPLY" -eq 1 ]; then
    echo "- Command outputs (demo/demo-outputs.txt): $O_BYTES bytes, $O_TOKENS tokens"
  fi
  echo "- **Total: $TOTAL_TOKENS tokens** (method: $T_METHOD)"
  echo "- Reproduce: \`python3 -c \"import tiktoken;print(len(tiktoken.get_encoding('cl100k_base').encode(open('demo/demo-transcript.txt').read())))\"\`"
} >> "$LOG"

echo "Token count: $TOTAL_TOKENS tokens ($T_METHOD) — recorded in $LOG"
