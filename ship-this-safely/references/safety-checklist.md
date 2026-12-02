# Safety checklist — run before every apply

- [ ] Plan written down: flag, variants, percentages, segment, rollback rule, watch period.
- [ ] Plan approved by the user (typed yes / explicit "go"). Approval recorded in the demo log AND in the `.rollout-approval` artefact (flag=, percents= incl. 0 for rollback, approved_by=, date=, rollback_rule=) — `rollout.sh --apply` refuses without it.
- [ ] Rollback rule is concrete (a number and a time window), not "if it looks bad".
- [ ] Dry-run done first: `scripts/rollout.sh <flag> <pct>` with no `--apply`.
- [ ] `flagsmith --version` reports v2 or later; `flagsmith auth status` passes.
- [ ] Environment key is the one in the plan (not production when the plan says staging).
- [ ] No API key printed, pasted, or committed anywhere.
- [ ] After apply: the script's asserted read-back matched (exit 0, "Verified: new variant at <pct>%"). A non-zero exit means the step did not apply — stop and report.
- [ ] Watch period observed before the next step. Rollback trigger checked, not assumed.
- [ ] Every command and its output bytes recorded in `demo/demo-log.md`.
