# 05: Harden the checks stage

**What to build:** Seven hardening changes to the `checks` stage and the `factory checks` command. Review round 31 of ticket 01 found three, review round 16 of ticket 02 found two and review round 13 of ticket 03 found two. They are not in the text of those tickets, so they moved here. See "Proof" and "Stage" in [the spec](../spec.md).

**Blocked by:** 03

**Status:** needs-triage

- [ ] Red proof needs evidence that the check found the finding. Today the fast check must only fail at the finding's commit, so an unrelated error (for example a missing helper file) counts as red. Proposed rule, not yet agreed: the output of the red run must contain the error message of the suggestion. If it does not, the state is `unproven` with the reason
- [ ] The checks commit contains exactly the files that the stage generated. Today the stage accepts each path in the ticket set folder, so a commit hook of the project can add an edit to another file of that folder
- [ ] A direct `factory retry <set> checks` after an interrupted stage keeps the result of the interrupted attempt in the timeline. Today the timeline can show `started, started, passed`, with no result for the first attempt
- [ ] A patch with an allow list needs its proof script. Today, if the builder leaves out the proof script and puts the allow list in a check folder, the factory cannot see the list. The list can hide the finding, an unrelated red failure gives the proof, and the state is `ready` with no old failures. Not yet agreed: how the factory finds an allow list without the script
- [ ] A fast check that reports the expected violations with an exit code other than 1 still proves an allow list. Today only exit 1 counts, and exit 2 gives `unproven` as a check error. The spec asks for compatibility with the project's verify skill
- [ ] `factory checks` refuses a choice that the state does not permit, also for an ID that is already done. Today `--ticket C1` after an accepted `ready` suggestion returns 0 with "C1: already done: accept"
- [x] `--accept` and `--fix-old` verify the patch with one method. Built in the set fix on `integration/check-suggestions`: the patch and the fast check run in a temporary worktree of `main`, as for a ticket, and `main` changes only by one fast-forward. The Bubblewrap overlay, the copied sibling checkout and all rollback code for `main` are deleted. History: on 2026-11-30 the user chose the check in the real `main` checkout. Review rounds 13 to 16 then found a new rollback gap each round, so on 2026-12-01 the design changed to the worktree check. Known limit, stated in the spec: the check does not see files that Git ignores in `main` or settings that apply only to that folder
- [ ] The factory's test file proves each case in a throwaway repo with fake agents

## Notes

- Source: `factory/logs/01-review-r31-code-review.md`, blockers 1, 3 and 4. Each has a reproduction.
- The user must agree the red proof rule before an agent builds this ticket. That is why the status is `needs-triage`.
- Source for the two allow-list items: `factory/logs/02-review-r16-code-review.md`, blockers 1 and 4. The quality lens of the same round reads the note of ticket 02 as an accepted limit for the first one, so it needs triage.
- Source for the two `factory checks` items: `factory/logs/03-review-r13-code-review.md` and `03-review-r13-thermo-nuclear-code-quality-review.md`. The sibling-checkout path is not verified on the Mac.
- Decision of the user on 2026-11-25: ticket 03 merges with these two items open. The `post-merge` hook finding of that round is fixed in ticket 03.
- Decision of the user on 2026-11-23: ticket 02 merges with these two items open. Blockers 2 and 3 of that report (a finding cited from another commit, and a product file declared as the allow list) are fixed in ticket 02.
- Decision of the user on 2026-11-22: ticket 01 merges with these three items open. The fourth blocker of that report (a product file named like a lint script) is fixed in ticket 01.
