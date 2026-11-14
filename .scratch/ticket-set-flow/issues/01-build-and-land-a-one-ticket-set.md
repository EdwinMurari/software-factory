# 01: Build and land a one-ticket set

**What to build:** Run a single ready ticket from build through set landing. The factory builds and reviews the ticket in its own worktree, merges it into a reusable integration branch, and proves the resulting set before landing it on local `main`.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] The integration branch is named for the ticket set, starts at `main`, and is reused on a rerun. The ticket worktree starts at the integration tip.
- [ ] The worker builds with `tdd`. The prompt delegates test guidance to upstream skills and directs builders and fixers to run only tests they change with the project's test tools. The factory runs the fast check after each write. Prompts give Claude the path to each skill it uses.
- [ ] One `code-review` loop uses the ticket as its spec. Each fixer gets every finding in the round and the report paths from earlier rounds of that loop. A clean review permits merge. Findings remaining at round 15 fail the ticket.
- [ ] The factory runs the fast check after the merge. The ticket stays `ready-for-agent` until landing.
- [ ] The worker runs the full test command in set proof and uses the project's existing verify skill. A build, review, merge, or proof failure prevents landing.
- [ ] The proven set lands in one fast-forward to local `main` with the ticket marked done. Landing holds the repository lock and runs the fast check on `main`.
- [ ] Worker and judge roles replace the previous role settings. They default to `codex:gpt-6.1-sol:medium` and `claude:claude-opus-5-5:medium` respectively. Each has an environment override.
- [ ] The factory command proves the one-ticket path and its failure gates in a throwaway repo with fake agents. The factory's verify skill exercises this slice.
