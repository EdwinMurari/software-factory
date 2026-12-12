# Software Factory

The factory builds an approved ticket set without the user. Upstream skills make the spec and tickets with the user; the factory only orchestrates agents through them.

## Language

**Ticket set**:
The approved brief, its receipt, the spec and its tickets for one feature, as `to-tickets` wrote them. The factory's unit of input.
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
Where a ticket or the ticket set is in its path. A ticket's stages are build and merge. The set merges `main` into the integration branch, then runs lenses, fixes any findings, runs the final proof, runs retro and correct once, and lands.
_Avoid_: Step, phase

**Lens**:
A read-only review of the full ticket set diff from `main`, using one skill. There are five: `code-review`, `thermo-nuclear-review`, `thermo-nuclear-code-quality-review`, `performance-optimization` and `principle-test-behavior-not-implementation`.

**Lens round**:
All five lenses review the same integration commit in parallel. If a lens reports a required finding, the set's builder session commits the fixes, and the lenses with a required finding check their findings and the fix. Only the first round reviews the whole change. The set proceeds to final proof when a round has no required finding.

**Builder**:
One Poteto session per set. It builds ready tickets in order, fixes findings, resolves conflicts, proves the change and applies local corrections. Independent reviewers start fresh.

**Judge**:
The model role that runs the interrogate parent. A builder session resolves merge conflicts.

**Integration branch**:
The one branch, `integration/<feature>`, that collects the tickets of a run. Each ticket branch starts from it, and each finished ticket merges into it after the fast check passes. A dependent ticket starts after its blocker merges, so it contains the blocker's commits. A rerun reuses the branch.
_Avoid_: Staging branch, release branch

**Landing**:
Bringing the whole integration branch onto local `main` after the lenses and final proof pass. One commit marks the tickets done and adds the interrogate reports. If `main` moves after proof, the factory merges it and repeats the lenses and proof. Nothing lands when a ticket fails. Only one set lands at a time. After a landing, the factory removes the landed tickets' worktrees and merged branches. It keeps a worktree with uncommitted changes and names it. A failed or blocked set keeps all its worktrees.
_Avoid_: Delivery, integration, merge

**Final proof**:
The builder measures affected workloads and runs the full test suite and uses the project's verify skill. The judge runs `interrogate` with two worker seats. Kept findings go straight to the set's builder session. If the builder commits a change, the lenses review the diff of that change before the set can land.

**Verification**:
Proof of the ticket set's behaviour on the integration branch, on a real running instance, through the project's verify skill. Every project has one.
_Avoid_: Acceptance check

**Retro**:
The set stage after the final proof first passes. An independent reviewer uses `retro` to assess the run, check verification coverage and identify each issue’s owner.

**Correct**:
The set stage after retro. The same builder session uses the `correct` skill to address local issues and maintain verification coverage, with one commit for each class. Its commits go through the lenses and the final proof before the set lands.

**Improvement report**:
`factory/improvements.json`: the retro issues, the fixes by correct with their commits, and the issues not applied. The factory checks it, and the run viewer shows it.
