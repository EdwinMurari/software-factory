# 05: Final proof with interrogate

**What to build:** After the lenses are clean, the final proof runs the full test command and the verify skill, and then the `interrogate` skill with the judge as the parent and two worker seats. Findings that `interrogate` keeps go directly to the fixer. A code change in the proof sends the set back to the lenses. See "Final proof" in [the spec](../spec.md).

**Blocked by:** 04

**Status:** ready-for-agent

- [ ] The proof starts a worker agent that runs the project's full test command and proves the set with the verify skill
- [ ] The proof then starts one judge agent, and its prompt gives the path of the `interrogate` skill file, the diff from `main` as the scope, and the spec and tickets as the intent
- [ ] The prompt names two seats on the worker model and gives the seat command without a sandbox
- [ ] The prompt tells the parent to start both seats in one foreground command and wait for them, and to ignore the pstack models rule file
- [ ] Findings that the parent keeps go to a fixer with no ruling
- [ ] Findings that the parent drops are kept in the evidence and listed by the status command
- [ ] When the proof changes the integration branch, the lenses run again before the set can land
- [ ] When the proof changes nothing and keeps no finding, the set lands
- [ ] The preflight fails with a clear message when the `interrogate` skill or the skill that it uses for the fan-out is not installed
- [ ] The README and glossary describe the final proof
