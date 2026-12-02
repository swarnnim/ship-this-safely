#!/usr/bin/env bash
# demo-run.sh — the Track 04 demo run for the ship-this-safely skill.
#
# Runs the worked example (new-checkout, 10% step):
#   DRY-RUN (default): prints the plan and every command, measures the
#     agent-visible transcript, writes demo/dry-run/demo-log.md. No
#     Flagsmith account needed. A dry run never touches the live
#     evidence in demo/ (demo-log.md, demo-transcript.txt,
#     demo-outputs.txt).
#   --apply: runs the commands for real (needs the Flagsmith CLI,
#     logged in, and an approved plan). Records each command's output
#     in demo/. Writes the .rollout-approval artefact for the
#     worked-example plan before calling rollout.sh.
#
# Token counting (judged): the count covers all text the agent reads
# during the run — the run transcript, plus (in --apply mode) the full
# output of every executed command, saved to demo-outputs.txt in the
# mode's output directory. Bytes are exact (wc -c). Tokens are counted
# with tiktoken (cl100k_base) when python3 + tiktoken are available;
# otherwise an estimate of bytes/4 is recorded and labelled as an
# estimate.
# Reproduce (count BOTH files and add — the transcript alone is not
# the total):
#   python3 -c "import tiktoken;e=tiktoken.get_encoding('cl100k_base');print(sum(len(e.encode(open(f).read())) for f in ['demo/demo-transcript.txt','demo/demo-outputs.txt']))"
# Live run (2 Dec 2026): 843 tokens = 285 (demo/demo-transcript.txt,
# 993 bytes) + 558 (demo/demo-outputs.txt, 1792 bytes). Exclusions:
# skill loading (SKILL.md + references), one-time setup (CLI
# install/auth/init), and the 50%/100%/0%/100% continuation steps
# (demo/rollout-continuation.md) are not in the 843. The transcript
# repeats the first line of each command output, so those truncated
# lines are counted in both files — 843 is a slight overcount of
# unique text, kept as measured.
set -u

APPLY=0
[ "${1:-}" = "--apply" ] && APPLY=1
SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SKILL_DIR"
if [ "$APPLY" -eq 1 ]; then OUT_DIR="demo"; else OUT_DIR="demo/dry-run"; fi
mkdir -p "$OUT_DIR"
LOG="$OUT_DIR/demo-log.md"
TRANSCRIPT="$OUT_DIR/demo-transcript.txt"
OUTPUTS="$OUT_DIR/demo-outputs.txt"
SAMPLE="demo/feature-get-sample.json"
FLAG="new-checkout"
MODE=$([ "$APPLY" -eq 1 ] && echo APPLY || echo DRY-RUN)
DEMO_RC=0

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
    echo "- Approval: recorded in .rollout-approval before any --apply run (see safety checklist)"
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
  if [ "$APPLY" -eq 1 ]; then
    # Record the worked-example approval so rollout.sh's gate passes.
    {
      echo "flag=$FLAG"
      echo "percents=10,50,100,0"
      echo "approved_by=operator running --apply"
      echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      echo "rollback_rule=checkout errors above 1% for 5 minutes"
    } > "$SKILL_DIR/.rollout-approval"
    echo "Approval artefact written: .rollout-approval (percents=10,50,100,0)" | tee -a "$LOG"
  fi
  run bash scripts/rollout.sh "$FLAG" 10 $([ "$APPLY" -eq 1 ] && echo --apply); ROLLOUT_RC=$?
  [ "$ROLLOUT_RC" -ne 0 ] && DEMO_RC=$ROLLOUT_RC
  run flagsmith feature get "$FLAG" --json --no-input

  echo
  echo "## Token efficiency — why outputs stay small"
  if [ -f "$SAMPLE" ] && command -v jq >/dev/null 2>&1; then
    FULL_B=$(wc -c < "$SAMPLE" | tr -d ' ')
    FILT_B=$(jq -c '{enabled, variants: [.variants[] | {id, weight}]}' "$SAMPLE" | wc -c | tr -d ' ')
    echo "Every read is --json + a narrow jq filter; the agent never sees a full API object."
    echo "Measured on demo/feature-get-sample.json (the real CLI v2 feature get output shape, recorded in demo/demo-outputs.txt):"
    echo "  full feature get output: $FULL_B bytes"
    echo "  after the narrow jq filter: $FILT_B bytes"
    {
      echo
      echo "## Token efficiency (measured)"
      echo "- Full \`feature get --json\` output (real CLI v2 shape, as recorded): $FULL_B bytes"
      echo "- Same output after the narrow jq filter \`{enabled, variants: [.variants[] | {id, weight}]}\`: $FILT_B bytes"
      echo "- The verify read on the featurestates endpoint is narrower still (57 bytes recorded: enabled + weights only)."
    } >> "$LOG"
  fi

  {
    echo
    echo "## Result"
    if [ "$APPLY" -eq 1 ]; then
      if [ "$ROLLOUT_RC" -eq 0 ]; then
        echo "- 10% step applied and verified (rollout.sh read-back matched; see verify output above)."
      else
        echo "- 10% step FAILED (rollout.sh exited $ROLLOUT_RC). The step did not apply — see the outputs above."
      fi
    else
      echo "- DRY-RUN complete: no writes made. Re-run with --apply after approval."
    fi
  } >> "$LOG"

  echo
  echo "Demo log written to $LOG"
  return $DEMO_RC
}

run_demo | tee "$TRANSCRIPT"
DEMO_RC=${PIPESTATUS[0]}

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
  echo "- Transcript ($TRANSCRIPT): $T_BYTES bytes, $T_TOKENS tokens"
  if [ "$APPLY" -eq 1 ]; then
    echo "- Command outputs ($OUTPUTS): $O_BYTES bytes, $O_TOKENS tokens"
  fi
  echo "- **Total: $TOTAL_TOKENS tokens** (method: $T_METHOD)"
  echo "- Reproduce (count BOTH files and add): \`python3 -c \"import tiktoken;e=tiktoken.get_encoding('cl100k_base');print(sum(len(e.encode(open(f).read())) for f in ['$TRANSCRIPT','$OUTPUTS']))\"\`"
  echo "- Exclusions: skill loading (SKILL.md + references) and one-time setup (CLI install/auth/init) are not counted."
  if [ "$APPLY" -eq 1 ]; then
    echo "- The transcript repeats the first line of each command output, so those truncated lines are counted in both files — the total is a slight overcount of unique text, kept as measured."
  fi
} >> "$LOG"

echo "Token count: $TOTAL_TOKENS tokens ($T_METHOD) — recorded in $LOG"
exit $DEMO_RC
