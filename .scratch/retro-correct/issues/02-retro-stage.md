# 02: Retro stage and the report

**What to build:** After the final proof first passes, a read-only agent runs the `retro` skill on the run and writes its issues. The factory checks them and writes `factory/improvements.json` with the issues and empty fix lists. See "Place in the set flow", "`retro` stage", "Report" and "Preflight" in [the spec](../spec.md).

**Blocked by:** 01

**Status:** done

- [ ] The `retro` stage runs after the final proof first passes and before the landing, and shows in `factory status` and the timeline
- [ ] The prompt only names the `retro` skill, the agent logs in the set's factory folder and the rollouts in the `.sessions` files as the sessions to review, the other evidence there, the output file and "Ask no question"
- [ ] An agent that changes HEAD or the worktree fails the stage, as for a reviewer
- [ ] The factory checks `issues.json` (unique IDs, known categories, summaries of at most 120 characters) and fails the stage with the rule if one fails
- [ ] The factory writes `factory/improvements.json` atomically, with the issues and empty `fixes` and `not_applied` lists
- [ ] The stage runs once per set: a lens fix, a proof fix, a merge of `main` or a restart after it passed does not run it again
- [ ] A failed stage and a `factory retry <set> set` that passes
- [ ] The preflight stops the run if the builder's CLI lacks `retro` or `writing-for-agents`
- [ ] The factory's test file proves these cases with fake agents
- [ ] The README, the usage text, the header comment and the glossary describe the stage and the report
