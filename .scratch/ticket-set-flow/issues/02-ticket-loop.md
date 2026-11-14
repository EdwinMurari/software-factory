# 02: One code-review loop for each ticket

**What to build:** A ticket is built with the `tdd` skill and passes one `code-review` loop against its own ticket file before it is merged. The quality loop, the test review loop and the factory's own test rules are removed. The roles become a worker and a judge. See "Agent prompts" and "Roles" in [the spec](../spec.md).

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] The build, ticket review and fix prompts are the texts in the "Prompts" section of the spec, with no added instruction
- [ ] The build prompt names the `tdd` skill and contains no "poteto mode", no test rules of the factory and no instruction to run the full test command
- [ ] A ticket passes exactly one review loop, with the `code-review` skill, before it is merged
- [ ] The review prompt names the ticket file as the spec, and the diff is the ticket branch against the integration branch
- [ ] The fixer prompt names all findings of the round and the paths of the earlier rounds of the same loop
- [ ] The build and fix prompts have the line that limits the agent to the tests that it adds or changes, and the fast check still runs after each writing step
- [ ] The loop repeats until the review is clean, and the round limit of 15 fails the ticket
- [ ] The defaults are worker `codex:gpt-6.1-sol:medium` and judge `claude:claude-opus-5-5:medium`, and an environment variable overrides each
- [ ] The list of reviewers is removed, and the usage text, README and glossary describe the two roles and the one loop
