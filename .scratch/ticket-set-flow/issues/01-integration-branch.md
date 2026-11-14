# 01: Integration branch and one landing

**What to build:** A run makes one integration branch for the ticket set. Each ticket is built from the tip of that branch, passes the review loops of today, and is merged into the branch. The verification runs one time on the integration branch, and the whole branch lands on local `main` in one fast-forward. See "Integration branch", "Stages" and "Landing" in [the spec](../spec.md).

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] A run with two independent tickets and one dependent ticket merges all three into one integration branch and lands them on `main` in one fast-forward
- [ ] A dependent ticket starts when its blocking ticket is merged, and its worktree contains that ticket's commits
- [ ] The judge role resolves a merge conflict between two tickets, and the fast check passes on the integration branch after each merge
- [ ] The verification runs one time, on the integration branch, after all tickets are merged
- [ ] If `main` moved, the proven commit contains the current `main` before the fast-forward
- [ ] All built tickets are marked done at landing, and no ticket is marked done before landing
- [ ] When a ticket fails, nothing lands, and the tickets that it blocks do not start
- [ ] A rerun after an interruption uses the same integration branch and does not repeat merged tickets
- [ ] The retry command restarts a failed ticket and a failed set stage
- [ ] The status command shows each ticket's stage and the set's stage, and its exit codes keep their meaning
- [ ] The glossary defines the integration branch and the changed meaning of landing, and the verify skill of this repository describes how to prove this flow
