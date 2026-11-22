# 02: Remove finished ticket worktrees after landing

**What to build:** After a ticket set lands, the factory removes the worktrees and merged branches of its tickets, so disk use does not grow with every run. A failed or blocked set keeps its worktrees for diagnosis. See "Worktree cleanup" in the spec.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] After a landing, each landed ticket's worktree is removed and its merged branch is deleted
- [ ] A failed or blocked set keeps every worktree and branch
- [ ] Cleanup never removes a worktree with uncommitted changes, and it names any it skipped
- [ ] Cleanup is safe to repeat
- [ ] `test/factory.test.sh` covers a landed set, a failed set and a repeated cleanup with fake agents
