# Read the factory prompts

Start with [what you approve](approval.md). The main agent owns the plan, ticket order and recovery. You approve the outcome and boundaries once. The spec and tickets can explain implementation details. They cannot add features.

| When | What the agent reads |
| --- | --- |
| Every stage | [Approved scope](scope.md). The runner inserts your brief literally. |
| Build | [Poteto builder](builder.md) plus [one ticket](build.md). The same session handles [conflicts](merge.md), [fixes](fix.md) and proof. |
| Independent review | Five fresh reviewers get [the lens instructions](lens.md) and [the full change](review.md). Each uses one upstream skill for scope, defects, code quality, [performance](performance.md) or [tests](tests.md). |
| Recheck | [Open findings](recheck.md) go back to the affected lenses. [Repeated reports](repeated.md) require a diagnosis. Later proof and correction commits get a [change review](delta.md). |
| Verify | [Live proof and performance measurement](proof.md), then [an independent judge](judge.md) with two seats using the configured [Codex](seat-codex.md) or [Claude](seat-claude.md) command. |
| Learn | [Retro](retro.md) checks verification coverage every time. The builder [corrects local issues](correct.md). Reviewers get the [reason for those changes](intent.md). |
| Outside the project | [Factory and skill follow-ups](followups.md) go to a separate approval. |
| Claude limit | [Continue the interrupted session](resume.md). |

Approval and follow-ups are operator instructions. The other files are the actual CLI templates. Double braces mark values supplied by the runner. Upstream skills own the engineering guidance.
