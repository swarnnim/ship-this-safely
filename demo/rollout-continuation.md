# Rollout continuation — 2 Dec 2026 (live, Production env)

## Step: new=50%
[rollout] Flag: new-checkout | step: new=50% control=50% | env: GVAEqqDZRYMzofafNQS2Fd | mode: APPLY
{"detail":"This environment uses v2 feature versioning. Use the environment feature version endpoint instead."}
[rollout] Environment uses Feature Versioning v2 — using the version flow.
[rollout] Draft version 2fe8595b-0577-4cb3-a05c-3062bac5d107, state 1919051 — applying 50%.
[rollout] Verifying with a narrow read:
      "pct": 50.0
[rollout] Done. If the new variant's pct above is not 50%, the step did NOT apply — stop and report it.

## Step: new=100%
[rollout] Flag: new-checkout | step: new=100% control=0% | env: GVAEqqDZRYMzofafNQS2Fd | mode: APPLY
{"detail":"This environment uses v2 feature versioning. Use the environment feature version endpoint instead."}
[rollout] Environment uses Feature Versioning v2 — using the version flow.
[rollout] Draft version 96933bdb-6f55-4092-b554-7dc0fa65f375, state 1919052 — applying 100%.
[rollout] Verifying with a narrow read:
      "pct": 100.0
[rollout] Done. If the new variant's pct above is not 100%, the step did NOT apply — stop and report it.

## Step: new=0%
[rollout] Flag: new-checkout | step: new=0% control=100% | env: GVAEqqDZRYMzofafNQS2Fd | mode: APPLY
{"detail":"This environment uses v2 feature versioning. Use the environment feature version endpoint instead."}
[rollout] Environment uses Feature Versioning v2 — using the version flow.
[rollout] Draft version 3fdfb9f2-c2a1-4a38-9a30-80a53887ae70, state 1919053 — applying 0%.
[rollout] Verifying with a narrow read:
      "pct": 0.0
[rollout] Done. If the new variant's pct above is not 0%, the step did NOT apply — stop and report it.

## Step: new=100%
[rollout] Flag: new-checkout | step: new=100% control=0% | env: GVAEqqDZRYMzofafNQS2Fd | mode: APPLY
{"detail":"This environment uses v2 feature versioning. Use the environment feature version endpoint instead."}
[rollout] Environment uses Feature Versioning v2 — using the version flow.
[rollout] Draft version c29b93d0-81b0-4bd2-90bc-0330d3fb991c, state 1919064 — applying 100%.
[rollout] Verifying with a narrow read:
      "pct": 100.0
[rollout] Done. If the new variant's pct above is not 100%, the step did NOT apply — stop and report it.
