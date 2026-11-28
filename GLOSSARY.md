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
Where a ticket or the ticket set is in its path. A ticket's stages are build, review and merge. The set merges `main` into the integration branch, then runs lenses, fixes any findings, runs the final proof and lands.
_Avoid_: Step, phase

**Review loop**:
One loop per ticket. Each round, three ticket lenses review the same commit of the ticket branch in parallel: spec (`code-review`), quality (`thermo-nuclear-code-quality-review`) and tests (`principle-test-behavior-not-implementation`). Each diffs the ticket branch against the integration branch and uses the ticket file as the spec. If they report findings, the judge writes a ruling. One fresh worker fixes the findings on its fix list, then all three lenses run again. The first 4 rounds review the whole ticket diff, and a later round reviews only the fix of the round before it. The loop ends when a round has no findings to fix, or fails at the round limit.

**Lens**:
A read-only review of a diff using one skill. A ticket lens reviews one ticket branch against the integration branch. There are three: `code-review`, `thermo-nuclear-code-quality-review` and `principle-test-behavior-not-implementation`. A set lens reviews the full ticket set diff from `main`. There are four: `code-review`, `thermo-nuclear-review`, `thermo-nuclear-code-quality-review` and `performance-optimization`.

**Lens round**:
All four set lenses review the same integration commit in parallel. If they report findings, the judge writes a ruling. If the ruling calls for fixes, one worker commits them and all four set lenses run again. A ticket review round runs the three ticket lenses instead, with the same ruling step. In both, the first 4 rounds review the whole change and a later round reviews only the last fix. The set proceeds to final proof when a round has no findings to fix.

**Worker**:
The model role that builds, reviews, fixes, verifies the set and runs interrogate seats.

**Judge**:
The model role that resolves merge conflicts, rules on lens findings and runs the interrogate parent.

**Ruling**:
The judge's record of which findings from a lens round need a fix. It gives a reason for each finding it leaves out. The landing commit saves the set rulings with the ticket set. Ticket rulings stay in `factory/logs/`.

**Integration branch**:
The one branch, `integration/<feature>`, that collects the tickets of a run. Each ticket branch starts from it, and each finished ticket merges into it after the fast check passes. A dependent ticket starts after its blocker merges, so it contains the blocker's commits. A rerun reuses the branch.
_Avoid_: Staging branch, release branch

**Landing**:
Bringing the whole integration branch onto local `main` after the lenses and final proof pass. One commit marks the tickets done and adds the rulings and interrogate reports. If `main` moves after proof, the factory merges it and repeats the lenses and proof. Nothing lands when a ticket fails. Only one set lands at a time.
_Avoid_: Delivery, integration, merge

**Final proof**:
The worker runs the full test suite and uses the project's verify skill. The judge runs `interrogate` with two worker seats. Kept findings go straight to a fixer. If either worker commits a change, the lenses review the new commit before the set can land.

**Verification**:
Proof of the ticket set's behaviour on the integration branch, on a real running instance, through the project's verify skill. Every project has one.
_Avoid_: Acceptance check
