# Demo video script — ship-this-safely (v2, re-rendered 2 Dec 2026)

`demo-video.mp4` — 149.5s, 1920×1080, H.264 + AAC. Narration: Kokoro TTS
(af_heart), burned captions. Frames are programmatic renders of genuine
captured output: the stub-CLI test run, a stub-backed rollout sequence
(dry-run, approval refusal, apply 10/50/100/0/100 with asserted
read-backs), the recorded live-run evidence
(`ship-this-safely/demo/demo-log.md` +
`ship-this-safely/demo/rollout-continuation.md`), the jq filter
measurement on `demo/feature-get-sample.json`, and a tiktoken recount.
No live Flagsmith account was touched for this recording.

This version replaces the first render, which narrated superseded
figures from before the champion-review fixes. The narration below is
the exact text spoken in the video, scene by scene.

## Narration

1. Ship this safely. A Flagsmith Agent Skill that rolls a feature out
   gradually, with a human approval gate, and a rollback decided before
   anything ships.
2. Shipping to one hundred percent of users at once is how small bugs
   become outages. Agents run commands well, but restraint is the hard
   part. This skill encodes the restraint.
3. The workflow has five steps. Plan. Human approval. Apply one step
   at a time. Watch, then advance or roll back. And clean up. No write
   command runs before approval.
4. Every step starts as a dry run. The script prints the exact
   commands it would run, and writes nothing. Here is the ten percent
   step for the new checkout flag.
5. Applying is mechanical, not a promise. Without a rollout approval
   file that names the flag, the approved percentages, and the rollback
   rule, the script refuses and exits with an error.
6. Weights go through Flagsmith's version two flow. Create a draft
   version. Edit the draft. Publish. Rollback is the same flow at zero
   percent.
7. With approval recorded, each step publishes, then verifies itself
   with a narrow read back. If the percentage does not match, the
   script exits non zero. This sequence runs against the stub CLI from
   the test suite.
8. The same steps ran live on the real account, in the toggle wars
   demo project. Ten percent, then fifty, one hundred, a rollback to
   zero, and one hundred again. Every step verified by reading the
   flag back.
9. Outputs stay small. The real feature get output is two hundred
   twenty eight bytes. After the narrow filter, fifty four bytes.
   Seventy six percent smaller. The verify read is fifty seven bytes.
10. The whole live demo run cost eight hundred forty three tokens. Two
    hundred eighty five for the transcript, plus five hundred fifty
    eight for the command outputs, counted with tiktoken. Count both
    files, and the number reproduces exactly.
11. A dry run needs no Flagsmith account, and finishes in under a
    minute. The recorded dry run measured two hundred thirty one
    tokens.
12. The stub test suite pins the safety behaviour. Twelve of twelve
    tests pass, including refusal without approval, and a verify
    mismatch exiting non zero.
13. Ship this safely. Gradual rollouts an agent can run, and a human
    can trust. Built by Swarnnim Agnihotri, for Toggle Wars twenty
    twenty six.

## Numbers stated (all verified against the package)

- Live run: **843 tokens = 285 (transcript) + 558 (command outputs)**,
  tiktoken `cl100k_base`; reproducible by counting both files
  (`demo/demo-transcript.txt` + `demo/demo-outputs.txt`).
- Filter: real CLI v2 `feature get --json` output **228 bytes → 54
  bytes** after `{enabled, variants: [.variants[] | {id, weight}]}`
  (**76% smaller**); verify read **57 bytes**.
- Flow: Feature Versioning **v2 draft → edit → publish**; rollback is
  the same flow at 0%.
- Safety: dry-run by default; `--apply` requires a `.rollout-approval`
  artefact matching flag + percents; verify asserts the read-back
  percentage and exits non-zero on mismatch.
- Live proof: **10% → 50% → 100% → rollback 0% → 100%**, each verified
  by read-back (flag `new-checkout`, project `toggle-wars-demo`,
  Production).
- Dry-run: **231 tokens** recorded, under a minute, no Flagsmith
  account needed.
- Stub-CLI test suite: **12/12 tests pass**.
