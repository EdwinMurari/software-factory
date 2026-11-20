# 01: Three lenses in each ticket round

**What to build:** Each round of the ticket review loop runs three lenses in parallel on the same commit: spec, quality and tests. One fixer gets the findings of all three. The ticket merges only when all three are clean on the same commit. See "Proposed change" and "Prompts" in [the spec](../spec.md).

**Blocked by:** none

**Status:** ready-for-agent

- [ ] Each ticket round starts three reviewers in parallel, one for each ticket lens in the spec table, and each prompt names its skill
- [ ] The quality lens uses the `DESIGN_REVIEWER` role, and the other two lenses use the `REVIEWER` role
- [ ] The lens prompts and the fix prompt are the texts in the "Prompts" section of the spec, with no added instruction
- [ ] The diff of each lens is the ticket branch against the integration branch, and the ticket file is the spec source
- [ ] The round is clean only when all three lenses end with `VERDICT: CLEAN` on the same commit
- [ ] One fixer gets the report paths of all lenses that have findings in the round, and the paths of the earlier rounds of the same loop
- [ ] After a fix, all three lenses run again, also the lenses that were clean
- [ ] A non-zero exit, a missing verdict line or a changed worktree in any lens fails the ticket, after all three reviewers have ended
- [ ] The round limit of 15 fails the ticket
- [ ] The ticket loop has no judge call
- [ ] Each lens writes its own log and report, and the file names contain the ticket, the round and the skill
- [ ] A retry continues the round numbers and gives the fixer the earlier reports that have findings
- [ ] The timeline keeps the stage name `review`, with one `started` event and one result event for each round
- [ ] The factory's test file proves these cases in a throwaway repo with fake agents: all clean, one lens with findings, a failed reviewer, the round limit and a retry
- [ ] The README, the glossary entry "Review loop", the usage text and the header comment of `bin/factory` describe the three ticket lenses

## Notes

- `lens_round` already runs reviewers in parallel and collects their verdicts. Use one implementation for the ticket stage and the set stage.
- The factory run viewer reads the timeline and the log names. Check that it still shows the ticket rounds.
