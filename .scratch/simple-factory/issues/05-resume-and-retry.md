# 05: Resume and retry

**What to build:** A rerun of `factory run` resumes where the last run stopped: worktrees and branches are reused and passed stages (marker holds the branch head) are skipped, while any new commit makes later stages run again. `factory retry <ticket-set> <id>...` clears named failures and the halt.

**Blocked by:** 02, 04

**Status:** ready-for-agent

- [ ] A rerun after an interruption skips passed stages and does not rebuild
- [ ] A new commit on the branch makes later stages run again
- [ ] `retry` clears the named failures and the halt, and the next run builds them
- [ ] Run state shows stopped after the run ends, and the heartbeat stops
