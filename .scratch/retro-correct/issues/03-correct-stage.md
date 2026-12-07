# 03: Correct stage, its review and the full report

**What to build:** After `retro`, an agent runs the `correct` skill on the in-repo issues and commits one fix for each class. The factory checks its outcomes against Git and completes `factory/improvements.json`. The existing lens check and final proof review the `correct` commits, with the report as their intent, and they land with the set. See "`correct` stage", "Report" and "Place in the set flow" in [the spec](../spec.md).

**Blocked by:** 02

**Status:** done

- [ ] The `correct` stage runs after `retro` in a fresh session, and shows in `factory status` and the timeline
- [ ] The prompt only names the `correct` skill, `issues.json`, the in-repo limit, the no-exception rule, the output file and "Ask no question"
- [ ] When `retro` found no issues, the factory skips `correct` and marks it passed
- [ ] The factory checks `outcomes.json`: each issue in exactly one fix or not-applied entry, known levels, one-line summaries, and each fix commit in the range that `correct` made. A failed rule fails the stage with the rule
- [ ] The factory writes the full `factory/improvements.json` atomically
- [ ] The lens round after `correct` names the report as the intent of the `correct` commits
- [ ] When `correct` commits, the lens check and the final proof run again before the landing; when it makes no commit, the set lands at once
- [ ] The `correct` commits land with the set
- [ ] The stage runs once per set, as `retro` does
- [ ] The preflight stops the run if the builder's CLI lacks `correct`
- [ ] The factory's test file proves: one fix that lands and is named in the report, an out-of-repo issue under `not_applied`, a broken outcomes file, a failed stage and a retry that passes
- [ ] The README and the glossary describe the stage
