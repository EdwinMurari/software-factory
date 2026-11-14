# 06: Memory cap for agents

**What to build:** A project can name a memory limit for agents in its factory settings file. The factory then starts each agent in a scope with that limit and no swap, so that a test run that an agent starts directly cannot exhaust the host. The verify skill contract does not change. See "Memory cap" in [the spec](../spec.md).

**Blocked by:** 05

**Status:** ready-for-agent

- [ ] With a limit in the project's settings file and `systemd-run` on the host, each agent of each role starts in a scope with that limit and no swap
- [ ] With no limit in the settings file, agents start as they do today
- [ ] On a host without `systemd-run`, the factory logs one time that there is no cap and continues
- [ ] A limit that is not a valid size fails the preflight with a clear message
- [ ] The README describes the setting and gives an example for a Rust project
