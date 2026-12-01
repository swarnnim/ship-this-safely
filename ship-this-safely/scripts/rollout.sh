#!/usr/bin/env bash
# rollout.sh — apply one rollout step for a Flagsmith multivariate flag.
# Default is DRY-RUN: prints the exact commands, changes nothing.
# Pass --apply to run the writes. Requires Flagsmith CLI v2+ and jq.
#
# Usage:
#   rollout.sh <flag> <percent> [--env <key>] [--apply]
# Example:
#   rollout.sh new-checkout 10            # dry-run: show the 10% step
#   rollout.sh new-checkout 10 --apply    # run the 10% step
#   rollout.sh new-checkout 0 --apply     # rollback: new variant to 0%
#
# Model: the flag's own value is the control (current behaviour, e.g.
# `old`); the `new` variant is the change. Setting the `new` variant's
# percentage_allocation to <percent> serves the change to that share;
# the control serves the remainder. If an explicit `old` multivariate
# option also exists, both allocations are sent (summing to 100).
#
# How the weights are set: the CLI creates flags and variants
# (flagsmith feature create / feature variant add — verified against
# docs.flagsmith.com and CLI v2.0.0). Percentage weights go through
# the documented feature-state endpoint via `flagsmith api`:
#   flagsmith api api/v1/environments/{env_key}/featurestates/{id}/ -X PUT
#   {"enabled": true,
#    "multivariate_feature_state_values": [
#      {"multivariate_feature_option": <new option id>, "percentage_allocation": <pct>}]}
# The feature-state id and option ids are read from
# `flagsmith feature get <flag> --json` — never guessed. If the `new`
# option id cannot be resolved, the script stops and says so instead
# of writing.
set -u

FLAG="${1:-}"
PCT="${2:-}"
ENV_KEY=""
APPLY=0
shift 2 2>/dev/null || true
while [ $# -gt 0 ]; do
  case "$1" in
    --env) ENV_KEY="$2"; shift 2 ;;
    --apply) APPLY=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

if [ -z "$FLAG" ] || [ -z "$PCT" ]; then
  echo "usage: rollout.sh <flag> <percent> [--env <key>] [--apply]" >&2
  exit 2
fi
case "$PCT" in
  ''|*[!0-9]*) echo "percent must be 0-100, got: $PCT" >&2; exit 2 ;;
esac
if [ "$PCT" -gt 100 ]; then echo "percent must be 0-100, got: $PCT" >&2; exit 2; fi
OLD_PCT=$((100 - PCT))

log() { echo "[rollout] $*"; }

if ! command -v flagsmith >/dev/null 2>&1; then
  log "Flagsmith CLI not found. Install v2+: curl -fsSL https://get.flagsmith.com | sh"
  exit 1
fi
if ! command -v jq >/dev/null 2>&1; then
  log "jq not found. Install it first (it keeps every output small)."
  exit 1
fi

# Resolve the environment key from flagsmith.json (written by
# `flagsmith init`), unless --env was given.
if [ -z "$ENV_KEY" ] && [ -f flagsmith.json ]; then
  ENV_KEY="$(jq -r '.environment // .environment_key // .environmentKey // .env // empty' flagsmith.json 2>/dev/null)"
fi
if [ -z "$ENV_KEY" ]; then
  log "No environment key. Pass --env <key>, or run: flagsmith init --project <project> --environment <key>"
  exit 1
fi

log "Flag: $FLAG | step: new=$PCT% control=$OLD_PCT% | env: $ENV_KEY | mode: $([ "$APPLY" -eq 1 ] && echo APPLY || echo DRY-RUN)"

# Read the flag (read-only) and resolve ids from its real state.
# --no-input: never prompt or open a browser (agent-safe).
FEATURE_JSON="$(flagsmith feature get "$FLAG" --json --no-input 2>&1)" || {
  log "Could not read flag '$FLAG'. Exact error:"
  echo "$FEATURE_JSON" >&2
  log "If the flag does not exist yet, create it first (control = current behaviour):"
  log "  flagsmith feature create $FLAG --value old --enabled"
  log "  flagsmith feature variant add $FLAG --value new --key new --weight 0"
  exit 1
}
echo "$FEATURE_JSON" | wc -c | xargs echo "[rollout] feature get output bytes:"

STATE_ID="$(echo "$FEATURE_JSON" | jq -r '.feature_state.id // .feature_states[0].id // empty' 2>/dev/null)"
NEW_OPT="$(echo "$FEATURE_JSON" | jq -r '.multivariate_options[]? | select(.key=="new" or .value=="new") | .id' 2>/dev/null | head -1)"
OLD_OPT="$(echo "$FEATURE_JSON" | jq -r '.multivariate_options[]? | select(.key=="old" or .value=="old") | .id' 2>/dev/null | head -1)"

if [ -z "$STATE_ID" ] || [ -z "$NEW_OPT" ]; then
  log "Could not resolve ids from 'flagsmith feature get $FLAG --json'."
  log "State id: ${STATE_ID:-?} | new option id: ${NEW_OPT:-?}"
  log "Inspect the output above, then re-run. Nothing was written."
  exit 1
fi

if [ -n "$OLD_OPT" ]; then
  log "Explicit 'old' option found (id $OLD_OPT): sending both allocations."
  BODY="$(jq -n --argjson new "$NEW_OPT" --argjson old "$OLD_OPT" --argjson pct "$PCT" --argjson oldpct "$OLD_PCT" \
    '{enabled: true, multivariate_feature_state_values: [
      {multivariate_feature_option: $new, percentage_allocation: $pct},
      {multivariate_feature_option: $old, percentage_allocation: $oldpct}]}')"
else
  log "No explicit 'old' option: control serves the remainder ($OLD_PCT%)."
  BODY="$(jq -n --argjson new "$NEW_OPT" --argjson pct "$PCT" \
    '{enabled: true, multivariate_feature_state_values: [
      {multivariate_feature_option: $new, percentage_allocation: $pct}]}')"
fi

log "Would run:"
echo "  flagsmith api api/v1/environments/$ENV_KEY/featurestates/$STATE_ID/ -X PUT --input - <<'JSON'"
echo "$BODY"
echo "JSON"

if [ "$APPLY" -eq 0 ]; then
  log "DRY-RUN — nothing written. Re-run with --apply after the plan is approved."
  exit 0
fi

echo "$BODY" | flagsmith api "api/v1/environments/$ENV_KEY/featurestates/$STATE_ID/" -X PUT --input - --no-input | tee /tmp/rollout-result.json
BYTES="$(wc -c < /tmp/rollout-result.json)"
log "Apply result bytes: $BYTES (record this in the demo log)"

log "Verifying with a narrow read:"
flagsmith feature get "$FLAG" --json --no-input | jq '{enabled: .enabled, weights: [(.feature_state.multivariate_feature_state_values // .multivariate_feature_state_values // [])[] | {option: .multivariate_feature_option, pct: .percentage_allocation}]}'
log "Done. If the new variant's pct above is not $PCT%, the step did NOT apply — stop and report it."
