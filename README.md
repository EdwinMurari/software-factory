# Software factory

**[Read the prompts in run order](prompts/README.md)** · [Approval screen](prompts/approval.md) · [Factory fixes](prompts/followups.md)

The factory builds, reviews and verifies one approved ticket set, then lands it on local `main`. It does not deploy.

## 1. Approve the outcome

The shared `software-factory` skill prepares the spec and tickets. The user approves the outcome, boundaries and proof. The main agent owns the technical plan, ticket order and recovery unless the user specifies a constraint. Only the brief can authorise behaviour. Resolve any conflict before starting.

After explicit agreement, run `factory approve .scratch/<feature>` on Berry. Commit `scope.md`, its `approved-scope` receipt, the spec and tickets together. The receipt records a content hash. It cannot authenticate who approved the brief. A changed brief or a legacy set without a receipt requires approval before running. The limit is 24 lines and 2,000 bytes.

## 2. Choose where to run

Use a clean main checkout under `/srv/appdata/berry/projects` on Berry so the viewer can list it. For concurrent work use a separate clone under that root. Syncthing copies on the Mac are for editing only.

## 3. Install on Berry

```sh
ln -sfn /srv/appdata/berry/projects/services/software-factory/bin/factory ~/.local/bin/factory
```

Use Bash 5.1+, Git, flock, jq, uuidgen, Python 3 and tmux. Keep both files in bin and the prompts directory alongside it. Install the [role skills](#roles) including Poteto Mode, performance-optimization, maintain-verification-skill, retro, writing-for-agents and correct.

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

When a verify skill command cannot start what it needs, such as a pinned backend instance, it exits with code `75` and prints the exact reason as its last line. The builder then ends its proof with the line `BLOCKED: <reason>`. The factory records the set as `blocked` with that reason. A blocked set counts no lens round and starts no fix. `factory status` shows `set: blocked at proof: <reason>` and exits 1. After you fix the environment, clear the block with `factory retry .scratch/<feature> set` and restart the run as shown below.

A project with a backend names its backend checkout in `.factory.env`:

```sh
BACKEND_REPO=/srv/appdata/berry/projects/apps/backend
```

A ticket set can name the backend commit it needs with a line in its spec, such as `**Backend commit:** dbb9a47`. If the spec names none and `BACKEND_REPO` is set, the factory pins the backend `main` commit when the run starts. The factory records the commit in `factory/backend-commit` and `run.json`, passes it to agents and the verify skill in `BACKEND_COMMIT`, and `factory status` shows it. A later run or retry uses the recorded commit, not a newer `main`. A project with no backend gets no `BACKEND_COMMIT`.

## 5. Run

Start from the project's clean main checkout:

```sh
tmux new-session -d -s factory-<feature> 'factory run .scratch/<feature>'
factory status .scratch/<feature>
```

Follow the run in the viewer or with `factory status`. After fixing the cause, use `retry` to clear only the affected tickets or `set`. Then restart the run to resume work.

```sh
factory retry .scratch/<feature> <id>|set...
tmux new-session -d -s factory-<feature> 'factory run .scratch/<feature>'
```

**Claude usage limit:** a Claude agent that stops on the usage limit does not fail. The factory reads the reset time from the agent's `rate_limit_event`, waits until 2 minutes after it, and resumes the same session. While it waits, no new job or Claude agent starts, so a parallel job does not hit the same limit. `factory status` shows the reset time. After 3 waits in one agent call, the stage fails. Set `LIMIT_MARGIN_SECS` and `LIMIT_MAX_WAITS` to change the margin and the cap. A Codex agent is not covered: its limit fails the stage.

## How a run works

### Stage 1: build the tickets

One Poteto builder session works in ticket order, one ready ticket at a time. Each branch starts from the integration branch. The builder runs focused tests. The runner checks each merge. Fixes, conflicts, verification and local corrections resume that session. Independent sets can run concurrently.

### Stage 2: review the set

A lens is one read-only review of `git diff main...HEAD` with one skill. Five lenses run in parallel on the same commit. The factory disables native subagent tools so each reviewer covers its own skill without starting extra reviewers.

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
- **Later rounds are checks.** Only lenses with a required finding run. Each checks that its findings are fixed and that the fix added no defect. Reviewers also check related code. An identical report prompts a root-cause investigation.
- The set fails after 15 rounds in one lens stage.
- The round number is the folder number under `logs/set-lenses/`. It keeps counting across proofs and restarts.
- A retry narrows the review only after a completed round and a checked fix on the same revision. Missing reports or a changed integration branch send the change back to all five reviewers.
- Reviewers start fresh. The same builder session compacts after each checked build, conflict resolution, fix, proof and correction. A clean ticket merge adds no conversation, so the build checkpoint covers it. Codex uses its app server and Claude uses `/compact`. Each request can consume quota. Check the stage’s `.compact` file for confirmation. On failure the runner warns and continues with automatic compaction, which defaults to 100k tokens during long stages.

### Stage 3: final proof and landing

1. The builder runs the full test suite.
2. The builder proves the set on a real instance with the project's verify skill. For affected workloads the builder measures baseline and candidate with the performance skill. A missing performance result or applicability decision fails proof. The judge checks the evidence.
3. The judge runs `interrogate` with two reviewer seats. Both seats use the factory's quota recovery and memory settings. Both must return a report from a clean, detached worktree at the verified commit. The builder fixes every finding that `interrogate` keeps.
4. Retro and correct run once (see below).
5. The factory fast-forwards local `main`. One commit marks the tickets done and adds the interrogate reports, with the reasons for dropped findings.

When a proof fix changes code, the lenses review the diff since the commit they passed. After a merge of `main`, they review the whole change. A commit that changes only `.scratch/` keeps the passed stages. A retry on the same commit reuses a passed verification.

### Retro and correct

After proof, a fresh read-only retro checks verification coverage. The result is `current`, `targeted` for a local gap or `full` for shared harness changes and widespread drift. The same builder uses `correct` and, for drift, `maintain-verification-skill`. Unresolved verification drift stops landing. Local commits go back through review and proof. A successful retro and correction run once per landing.

`factory/improvements.json` records the assessment, issues by owner, fixes and reasons for unapplied work. When all findings are external the builder skips correction. Run `factory followups [project-root]` to list factory, shared-skills and upstream issues from reports with owner information. This reads existing evidence. Reconcile it with completed fixes before [preparing separate work](prompts/followups.md).

### Every session stays findable

`retro` reads `factory/logs/`. Each agent's `.log` is its full transcript: `stream-json` for Claude, the `codex exec` output for Codex. No attempt overwrites an earlier log: a later attempt gets `-2`, `-3` and so on. A Codex agent also gets a `.sessions` file that lists its rollout file and those of its subagents in `~/.codex/sessions`. Each interrogate seat keeps its prompt, log and report in `logs/set-proof/<n>/seats/`.

## Roles

Each role is `cli:model[:effort]`. To change a role, set its environment variable when you start the factory.

| Role | Work | Default |
| --- | --- | --- |
| `BUILDER` | Builds, merge conflicts, proof, interrogate seat 2 in a fresh session, fixes after set reviews (with `poteto-mode`), `retro` and `correct` | `codex:gpt-6.3-astra:medium` |
| `REVIEWER` | Four set lenses and interrogate seat 1 | `claude:claude-opus-5-5:medium` |
| `DESIGN_REVIEWER` | The `thermo-nuclear-code-quality-review` lens | `claude:claude-opus-5-5:medium` |
| `JUDGE` | The interrogate parent (needs `interrogate` and `arena`) | `claude:claude-opus-5-5:medium` |

All roles default to medium effort. A Claude role reads its skills from `~/.claude/skills/<skill>/SKILL.md`.
