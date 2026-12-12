# Fix the factory separately

Run `factory followups` on Berry. Each row gives the owner, originating ticket set, issue ID and summary. Open that set’s retro evidence. Group duplicate symptoms by root cause. Check the latest owner checkout and existing tickets before proposing work. Skip resolved findings.

For a factory defect, reproduce it with fake CLIs. Prepare a separate [approval](approval.md) in the factory repository with the source IDs and the failing behaviour. Fix orchestration in the runner and instructions in Markdown. Use the factory verification skill to prove the regression and the full suite. Link the fix commit back to the source IDs in the ticket.

Route shared instructions to the skills catalogue. Prefer an existing upstream skill or an upstream fix. Ask before publishing an upstream report. Never start a nested run or edit another repository from the product run.
