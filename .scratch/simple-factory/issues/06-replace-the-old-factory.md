# 06: Replace the old factory in this repository

**What to build:** This repository holds one factory. The software-factory skill becomes a short pointer to the flow (brainstorm, `grill-with-docs`, `to-spec`, `to-tickets`, then `factory run` detached in tmux on Berry, `factory status`, `factory retry`). The TypeScript runner, its deploy scripts, the reference documents and diagrams are deleted. `factory` is installed on Berry as a link to the script.

**Blocked by:** 03, 05

**Status:** ready-for-agent

- [ ] The skill and README describe only the new flow and hold no quality, testing or review rules
- [ ] The old runner, its tests, deploy scripts and references are gone, and so is the orchestrator script (`scripts/orchestrate.sh`)
- [ ] `factory` on Berry's `PATH` runs the script
- [ ] The repository's checks pass
