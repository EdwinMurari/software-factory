# 01: Show the correct trace for each proof and fix

Status: needs-triage

Owner: factory-run-viewer

On 13 December 2026 at 22:10 AEDT, the Berry viewer returned `trace: false` for
`services/sekai-backend-search-themes/search-themes` run `set:fix:3`.
The corresponding `factory/logs/set-proof/000001/fix.log` already held 88 KB.
The viewer also marked `set:proof:2` as having no trace despite `set-proof-2.log`.

The viewer resolves every set fix through the latest lens folder. Its log
reader accepts numbered lens folders but excludes numbered proof folders.
The proof stage can also resume at the judge without a new builder log.
The timeline round alone cannot identify the file.

Use a disposable fixture with a stopped proof, a successful retry that
changes the commit, a judge-only proof, and a fix. Check the state and trace
endpoints for each attempt. Keep older lens fixes readable. Report ambiguity
when evidence cannot be matched. Preserve read-only access, path restrictions,
symlink checks and log size limits. Do not copy or expose raw production logs.
