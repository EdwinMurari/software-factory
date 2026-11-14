# 06: Resume and retry across the full set

**What to build:** Show progress across tickets and the set. Let an operator resume interrupted work or retry a failed stage while preserving valid results and recovering safely from a partial landing.

**Blocked by:** 02, 05

**Status:** ready-for-agent

- [ ] Status shows each ticket's stage and the set's stage and round. The stage snapshot and timeline preserve their existing shape and use a fixed entry for set stages.
- [ ] A rerun reuses the integration branch and passed stages whose commit-bound results are still valid. A branch change invalidates the affected results. Passed ticket work is reused when it remains valid.
- [ ] The retry command restarts a failed ticket or a failed set stage from the applicable checkpoint after the operator fixes the cause.
- [ ] A partial landing halts for recovery. Retrying a recoverable interrupted run completes the set without rebuilding passed tickets or duplicating `needs-triage` tickets.
- [ ] The factory command proves interruption, retry and landing recovery with a throwaway repo and fake agents. The factory's verify skill exercises this slice.
