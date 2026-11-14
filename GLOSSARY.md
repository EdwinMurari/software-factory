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
A ticket with status `ready-for-agent` whose blocking tickets are all done or merged into the integration branch. Only ready tickets are built.

**Run**:
One invocation of the factory over one ticket set. A later run resumes the same ticket set; evidence belongs to the ticket set, not the run.
_Avoid_: Job, instance, pipeline

**Stage**:
Where a ticket or the ticket set is in its path. A ticket's stages are build, review and merge. The set merges `main` into the integration branch, then runs lenses, fixes any findings, verifies and lands.
_Avoid_: Step, phase

**Review loop**:
One `code-review` loop per ticket. The worker reviews the ticket branch against the integration branch and uses the ticket file as the spec. A fresh worker fixes the findings. The loop ends when the review is clean or reaches the round limit.

**Lens**:
A read-only review of the full ticket set diff from `main` using one skill.

**Lens round**:
All five lenses review the same integration commit in parallel. If they find defects, one fixer commits the changes and all five lenses run again. The set can proceed to verification after a clean round.

**Worker**:
The model role that builds, reviews and fixes tickets and verifies the set.

**Judge**:
The model role that resolves merge conflicts and rules on set findings.

**Ruling**:
The judge's record of which findings from a lens round need a fix. It gives a reason for each finding it leaves out. The landing commit saves the rulings with the ticket set.

**Integration branch**:
The one branch, `integration/<feature>`, that collects the tickets of a run. Each ticket branch starts from it, and each finished ticket merges into it after the fast check passes. A dependent ticket starts after its blocker merges, so it contains the blocker's commits. A rerun reuses the branch.
_Avoid_: Staging branch, release branch

**Landing**:
Bringing the whole integration branch onto local `main`, after every ticket has merged: merge `main` in, pass the lenses, verify, fast-forward `main`, then mark all merged tickets done and save the rulings in one commit. If `main` moves after verification, the factory merges it, runs the lenses, and verifies again. Nothing lands when a ticket fails. Only one set lands at a time.
_Avoid_: Delivery, integration, merge

**Verification**:
Proof of the ticket set's behaviour on the integration branch, on a real running instance, through the project's verify skill. Every project has one.
_Avoid_: Acceptance check
