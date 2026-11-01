# 03: Many tickets in order

**What to build:** The factory works the whole ticket set: only `ready-for-agent` tickets whose blockers are done start, up to 2 at once, and a new ticket waits while free memory is under 2 GiB unless nothing runs. A failed ticket never restarts by itself and its dependents stay blocked. `factory status <ticket-set>` shows each open ticket as running, ready, blocked (by which), failed (why) or not for agent.

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] Tickets with any status other than `ready-for-agent` are never built
- [ ] Blockers order the work; dependents of a failed ticket stay blocked
- [ ] No more than 2 tickets run at once
- [ ] Any unrecorded exit marks the ticket failed
- [ ] `status` output and exit code match the ticket set's state
