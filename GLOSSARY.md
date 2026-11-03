# Software Factory

The factory builds an approved ticket set without the user. Upstream skills make the spec and tickets with the user; the factory only orchestrates agents through them.

## Language

**Ticket set**:
The spec and its tickets for one feature, as `to-tickets` wrote them. The factory's unit of input.
_Avoid_: Plan, backlog

**Ticket**:
One vertical slice in a ticket set, with its blocking tickets and a status.
_Avoid_: Task, issue

**Ready ticket**:
A ticket with status `ready-for-agent` whose blocking tickets are all done. Only ready tickets are built.

**Run**:
One invocation of the factory over one ticket set. A later run resumes the same ticket set; evidence belongs to the ticket set, not the run.
_Avoid_: Job, instance, pipeline

**Stage**:
Where a ticket is in its path: build, review, quality, tests, verify or land.
_Avoid_: Step, phase

**Review loop**:
A fresh review of a ticket's branch, then a fresh fix of its findings, repeated until a review is clean or the round limit is reached.
_Avoid_: Repair loop

**Landing**:
Bringing one finished ticket onto local `main`: merge `main` in, verify, fast-forward, mark done. Only one ticket lands at a time.
_Avoid_: Delivery, integration, merge

**Verification**:
Proof of a ticket's behaviour on a real running instance, through the project's verify skill. Every project has one.
_Avoid_: Acceptance check
