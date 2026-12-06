# Software factory

The factory builds an agreed ticket set without a human. It builds, reviews, proves and lands the work on local `main`.

![Overview](docs/diagrams/overview.svg)

## 1. Design the ticket set

Do this part with the user.

1. Brainstorm the outcome.
2. Use `grill-with-docs`, then `to-spec`, then `to-tickets`.
3. Agree the tickets and their order before you start the factory.

## 2. Choose where to run

![Where to run](docs/diagrams/where.svg)

- **Berry project:** run on Berry. The checkout must be under `/srv/appdata/berry/projects`. If not, the run viewer cannot list it, and the factory refuses it.
- **Mac-only repository:** run on the Mac. The viewer does not list Mac runs. Use `factory status`.
- **Work in progress in the main checkout:** clone the project to `/srv/appdata/berry/projects/<group>/<project>-<feature>`. Check out `main` there. Syncthing does not copy this clone to the Mac.

The factory refuses a Syncthing copy of a Berry project on the Mac. A landing there would commit to a synced `main`.

## 3. Install

On Berry:

```sh
ln -sfn /srv/appdata/berry/projects/services/software-factory/bin/factory ~/.local/bin/factory
```

On the Mac:

```sh
brew install bash flock tmux jq
ln -sfn ~/Documents/Projects/Berry/software-factory/bin/factory ~/.local/bin/factory
```

On the Mac, put Homebrew first on `PATH`. The factory needs bash 5.1 or later.

Install every skill that a role uses, for the CLI of that role (see [Roles](#roles)). If a skill is missing, the preflight stops the run.

## 4. Configure the project

Add `.factory.env` to the project's main checkout:

```sh
VERIFY_SKILL=.claude/skills/verify-project   # required
AGENT_MEMORY_MAX=8G                          # optional
```

| Setting | What it does |
| --- | --- |
| `VERIFY_SKILL` | Folder with `SKILL.md` and an executable `verify.sh`. `verify.sh` has `check` and `test` commands. No verify skill? Use `create-verification-skill` first. |
| `AGENT_MEMORY_MAX` | Memory cap for each agent and its child processes. Bytes, or a `K`, `M`, `G` or `T` suffix (base 1024). Omit it for no cap. |

The memory cap needs a systemd user manager and cgroup v2. Each agent then runs in its own scope with swap off. If `systemd-run` is missing, the factory logs one message and runs with no cap.

## 5. Run

Start from the project's clean main checkout:

```sh
tmux new-session -d -s factory-<feature> 'factory run .scratch/<feature>'
factory status .scratch/<feature>
```

Follow the run in the viewer or with `factory status`. After you fix a failure, retry the failed tickets, or `set` for a failed set stage:

```sh
factory retry .scratch/<feature> <id>|set...
```

## How a run works

### Stage 1: build the tickets

![Ticket stage](docs/diagrams/tickets.svg)

- Each ticket gets its own worktree. The builder builds it with `tdd`.
- A built ticket merges into `integration/<feature>`. There is no ticket review.
- A ticket waits until its blocking tickets merge.
- **Merge conflict:** the ticket's builder session resolves it. A conflict with `main` goes to the set's builder session. Each session runs only the tests for the conflicted files.

### Stage 2: review the set

![Set review loop](docs/diagrams/lenses.svg)

A lens is one read-only review of `git diff main...HEAD` with one skill. Five lenses run in parallel on the same commit.

| Lens | Skill | Role |
| --- | --- | --- |
| Spec | `code-review` | `REVIEWER` |
| Defects | `thermo-nuclear-review` | `REVIEWER` |
| Quality | `thermo-nuclear-code-quality-review` | `DESIGN_REVIEWER` |
| Performance | `performance-optimization` | `REVIEWER` |
| Tests | `principle-test-behavior-not-implementation` | `REVIEWER` |

Each finding is **required** or **optional**. Each report ends with one verdict:

| Verdict | Meaning | Next |
| --- | --- | --- |
| `VERDICT: FINDINGS` | At least one required finding | The set's builder session fixes them |
| `VERDICT: NITS` | Only optional findings | No fix. The report stays in `factory/logs/` as a follow-up |
| `VERDICT: CLEAN` | No findings | Final proof |

Rules for the loop:

- Each finding gives the file, the line, the defect and its effect. If a finding is one case of a wider defect, the lens names that defect. The fixer fixes every case.
- The builder answers each finding in one line. If it thinks a finding is wrong, it gives the reason.
- **Round 1** reviews the whole change.
- **Later rounds are checks.** Only lenses with a required finding run. Each checks that its findings are fixed and that the fix added no defect. Other new findings are optional. This stops the loop from running forever.
- The set fails after 15 rounds in one lens stage.
- The round number is the folder number under `logs/set-lenses/`. It keeps counting across proofs and restarts.
- A retry starts with a check of the last round. If that round has a missing report, all lenses review the whole diff again.
- Reviewers always start fresh. The builder session keeps its context across rounds. It compacts at 200k tokens.

### Stage 3: final proof and landing

![Final proof and landing](docs/diagrams/proof.svg)

1. The builder runs the full test suite.
2. The builder proves the set on a real instance with the project's verify skill.
3. The judge runs `interrogate` with two reviewer seats. The builder fixes every finding that `interrogate` keeps.
4. The factory fast-forwards local `main`. One commit marks the tickets done and adds the interrogate reports, with the reasons for dropped findings.

When a proof fix changes code, the lenses review the diff since the commit they passed. After a merge of `main`, they review the whole change. A commit that changes only `.scratch/` keeps the passed stages. A retry on the same commit reuses a passed verification.

## Roles

Each role is `cli:model[:effort]`. To change a role, set its environment variable when you start the factory.

| Role | Work | Default |
| --- | --- | --- |
| `BUILDER` | Builds, merge conflicts, proof, and fixes after set reviews (with `poteto-mode`) | `claude:claude-opus-5-5:medium` |
| `REVIEWER` | Four set lenses and the interrogate seats | `codex:gpt-6.2-sol:high` |
| `DESIGN_REVIEWER` | The `thermo-nuclear-code-quality-review` lens | `claude:claude-opus-5-5:high` |
| `JUDGE` | The interrogate parent (needs `interrogate` and `arena`) | `claude:claude-opus-5-5:medium` |

Reviews use high effort. A missed finding costs one more round. A Claude role reads its skills from `~/.claude/skills/<skill>/SKILL.md`.

## Diagrams

The diagrams are generated SVG files. To change one, edit [`docs/diagrams/draw.js`](docs/diagrams/draw.js), then run:

```sh
npm i --prefix "$TMPDIR/rough" roughjs@4.6.6
NODE_PATH="$TMPDIR/rough/node_modules" node docs/diagrams/draw.js docs/diagrams
```
