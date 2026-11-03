# Simple software factory

**Status:** ready-for-agent

## Problem Statement

The current software factory is too complex to trust or maintain. It is a large TypeScript runner with its own preflight, planning, delivery, merge and cleanup rules. Its skill repeats agent instructions that upstream skills already own. Every extra rule is another way for a run to fail and another thing to keep in step with the upstream skills.

The stock-analyst orchestrator showed a simpler way that worked: a short script that takes a ticket set from `to-tickets`, builds each ready ticket in its own worktree, runs fresh review loops, verifies on a real instance, and lands tickets on local `main` one at a time. But it is tied to one project and one ticket set, and the run viewer cannot show it.

The user wants that simple orchestrator as the software factory for every project, and wants to see each ticket set's dependency graph and each ticket's current stage in the viewer.

## Solution

The user designs work in a normal session: brainstorm, `grill-with-docs`, `to-spec`, then `to-tickets`. Once the tickets and their order are agreed, the software-factory skill starts the factory on that ticket set, detached on Berry. From then on the factory runs with no user input.

The factory is one script, rewritten from the stock-analyst orchestrator and made general. For each ready ticket it does build, review, quality, tests, verify and land. Upstream skills own every agent instruction. The factory only chooses which skill an agent uses, in which worktree, and what counts as done.

The run viewer reads ticket sets straight from each project, where the Matt Pocock skills keep them. It draws the tickets as a dependency graph and shows each ticket's state and stage, live.

## User Stories

### Starting and following work

1. As the user, I want the factory to start only after I have agreed the tickets and their order, so that no agent builds work I have not approved.
2. As the user, I want the factory to take a ticket set exactly as `to-tickets` wrote it, so that I never convert or re-enter tickets.
3. As the user, I want to start the factory with one command naming the ticket set folder, so that starting is trivial.
4. As the user, I want the skill to start the factory detached on Berry, so that it survives my session and an SSH drop.
5. As the user, I want a status command for a ticket set, so that I can see from a terminal what is running, ready, blocked, failed or done.
6. As the user, I want a retry command for named tickets, so that I can restart a failed ticket after I fix its cause.
7. As the user, I want a rerun to resume where the last run stopped, so that an interruption never costs finished work.
8. As the user, I want to run the factory on two ticket sets at once, so that unrelated features progress in parallel.
9. As the user, I want the factory to refuse to start when it is not on Berry, not in the main checkout, or main has uncommitted changes, so that it never builds from a wrong base.
10. As the user, I want the factory to refuse to start when the project has no verify skill, so that no ticket lands unverified.
11. As the user, I want the refusal to tell me to set up verification first, so that I know the fix.

### Choosing tickets

12. As the user, I want only tickets with status `ready-for-agent` to be built, so that tickets with any other status are left for me.
13. As the user, I want a ticket to start only when every ticket it is blocked by is done, so that work follows the agreed order.
14. As the user, I want several ready tickets to build in parallel up to a fixed limit, so that the set finishes sooner without overloading Berry.
15. As the user, I want a new ticket to wait when Berry is low on memory, so that parallel builds do not crash the host.
16. As the user, I want a failed ticket never to restart by itself, so that a broken ticket cannot loop forever.
17. As the user, I want tickets blocked by a failed ticket to stay blocked, so that nothing builds on broken work.

### Building

18. As the user, I want each ticket built in its own worktree and branch, so that tickets never touch each other's files.
19. As the user, I want worktrees kept outside Syncthing, so that build files never sync to my Mac.
20. As the user, I want a fresh implementer agent to build each ticket in full, so that no earlier conversation leaks into the work.
21. As the user, I want the implementer to commit its work and leave the worktree clean, so that every later stage reviews exactly what was committed.
22. As the user, I want the project's fast check to pass after every writing step, so that broken code never reaches review.
23. As the user, I want a build that makes no commits to fail the ticket, so that silent no-ops are caught.

### Review loops

24. As the user, I want each ticket to pass a `code-review` loop, a `thermo-nuclear-code-quality-review` loop and then a test review loop, so that spec fit, code quality and test value are checked.
25. As the user, I want every review round to use a fresh reviewer, so that each review is independent of the code's author and of earlier rounds.
26. As the user, I want reviewers to review only and never edit, so that review and fix stay separate.
27. As the user, I want a reviewer that changes the worktree to fail the ticket, so that the rule is enforced.
28. As the user, I want each review to end with a clear clean-or-findings verdict, so that the factory decides without guessing.
29. As the user, I want a missing verdict to fail the ticket, so that an unclear review is never treated as clean.
30. As the user, I want a fresh fixer to fix every finding and commit, so that findings are acted on.
31. As the user, I want a loop to stop after a fixed number of rounds, so that a loop never runs forever.
32. As the user, I want every reviewer's findings given to the fixer when there is more than one reviewer, so that no finding is lost.
33. As the user, I want a round to be clean only when every reviewer reports clean, so that one reviewer cannot overrule another.

### Landing and verification

34. As the user, I want only one ticket of a ticket set to land at a time, so that main has one writer per ticket set.
35. As the user, I want main merged into the ticket branch before verification, so that verification proves what main will hold.
36. As the user, I want merge conflicts resolved by a merger agent that keeps both sides' behaviour, so that landing does not stop on routine conflicts.
37. As the user, I want every ticket proved on a real running instance through the project's verify skill before it lands, so that "done" means it works.
38. As the user, I want the verifying agent to fix what fails and verify again, so that small failures do not fail the ticket.
39. As the user, I want main to move only by fast-forward, so that main never gets an unverified merge.
40. As the user, I want a failed fast-forward to fail only that ticket, so that a race with another ticket set is safe and retryable.
41. As the user, I want the check to run on main after each landing, and the ticket set to halt if it fails, so that a broken main stops further landings.
42. As the user, I want a landed ticket marked `done` in its ticket file on main, so that the ticket file stays the source of truth.
43. As the user, I want a landed ticket's worktree and branch removed, so that finished work leaves nothing behind.
44. As the user, I want the factory never to push, release or deploy, so that those stay my decisions.

### Agents

45. As the user, I want three agent roles (implementer, reviewer, merger), so that each kind of work can use the model best at it.
46. As the user, I want each role set as a CLI, a model and an optional effort, so that switching between Claude and Codex is one change.
47. As the user, I want the defaults to be Sonnet 5.5 to implement, GPT 6.1 Sol at high effort to review, and Opus 5.5 to merge, so that it works well with no setup.
48. As the user, I want to add a second reviewer, such as Opus, by changing one setting, so that I can try multi-model review later.
49. As the user, I want to override any role for a single run, so that I can try a model without editing the factory.
50. As the user, I want the same agent settings for every project, so that projects never drift apart.
51. As the user, I want the factory prompts to name the upstream skill to use and hold no rules of their own, so that upstream skills stay the only source of agent instructions.

### Project setup

52. As the user, I want a project's only factory setting to be which verify skill it uses, so that adding a project is one line.
53. As the user, I want every verify skill to give a fast check, a test command and a real-instance proof procedure, so that the factory treats every project the same way.

### Seeing the work

54. As the user, I want the viewer to find ticket sets in each project where the Matt Pocock skills keep them, so that I never register or copy anything.
55. As the user, I want the viewer to list every ticket set the factory has worked on, so that I can pick one.
56. As the user, I want each ticket set shown as a dependency graph with blocked-by edges, so that I can see the order at a glance.
57. As the user, I want each ticket node to show its state (not for agent, blocked, ready, running, failed, done), so that I can see what is moving.
58. As the user, I want a running ticket to show its current stage and review round, so that I know exactly where it is.
59. As the user, I want a failed ticket to show why it failed and which log to read, so that I can fix it quickly.
60. As the user, I want the viewer to update live while the factory runs, so that I do not refresh by hand.
61. As the user, I want a timeline of each ticket's stages, so that I can see where time went.
62. As the user, I want the viewer to show when the factory has stopped or lost contact, so that I do not mistake a dead run for a slow one.
63. As the user, I want ticket titles, blockers and done state read from the ticket files, so that the viewer never disagrees with the tickets.
64. As the user, I want the viewer to stay read-only, so that looking can never change work.

### Maintenance

65. As a maintainer, I want the factory to be one short script, so that I can read all of it in one sitting.
66. As a maintainer, I want the old TypeScript runner, its references and its install removed, so that there is one implementation of the factory.
67. As a maintainer, I want the software-factory skill to be a short pointer to the flow, so that it does not repeat upstream instructions.
68. As a maintainer, I want the viewer's old run-evidence reader removed, so that the viewer has one input format.

## Implementation Decisions

### Shape

- The factory is one bash script in this repository, rewritten from the stock-analyst orchestrator. It replaces the TypeScript runner, its deploy scripts and the reference documents completely. There is no compatibility layer.
- It runs on Berry only, and uses Linux-only tools (`flock`, `/proc/meminfo`, bash 5 `wait -n`). It is installed on Berry as a `factory` command linked to the script.
- Commands: `factory run <ticket-set>`, `factory status <ticket-set>`, `factory retry <ticket-set> <id>...`. The ticket set is named by its folder, `.scratch/<feature>/` in a project's main checkout.
- The software-factory skill becomes a short pointer. Use the upstream flow (brainstorm, `grill-with-docs`, `to-spec`, `to-tickets`). After the tickets and order are agreed, start `factory run` detached in tmux on Berry, follow it with `factory status` or the viewer, and use `factory retry` after a fix. It holds no quality, testing or review rules.

### Ticket set contract (input, unchanged from `to-tickets`)

- The spec is `.scratch/<feature>/spec.md`. Tickets are `.scratch/<feature>/issues/<NN>-<slug>.md`.
- A ticket's ID is its number prefix. Its `Blocked by:` line lists ticket numbers. Its `Status:` line holds the triage label.
- A ticket is ready when its status is `ready-for-agent` and every blocker's status is `done` (or `resolved`). Any other status is never built.
- The factory changes a ticket file in one way only: it sets `Status: done` on main after the ticket lands.

### Per-ticket pipeline (as in the stock-analyst orchestrator)

- **Build:** create or reuse the ticket's branch and worktree from main. A fresh implementer implements the ticket in full and commits. Skip if the branch already has commits.
- **Review:** a review loop with the `code-review` skill against main.
- **Quality:** a review loop with the `thermo-nuclear-code-quality-review` skill.
- **Tests:** a review loop with a short inline instruction, not a skill. It reports tautological, duplicate or timing-bound tests, tests for edge cases the ticket does not ask for, and acceptance criteria with no test. The implementer prompt carries the same rule: test only the behaviour the acceptance criteria name, one test per behaviour, through the highest seam.
- **Land:** take the ticket set's landing lock. Merge main into the branch, with the merger resolving any conflicts. A fresh implementer then proves the ticket with the project's verify skill, fixing what fails. Fast-forward main, run the check on main, set `Status: done`, commit, and remove the worktree and branch.
- After every writing step (build, fix, merge, verify) the worktree must be clean and the verify skill's fast check must pass, or the ticket fails.
- A review loop runs at most 15 rounds. Each round: all reviewers run in parallel, read-only. A reviewer that changes HEAD or the worktree fails the ticket. Each reviewer must end with exactly one `VERDICT: CLEAN` or `VERDICT: FINDINGS` line. A missing verdict fails the ticket. The round is clean when every reviewer is clean. Otherwise a fresh implementer fixes all findings from all reviewers.
- A stage is passed when its marker holds the branch's current commit. A rerun skips passed stages. Any new commit makes later stages run again.
- Up to 2 tickets run at once. A new ticket waits while free memory is under 2 GiB, unless nothing is running.
- A ticket fails on any unrecorded exit, so the scheduler never restarts it. Only `retry` clears a failure.
- A failed check on main after a landing halts the ticket set. No further tickets land until `retry`.
- The landing lock is per ticket set, not per repository. Two ticket sets in one repository can land at the same time. The fast-forward-only rule makes the loser fail safely and become retryable.
- The factory never pushes, releases or deploys.

### Agents

- Three roles, set once in the factory for all projects as `cli:model[:effort]` strings:
  - implementer `claude:claude-sonnet-5-5`
  - reviewers `codex:gpt-6.1-sol:high` (a space-separated list, one entry to start)
  - merger `claude:claude-opus-5-5`
- Environment variables override each role for one run.
- One function runs an agent: given a role entry, a worktree, a log name and a prompt, it runs `claude -p` or `codex exec` with no sandbox and no approval prompts, saves the final message, and saves the full output. It is the only place that knows CLI flags.
- The implementer prompt says to use poteto mode. Prompts name the ticket file, the spec, the branch, the skill to use, the verify skill's commands, and the boundaries (commit only on this branch; never merge, push, touch main or other worktrees, or edit the Status line). They hold no other instructions.

### Project contract

- Each project has a `.factory.env` file in its root with one setting: the path of its verify skill folder.
- A verify skill folder has a `SKILL.md` (the real-instance proof procedure) and a `verify.sh` that supports `check` (the fast gate) and `test`. This matches the existing stock-analyst verify skill.
- Preflight refuses to start if the setting or the folder is missing, and says to run `create-verification-skill`.

### Evidence contract (output, read by the viewer)

- Each ticket set gets a `factory/` folder beside its `issues/`, ignored by Git. Runs append to it, so the viewer shows one entry per ticket set.
- `factory/` holds only what ticket files cannot:
  - **Run state:** whether a run is running or stopped, its start time, the halt flag, and a heartbeat the running factory updates.
  - **Ticket stage state:** one snapshot rewritten atomically on every change. For each ticket that has started: its state (running, failed), current stage, review round, failure reason and log path.
  - **Timeline:** one appended event per stage start and end, with the time, ticket, stage, round and outcome.
  - **Agent logs and stage markers.**
- Ticket titles, blockers and done state are never copied into `factory/`.
- Worktrees live at `/srv/appdata/berry/work/<project>/<feature>/<ticket>`, outside Syncthing. Files written into `.scratch/` sync to the Mac. That is acceptable for small evidence.

### Viewer (separate repository, on Berry)

- The viewer finds ticket sets by scanning Berry's projects folder for `.scratch/*/issues/` folders that have a `factory/` folder beside them. The projects folder is mounted read-only.
- For each ticket set, the viewer joins the ticket files (titles, blockers, status) with `factory/` (state, stage, round, failure, timeline, heartbeat). A ticket's state is:
  - **not for agent**: any status other than `ready-for-agent` or done.
  - **done**: its status is done.
  - **running** or **failed**: from the stage snapshot.
  - **blocked**: a blocker is not done.
  - **ready**: none of the above.
- The graph lays tickets out by dependency depth, with blocked-by edges. Each node shows title, state, stage and round. Selecting a node shows its stage timeline, failure reason and log path.
- Live updates, read-only routes, the safe-read limits and the container hardening stay as they are.
- The old run-evidence reader and its event derivation are deleted. Old run folders are left on disk, untouched.

### Retirement

- After the first ticket set lands through the new factory, remove the `berry-afk` command and its install from Berry.

## Testing Decisions

- A good test drives the deliverable only through its public surface and checks only externally visible results. It never asserts on internal functions, prompt wording or file layout beyond the evidence contract.
- **Factory seam:** tests run the real `factory run|status|retry` against a throwaway Git repository holding a real ticket set, a fake verify skill, and fake `claude` and `codex` executables first on `PATH`. The fakes act from the prompt and from environment switches: commit a change, print a verdict, change the worktree, create a conflict, or fail. Tests assert on:
  - ticket `Status:` lines
  - main's commits and fast-forwards
  - branches and worktrees that remain
  - the `factory/` run state, stage snapshot and timeline
  - `status` output and exit codes
- Factory cases to cover:
  - only `ready-for-agent` tickets build
  - blockers order the work
  - the parallel limit holds
  - a build with no commits fails
  - both review loops pass after a fix
  - the round limit fails a ticket
  - a reviewer that edits fails the ticket
  - a missing verdict fails the ticket
  - several reviewers are combined
  - a merge conflict goes to the merger
  - a failed verify fails the ticket
  - a failed check on main halts the ticket set
  - a lost fast-forward race fails only that ticket
  - a rerun resumes passed stages
  - retry clears a failure and the halt
  - preflight refuses with no verify skill
  - a landed ticket's worktree and branch are removed
- Prior art: the fake provider CLIs in the current runner's tests. They are the same idea, much smaller. Those tests are deleted with the runner.
- **Viewer seam:** extend the viewer's existing real temporary-directory HTTP tests and Playwright journeys. They use synthetic project folders that contain ticket sets with `factory/` evidence. Tests cover:
  - ticket-set discovery
  - the graph's nodes and blocked-by edges
  - each ticket state, including not for agent
  - the running stage and round
  - the failure reason and log path
  - live updates when evidence changes
  - stopped and lost-contact display
  - read-only behaviour
- Agent prompts and upstream skill behaviour are not tested here. The upstream skills own them.

## Out of Scope

- Making stages, review skills or round limits configurable per project. The factory uses the stock-analyst pipeline everywhere for now.
- Running the factory on the Mac or any host other than Berry.
- Pushing, releasing or deploying, and any merge to a remote.
- Reading tickets from a real issue tracker (GitHub, Linear). Only local `.scratch/` ticket sets are supported.
- New gating mechanisms beyond the `to-tickets` status labels.
- Migrating or displaying old `berry-afk` run evidence.
- Changing the upstream skills (`to-spec`, `to-tickets`, the review skills, the verify skills).

## Further Notes

- Two repositories change: this one (factory and skill) and the run viewer on Berry. Tickets for the viewer must be built in the viewer's repository, because a run targets one repository.
- The stock-analyst orchestrator is the reference implementation. When in doubt, behave as it does.
- Agreed terms are in `GLOSSARY.md`: ticket set, ticket, ready ticket, run, stage, review loop, landing, verification.
