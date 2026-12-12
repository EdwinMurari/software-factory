---
name: verify-software-factory
description: Check, test and prove the software factory script on Berry with a throwaway project and fake agents. Use to run the factory's tests in a TDD loop, or to prove a factory ticket's behaviour on a real run before it lands.
---

# Verify Software Factory

Run on Berry via `ssh berry` after Syncthing transfers the edits and file hashes match. Use Bash 5.1+, `flock`, `jq`, `uuidgen` and `git`. Below, `V` means `.claude/skills/verify-software-factory/verify.sh` in the checkout you work in.

## Test loop

```bash
V test    # every test/*.test.sh
V check   # bash -n on tracked scripts, shellcheck when installed, then V test
```

A test file is a bash script under `test/` named `*.test.sh` that exits non-zero on failure. It builds its own throwaway Git repository in `mktemp -d`, puts fake `claude` and `codex` executables first on `PATH`, runs the real factory command, and asserts only on what a user sees: ticket `Status:` lines, `main`'s commits, remaining branches and worktrees, the `factory/` evidence folder, `status` output and exit codes. Run `V check` before you call a ticket done.

## Prompt and approval checks

Use the CLI suite to check missing prompts, literal substitution, an altered brief before launch and at landing, missing performance evidence, repeat reports, unresolved verification drift and external-only follow-ups. Compare the linked templates in `prompts/README.md` with the files on disk. Confirm that both CLI doubles use the saved builder ID on resume. No paid agents are needed.

## Real-instance proof

A real instance is a real factory run on a throwaway project. It never uses real agents and never touches a real project.

1. `D=$(V evidence-dir <ticket>)`.
2. In `mktemp -d`, create a Git repository on `main` with: a ticket set in `.scratch/<feature>/` (a short `scope.md`, `spec.md` and `issues/NN-slug.md` tickets with `Blocked by:` and `Status:` lines, as `to-tickets` writes them); a fake verify skill whose `verify.sh check` and `test` pass; and whatever project setting the factory requires. For this disposable fixture only, use `factory approve .scratch/<feature>` to record its test scope. Commit the fixture with the receipt.
3. Write fake `claude` and `codex` scripts in another temporary folder and put it first on `PATH`. They act from the prompt on stdin: commit a change for build and fix prompts, print `VERDICT: CLEAN` or `VERDICT: FINDINGS` for review prompts, and resolve a conflict for merge prompts, emit a performance decision for proof and a verification assessment for retro. Record session IDs. Use environment switches to drive the failure the ticket is about.
4. Point the factory's work folder at a temporary folder (never the real work root, `/srv/appdata/berry/work` on Berry), then run the factory command from this worktree against the throwaway ticket set.
5. Show the ticket's behaviour: ticket files, `git log --oneline` on `main`, `git branch`, `git worktree list`, the factory's `status` output and exit code, and the evidence folder. Save the commands and their output to `$D/transcript.txt`.
6. Delete the temporary folders. Keep `$D`.

Report the evidence folder path in your final message.

For review-loop changes, run separate real instances for the set lens loop passing after fixes, a reviewer changing HEAD or the worktree, a missing verdict, findings in round five, and multiple reviewers with findings. Capture the running stage snapshot, the round outcomes in the timeline, and the reviews supplied to the fixer. Verify the failed cases leave the ticket unlanded.

For scheduling changes, include independent ready tickets, a dependent ticket and a ticket with a different status. Hold a build open to prove that the next waits for its merge. Check that one session continues through builds, conflicts, proof and corrections, with fresh independent reviewers. Fail a blocker and rerun to show that it stays failed and its dependent stays blocked. Simulate an unrecorded exit and capture the failed snapshot. Record status exit codes and the ticket files and timeline that show the dependency order.

For integration-branch changes, use two independent tickets and one ticket that depends on one of them. Show that each ticket merges into `integration/<feature>`, that the dependent ticket starts after its blocker merges and its worktree has the blocker's commits, that the fast check runs after each merge, that verification runs one time in the set worktree, and that `main` gets one fast-forward with all tickets marked done in one commit. In separate instances, make two tickets conflict and show the builder resolve it; make two merged tickets fail the fast check together and show that the ticket fails at merge and nothing lands; fail a blocker and show that its dependents do not start and nothing lands; interrupt a run and rerun it to show that the integration branch is reused and merged tickets do not repeat. Retry a failed ticket and a failed set with `retry <id>` and `retry set`. Capture `status` with its `set:` line and exit codes, ticket files, the snapshot, the timeline and main's reflog.

For landing changes, run separate instances that advance main before verification, resolve a merge conflict, fail verification, move main after the proof, and fail the check on main. Show that the set merges the new main, proves again and lands. Rerun the halted set and show that no later ticket lands. Hold one set's landing lock while another set lands in the same repository. Capture the merge and check logs, status exit codes, ticket files, branches, worktrees, timeline, and main's history for each case.

For resume and retry changes, interrupt a run after a stage passes and rerun it with the same worktree. Show that the build and passed stages are not repeated. In a separate run, add a branch commit before retry and show that stale stages run again. Fail a check on main, show the halted state, retry with `retry set`, and show the halt cleared and the set landed. Capture the stopped run state and show that the heartbeat writer has stopped.

For replacement and installation changes, also inspect the tracked files and the software-factory skill and README for the old runner and its instructions. Record the installed `factory` command's resolved path, compare its script with this worktree, and run the worktree script against the throwaway project. Show that the ticket lands and the status command reports it done. Do not repoint the installed link during verification.
