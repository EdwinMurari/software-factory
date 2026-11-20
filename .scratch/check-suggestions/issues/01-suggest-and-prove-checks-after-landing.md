# 01: Suggest and prove checks after landing

**What to build:** After a ticket set lands, a new `checks` stage asks the builder for check suggestions from the findings of the run. The factory proves each one red on the finding's commit and green on the landed commit, then commits the data file, the patches and a text report to the ticket set. See "Stage", "Suggestion step", "Proof" and "States of a suggestion" in [the spec](../spec.md). This ticket covers the states `ready`, `unproven` and `ticket-only`.

**Blocked by:** none

**Status:** ready-for-agent

- [ ] The `checks` stage starts only after a successful landing, and a failed run has no `checks` stage
- [ ] The factory records the commit that each ticket review report, lens report and interrogate report reviewed
- [ ] One builder call gets the report paths, the rulings, the recorded commits, the landed diff and the rejected-classes file if the project has one
- [ ] The builder prompt names ASD-STE100 principles and the `i-have-adhd` skill for the card text, and the preflight stops the run if the builder's CLI does not have that skill
- [ ] The builder writes one structured data file and one patch for each suggestion, with the fields in the spec
- [ ] The factory rejects a data file with a missing field, a duplicate ID or a patch that changes a file outside the permitted kinds, and fails the stage with the reason
- [ ] Red proof: the factory applies the patch in a temporary worktree at the finding's commit, and the fast check must fail
- [ ] Green proof: the factory applies the patch in a temporary worktree at the landed commit, and the fast check must pass
- [ ] A patch that is not red, or that does not apply at the finding's commit, gives the state `unproven` with the reason
- [ ] A patch that is not green gives the builder one more attempt with the check output, and then the state `ticket-only`
- [ ] A suggestion with the mechanism "design change" has no patch and the state `ticket-only`
- [ ] The factory removes the temporary worktrees, also after a failure
- [ ] The stage makes one commit on `main` that changes only files in the ticket set folder: the data file with the proof results, the patches and a plain text report
- [ ] A run with no suitable findings records that result and commits no patches
- [ ] A failure in the stage leaves the landed commit and the ticket statuses as they are
- [ ] `factory retry <set> checks` runs the stage again and replaces the earlier output
- [ ] `factory status` and the timeline show the `checks` stage and its result
- [ ] The factory's test file proves these cases in a throwaway repo with fake agents: one `ready` suggestion, an `unproven` suggestion, a not-green patch that becomes `ticket-only`, no suitable findings, a failed stage with a retry
- [ ] The README, the usage text, the header comment of the factory script and the glossary describe the `checks` stage and the term "check suggestion"

## Notes

- The landing commit already saves the rulings and the interrogate reports with the ticket set. Use the same promotion path for the `checks` output.
- The stage must hold the landing lock while it commits to `main`.
- The proof is the factory's work. Do not ask the builder to report its own proof.
