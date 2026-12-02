#!/usr/bin/env bash
# stub-test.sh — ship-this-safely tests against a stubbed Flagsmith CLI.
# No account, no network: tests/stub/flagsmith stands in for the CLI.
# Run: bash tests/stub-test.sh   (exit 0 = all pass)
set -u

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$TESTS_DIR/.." && pwd)"
ROLLOUT="$SKILL_DIR/scripts/rollout.sh"
DEMO="$SKILL_DIR/scripts/demo-run.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/state"
cp "$TESTS_DIR/stub/flagsmith" "$WORK/bin/flagsmith"
chmod +x "$WORK/bin/flagsmith"
export PATH="$WORK/bin:$PATH"
export STUB_STATE_DIR="$WORK/state"
cd "$WORK"
printf '{"environment":"TESTENVKEY"}\n' > flagsmith.json

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "PASS: $1"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
check() { # $1 = name, $2 = condition result (0/1)
  if [ "$2" -eq 0 ]; then ok "$1"; else bad "$1"; fi
}
reset_state() { rm -f "$STUB_STATE_DIR/writes.log" "$STUB_STATE_DIR/pending"; echo 0 > "$STUB_STATE_DIR/pct"; unset STUB_V2 STUB_NO_NEW_OPT STUB_VERIFY_PCT; }
writes() { cat "$STUB_STATE_DIR/writes.log" 2>/dev/null; }
write_approval() { # $1 = percents, $2 = flag (default new-checkout)
  printf 'flag=%s\npercents=%s\napproved_by=test-suite\ndate=2026-12-02\nrollback_rule=checkout errors above 1%% for 5 minutes\n' "${2:-new-checkout}" "$1" > "$WORK/approval"
  export ROLLOUT_APPROVAL_FILE="$WORK/approval"
}

echo "== ship-this-safely stub tests =="

# 1. Dry-run writes nothing (and needs no approval file).
reset_state; rm -f "$WORK/approval"; export ROLLOUT_APPROVAL_FILE="$WORK/approval"
OUT="$(bash "$ROLLOUT" new-checkout 10 2>&1)"; RC=$?
[ $RC -eq 0 ] && echo "$OUT" | grep -q "DRY-RUN" && [ -z "$(writes)" ]; check "dry-run writes nothing" $?

# 2. Unresolvable id refuses.
reset_state; export STUB_NO_NEW_OPT=1
OUT="$(bash "$ROLLOUT" new-checkout 10 2>&1)"; RC=$?
[ $RC -ne 0 ] && echo "$OUT" | grep -q "Could not resolve" && [ -z "$(writes)" ]; check "unresolvable id refuses" $?

# 3. --apply without approval file refuses.
reset_state; rm -f "$WORK/approval"
OUT="$(bash "$ROLLOUT" new-checkout 10 --apply 2>&1)"; RC=$?
[ $RC -ne 0 ] && echo "$OUT" | grep -q "no approval artefact" && [ -z "$(writes)" ]; check "--apply without approval file refuses" $?

# 4. Approval file with wrong percent refuses.
reset_state; write_approval "50"
OUT="$(bash "$ROLLOUT" new-checkout 10 --apply 2>&1)"; RC=$?
[ $RC -ne 0 ] && echo "$OUT" | grep -q "not in the approved percents" && [ -z "$(writes)" ]; check "approval with wrong percent refuses" $?

# 4b. Approval file for a different flag refuses.
reset_state; write_approval "10,50,100,0" "other-flag"
OUT="$(bash "$ROLLOUT" new-checkout 10 --apply 2>&1)"; RC=$?
[ $RC -ne 0 ] && echo "$OUT" | grep -q "approval artefact is for flag" && [ -z "$(writes)" ]; check "approval for wrong flag refuses" $?

# 5. v2-first path publishes and verifies.
reset_state; write_approval "10,50,100,0,8,7"
OUT="$(bash "$ROLLOUT" new-checkout 10 --apply 2>&1)"; RC=$?
W="$(writes)"
[ $RC -eq 0 ] && echo "$W" | grep -q "versions-create" && echo "$W" | grep -q "draft-put pct=10" \
  && echo "$W" | grep -q "publish" && ! echo "$W" | grep -q "legacy-put" \
  && echo "$OUT" | grep -q "Verified: new variant at 10%"; check "v2-first path publishes + verifies" $?

# 6. Verify mismatch exits non-zero.
reset_state; export STUB_VERIFY_PCT=42
OUT="$(bash "$ROLLOUT" new-checkout 10 --apply 2>&1)"; RC=$?
[ $RC -ne 0 ] && echo "$OUT" | grep -q "VERIFY FAILED"; check "verify mismatch exits non-zero" $?

# 7. PCT=08 works (octal guard).
reset_state
OUT="$(bash "$ROLLOUT" new-checkout 08 --apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && echo "$OUT" | grep -q "Verified: new variant at 8%"; check "PCT=08 works" $?

# 8. PCT=007 works.
reset_state
OUT="$(bash "$ROLLOUT" new-checkout 007 --apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && echo "$OUT" | grep -q "Verified: new variant at 7%"; check "PCT=007 works" $?

# 9. Legacy fallback when the versions endpoint is unavailable.
reset_state; export STUB_V2=0
OUT="$(bash "$ROLLOUT" new-checkout 10 --apply 2>&1)"; RC=$?
W="$(writes)"
[ $RC -eq 0 ] && echo "$W" | grep -q "legacy-put pct=10" && ! echo "$W" | grep -q "publish" \
  && echo "$OUT" | grep -q "Verified: new variant at 10%"; check "legacy fallback path works" $?

# 10. Bad percentages are rejected (exit 2).
reset_state
bash "$ROLLOUT" new-checkout 101 >/dev/null 2>&1; RC1=$?
bash "$ROLLOUT" new-checkout abc >/dev/null 2>&1; RC2=$?
[ $RC1 -eq 2 ] && [ $RC2 -eq 2 ]; check "bad percentages rejected (exit 2)" $?

# 11. demo-run dry-run leaves demo/ live evidence untouched.
reset_state
BEFORE="$(md5sum "$SKILL_DIR/demo/demo-transcript.txt" "$SKILL_DIR/demo/demo-outputs.txt" "$SKILL_DIR/demo/demo-log.md")"
OUT="$(bash "$DEMO" 2>&1)"; RC=$?
AFTER="$(md5sum "$SKILL_DIR/demo/demo-transcript.txt" "$SKILL_DIR/demo/demo-outputs.txt" "$SKILL_DIR/demo/demo-log.md")"
[ $RC -eq 0 ] && [ "$BEFORE" = "$AFTER" ] && [ -f "$SKILL_DIR/demo/dry-run/demo-log.md" ]; check "demo dry-run leaves live evidence untouched" $?

echo "== $PASS passed, $FAIL failed =="
[ $FAIL -eq 0 ]
