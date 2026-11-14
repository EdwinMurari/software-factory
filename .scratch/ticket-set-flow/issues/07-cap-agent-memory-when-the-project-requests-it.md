# 07: Cap agent memory when the project requests it

**What to build:** Let each project set an optional memory cap for factory agents, including the workers used during final proof.

**Blocked by:** 05

**Status:** ready-for-agent

- [ ] With a cap set and `systemd-run` available, each agent runs in a scope with that memory limit and swap disabled. This covers workers, judges and proof seats.
- [ ] With a cap set and `systemd-run` unavailable, the factory logs that it cannot apply the cap and continues. Projects without a cap keep their current launch behaviour.
- [ ] The project's existing verify skill contract still works with the cap in place.
- [ ] The factory command proves configured, unconfigured and unavailable cap cases in a throwaway repo with fake agents. The factory's verify skill exercises this slice.
