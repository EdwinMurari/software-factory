# 02: Four lenses on the ticket set

**What to build:** The set stage runs four lenses on the full diff. The test lens is removed from the set stage, because each ticket now passes it before the merge. See "Proposed change" in [the spec](../spec.md).

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] A set lens round starts four reviewers: `code-review`, `thermo-nuclear-review`, `thermo-nuclear-code-quality-review` and `performance-optimization`
- [ ] No set lens round starts `principle-test-behavior-not-implementation`
- [ ] The set lens prompts, the ruling, the fix, the proof and the landing do not change
- [ ] The preflight still stops the run when one of the five skills is missing for the CLI of the role that runs it
- [ ] A set that stopped in the lens stage under the old factory resumes with four lenses, and its round number continues
- [ ] The factory's test file proves the four set lenses and the resume case in a throwaway repo with fake agents
- [ ] The README and the glossary entries "Lens" and "Lens round" name four set lenses and three ticket lenses
