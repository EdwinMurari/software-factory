# 04: Safe landing

**What to build:** Landing is safe under conflict and races. One ticket of a ticket set lands at a time under a per-ticket-set lock. `main` is merged into the branch first; conflicts go to the merger agent. The implementer proves the ticket with the verify skill and fixes what fails. `main` moves only by fast-forward; a lost race fails only that ticket. A failed check on `main` after landing halts the ticket set.

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] Main is merged into the ticket branch before verification
- [ ] A merge conflict goes to the merger and the merge is committed with the check passing
- [ ] A failed verify fails the ticket
- [ ] A lost fast-forward race fails only that ticket and is retryable
- [ ] A failed check on `main` halts the ticket set; no later ticket lands
- [ ] Two ticket sets in one repository take separate landing locks
