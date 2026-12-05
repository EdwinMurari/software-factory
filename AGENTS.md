# Software Factory

## Agent skills

### Issue tracker

Issues live as local markdown files under `.scratch/<feature>/`. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`, recorded as a `Status:` line in each issue file. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Rules and what enforces them

| Rule | Enforced by |
| --- | --- |
| A Berry run starts from a checkout under Berry's project root, so the run viewer lists it | `preflight` refuses a checkout outside `FACTORY_HOST_DIR` when that folder exists; `test/factory.test.sh` |
| A Syncthing copy of a Berry project never runs on the Mac | `preflight` refuses it; `test/factory.test.sh` |
