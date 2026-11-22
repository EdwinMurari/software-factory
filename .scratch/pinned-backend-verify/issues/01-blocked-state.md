# 01: Stop a run as blocked when its environment is not ready

**What to build:** When the verify skill cannot start what it needs, such as a pinned backend instance, the factory stops the run as blocked with the exact reason. A blocked run uses no review round and starts no fixer, and `factory retry` resumes it. The factory also gives the verify skill the backend commit the ticket set needs, and records it. See "Ticket set input" and "Factory run state" in the spec.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] The verify skill contract has a distinct exit code for "blocked", with the reason on its last line, and the README documents it
- [ ] A verify step that exits with that code leaves the run blocked with the reason, adds no review round and starts no fixer
- [ ] `factory status` and the viewer show the blocked reason and the backend commit
- [ ] `factory retry` on a blocked run resumes it at the same stage
- [ ] The factory reads the backend commit from the ticket set spec, or pins the backend `main` commit when the run starts if the spec names none, records it with the run and passes it to the verify skill
- [ ] A retry verifies against the recorded commit, not a newer one
- [ ] A ticket set for a project with no backend still runs as before
- [ ] `test/factory.test.sh` covers the blocked exit, the retry and the recorded commit with fake agents
