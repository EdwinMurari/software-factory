# 02: Build two ready tickets and merge them in order

**What to build:** Let two ready tickets build concurrently and merge each clean ticket into the integration branch. Dependent tickets build on their merged blockers. The set lands as a unit once its tickets and set stages pass.

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] Up to two tickets can build concurrently. A ticket starts only when it is `ready-for-agent` and each blocker is merged into this run's integration branch or is already done.
- [ ] Each new ticket worktree starts at the integration tip. A dependent ticket can start after its blocker merges, before either ticket is marked done.
- [ ] A lock serializes merges into the integration branch. The judge resolves a merge conflict, and each merge must pass the integration branch's fast check.
- [ ] If a ticket fails, no part of the set lands on `main`. A successful run marks every built ticket done at set landing.
- [ ] The factory command proves concurrent builds, dependent starts, serialized merges, judge conflict resolution and failure behaviour in a throwaway repo with fake agents. The factory's verify skill exercises this slice.
