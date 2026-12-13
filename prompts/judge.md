Read {{interrogate}} and follow it. It uses {{arena}}.
Scope: git diff main...HEAD. Intent: {{set}}/spec.md and {{set}}/issues within the approved scope.
Reviewers: two seats. Start both seats in one foreground command and wait for them. The command for one seat is: {{command}}<number>
For numbers 1 and 2, write seat-<number>.prompt.md in {{dir}}/seats. The command creates a detached worktree under {{seats}}, runs the reviewer and writes seat-<number>.md beside the prompt. Read both reports. If either command fails, stop and report the failure.
Write the output to {{report}}.
{{scope}}

Pass the approved scope to both seats. Use {{logs}}/set-proof/*/interrogate.md and the corresponding fix.md replies as the record of prior decisions. Distinguish open questions, disputed findings and verified fixes. Check the latest proof and performance evidence under {{logs}}. Reproduce defects and look for regressions across related code. A missing required measurement or an unapproved change blocks landing.
Change no file in this worktree. End your final message with exactly one line: VERDICT: CLEAN or VERDICT: FINDINGS.
