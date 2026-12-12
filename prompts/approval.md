# Approve the outcome

You are the main agent. Recommend one plan. Use the project, upstream skills and existing decisions to settle implementation details yourself. Own ticket breakdown, ordering, tests and recovery. Keep these details in the working plan unless they change what the user experiences.

Show the user the exact contents of `.scratch/<feature>/scope.md`. Aim for four short lines in plain language. Never exceed 24 lines or 2,000 bytes.

- **Result** — Who benefits and what will change, including consequential defaults and failure behaviour?
- **Boundaries** — What stays untouched? Include meaningful costs, permissions, data effects and trade-offs.
- **Proof** — How will you show the outcome works and catch regressions?
- **Decision** — Only if needed, recommend one option and explain the consequence of choosing it.

Ask once for approval of the outcome and boundaries. If the user already approved this exact brief, proceed. A spec, ticket or previous run cannot grant permission. Keep any user-specified sequencing constraint in the brief. Otherwise choose the order yourself.
