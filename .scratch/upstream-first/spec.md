# Factory changes for agent-owned projects

## Problem
Edwin needs to approve what will change without reading a long specification or shell code. Builders lose context between tickets. Reviewers can mistake an open decision for a fix.

## Solution
1. Give Edwin one index with links to the actual templates in run order. Scripts supply facts and coordinate work.
2. Show the intended changes, exclusions, consequential choices and proof before starting. The approved brief wins over every longer document.
3. Use one serial builder session per set for implementation, conflicts, corrections and proof. Keep fresh independent review sessions and five distinct lenses.
4. Use upstream performance and Poteto guidance in proof. Carry review evidence forward. Check fixes across related code and escalate repeated failures to root-cause investigation.
5. Check verification drift after each retro. Fix proven local gaps with the builder. Send factory and shared-skill issues to a separate reviewable queue.

## Testing decisions
Run the factory against disposable Git projects and recording CLI doubles on Berry. Check prompts, session identity, evidence, retries, failure paths and what lands. Report unverified provider behaviour separately.

## Exclusions
No new tracking, model changes, product features, scheduled jobs, or automatic edits to upstream skills.
