# Ticket set flow

**Status:** ready-for-agent

## Problem Statement

The factory is slow. A retro on 7 ticket sets (15 tickets, 104 hours) measured where the time goes.

- Review and fix rounds take 79% of the active time. The first build takes 15%.
- Each ticket goes through three review loops in sequence. The 15 tickets needed 185 review rounds and 126 fix rounds.
- Each fixer runs the project's full test suite. In one project, one fix round takes 25 to 75 minutes.
- A fix can add behaviour that the ticket did not ask for. The next review then finds defects in that new behaviour. One ticket reached review round 13 this way.
- The quality loop changes a ticket's code, and the spec review does not check that change.
- The factory keeps its own test rules and its own test review prompt. Upstream skills are supposed to own every agent instruction.

The user wants a fast development loop and code without defects. The user also wants the factory to orchestrate only, with upstream skills and little machinery.

## Solution

The factory follows the shape of the upstream `implement-spec` skill, as a deterministic script.

1. The factory makes one **integration branch** for the run.
2. For each ready ticket, a fresh agent builds the ticket with the `tdd` skill. A `code-review` loop then runs on the ticket until the review is clean. The factory merges the ticket into the integration branch.
3. When all tickets are merged, five **lenses** review the full diff in parallel. A **ruling** sorts each finding. One fixer fixes the findings. This repeats until all lenses are clean on the same commit.
4. A **final proof** runs the full test suite, the project's verify skill and the `interrogate` skill.
5. The factory lands the integration branch on local `main` and marks the tickets done.

Every finding gets a result: it is fixed, or the ruling records why it is wrong or out of scope. The rulings land with the set. There is no severity limit.

## User Stories

### Building tickets

1. As the user, I want one integration branch for each run, so that all tickets of the run come together before review of the whole.
2. As the user, I want each ticket built in its own worktree from the tip of the integration branch, so that a ticket builds on the tickets that block it.
3. As the user, I want the builder to use the `tdd` skill, so that an upstream skill owns the build and test instructions.
4. As the user, I want the factory to give no test rules of its own to an agent, so that there is one source for each instruction.
5. As the user, I want the full test suite kept out of the build and fix rounds, so that a fix round takes minutes.
6. As the user, I want the project's fast check to pass after each writing step, so that broken code does not go to review.
7. As the user, I want a ticket to be ready when the tickets that block it are merged into the integration branch, so that work follows the agreed order.
8. As the user, I want two ready tickets to build at the same time, so that the set finishes sooner.

### Review of each ticket

9. As the user, I want a `code-review` loop on each ticket before it is merged, so that each ticket stays in the scope of its own ticket file.
10. As the user, I want that review to use the ticket as its spec, so that the reviewer does not widen the scope to the whole spec.
11. As the user, I want the fixer to get all findings of the round directly, so that no model call is added to a ticket loop.
12. As the user, I want the fixer to get the paths of the earlier rounds of the same loop, so that it can see a finding that came back and fix the cause.
13. As the user, I want the ticket loop to repeat until the review is clean, so that no finding stays open.
14. As the user, I want the quality loop and the test review loop removed from the ticket path, so that each ticket has one loop.

### Merging tickets

15. As the user, I want the factory to merge a clean ticket into the integration branch, so that later tickets build on it.
16. As the user, I want the builder model to resolve a merge conflict and run only the tests for the conflicted files, so that the run continues without me.
17. As the user, I want the fast check to pass on the integration branch after each merge, so that the branch stays sound.
18. As the user, I want only one ticket to merge at a time, so that merges do not race.

### Review of the ticket set

19. As the user, I want five lenses to review the full diff from `main` when all tickets are merged, so that the whole change is checked for scope, defects, quality, performance and test value.
20. As the user, I want the lenses to run in parallel on the same commit, so that a round costs the time of the longest lens.
21. As the user, I want each lens to be a fresh read-only agent, so that each review is independent.
22. As the user, I want each lens to report only on code that the diff adds or changes, or on behaviour that the spec requires and the diff does not deliver, so that reviews stay in scope.
23. As the user, I want the test lens to use the `principle-test-behavior-not-implementation` skill and to report each tautological test, so that tests prove behaviour.
24. As the user, I want the set to be clean only when all lenses are clean on the same commit, so that a fix for one lens is checked by the other lenses.
25. As the user, I want one fixer for all findings of a round, so that fixes do not conflict.

### Rulings

26. As the user, I want the judge model to rule on each finding of a set round, so that a finding outside the scope does not enter the branch.
27. As the user, I want "fix" to be the default ruling, so that an important finding is not lost.
28. As the user, I want a rejection to quote the code or the spec line that shows the finding is wrong, so that I can check each rejection.
29. As the user, I want a defect in changed code to be fixed or disproved, and never ruled out of scope, so that a real defect does not leave the branch unfixed.
30. As the user, I want behaviour that the spec requires and the diff does not deliver to be ruled "fix", so that missing work is done.
31. As the user, I want a finding that needs behaviour the spec does not name to be left out of the fix list with its reason, so that the branch stays in scope and I decide on it later.
32. As the user, I want a finding that was rejected and is reported again by a later round to be ruled "fix", so that a wrong rejection corrects itself.
33. As the user, I want all lenses to run again after each fix, so that a finding that a ruling skipped by mistake is reported again and then fixed.
34. As the user, I want the rulings committed with the landing, so that I can read each finding that was not fixed and why.
35. As the user, I want later reviewers to get the earlier rulings, so that they do not report a rejected finding without new evidence.

### Final proof

36. As the user, I want the full test suite to run one time, on the clean integration branch, so that the slow suite does not run in each fix round.
37. As the user, I want the project's verify skill to prove the ticket set on a real instance, so that the set works before it lands.
38. As the user, I want the `interrogate` skill to try to break the change, so that defects are proven by a run.
39. As the user, I want the interrogate seats to run on the reviewer model with the same access as other factory agents, so that they can run all tests.
40. As the user, I want a finding that `interrogate` keeps to go directly to the fixer, so that a proven defect cannot be rejected.
41. As the user, I want the findings that `interrogate` drops to be listed with their reasons, so that I can check them.
42. As the user, I want a code change in the final proof to send the set back to the lenses, so that no unreviewed code lands.

### Landing

43. As the user, I want the whole integration branch to land on local `main` in one fast-forward, so that `main` gets a complete, proven change.
44. As the user, I want the proof to run on a commit that contains the current `main`, so that the landed code is the proven code.
45. As the user, I want all built tickets marked done at landing, so that ticket files stay the source of truth.
46. As the user, I want one landing commit to mark the tickets done and add the rulings, so that the record of the run is on `main`.
47. As the user, I want nothing to land when a ticket or a set stage fails, so that `main` never gets a part of a set.

### Models

48. As the user, I want a builder role for builds, fixes, the proof and merge conflicts, with Opus at medium effort as the default, and a reviewer role for ticket reviews, four lenses and the interrogate seats, with `gpt-6.1-sol` at high effort as the default, so that each model does the work it is best at.
49. As the user, I want a design reviewer role for the code quality lens, with Opus at high effort as the default, and a judge role for rulings and the interrogate parent, with Opus at medium effort as the default, so that design judgment uses Opus.
50. As the user, I want to override each role with an environment variable, so that I can change models without an edit.

### Limits and recovery

51. As the user, I want an optional memory cap for each agent, set by the project, so that a direct test run cannot exhaust the host.
52. As the user, I want the project's verify skill to work as it does today, so that no project must change its verification.
53. As the user, I want a rerun to resume from the last passed stage, so that an interruption does not cost finished work.
54. As the user, I want the retry command to restart a failed ticket or a failed set stage, so that I can continue after I fix a cause.
55. As the user, I want the status command to show each ticket's stage and the set's stage and round, so that I can follow a run.
56. As the user, I want the existing round limit kept as a safety stop only, so that a loop that does not converge fails and waits for me.

## Implementation Decisions

### Stages

- A ticket has three stages: build, review and merge. A merged ticket is not done. It is done at landing.
- The ticket set has four stages after all tickets are merged: lenses, fix, proof and land. The ruling is a step of a lens round.
- A run builds the tickets that have status `ready-for-agent`. A ticket is ready when each blocking ticket is merged in this run or is done.
- A run lands only when every ticket that it started is merged and the set stages passed.
- The round limit of 15 stays, for the ticket loop and for the set loop.

### Integration branch

- The branch name includes the ticket set name. It is cut from `main` when the run starts, and a rerun uses it again.
- Ticket worktrees are cut from the tip of the integration branch.
- One lock orders merges into the integration branch.
- The landing rules for `main` stay: one landing at a time for a repository, fast-forward only, the fast check on `main`, and a halt when a landing fails part-way.
- If `main` moved, the factory merges `main` into the integration branch before the proof. If `main` moves after the proof, the proof runs again.

### Agent prompts

- The factory's prompt names the skill, the worktree, the diff and the spec source. It adds only the rules that the factory enforces: commit the work, stay in the worktree, and end a review with a verdict line.
- The build prompt names the `tdd` skill. The words "poteto mode", the factory's own test rules and the instruction to run the full test command are removed.
- The build and fix prompts limit the agent to the tests that it adds or changes. The fast check after each writing step stays, and the full suite runs in the final proof.
- For an agent on the Claude CLI, the prompt gives the path of the skill file, because the pstack skills cannot be called by name.

### Lenses

| Lens | Skill |
| --- | --- |
| Scope and standards | `code-review` |
| Defects and security | `thermo-nuclear-review` |
| Quality | `thermo-nuclear-code-quality-review` |
| Performance | `performance-optimization`, used as a check of the diff against its known patterns |
| Tests | `principle-test-behavior-not-implementation`, with the instruction to report each tautological test |

- Each lens ends with the verdict line, as reviews do today.
- A reviewer that changes the worktree fails the stage, as today.
- The preflight fails when a lens skill is not installed on the host.

### Ruling

- The judge gets the findings of the round, the spec, the tickets and the earlier rulings.
- The ruling is one file with a fix list and a list of the findings that are not fixed, each with its reason.
- The factory reads only the verdict line of the ruling. A clean verdict means that the round is clean.
- The fixer gets the ruling and the paths of the earlier rounds.
- The factory does not match findings to ruling entries. The safety net is the next round: all lenses run again on the full diff, and a finding that was left out and is reported again goes on the fix list.
- At landing, the factory copies the ruling files into the ticket set and commits them. The user reads them and makes tickets for what must be done later.

### Final proof

- The builder runs the project's full test command and proves the set with the verify skill, as the verify stage does today.
- The judge runs the `interrogate` skill as the parent. The scope is the diff of the integration branch from `main`. The intent is the spec and the tickets.
- The prompt names two seats on the reviewer model. It gives the seat command, without a sandbox. It tells the parent to start both seats in one foreground command and wait for them. A trial showed that a background start keeps the parent process open for 20 minutes after the report.
- Kept findings go to the fixer with no ruling. Dropped findings stay in the interrogate report, which is committed with the rulings.
- If the proof changes the branch, the set goes back to the lenses.

### Roles

- Four roles: builder, reviewer, design reviewer and judge. The list of reviewers is removed, because the lenses replace it.
- Defaults: builder `claude:claude-opus-5-5:medium`, reviewer `codex:gpt-6.1-sol:high`, design reviewer `claude:claude-opus-5-5:high`, judge `claude:claude-opus-5-5:medium`.
- A stage marker stays passed when later commits change only `.scratch/`.
- The lens round number is the serial of its folder under `logs/set-lenses/`.

### Memory cap

- The project's factory settings file can name a memory limit for agents.
- When the limit is set and the host has `systemd-run`, the factory starts each agent in a scope with that limit and no swap.
- On a host without `systemd-run`, the factory logs that there is no cap and continues.
- The verify skill contract does not change.

### Evidence

- The stage snapshot and the timeline keep their shape. The set stages use one fixed entry beside the ticket entries.
- Stage markers stay bound to a commit, so a rerun repeats only the stages that the branch has outgrown.

## Prompts

The prompts stay small. A prompt names the upstream skill and the inputs, and the skill owns the method. The factory adds a line of its own only for something that it must check, or that no skill covers. The ruling is the only prompt with rules of its own.

Words in angle brackets are filled by the factory. `<earlier>` and `<rulings>` are paths of the earlier rounds of the same loop.

**Lines that the factory adds**

- To each agent that writes: `Work only in this worktree, on branch <branch>. Commit your work and make <check> pass. Do not push, touch main or other worktrees, or edit a ticket's Status line.` This is the rule of today.
- To each build and fix: `Run only the tests that you add or change. The full test suite runs in a later stage.`
- To each review and ruling: `Change no file. End your final message with exactly one line: VERDICT: CLEAN or VERDICT: FINDINGS.` This is the rule of today.

**Prompt bodies**

| Agent | Body |
| --- | --- |
| Build | `Use the tdd skill to build the ticket <ticket>. The spec is <spec>. The agreed seams are in the spec's testing decisions. Ask no question.` |
| Ticket review | `Use the code-review skill on git diff <integration>...HEAD. The spec source is the ticket <ticket>.` |
| Ticket fix | `Fix every finding in <findings>. The ticket is <ticket> and the spec is <spec>. Earlier rounds: <earlier>. A finding that came back was not fixed at its cause: fix the cause.` |
| Set fix | `Fix every finding in the ## Fix section of <ruling>. The findings are in <reports of this round>. The tickets are in <issues folder> and the spec is <spec>. Earlier rounds: <earlier>. A finding that came back was not fixed at its cause: fix the cause.` |
| Proof fix | `Fix every finding in the Findings section of <report>. The tickets are in <issues folder> and the spec is <spec>. Earlier rounds: <earlier>. A finding that came back was not fixed at its cause: fix the cause.` |
| Merge conflict | The text of today. |
| Lens | `Use the <skill> skill to review git diff main...HEAD. Report on the code that the diff changes and on behaviour that the spec requires. The spec is <spec> and the tickets are in <tickets>. Earlier rulings: <rulings>.` |
| Test lens, added line | `Review the tests in the diff. No tautological test.` |
| Performance lens, added line | `Do not measure or optimise. Check the diff against the patterns that the skill lists.` |
| Proof | `Prove the ticket set on a real instance with the verify skill at <verify skill file>, run from this worktree. Run <test> one time, in full. If anything fails, fix it, then prove it again. The spec is <spec> and the tickets are in <tickets>. Do not deploy, release or push.` |

- For the ticket fix, `<findings>` is the review files. The set fix names the ruling and the lens reports with findings from the current round. Earlier rounds list the prior reports with findings and their rulings. The set fix and the proof fix say “The tickets are in” and give the issues folder.
- `<test>` is the project's full test command. The proof gets the line for an agent that writes, and not the line for a build or fix.

**Ruling**

```text
Rule on every finding in <findings> for the change git diff main...HEAD. The spec is <spec> and the tickets are in <tickets>. Earlier rulings: <rulings>. Read the code before you rule.
The default is to fix. Leave a finding out of the fix list only for one of these reasons, and give the reason:
- Wrong: quote the code line or the spec line that disproves it.
- Out of scope: it asks for behaviour that the spec and the tickets do not name.
A defect in changed code is always in scope. So is behaviour that the spec requires and the diff does not deliver.
A finding that an earlier ruling left out and that a reviewer reports again goes on the fix list.
Write "## Fix" with the findings to fix, then "## Not fixed" with each other finding and its reason.
VERDICT: CLEAN means that the fix list is empty.
```

**Interrogate**

```text
Read <interrogate skill file> and follow it. It uses <arena skill file>.
Scope: git diff main...HEAD. Intent: the spec <spec> and the tickets in <tickets>. Ask no question.
Reviewers: two seats. Ignore every pstack models rule file. Start both seats in one foreground command and wait for them. The command for one seat is: <seat command> -C <seat worktree> -o <seat report> - < <seat prompt>
Put each seat's worktree, prompt and report under <seat folder>. Write the output to <report>.
VERDICT: CLEAN means that you keep no finding.
Change no file in this worktree. End your final message with exactly one line: VERDICT: CLEAN or VERDICT: FINDINGS.
```

- `<seat command>` is the reviewer role's command line, as the factory builds it for other reviewer agents.
- For a Claude reviewer, tell the parent to run each command from its seat worktree and use `<seat command> < <seat prompt> > <seat log>`. The parent fills the seat placeholders for each invocation.
- `<seat folder>` is in the work folder outside the project checkout. The factory removes the seat worktrees and their attempt folder after the fix.

**Why each added line exists**

Each line that is not a pointer covers a gap that the retro or a trial showed.

| Line | Gap |
| --- | --- |
| "The agreed seams are in the spec. Ask no question." | The `tdd` skill tells the agent to confirm the seams with the user. A headless agent has no user. |
| "Run only the tests that you add or change." | A fix round with the full suite took 25 to 75 minutes. |
| "A finding that came back was not fixed at its cause." | One finding came back as a P1 in three rounds in sequence. |
| "Report on the code that the diff changes and on behaviour that the spec requires." | A trial proved a required behaviour that was missing in code outside the diff. |
| "Do not measure or optimise." | The performance skill is a workflow that starts with a measurement. |
| "Start both seats in one foreground command." | A background start kept the parent open for 20 minutes after its report. |
| "Ignore every pstack models rule file." | Without this line, the skill's default seats are Opus and Grok. |
| "End your final message with exactly one line" in interrogate | The parent otherwise ends with the skill's own output. |
| "The findings are in <reports of this round>." | The ruling does not hold the file, line and evidence. |

## Testing Decisions

- A good test runs the real factory command on a throwaway repository with fake agent executables. It asserts only on what the user sees: ticket status lines, the commits on `main`, branches and worktrees, the evidence folder, the status output and exit codes.
- The existing factory test file is the only seam and the prior art. The fake agents act on the prompt text, so a test can check which skill and which inputs a prompt names.
- Each ticket adds tests for its own behaviour at that seam. The verify skill of this repository proves each ticket on a real instance with fake agents.
- Real models are never used in tests.

## Out of Scope

- Changes to any project's verify skill.
- A cap on rounds below the existing limit, and any severity limit.
- A model as the orchestrator.
- A notification when a run fails, and a failure reason in the timeline.
- The run viewer. It can need a follow-up change to show the set stages.
- A pre-commit hook or CI job for this repository.
- A limit of one ticket set for each project.

## Further Notes

- Two trials of `interrogate` ran on `stock-analyst`, on a commit with known defects. Each wrote its report in 6 to 9 minutes and proved the same 2 of 5 known findings. The static lenses stay necessary.
- `interrogate` is not tested on `sekai-backend`. Its builds are slow, and its database tests need Docker. The first run there is the trial.
- The `performance-optimization` skill is not in the shared skill catalogue. Ticket 07 installs it.
- The expected gain is an estimate. The timeline of the first runs gives the true numbers.
