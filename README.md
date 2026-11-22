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

When a verify skill command cannot start what it needs, such as a pinned backend instance, it exits with code `75` and prints the exact reason as its last line. The builder then ends its proof with the line `BLOCKED: <reason>`. The factory records the set as `blocked` with that reason. A blocked set counts no lens round and starts no fix. `factory status` shows `set: blocked at proof: <reason>` and exits 1. After you fix the environment, `factory retry .scratch/<feature> set` resumes the set at the proof.

A project with a backend names its backend checkout in `.factory.env`:

```sh
BACKEND_REPO=/Users/me/Projects/backend
```

A ticket set can name the backend commit it needs with a line in its spec, such as `**Backend commit:** dbb9a47`. If the spec names none and `BACKEND_REPO` is set, the factory pins the backend `main` commit when the run starts. The factory records the commit in `factory/backend-commit` and `run.json`, passes it to agents and the verify skill in `BACKEND_COMMIT`, and `factory status` shows it. A later run or retry uses the recorded commit, not a newer `main`. A project with no backend gets no `BACKEND_COMMIT`.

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

**Claude usage limit:** a Claude agent that stops on the usage limit does not fail. The factory reads the reset time from the agent's `rate_limit_event`, waits until 2 minutes after it, and resumes the same session. While it waits, no new job or Claude agent starts, so a parallel job does not hit the same limit. `factory status` shows the reset time. After 3 waits in one agent call, the stage fails. Set `LIMIT_MARGIN_SECS` and `LIMIT_MAX_WAITS` to change the margin and the cap. A Codex agent is not covered: its limit fails the stage.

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
4. Retro and correct run once (see below).
5. The factory fast-forwards local `main`. One commit marks the tickets done and adds the interrogate reports, with the reasons for dropped findings.

When a proof fix changes code, the lenses review the diff since the commit they passed. After a merge of `main`, they review the whole change. A commit that changes only `.scratch/` keeps the passed stages. A retry on the same commit reuses a passed verification.

### Retro and correct

After the final proof first passes, two set stages look back at the run and fix its repeated mistakes. Upstream skills own the work; the factory gives each one only the evidence and the output file.

1. **`retro`**: a read-only builder session uses the `retro` skill on every session of the set. It writes `logs/set-retro/issues.json`.
2. **`correct`**: a fresh builder session uses the `correct` skill on those issues. It fixes each issue in this repository at the highest level that works (architecture, types, lint, test, docs), with one commit for each class. It adds no exception that needs a human's approval. It writes `logs/set-correct/outcomes.json`.

- If `retro` finds no issue, `correct` is skipped.
- If `correct` commits, the lenses check its diff and the final proof runs again before the set lands. The lenses and `interrogate` get the report as the intent of those commits.
- Both run once per landing. A later lens fix, proof or restart does not run them again. A failure fails the set at that stage, and `factory retry <set> set` runs it again. A failed `correct` leaves the integration branch as it was before `correct`.

The factory checks both files and writes one report, `factory/improvements.json`. The run viewer shows it:

```json
{
  "issues": [{ "id": "R1", "category": "Automated checks", "summary": "Tests sleep to wait for the server" }],
  "fixes": [{ "issues": ["R1"], "level": "lint", "summary": "Lint rule bans sleep in tests", "commit": "<full hash>" }],
  "not_applied": [{ "issues": ["R2"], "reason": "In the global AGENTS.md, outside this repo" }]
}
```

`category` is a `retro` category, and `level` is a `correct` level. Each summary and reason is one line of at most 120 characters. Each issue is in exactly one fix or not-applied entry. Each fix commit is a commit that `correct` made.

### Every session stays findable

`retro` reads `factory/logs/`. Each agent's `.log` is its full transcript: `stream-json` for Claude, the `codex exec` output for Codex. No attempt overwrites an earlier log: a later attempt gets `-2`, `-3` and so on. A Codex agent also gets a `.sessions` file that lists its rollout file and those of its subagents in `~/.codex/sessions`. Each interrogate seat keeps its prompt, log and report in `logs/set-proof/<n>/seats/`.

## Roles

Each role is `cli:model[:effort]`. To change a role, set its environment variable when you start the factory.

| Role | Work | Default |
| --- | --- | --- |
| `BUILDER` | Builds, merge conflicts, proof, fixes after set reviews (with `poteto-mode`), `retro` and `correct` | `claude:claude-opus-5-5:medium` |
| `REVIEWER` | Four set lenses and the interrogate seats | `codex:gpt-6.1-sol:medium` |
| `DESIGN_REVIEWER` | The `thermo-nuclear-code-quality-review` lens | `claude:claude-opus-5-5:high` |
| `JUDGE` | The interrogate parent (needs `interrogate` and `arena`) | `claude:claude-opus-5-5:medium` |

The reviewer uses medium effort. The design reviewer uses high effort. A Claude role reads its skills from `~/.claude/skills/<skill>/SKILL.md`.
