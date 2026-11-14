# 03: Lens rounds on the ticket set

**What to build:** When all tickets are merged, five lenses review the full diff of the integration branch from `main`, in parallel and on the same commit. One fixer gets all findings. The round repeats until all lenses are clean on the same commit. Only then does the verification run. See "Lenses" in [the spec](../spec.md).

**Blocked by:** 02

**Status:** ready-for-agent

- [ ] After the last merge, five reviewers start in parallel, one for each lens in the spec table, and each prompt names its skill
- [ ] Each lens prompt names the diff from `main`, the spec and the tickets, and limits the report to code that the diff adds or changes and to required behaviour that the diff does not deliver
- [ ] The test lens prompt names `principle-test-behavior-not-implementation` and tells the reviewer to report each tautological test
- [ ] Each lens numbers its findings and ends with the verdict line; a missing verdict line or a changed worktree fails the stage
- [ ] One fixer gets the findings of all lenses and the paths of the earlier rounds, and commits
- [ ] After a fix, all five lenses run again; the stage passes only when all are clean on the same commit
- [ ] The round limit of 15 fails the set stage, and nothing lands
- [ ] The preflight fails with a clear message when a lens skill is not installed
- [ ] The status command and the timeline show the set stage and its round
- [ ] The README and glossary define a lens and describe the round
