# 04: Rule on findings and repeat set review

**What to build:** Give every set review finding an evidenced ruling. One worker fixes the accepted findings for each round, and the five lenses review the resulting commit together. Preserve follow-up tickets and rejection evidence for the user.

**Blocked by:** 03

**Status:** ready-for-agent

- [ ] The judge receives all numbered findings, the spec, the tickets and earlier rulings. Every finding gets exactly one `fix`, `ticket` or `reject` ruling with evidence. Missing, duplicate or unknown finding IDs fail the round.
- [ ] The default is `fix`. Missing required behaviour must be fixed. Defects in changed code must be fixed or disproved. A rejection quotes the code or spec that disproves the finding.
- [ ] A finding that requires behaviour outside the spec creates a `needs-triage` ticket. Landing commits those files with the set.
- [ ] Status shows each rejection with its evidence. Later lenses receive earlier rulings, and a rejected finding reported again is ruled `fix`.
- [ ] One fixer receives every `fix` entry and the earlier round paths. After the fast check, all five lenses run again on the new commit. A round with no `fix` rulings permits proof. Remaining fixes at round 15 fail the set.
- [ ] The factory command proves ruling validation, repeated findings, fixes, rejection evidence and follow-up ticket landing in a throwaway repo with fake agents. The factory's verify skill exercises this slice.
