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
# Option ids are read from `flagsmith feature get <flag> --json`
# (.variants[] in CLI v2.0.0); the feature-state id is resolved from
# the featurestates endpoint by feature id — never guessed. If the `new`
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

# CLI v2.0.0 `feature get --json` shape (verified live 2 Dec 2026):
# {id, name, type, default_value, enabled, variants: [{id, value, weight, key}]}
# Option ids come from .variants[]; the feature-state id is resolved
# from the featurestates endpoint by feature id — read, never guessed.
FEATURE_ID="$(echo "$FEATURE_JSON" | jq -r '.id // empty' 2>/dev/null)"
NEW_OPT="$(echo "$FEATURE_JSON" | jq -r '(.variants // .multivariate_options // [])[] | select(.key=="new" or .value=="new") | .id' 2>/dev/null | head -1)"
OLD_OPT="$(echo "$FEATURE_JSON" | jq -r '(.variants // .multivariate_options // [])[] | select(.key=="old" or .value=="old") | .id' 2>/dev/null | head -1)"
STATE_ID=""
if [ -n "$FEATURE_ID" ]; then
  STATE_ID="$(flagsmith api "api/v1/environments/$ENV_KEY/featurestates/?feature=$FEATURE_ID" --no-input 2>/dev/null | jq -r '(if type=="array" then . else .results end)[0].id // empty' 2>/dev/null)"
fi
if [ -z "$STATE_ID" ]; then
  STATE_ID="$(echo "$FEATURE_JSON" | jq -r '.feature_state.id // .feature_states[0].id // empty' 2>/dev/null)"
fi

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

echo "$BODY" | flagsmith api "api/v1/environments/$ENV_KEY/featurestates/$STATE_ID/" -X PUT --input - --no-input > /tmp/rollout-result.json 2>&1 || true
cat /tmp/rollout-result.json

# Feature Versioning v2 environments reject the legacy PUT (verified
# live 2 Dec 2026: "This environment uses v2 feature versioning").
# Fall back to the versioning flow: create a draft version, edit its
# feature state, publish. Ids are resolved from API reads throughout.
if grep -q "v2 feature versioning" /tmp/rollout-result.json; then
  log "Environment uses Feature Versioning v2 — using the version flow."
  ENV_ID="$(flagsmith api "api/v1/environments/$ENV_KEY/" --no-input 2>/dev/null | jq -r '.id // empty')"
  CONTROL_VALUE="$(flagsmith api "api/v1/environments/$ENV_KEY/featurestates/$STATE_ID/" --no-input 2>/dev/null | jq -r '.feature_state_value // "old"')"
  DRAFT_UUID="$(echo '{}' | flagsmith api "api/v1/environments/$ENV_ID/features/$FEATURE_ID/versions/" -X POST --input - --no-input 2>/dev/null | jq -r '.uuid // empty')"
  DRAFT_STATE="$(flagsmith api "api/v1/environments/$ENV_ID/features/$FEATURE_ID/versions/$DRAFT_UUID/featurestates/" --no-input 2>/dev/null | jq -r '(if type=="array" then . else .results end)[0].id // empty')"
  DRAFT_MV_ID="$(flagsmith api "api/v1/environments/$ENV_ID/features/$FEATURE_ID/versions/$DRAFT_UUID/featurestates/" --no-input 2>/dev/null | jq -r --argjson opt "$NEW_OPT" '(if type=="array" then . else .results end)[0].multivariate_feature_state_values[] | select(.multivariate_feature_option==$opt) | .id' | head -1)"
  if [ -z "$ENV_ID" ] || [ -z "$DRAFT_UUID" ] || [ -z "$DRAFT_STATE" ] || [ -z "$DRAFT_MV_ID" ]; then
    log "Could not resolve v2 version ids. Nothing published — stop and report."
    exit 1
  fi
  log "Draft version $DRAFT_UUID, state $DRAFT_STATE — applying $PCT%."
  V2_BODY="$(jq -n --argjson mvid "$DRAFT_MV_ID" --argjson opt "$NEW_OPT" --argjson pct "$PCT" --arg cv "$CONTROL_VALUE" \
    '{enabled: true, feature_state_value: {type: "unicode", value: $cv}, multivariate_feature_state_values: [{id: $mvid, multivariate_feature_option: $opt, percentage_allocation: $pct}]}')"
  if echo "$V2_BODY" | flagsmith api "api/v1/environments/$ENV_ID/features/$FEATURE_ID/versions/$DRAFT_UUID/featurestates/$DRAFT_STATE/" -X PUT --input - --no-input > /tmp/rollout-v2.json 2>&1; then
    echo '{}' | flagsmith api "api/v1/environments/$ENV_ID/features/$FEATURE_ID/versions/$DRAFT_UUID/publish/" -X POST --input - --no-input | tee /tmp/rollout-result.json
  else
    log "Draft edit failed — not publishing. Error:"
    cat /tmp/rollout-v2.json >&2
    exit 1
  fi
fi
BYTES="$(wc -c < /tmp/rollout-result.json)"
log "Apply result bytes: $BYTES (record this in the demo log)"

log "Verifying with a narrow read:"
flagsmith api "api/v1/environments/$ENV_KEY/featurestates/?feature=$FEATURE_ID" --no-input | jq '(if type=="array" then . else .results end)[0] | {enabled: .enabled, weights: [.multivariate_feature_state_values[] | {option: .multivariate_feature_option, pct: .percentage_allocation}]}'
log "Done. If the new variant's pct above is not $PCT%, the step did NOT apply — stop and report it."
