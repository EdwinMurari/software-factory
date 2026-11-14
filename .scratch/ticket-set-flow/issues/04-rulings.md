# 04: Rulings on set findings

**What to build:** In a lens round with findings, the judge rules on each finding before the fixer starts: `fix`, `ticket` or `reject`. The fixer gets only the `fix` entries. A `ticket` entry becomes a `needs-triage` ticket that lands with the set. The status command lists each rejection. The ticket loops get no ruling. See "Ruling" and user stories 26 to 35 in [the spec](../spec.md).

**Blocked by:** 03

**Status:** ready-for-agent

- [ ] A lens round with findings starts one judge agent, and its prompt names the findings, the spec, the tickets and the earlier rulings
- [ ] The ruling prompt states the rules of the spec: `fix` is the default; a rejection quotes the code or spec line that disproves the finding; a defect in changed code is `fix` or `reject`; required behaviour that the diff does not deliver is `fix`; behaviour that the spec does not name is `ticket`; a finding reported again after a rejection is `fix`
- [ ] The factory fails the round when the ruling does not have exactly one entry for each finding
- [ ] The fixer prompt names only the `fix` entries and the paths of the earlier rounds
- [ ] A round whose ruling has no `fix` entry counts as clean
- [ ] Each `ticket` entry becomes a ticket file with status `needs-triage` in the ticket set, and these files are committed on `main` at landing
- [ ] The lens prompts of later rounds name the earlier rulings
- [ ] The status command lists each rejection with its evidence
- [ ] The ticket review loops start no judge agent
- [ ] The README and glossary define a ruling
