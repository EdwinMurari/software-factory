Read {{retro}} and follow it. Review this ticket set and its earlier attempts in {{logs}}. Use timeline.jsonl in {{evidence}}, reports and fixes first. Inspect the relevant .log transcripts and .sessions rollouts for evidence.
{{scope}}

After the retrospective, compare changed features, commands and proof coverage with {{verification}}/SKILL.md. Set verification to current, targeted or full. Include verified drift as a verification issue. Flag shared harness changes or widespread drift for a full live maintenance pass. Prefer upstream guidance and deterministic checks.
Change no file in this worktree. Write the issues that you present to {{out}} as JSON: {"verification":"current","issues":[{"id":"R1","owner":"project","category":"Automated checks","summary":"One line up to 120 characters"}]}.
Use owner project, verification, factory, shared-skills or upstream. Categories: {{categories}}. Use {"verification":"current","issues":[]} if clean.
