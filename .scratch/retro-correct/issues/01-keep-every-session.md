# 01: Keep every session of a set findable

**What to build:** Close the three gaps that hide sessions from `logs/`: overwritten logs, Codex subagent sessions and interrogate seat logs. After this ticket, every Claude and Codex session of a set can be found from its factory folder. See "`retro` stage" in [the spec](../spec.md).

**Blocked by:** none

**Status:** done

- [ ] Every agent call writes new log files and never truncates an earlier one: a retried build, a second merge and a second proof attempt keep the logs of the first
- [ ] After each Codex agent call, the factory writes `<log>.sessions` with the rollout path of the session and of every descendant session, found by `source.subagent.thread_spawn.parent_thread_id`
- [ ] The judge prompt puts each interrogate seat's prompt, full log and report in `logs/set-proof/<n>/seats/`, and only the seat worktrees in `$WORK/seats`. A Codex seat redirects its output to its log and gets a `.sessions` file
- [ ] Existing readers of the logs (the lens retry logic, `factory status`, the landing of interrogate reports) still find the files they need
- [ ] The factory's test file proves: a retried build keeps both logs; a fake Codex agent with a fake child rollout gets a `.sessions` file with both paths and no other session; seat logs survive the proof
