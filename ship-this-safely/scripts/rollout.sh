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
# Approval gate: --apply refuses to write unless an approval artefact
# exists (default: .rollout-approval in the skill directory; override
# with ROLLOUT_APPROVAL_FILE). The file records the human approval:
#   flag=<flag>
#   percents=10,50,100,0
#   approved_by=<who approved>
#   date=<when>
#   rollback_rule=<concrete trigger>
# The requested percent must be in the percents list. Missing or
# mismatched approval → exit 1, nothing written. Dry-run needs none.
#
# How the weights are set (verified live 2 Dec 2026): percentage
# weights go through the Feature Versioning v2 flow via `flagsmith api`:
#   POST api/v1/environments/{env_id}/features/{feature_id}/versions/
#     → draft version
#   GET  .../versions/{uuid}/featurestates/ → draft state + mv ids
#   PUT  .../versions/{uuid}/featurestates/{state_id}/
#     {"enabled": true,
#      "feature_state_value": {"type": "unicode", "value": <control>},
#      "multivariate_feature_state_values": [
#        {"id": <mv id>, "multivariate_feature_option": <new option id>,
#         "percentage_allocation": <pct>}]}
#   POST .../versions/{uuid}/publish/
# On environments without Feature Versioning v2 (the versions endpoint
# is unavailable), the script falls back to the legacy feature-state PUT:
#   PUT api/v1/environments/{env_key}/featurestates/{id}/
# Option ids are read from `flagsmith feature get <flag> --json`
# (.variants[] in CLI v2.0.0); state and version ids are resolved from
# API reads — never guessed. If an id cannot be resolved, the script
# stops and says so instead of writing. After applying, the step is
# verified by a narrow read-back and the script exits non-zero if the
# read-back percentage does not match.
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

log() { echo "[rollout] $*"; }

if [ -z "$FLAG" ] || [ -z "$PCT" ]; then
  echo "usage: rollout.sh <flag> <percent> [--env <key>] [--apply]" >&2
  exit 2
fi
case "$PCT" in
  ''|*[!0-9]*) echo "percent must be 0-100, got: $PCT" >&2; exit 2 ;;
esac
PCT=$((10#$PCT))   # normalise leading zeros (08/09 are not octal here)
if [ "$PCT" -gt 100 ]; then echo "percent must be 0-100, got: $PCT" >&2; exit 2; fi
OLD_PCT=$((100 - PCT))

# Approval gate: --apply writes only against a recorded human approval.
if [ "$APPLY" -eq 1 ]; then
  SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"
  APPROVAL_FILE="${ROLLOUT_APPROVAL_FILE:-$SKILL_DIR/.rollout-approval}"
  if [ ! -f "$APPROVAL_FILE" ]; then
    log "Refusing --apply: no approval artefact at $APPROVAL_FILE."
    log "After the plan is approved, record it there (flag=, percents=, approved_by=, date=, rollback_rule=). Nothing written."
    exit 1
  fi
  AP_FLAG="$(sed -n 's/^flag=//p' "$APPROVAL_FILE" | head -1)"
  AP_PERCENTS="$(sed -n 's/^percents=//p' "$APPROVAL_FILE" | head -1)"
  AP_BY="$(sed -n 's/^approved_by=//p' "$APPROVAL_FILE" | head -1)"
  AP_RULE="$(sed -n 's/^rollback_rule=//p' "$APPROVAL_FILE" | head -1)"
  if [ "$AP_FLAG" != "$FLAG" ]; then
    log "Refusing --apply: approval artefact is for flag '${AP_FLAG:-?}', not '$FLAG'. Nothing written."
    exit 1
  fi
  case ",$AP_PERCENTS," in
    *",$PCT,"*) : ;;
    *) log "Refusing --apply: $PCT% is not in the approved percents ($AP_PERCENTS). Nothing written."; exit 1 ;;
  esac
  if [ -z "$AP_BY" ] || [ -z "$AP_RULE" ]; then
    log "Refusing --apply: approval artefact must name approved_by= and rollback_rule=. Nothing written."
    exit 1
  fi
  log "Approval artefact ok: $APPROVAL_FILE (approved_by=$AP_BY, percents=$AP_PERCENTS)."
fi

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

# Environment id (numeric) for the v2 versions endpoints.
ENV_ID="$(flagsmith api "api/v1/environments/$ENV_KEY/" --no-input 2>/dev/null | jq -r '.id // empty' 2>/dev/null)"
# Control value, read from the current feature state (typed or plain).
CONTROL_VALUE="$(flagsmith api "api/v1/environments/$ENV_KEY/featurestates/$STATE_ID/" --no-input 2>/dev/null | jq -r '(.feature_state_value | if type=="object" then .value else . end) // "old"' 2>/dev/null)"
[ -z "$CONTROL_VALUE" ] && CONTROL_VALUE="old"

if [ -n "$OLD_OPT" ]; then
  log "Explicit 'old' option found (id $OLD_OPT): sending both allocations."
  MV_ENTRIES="$(jq -n --argjson new "$NEW_OPT" --argjson old "$OLD_OPT" --argjson pct "$PCT" --argjson oldpct "$OLD_PCT" \
    '[{multivariate_feature_option: $new, percentage_allocation: $pct},
      {multivariate_feature_option: $old, percentage_allocation: $oldpct}]')"
else
  log "No explicit 'old' option: control serves the remainder ($OLD_PCT%)."
  MV_ENTRIES="$(jq -n --argjson new "$NEW_OPT" --argjson pct "$PCT" \
    '[{multivariate_feature_option: $new, percentage_allocation: $pct}]')"
fi
LEGACY_BODY="$(jq -n --argjson mv "$MV_ENTRIES" '{enabled: true, multivariate_feature_state_values: $mv}')"

log "Would run (Feature Versioning v2 flow; legacy PUT only if the versions endpoint is unavailable):"
echo "  flagsmith api api/v1/environments/${ENV_ID:-<env_id>}/features/$FEATURE_ID/versions/ -X POST --input - <<'JSON'"
echo '{}'
echo "JSON"
echo "  flagsmith api api/v1/environments/${ENV_ID:-<env_id>}/features/$FEATURE_ID/versions/<draft_uuid>/featurestates/<draft_state_id>/ -X PUT --input - <<'JSON'"
jq -n --argjson mv "$MV_ENTRIES" --arg cv "$CONTROL_VALUE" \
  '{enabled: true, feature_state_value: {type: "unicode", value: $cv}, multivariate_feature_state_values: $mv}'
echo "JSON"
echo "  flagsmith api api/v1/environments/${ENV_ID:-<env_id>}/features/$FEATURE_ID/versions/<draft_uuid>/publish/ -X POST --input - <<'JSON'"
echo '{}'
echo "JSON"

if [ "$APPLY" -eq 0 ]; then
  log "DRY-RUN — nothing written. Re-run with --apply after the plan is approved."
  exit 0
fi

RESULT_FILE="$(mktemp)"
trap 'rm -f "$RESULT_FILE"' EXIT

apply_v2() {
  # Returns 0 if the v2 flow published; 2 if the versions endpoint is
  # unavailable (caller falls back to legacy); 1 on a hard failure.
  [ -z "$ENV_ID" ] && return 2
  local draft_json draft_uuid draft_states draft_state draft_mv_id draft_old_mv_id v2_body
  draft_json="$(echo '{}' | flagsmith api "api/v1/environments/$ENV_ID/features/$FEATURE_ID/versions/" -X POST --input - --no-input 2>/dev/null)"
  draft_uuid="$(echo "$draft_json" | jq -r '.uuid // empty' 2>/dev/null)"
  [ -z "$draft_uuid" ] && return 2
  draft_states="$(flagsmith api "api/v1/environments/$ENV_ID/features/$FEATURE_ID/versions/$draft_uuid/featurestates/" --no-input 2>/dev/null)"
  draft_state="$(echo "$draft_states" | jq -r '(if type=="array" then . else .results end)[0].id // empty' 2>/dev/null)"
  draft_mv_id="$(echo "$draft_states" | jq -r --argjson opt "$NEW_OPT" '(if type=="array" then . else .results end)[0].multivariate_feature_state_values[] | select(.multivariate_feature_option==$opt) | .id' 2>/dev/null | head -1)"
  if [ -z "$draft_state" ] || [ -z "$draft_mv_id" ]; then
    log "Could not resolve v2 draft ids. Nothing published — stop and report."
    return 1
  fi
  log "Draft version $draft_uuid, state $draft_state — applying $PCT%."
  if [ -n "$OLD_OPT" ]; then
    draft_old_mv_id="$(echo "$draft_states" | jq -r --argjson opt "$OLD_OPT" '(if type=="array" then . else .results end)[0].multivariate_feature_state_values[] | select(.multivariate_feature_option==$opt) | .id' 2>/dev/null | head -1)"
    if [ -z "$draft_old_mv_id" ]; then
      log "Could not resolve the 'old' option's draft mv id. Nothing published — stop and report."
      return 1
    fi
    v2_body="$(jq -n --argjson mvid "$draft_mv_id" --argjson oldmvid "$draft_old_mv_id" --argjson opt "$NEW_OPT" --argjson oldopt "$OLD_OPT" --argjson pct "$PCT" --argjson oldpct "$OLD_PCT" --arg cv "$CONTROL_VALUE" \
      '{enabled: true, feature_state_value: {type: "unicode", value: $cv}, multivariate_feature_state_values: [{id: $mvid, multivariate_feature_option: $opt, percentage_allocation: $pct}, {id: $oldmvid, multivariate_feature_option: $oldopt, percentage_allocation: $oldpct}]}')"
  else
    v2_body="$(jq -n --argjson mvid "$draft_mv_id" --argjson opt "$NEW_OPT" --argjson pct "$PCT" --arg cv "$CONTROL_VALUE" \
      '{enabled: true, feature_state_value: {type: "unicode", value: $cv}, multivariate_feature_state_values: [{id: $mvid, multivariate_feature_option: $opt, percentage_allocation: $pct}]}')"
  fi
  if ! echo "$v2_body" | flagsmith api "api/v1/environments/$ENV_ID/features/$FEATURE_ID/versions/$draft_uuid/featurestates/$draft_state/" -X PUT --input - --no-input > "$RESULT_FILE" 2>&1; then
    log "Draft edit failed — not publishing. Error:"
    cat "$RESULT_FILE" >&2
    return 1
  fi
  if ! echo '{}' | flagsmith api "api/v1/environments/$ENV_ID/features/$FEATURE_ID/versions/$draft_uuid/publish/" -X POST --input - --no-input > "$RESULT_FILE" 2>&1; then
    log "Publish failed. Error:"
    cat "$RESULT_FILE" >&2
    return 1
  fi
  cat "$RESULT_FILE"
  return 0
}

apply_legacy() {
  if ! echo "$LEGACY_BODY" | flagsmith api "api/v1/environments/$ENV_KEY/featurestates/$STATE_ID/" -X PUT --input - --no-input > "$RESULT_FILE" 2>&1; then
    log "Legacy feature-state PUT failed. Error:"
    cat "$RESULT_FILE" >&2
    return 1
  fi
  if grep -q "v2 feature versioning" "$RESULT_FILE"; then
    log "This environment uses Feature Versioning v2 but the versions flow was unavailable — stop and report. Nothing applied."
    cat "$RESULT_FILE" >&2
    return 1
  fi
  cat "$RESULT_FILE"
  return 0
}

apply_v2; V2_RC=$?
if [ "$V2_RC" -eq 2 ]; then
  log "Versions endpoint unavailable (non-v2 environment) — using the legacy feature-state PUT."
  apply_legacy || exit 1
elif [ "$V2_RC" -ne 0 ]; then
  exit 1
fi
BYTES="$(wc -c < "$RESULT_FILE" | tr -d ' ')"
log "Apply result bytes: $BYTES (record this in the demo log)"

# Verify by narrow read-back, and ASSERT the percentage matches.
log "Verifying with a narrow read:"
VERIFY_JSON="$(flagsmith api "api/v1/environments/$ENV_KEY/featurestates/?feature=$FEATURE_ID" --no-input 2>/dev/null)"
VERIFY_NARROW="$(echo "$VERIFY_JSON" | jq -c '(if type=="array" then . else .results end)[0] | {enabled: .enabled, weights: [.multivariate_feature_state_values[] | {option: .multivariate_feature_option, pct: .percentage_allocation}]}' 2>/dev/null)"
echo "$VERIFY_NARROW"
GOT_PCT="$(echo "$VERIFY_JSON" | jq -r --argjson opt "$NEW_OPT" '(if type=="array" then . else .results end)[0].multivariate_feature_state_values[] | select(.multivariate_feature_option==$opt) | .percentage_allocation' 2>/dev/null | head -1)"
if [ -z "$GOT_PCT" ] || ! echo "$GOT_PCT" | jq -e --argjson want "$PCT" '. == $want' >/dev/null 2>&1; then
  log "VERIFY FAILED: read-back shows new variant at ${GOT_PCT:-<unparseable>}%, expected $PCT%. The step did NOT apply — stop and report it."
  exit 1
fi
log "Verified: new variant at $PCT% (read-back matches)."
