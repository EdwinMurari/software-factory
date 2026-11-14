# 05: Prove the reviewed set and re-review any proof changes

**What to build:** Add `interrogate` to final proof and land the set only when its reviewed and proven candidate contains current `main`. Send any proof changes through the lenses again.

**Blocked by:** 04

**Status:** ready-for-agent

- [ ] A worker runs the full suite on the clean integration candidate and proves the set with the project's existing verify skill.
- [ ] The judge runs `interrogate` against the integration diff from `main` with the spec and tickets as intent. The judge starts two worker seats in one foreground command and waits for them. The seats use the configured worker role and the same access as other agents. The prompt overrides the pstack model rules for these seats.
- [ ] Kept findings go straight to the fixer. Evidence lists dropped findings with their reasons. A code change during proof sends the set back through all five lenses before another proof.
- [ ] When `main` advances, the factory brings it into the integration branch before proof. If it advances again before landing, the factory refreshes and repeats proof. A refresh that changes the reviewed diff also repeats lens review.
- [ ] The repository lock guards the final commit check and fast-forward. A failed proof prevents landing.
- [ ] The factory command proves the proof loop, evidence, and changes to `main` before landing in a throwaway repo with fake agents. The factory's verify skill exercises this slice.
