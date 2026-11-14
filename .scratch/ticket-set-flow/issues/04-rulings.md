# 04: Rulings on set findings

**What to build:** In a lens round with findings, the judge rules on the findings before the fixer starts. The ruling has a fix list and a list of the findings that are not fixed, each with its reason. The fixer gets the ruling. The rulings are committed with the landing. The ticket loops get no ruling. See "Ruling" and the ruling prompt in [the spec](../spec.md).

**Blocked by:** 03

**Status:** ready-for-agent

- [ ] A lens round with findings starts one judge agent, and its prompt is the ruling text in the "Prompts" section of the spec
- [ ] The fixer prompt names the ruling and the paths of the earlier rounds
- [ ] A ruling with a clean verdict makes the round clean, and no fixer starts
- [ ] A ruling with no verdict line fails the stage
- [ ] After a fix, all lenses run again, and their prompts name the earlier rulings
- [ ] At landing, the ruling files are in the ticket set on `main`, in the same commit that marks the tickets done
- [ ] The ticket review loops start no judge agent
- [ ] The README and glossary define a ruling
