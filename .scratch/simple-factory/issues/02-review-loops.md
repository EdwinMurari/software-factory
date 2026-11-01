# 02: Review loops

**What to build:** Between build and landing, each ticket passes a `code-review` loop against `main` and then a `thermo-nuclear-code-quality-review` loop. Each round runs every reviewer fresh and read-only; a fresh implementer fixes all findings; the loop stops at 5 rounds.

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] Both loops run in order and pass after a fix
- [ ] A reviewer that changes HEAD or the worktree fails the ticket
- [ ] A missing `VERDICT: CLEAN` / `VERDICT: FINDINGS` line fails the ticket
- [ ] Findings remaining after 5 rounds fail the ticket
- [ ] With several reviewers, a round is clean only when all are clean, and the fixer gets every reviewer's findings
- [ ] The stage snapshot and timeline show the current loop and round
