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

The worker builds each ticket with `tdd`, then runs a `code-review` loop against its ticket file. The factory stops after 15 rounds if findings remain. After a clean review, the factory merges the ticket into the integration branch. The judge resolves merge conflicts and rules on set findings.

Use `WORKER` and `JUDGE` to override the role defaults when you start the factory. Both use `cli:model[:effort]`. The worker defaults to `codex:gpt-6.1-sol:medium`. The judge defaults to `claude:claude-opus-5-5:medium`. A Claude worker reads its skills from `~/.claude/skills/<skill>/SKILL.md`.

After all tickets merge, the factory runs five lenses. A lens is one read-only review of `git diff main...HEAD` using a specific skill. The five skills are `code-review`, `thermo-nuclear-review`, `thermo-nuclear-code-quality-review`, `performance-optimization`, and `principle-test-behavior-not-implementation`. Install each skill for the worker CLI before you start a run.

In each round, all five lenses review the same integration commit in parallel. When they report findings, the judge writes a ruling with a fix list and a reason for each finding it leaves out. One worker fixes the list, then all five lenses review the new commit. `factory status` and the timeline show the stage and round. The set fails if findings remain after round 15.

When a round has no findings to fix, the worker runs the full test suite and uses the project's verify skill to prove the set on a real instance. The judge then runs `interrogate` with two worker seats. Install `interrogate` and `arena` for the judge CLI before you start the run.

The worker fixes every finding that `interrogate` keeps. A commit during proof sends the set back through all five lenses. A retry on the same commit reuses a passed verification.

After the proof passes, the factory fast-forwards local `main`. One commit marks the tickets done and adds the rulings and interrogate reports to the ticket set. The reports include the reasons for dropped findings.
