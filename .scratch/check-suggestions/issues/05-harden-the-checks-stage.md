# 05: Harden the checks stage

**What to build:** Three hardening changes to the `checks` stage of ticket 01. Review round 31 of ticket 01 found them. They are not in the text of ticket 01, so they moved here. See "Proof" and "Stage" in [the spec](../spec.md).

**Blocked by:** 03

**Status:** needs-triage

- [ ] Red proof needs evidence that the check found the finding. Today the fast check must only fail at the finding's commit, so an unrelated error (for example a missing helper file) counts as red. Proposed rule, not yet agreed: the output of the red run must contain the error message of the suggestion. If it does not, the state is `unproven` with the reason
- [ ] The checks commit contains exactly the files that the stage generated. Today the stage accepts each path in the ticket set folder, so a commit hook of the project can add an edit to another file of that folder
- [ ] A direct `factory retry <set> checks` after an interrupted stage keeps the result of the interrupted attempt in the timeline. Today the timeline can show `started, started, passed`, with no result for the first attempt
- [ ] The factory's test file proves each case in a throwaway repo with fake agents

## Notes

- Source: `factory/logs/01-review-r31-code-review.md`, blockers 1, 3 and 4. Each has a reproduction.
- The user must agree the red proof rule before an agent builds this ticket. That is why the status is `needs-triage`.
- Decision of the user on 2026-11-22: ticket 01 merges with these three items open. The fourth blocker of that report (a product file named like a lint script) is fixed in ticket 01.
