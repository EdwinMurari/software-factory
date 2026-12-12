Read {{interrogate}} and follow it. It uses {{arena}}.
Scope: git diff main...HEAD. Intent: {{set}}/spec.md and {{set}}/issues within the approved scope.
Reviewers: two seats. Use the factory's configured reviewer for both. Start both seats in one foreground command and wait for them. The command for one seat is: {{command}}
Run each command from its own seat worktree.
Put each seat's worktree under {{seats}}, and its prompt, log and report under {{dir}}/seats. Write the output to {{report}}.
{{scope}}

Pass the approved scope to both seats. Use {{logs}}/set-proof/*/interrogate.md and the corresponding fix.md replies as the record of prior decisions. Distinguish open questions, disputed findings and verified fixes. Check the latest proof and performance evidence under {{logs}}. Reproduce defects and look for regressions across related code. A missing required measurement or an unapproved change blocks landing.
Change no file in this worktree. End your final message with exactly one line: VERDICT: CLEAN or VERDICT: FINDINGS.
