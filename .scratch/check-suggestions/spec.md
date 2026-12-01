# Check suggestions

**Status:** ready-for-agent

**Run order:** after the `ticket-lenses` set lands. Both sets change the factory script and its test file.

## Problem Statement

Reviewers find the same classes of problem in each run. In three runs, 148 of 209 fix items (71%) were code-quality or test-gap items. The builder fixes each one where it was found. Nothing stops the next run from making the same error, so the next run pays for the same review rounds.

The factory has one deterministic gate, the fast check of the verify skill. It does not grow from what the reviews find.

Sources for the approach:

- Lauren Tan, "All Code Is Slop (Except Mine)": change each correction into a deterministic check.
- "How we made claude.ai 3x faster in two weeks": a ratchet blocks new regressions while old ones stay on a list that can only get shorter.

## Solution

After a ticket set lands, the factory suggests permanent checks from the findings of that run. The user reviews the suggestions on one page and chooses which become permanent.

1. The set lands as it does now. Landing does not wait for the review.
2. A new last stage, `checks`, starts. A builder reads all findings of the run and the fixes that worked. It groups the findings into classes. For each class that a machine can detect, it writes a check suggestion.
3. The factory proves each suggestion. The check must fail on the commit where the finding was reported (red). It must pass on the landed commit (green).
4. The factory publishes a review page as a private Berry artefact. Each suggestion is one card with choices.
5. The user ticks the choices. The page shows one `factory checks` command.
6. The command applies the accepted checks to `main`, records the rejected classes and writes a clean-up ticket set where the user asked for one.

## User Stories

1. As the user, I want a list of check suggestions after each landed run, so that repeated findings become permanent checks.
2. As the user, I want landing to finish before the suggestions are made, so that the review does not delay the ticket set.
3. As the user, I want each suggestion to name the findings behind it and how many times they appeared, so that I can judge its value.
4. As the user, I want each suggestion to show the fix that worked, so that I can see what the rule enforces.
5. As the user, I want findings from ticket reviews, set lenses and interrogate to feed the suggestions, so that no source is lost.
6. As the user, I want findings that the judge ruled wrong to be left out, so that I do not review noise.
7. As the user, I want proof that a check fails on the commit with the finding, so that I know the check detects the problem.
8. As the user, I want proof that a check passes on the landed commit, so that an accepted check does not break `main`.
9. As the user, I want a suggestion with no red proof to be marked unproven, so that I do not accept a check that detects nothing.
10. As the user, I want the error message of each check to name the correct fix, so that a later agent fixes the cause.
11. As the user, I want a check that fails on old code to carry an allow list of the old places, so that the rule blocks new failures at once.
12. As the user, I want to see the old places and their count on the card, so that I know the clean-up cost.
13. As the user, I want to choose for each suggestion: accept and skip old code, accept and fix old code, or reject.
14. As the user, I want "fix old code" to write a ticket set, so that the clean-up gets the normal factory review.
15. As a user on a project with other contributors, I want to skip old code, so that my runs change only my work.
16. As the user, I want the review as an HTML page with a private link, so that I can read it on any of my devices.
17. As a reader with ADHD, I want the first line of the page to give the action and the time it takes, so that I can start.
18. As a reader with ADHD, I want at most five cards visible at first, with the most frequent class first, so that the page is not too long.
19. As the user, I want the page text to follow ASD-STE100 principles, so that each card is fast to read.
20. As the user, I want tick boxes that build one command, so that one action applies all my choices.
21. As the user, I want the command to run the fast check before each commit, so that a bad patch does not land.
22. As the user, I want rejected classes to be recorded in the project, so that later runs do not suggest them again.
23. As the user, I want `factory status` to show the `checks` stage and the page link, so that I can find the review.
24. As the user, I want a failure in the `checks` stage to leave the landed set as it is, so that a bad suggestion step cannot undo good work.
25. As the user, I want to retry the `checks` stage alone, so that I do not repeat the run.
26. As the user, I want a run with no suitable findings to say so and publish no page, so that I get no empty review.
27. As the user, I want a suggestion that needs an API or design change to be shown as a ticket suggestion, so that it is not forced into a lint rule.
28. As a project owner, I want the stage to work with the verify skill that the project has, so that no project needs new set-up.

## Implementation Decisions

**Stage**

- `checks` is a new set stage after landing. It runs only when the landing succeeded.
- A failed run gets no `checks` stage, because the green proof needs a landed commit.
- A failure in `checks` does not change the landed state. `factory retry <set> checks` runs the stage again.
- The stage commits only files in the ticket set folder. It makes one commit on `main` after the landing commit.

**Suggestion step**

- One builder call writes the suggestions. Its inputs are the review reports, the rulings, the interrogate reports, the commit of each report, the landed diff and the project's rejected-classes file.
- The factory records the commit that each report reviewed. If a report has no recorded commit, its findings can only give unproven suggestions.
- The builder writes one structured data file and one patch file for each suggestion. The data file is the single source for the report text, the page and the command.
- Each suggestion has: an ID, a class name, the findings behind it with their count, the fix that worked, the rule, the mechanism (lint rule, type, test, or design change), the error message, and the commit to prove red against.
- The builder writes the card text with ASD-STE100 principles and the `i-have-adhd` skill. The preflight stops the run if the builder's CLI does not have that skill.
- A patch can change lint rules, lint configuration, tests and the fast check of the verify skill. It cannot change product code.
- A suggestion with the mechanism "design change" has no patch. Its only accept choice is a ticket.

**Proof**

- The factory runs the proof, not the builder. This makes the proof deterministic.
- Red: the factory applies the patch to a temporary worktree at the finding's commit and runs the fast check. The check must fail.
- Green: the factory applies the patch to a temporary worktree at the landed commit and runs the fast check. The check must pass.
- A patch that does not apply to the finding's commit, or that is not red there, gives the state `unproven`. The card says why.
- A patch that is not green is not offered for acceptance. The builder gets one more attempt with the check output. After that the card shows the suggestion as a ticket suggestion.
- The factory removes the temporary worktrees after the proof.

**Old failures and the allow list**

- When the rule fails on old code at the landed commit, the patch includes an allow list. The list is data next to the rule. It names each old place.
- With the allow list, the check passes on the landed commit. A failure in a place that is not on the list fails the check. The red proof covers this case, because the fixed place is not on the list.
- The data file records the old places and their count for the card.

**States of a suggestion**

| State | Meaning | Choices on the card |
| --- | --- | --- |
| `ready` | Red and green proven. No old failures. | Accept, reject |
| `ready-with-old-failures` | Red and green proven with an allow list. | Accept and skip old code, accept and fix old code, reject |
| `unproven` | Green proven. Red not proven. | Accept, reject, with a warning |
| `ticket-only` | No patch, or the patch was not green. | Write a ticket, reject |

**Review page**

- The factory renders the page from the data file with one fixed template. The builder does not write HTML.
- The page is one standalone HTML file with inline CSS and JavaScript. It makes no network calls and uses no browser storage, because the artefact viewer runs it in a sandbox.
- Layout: the first line gives the number of suggestions and a time estimate. One card for each suggestion. At most five cards show at first, sorted by finding count. A control shows the rest. The last element is the command.
- The command updates when a tick box changes. The page shows it as selectable text. A copy button is an addition only, because the sandbox can block the clipboard.
- The factory publishes the page with the File Publisher helper, with the project name and the ticket set name in the title. A retry of the stage replaces the same artefact ID.
- If publishing fails, the stage ends with a warning. The page stays in the evidence folder and `factory status` gives its path.
- The ticket set also gets a plain text report with the same content, for agents and for terminals.

**`factory checks` command**

- Form: `factory checks <set> --accept <ids> --fix-old <ids> --ticket <ids> --reject <ids>`. Each option is optional. An ID can be in one option only.
- The command runs in the project's clean main checkout. It takes the same landing lock as a run.
- For each accepted ID it applies the patch with a three-way merge, runs the fast check and makes one commit. If the patch does not apply or the check fails, it undoes that patch, reports the ID and continues with the next ID.
- `--fix-old` does the same as `--accept`, and also writes a ticket set that removes the old places and the allow list entries.
- `--ticket` writes a ticket set that builds the suggestion. All tickets from one command go into one new ticket set with a spec that the factory can run.
- `--reject` adds the class to the project's rejected-classes file, with the date and the ticket set it came from. The file is committed on `main`.
- The command records the result of each ID in the ticket set, so a second call does not apply a patch twice.
- The patch and its fast check run in a temporary worktree of `main`, as for a ticket before its merge. `main` changes only by one Git fast-forward to a commit that passed, under the landing lock. So the factory needs no rollback of `main`: a failed or stopped command leaves `main` as it was. Decided on 1 December 2026. This replaces the choice of 30 November 2026 to run the check in the main checkout, because four review rounds showed that a rollback of `main` cannot be made complete.

**Limits of the protection of `main`**

- The factory guards `main` against its own failures: a patch that does not apply, a fast check that fails, and a command or stage that stops.
- The Git hooks, filters, attributes and settings of the project, and its fast check, are the project's own code. The factory trusts them, as it does at a ticket merge and at a landing. It does not guard `main` against a hook, a filter or a fast check that works against the factory.
- The fast check of a choice does not see files that Git ignores in the main checkout, or Git settings that apply only to that folder.
- The `checks` stage and the command advance `main` with one Git fast-forward and no project merge hook. A landing runs the project's hooks as before. If Git itself is killed during a fast-forward, the checkout can be part-written, as at a landing today. The next command refuses a checkout that is not clean.
- The landing keeps the method of `main`: one fast-forward, the fast check, and one commit that marks the tickets done, with the project hooks. This set adds one thing to it. The landing record names `main` before the landing, the integration commit and the last lens round, so the `checks` stage can find what landed. The commit that marks the tickets done is the one commit after the integration commit on `main` that has the tickets done and whose parent does not. Decided on 1 December 2026, after seven review rounds on a larger recovery method did not converge.
- Recovery of a stopped landing assumes that, until the retry, nobody rewrites the history of `main`, and nobody renames or edits the ticket files of the set. If the factory cannot tell whether the landing finished, it stops and says so. It does not search the history for a replayed, reordered or reformatted commit.
- A review finding that depends on a case outside these limits is an optional comment, not a required fix.

**Documents**

- The README, the usage text and the glossary describe the `checks` stage, the command and these terms: check suggestion, allow list, rejected class.

## Testing Decisions

- A good test drives the `factory` command in a throwaway repository with fake agents and checks the files, commits and status that result. It does not test internal functions.
- The seam is the existing one: the factory's test file and the `verify-software-factory` skill. No new seam.
- The fake builder writes a fixed data file and fixed patches. The throwaway project has a fast check that a patch can extend.
- Cases to prove:
  - A landed run with one finding gives one `ready` suggestion with red and green proof.
  - A patch that is not red gives `unproven`.
  - A patch that is not green gets one more builder attempt, then becomes `ticket-only`.
  - Old failures give an allow list and the state `ready-with-old-failures`.
  - A failed `checks` stage leaves the landing in place, and a retry passes.
  - A run with no suitable findings publishes no page.
  - The page contains each card, the five-card limit and the command text for a set of choices.
  - `factory checks` applies, commits, skips a failing patch, writes the ticket set and records rejections.
  - A later run gives the rejected classes to the builder.
- The publish helper is replaced by a fake in the tests. One real publish is part of the proof on Berry.

## Out of Scope

- Checks added during a run. The user rejected this on 20 November 2026.
- Performance baselines, load tests and user-journey tests. A separate session covers these.
- Hooks inside agent sessions.
- Suggestions from failed runs.
- Direct changes to old product code by a patch.
- Automatic acceptance of any suggestion.
- Changes to how a set lands, and recovery of a landing after someone rewrites `main` or the ticket files. See "Limits of the protection of `main`".
- Protection of `main` against the project's own Git hooks, filters and fast check. See "Limits of the protection of `main`".
