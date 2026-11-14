# 03: Review the integrated set with five lenses

**What to build:** Review the full integration diff from `main` once all started tickets have merged. A clean round permits set proof. A round with findings stops before proof until rulings and fixes are available.

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] Install `performance-optimization` for the performance lens. Preflight names any missing lens skill and fails before starting the run.
- [ ] Five fresh, read-only worker agents review the same commit in parallel. The lenses use `code-review`, `thermo-nuclear-review`, `thermo-nuclear-code-quality-review`, `performance-optimization` and `principle-test-behavior-not-implementation`.
- [ ] Review inputs give the set spec, tickets and full integration diff. Findings cover changed code or missing required behaviour. The test lens reports each tautological test.
- [ ] Each lens numbers its findings and ends with the required verdict line. A lens that changes the worktree or HEAD fails the stage. Proof starts only after a clean round on one commit.
- [ ] The factory command proves lens preflight, parallel execution, shared commit identity and the proof gate in a throwaway repo with fake agents. The factory's verify skill exercises this slice.
