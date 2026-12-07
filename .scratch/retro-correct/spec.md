# Retro and correct

**Status:** done

Replaces the `check-suggestions` ticket set. That set had its own prompt, proof and review page. This set uses two upstream skills: `retro` (mattpocock/skills) and `correct` (cursor/plugins pstack).

## Problem Statement

Reviewers find the same classes of problem in each run. In three runs, 148 of 209 fix items (71%) were code-quality or test-gap items. The builder fixes each one where it was found. Nothing stops the next run from making the same error, so the next run pays for the same review rounds.

## Solution

After the final proof passes and before the set lands, the factory runs two new set stages:

1. **`retro`**: a read-only agent uses the `retro` skill on the run. It lists the issues it found.
2. **`correct`**: an agent uses the `correct` skill on those issues. It fixes each in-repo issue at the highest level that works (architecture, types, lint, test, docs), with one commit for each class.

The commits of `correct` then go through the existing lens check and a new final proof, and land with the set. The factory writes one short report. The run viewer shows it: the issues that retro found, the fixes that correct made, and the issues that were not applied.

## User Stories

1. As the user, I want each run to look back at its own mistakes, so that the next run does not repeat them.
1a. As the user, I want retro to read every Claude and Codex session of the set (builders, reviewers, fixers, the judge and the interrogate seats), so that no finding, implementation or fix is missed.
2. As the user, I want the run to fix the repeated mistakes itself, so that I do not have to start a session for it.
3. As the user, I want every change by `correct` reviewed and proven before it lands, so that it cannot break `main`.
4. As the user, I want the fixes to land with the set, so that there is one landing and no second path to `main`.
5. As the user, I want issues outside the project repo (my global `AGENTS.md`, a skill, the factory) listed as "not applied", so that I can act on them.
6. As the user, I want a short report in the viewer, so that I can see in a few seconds what was found and what was fixed.
7. As the user, I want each fix to name its commit, so that I can read the change.
8. As the user, I want the agent instructions to come from the upstream skills, so that the factory keeps no prompt of its own for this.
9. As the user, I want `retro` and `correct` to run once per set, so that a later proof or a restart does not run them again.
10. As the user, I want a failed `retro` or `correct` to fail the set stage with a reason, so that `factory retry <set> set` can run it again.

## Implementation Decisions

**Place in the set flow**

- `retro` and `correct` run after the final proof first passes and before the landing. Then every session of the run exists, including the proof, the judge and the interrogate seats. They are set stages and show in `factory status` and the timeline. Decided on 7 December 2026.
- They run once per set. A marker records that each one passed. Unlike the other markers, it stays valid when the integration branch moves, so a later lens fix, proof fix or merge of `main` does not run them again.
- A failure in either stage fails the set at that stage. `factory retry <set> set` runs the failed stage again.
- When `correct` commits, the existing loop applies: the lenses review the diff since the commit they passed, then the final proof (verify and interrogate) runs again, then the set lands. This costs one more proof cycle in a run where `correct` commits. When `correct` makes no commit, the set lands at once. In that lens round, the task names the report as the intent of the `correct` commits. Without this, the spec lens would report them as out of scope.

**`retro` stage**

- One read-only agent in the set worktree, with the `BUILDER` role. A fresh session.
- The sessions to review are all Claude and Codex sessions of the ticket set: every build, merge-conflict, lens, fix, proof, judge and interrogate seat session, of every run of the set.
- Rule: every session of the set can be found from `logs/`. Today most can. Each agent's `.log` is its full transcript: `stream-json` for Claude (including its subagents, by `parent_tool_use_id`), the `codex exec` output for Codex. Each `.md` is its final message. The folder names give the ticket, stage and round.
- Checked on Berry on 7 December 2026, three gaps break the rule. This set closes them:
  - **Overwritten logs.** Some agent logs have a fixed name and are truncated by the next attempt: `<id>-build` on a retry, `<id>-merge` at each merge and `set-proof` at each proof attempt. Lens and fix rounds are safe, because each round has its own folder. Change: every agent call writes new log files and never truncates an earlier one. For example, add an attempt number when the name exists.
  - **Codex subagents.** A skill such as `code-review` makes Codex start child sessions. Their work is not in the parent's `.log`. Each child is a rollout file in `~/.codex/sessions` whose first line names the parent in `source.subagent.thread_spawn.parent_thread_id`. Change: after each Codex agent call, the factory writes `<log>.sessions`. It lists the rollout path of the session and of each descendant session, found by that parent link. It holds paths, not copies, so the transcripts do not sync through `.scratch`.
  - **Interrogate seats.** Today the judge puts each seat's prompt, log and report under `$WORK/seats`, and the factory deletes that folder after each proof. Change: the judge prompt puts only the seat worktrees under `$WORK/seats`. Each seat's prompt, full log and report go under `logs/set-proof/<n>/seats/`. A Codex seat redirects its output to its log, and the factory writes its `.sessions` file there too.
- The prompt says: read the `retro` skill and follow it. The sessions to review are the agent logs in the set's factory folder (`logs/`, including the seat logs) and the rollouts that the `.sessions` files list. The other evidence in that folder is the timeline, the lens reports with their findings, the fix replies and the interrogate reports. Ask no question.
- The agent writes the issues to `logs/set-retro/issues.json` in the evidence folder. It changes no file in the worktree. This is the same rule as for a reviewer.

**`correct` stage**

- One agent in the set worktree, with the `BUILDER` role. A fresh session, because `correct` needs a view of the whole repo, not the context of the set's fixes.
- The prompt says: read the `correct` skill and follow it. The mistake classes are the issues in `issues.json`. Act only on issues that are in this repo. Ask no question.
- `correct` asks for a human's approval for an exception. No human is present, so the agent adds no exception. It lists that issue as not applied, with the reason.
- The agent writes its outcomes to `logs/set-correct/outcomes.json`. Each issue gets one fix or one not-applied reason.
- If `retro` found no issues, the factory skips `correct` and marks it passed.

**Report: `factory/improvements.json`**

The factory builds this file from `issues.json`, `outcomes.json` and Git. This file is the contract with the viewer.

```json
{
  "issues": [
    { "id": "R1", "category": "Automated checks", "summary": "Tests use sleep to wait for the server" }
  ],
  "fixes": [
    { "issues": ["R1"], "level": "lint", "summary": "Lint rule bans sleep in tests; error names waitForServer", "commit": "3f2a91c0..." }
  ],
  "not_applied": [
    { "issues": ["R2"], "reason": "In the global AGENTS.md, outside this repo" }
  ]
}
```

- `category` is one of the `retro` categories: Navigation, Automated checks, Coding standards, Global AGENTS.md, Tool economy, No-ops, Information access.
- `level` is one of the `correct` levels: architecture, types, lint, test, docs.
- Each summary and reason is one line of at most 120 characters.
- Each issue ID is in exactly one fix or one not-applied entry.
- Each fix commit is a commit that `correct` made: it is in the range from the head before `correct` to the head after it.
- The factory checks these rules with `jq` and Git. If a rule fails, the stage fails with the rule and the file path.
- The factory writes the file atomically: once after `retro` (issues only, empty lists for the rest) and once after `correct`.
- The full replies of `retro` and `correct` stay in `logs/` for detail.

**Preflight**

- The preflight stops the run if the builder's CLI does not have `retro`, `correct` or `writing-for-agents` (which `retro` uses).

**Documents**

- The README, the usage text, the header comment of the script and the glossary describe the two stages and the report.

**Viewer (separate ticket set in `apps/factory-run-viewer`)**

- The viewer reads `factory/improvements.json` with its safe-read limits and watches it for live updates.
- On the set view it shows one short panel: "Retro found N issues", one line each with the category; "Correct fixed M", one line each with the level and the short commit; "Not applied K", one line each with the reason.
- No file: no panel. Empty issue list: "Retro found no issues." A file that does not parse or breaks the contract: one line, "Report unreadable", and the path.

## Testing Decisions

- A good test drives the `factory` command in a throwaway repo with fake agents and checks the files, commits, status and report that result. It does not test internal functions.
- The seam is the existing one: `test/factory.test.sh` and the `verify-software-factory` skill.
- Cases to prove:
  - After a proof, each seat's prompt, log and report are in `logs/set-proof/<n>/seats/`, and the seat worktrees are removed.
  - A retried build and a second proof attempt keep the logs of the first attempt.
  - A fake Codex agent with a fake child rollout gets a `.sessions` file that lists both rollout paths, and no rollout of another session.
  - A run with one issue: `retro` writes it, `correct` commits a fix, the lenses check the fix commit, the set lands with it, and the report names the commit.
  - An out-of-repo issue appears under `not_applied`.
  - `retro` with no issues: `correct` is skipped and the report has empty lists.
  - A report that breaks a rule (an unknown issue ID, a commit outside the range, a missing outcome) fails the stage.
  - A restart after `correct` passed does not run `retro` or `correct` again.
  - A failed `correct` and a `factory retry <set> set` that passes.
- One real run on Berry proves the stages with the real skills.

## Out of Scope

- Any prompt for finding mistake classes beyond naming the skill, the evidence and the output file.
- A review page, a command to accept suggestions, and a rejected-classes file.
- Changes outside the project repo. They are listed only.
- Running `retro` or `correct` after landing or on a failed run.
