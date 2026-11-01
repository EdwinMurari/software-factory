# 01: One ticket from start to landed

**What to build:** `factory run <ticket-set>` takes one ready ticket from a `to-tickets` ticket set through build, verification and landing on local `main`. Preflight refuses a wrong host, a worktree, a dirty `main`, or a project with no verify skill (and says to run `create-verification-skill`). The ticket is built by a fresh implementer in its own worktree outside Syncthing, checked with the verify skill's fast check, proved with the verify skill, fast-forwarded onto `main`, marked `Status: done`, and its worktree and branch are removed. Agents run through one role function (`cli:model[:effort]`, defaults from the spec, env overrides). The `factory/` evidence folder holds run state, heartbeat, the stage snapshot and the timeline.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] `factory run .scratch/<feature>` lands a single ready ticket on `main` and sets its `Status:` line to `done`
- [ ] Preflight refuses each wrong precondition with a clear message, including a missing `.factory.env` or verify skill
- [ ] A build with no commits fails the ticket; a dirty worktree or failed check after a writing step fails the ticket
- [ ] The landed ticket's worktree and branch are removed
- [ ] `factory/` beside `issues/` holds run state, heartbeat, an atomic stage snapshot and an appended timeline, and is ignored by Git
- [ ] Roles are set as `cli:model[:effort]` with spec defaults and env overrides; one function knows CLI flags
- [ ] Tests drive the real script against a throwaway repository with fake `claude` and `codex` on `PATH`
