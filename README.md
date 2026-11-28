# Software factory

Design the outcome with the user. Brainstorm, then use `grill-with-docs`, `to-spec`, and `to-tickets`. Agree the tickets and their order before starting the factory.

On Berry, link `factory` from the permanent main checkout:

```sh
ln -sfn /srv/appdata/berry/projects/services/software-factory/bin/factory ~/.local/bin/factory
```

On the Mac, install the tools, then link `factory` from the Mac checkout:

```sh
brew install bash flock tmux jq
ln -sfn ~/Documents/Projects/Berry/software-factory/bin/factory ~/.local/bin/factory
```

Put Homebrew first on `PATH`, so that `bash` is bash 5.1 or later. On the Mac, use the factory for Mac-only repositories. A Berry project that Syncthing shares to the Mac must run on Berry. The factory refuses a project in a Syncthing folder outside Berry's project root, because a landing there would commit to a synced `main`.

The project's main checkout needs a `.factory.env` file naming its verify skill folder:

```sh
VERIFY_SKILL=.claude/skills/verify-project
```

The verify skill folder contains `SKILL.md` and an executable `verify.sh` with `check` and `test` commands. If the project has no verify skill, use `create-verification-skill` first.

To cap memory for each agent and the commands it starts, add `AGENT_MEMORY_MAX` to `.factory.env`. For example, a Rust project can give each agent and its Cargo processes up to 8 GiB:

```sh
VERIFY_SKILL=.claude/skills/verify-project
AGENT_MEMORY_MAX=8G
```

Use a positive whole number of bytes or add a `K`, `M`, `G`, or `T` suffix for units based on 1024. With a systemd user manager and cgroup v2, the factory starts each agent in its own scope with swap disabled. If `systemd-run` is missing, the factory logs one message and continues with no cap. Omit the setting to leave agents uncapped.

From the project's clean main checkout, start the agreed ticket set in a detached tmux session:

```sh
tmux new-session -d -s factory-feature 'factory run .scratch/<feature>'
factory status .scratch/<feature>
```

Use the viewer to follow the run, or use `factory status` in the terminal. After fixing a failure, retry the affected tickets, or `set` for a failed set stage:

```sh
factory retry .scratch/<feature> <id>|set...
```

The builder builds each ticket with `tdd`. Then each ticket passes a review loop. In each round, three ticket lenses review `git diff integration/<feature>...HEAD` of the ticket branch in parallel, with the ticket file as the spec:

| Lens | Skill | Role |
| --- | --- | --- |
| Spec | `code-review` | `REVIEWER` |
| Quality | `thermo-nuclear-code-quality-review` | `DESIGN_REVIEWER` |
| Tests | `principle-test-behavior-not-implementation` | `REVIEWER` |

When the lenses report findings, the judge writes a ruling with a fix list and a reason for each finding it leaves out. One fixer fixes the list, then all three lenses review the new commit. A lens names the wider defect when a finding is one case of it, and the fixer fixes every case. Each lens ends its report with `VERDICT: FINDINGS` when something must change before merge, `VERDICT: NITS` when it has only optional improvements, or `VERDICT: CLEAN`. The ticket passes when a round leaves nothing to fix: no lens has findings, or the ruling has an empty fix list. A report with nits starts no fix: the run log names it, and it stays in `factory/logs/` as a follow-up. Each lens writes `<id>-review-r<round>-<skill>.log` and `.md` under `factory/logs/`, and the judge writes `<id>-review-r<round>-ruling`. Later rounds get the earlier rulings. A retry continues the round numbers and gives the fixer the earlier reports and rulings.

The first 4 rounds review the whole ticket diff. A later round reviews only the fix of the round before it, because a full review in every round keeps finding more in code that earlier rounds passed. A retry starts with one review of the whole diff. The set lens stage follows the same rule. The factory stops at round 15 if findings remain. The limit counts every round of the ticket, so a retry after the limit runs one more review and no fix. After a clean review, the factory merges the ticket into the integration branch. The builder resolves merge conflicts and runs only the tests for the conflicted files.

The factory has five roles. Each role is `cli:model[:effort]`. Set the environment variable to override a default when you start the factory.

| Role | Work | Default |
| --- | --- | --- |
| `BUILDER` | Builds, the proof and merge conflicts | `claude:claude-opus-5-5:medium` |
| `FIXER` | Fixes after ticket and set reviews | `codex:gpt-6.2-sol:medium` |
| `REVIEWER` | The spec and tests ticket lenses, four set lenses and the interrogate seats | `codex:gpt-6.2-sol:high` |
| `DESIGN_REVIEWER` | The `thermo-nuclear-code-quality-review` lens, for tickets and the set | `claude:claude-opus-5-5:high` |
| `JUDGE` | Lens rulings and the interrogate parent | `claude:claude-opus-5-5:medium` |

Reviews run at high effort because a missed finding costs a later round. A Claude role reads its skills from `~/.claude/skills/<skill>/SKILL.md`.

After all tickets merge, the factory runs four set lenses. A set lens is one read-only review of `git diff main...HEAD` using a specific skill. The four skills are `code-review`, `thermo-nuclear-review`, `thermo-nuclear-code-quality-review` and `performance-optimization`. The set does not run the tests lens, because each ticket passes it before it merges. The quality lens stays, because only the full diff shows duplication across tickets. The ticket and set lenses use five skills in total. Install each skill for the CLI of the role that runs it before you start a run. The preflight stops the run if a skill is missing.

In each round, all four set lenses review the same integration commit in parallel. When they report findings, the judge writes a ruling with a fix list and a reason for each finding it leaves out. The fixer fixes the list, then all four set lenses review the new commit. `factory status` and the timeline show the stage and round. The round number is the number of the lens folder under `logs/set-lenses/`, so it keeps counting across proofs and restarts. A set that an older factory stopped in the lens stage resumes with four set lenses, and its round number continues. The set fails if findings remain after 15 rounds in one lens stage.

When a round has no findings to fix, the builder runs the full test suite and uses the project's verify skill to prove the set on a real instance. The judge then runs `interrogate` with two reviewer seats. Install `interrogate` and `arena` for the judge CLI before you start the run.

The builder fixes every finding that `interrogate` keeps. A proof commit that changes code sends the set back through all four set lenses. A commit that changes only `.scratch/`, such as proof evidence, keeps the passed stages. A retry on the same commit reuses a passed verification.

After the proof passes, the factory fast-forwards local `main`. One commit marks the tickets done and adds the rulings and interrogate reports to the ticket set. The reports include the reasons for dropped findings.
