<!-- Copy of the master spec in Sekai-Tizen .scratch/pinned-backend-verify/spec.md. This repository owns only the tickets in issues/. -->

# Pinned backend for verification

Status: ready-for-agent

## Problem Statement

The factory proves a Sekai Tizen ticket set with the verify skill, and the verify skill sends every request to the one backend that is live on GL502. Nobody chose that backend for the ticket set. When a ticket set needs a backend change that is committed but not deployed, verification fails, and no fix to the ticket can make it pass.

The Source Review set showed this. The Tizen client stopped sending `capabilities.containers`. Backend commit `dbb9a47` stops requiring it, but the live image is still `1b51f6a`. Every Source Review request got `GRAPHQL_REQUEST_INVALID`. The review lenses then reported the missing live captures as a finding in each round, until the ticket reached the 15-round limit.

The shared live backend causes two more problems:

- Verification writes real household data, so the verify skill must ask before it plays, marks a title watched or edits the watchlist.
- Captures start from whatever state the live service is in, so two runs of the same journey can see different screens.

## Solution

Each verification runs the Tizen build against its own backend. That backend is built from the exact backend commit the ticket set names. It runs as a native process on the GL502 host, outside Docker, with a fresh Postgres database loaded from a fixed seed. The Tizen verifier stays on the Mac and reaches the instance through an SSH tunnel. No backend process, Postgres or backend secret runs on the Mac.

- The ticket set names the backend commit it needs.
- The verify skill starts a backend instance at that commit, seeds it, pairs the browser automatically, drives the journeys, and then removes the instance.
- If the instance cannot start, or reports a different revision, the factory marks the run as blocked and names the reason. It does not spend a review round.
- Verification writes go to the throwaway database only, so journeys that play or edit data need no approval. Real-Debrid is still the real shared account.
- After a ticket set lands, the factory removes its finished ticket worktrees.

## User Stories

1. As the owner, I want each verification to use the backend commit the ticket set needs, so that a backend change that is not deployed can be proved before it is deployed.
2. As the owner, I want verification to stay off the live backend, so that a factory run cannot change my watch history, watchlist or progress.
3. As the owner, I want verification to stay off the live Postgres, so that a newer commit's migrations never change live data.
4. As the owner, I want the verify backend to run natively on GL502, not in Docker and never on the Mac, so that the loop is fast and all backend runtime stays on the server.
5. As the owner, I want verification to start from a fixed seed, so that the same journey shows the same screens on every run.
6. As the owner, I want the seed to contain test data only, so that no personal data is ever copied off the live service.
7. As the owner, I want the browser to pair with the verify backend automatically, so that a verify run needs no approval from me at the admin desk.
8. As the owner, I want the verify backend to read the provider secrets where they already live on GL502, so that no secret is copied, committed or synced.
9. As the owner, I want a clear "blocked" status when the required backend cannot run, so that I know a run is waiting on the environment, not on code.
10. As the owner, I want a blocked run to use no review rounds, so that the 15-round limit counts only real code findings.
11. As the owner, I want `factory status` to show which backend commit a run verified against, so that I can trust the evidence.
12. As the owner, I want finished ticket worktrees removed after landing, so that disk use does not grow with every run.
13. As the owner, I want a bounded backend build cache, so that the shared build output cannot grow without limit. The current backend `target` folder is already 101 GB.
14. As a builder agent, I want one command that starts a backend at a given commit and prints its URL and revision, so that I do not need to know how the backend is built.
15. As a builder agent, I want a second start at the same commit to reuse the binary already built, so that a retry takes seconds, not 97 seconds.
16. As a builder agent, I want builds of nearby commits to reuse the shared build cache, so that only the changed crates compile again.
17. As a builder agent, I want one command that stops the instance and drops its database, so that I can clean up after any failed attempt.
18. As a builder agent, I want the stop command to succeed when the instance is already gone, so that cleanup is safe to repeat.
19. As a builder agent, I want the start command to build from a clean worktree at the exact commit, so that uncommitted work in any backend checkout never enters a verification.
20. As a builder agent, I want the start command to fail with an exact reason (unknown commit, build failure, migration failure, seed failure, health timeout), so that I can fix the right thing.
21. As a builder agent, I want `doctor` to report the instance revision and compare it with the commit the ticket set names, so that I can see a mismatch before I drive.
22. As a builder agent, I want two verify instances to run side by side on different ports and databases, so that parallel checks do not share state.
23. As a review lens, I want the verification evidence to record the backend commit and the seed version, so that I can judge whether the proof matches the ticket set.
24. As a review lens, I want a blocked verification reported as an environment state, not as a finding, so that I do not ask for code changes that cannot help.
25. As the owner, I want a ticket set without a backend commit to keep working, so that sets which need no backend change can still verify.
26. As the owner, I want a ticket set with no backend commit to use the backend `main` commit at the time the run starts, and to record that commit, so that verification is still pinned and repeatable.
27. As a backend developer, I want the seed to live in the backend repository and to follow its migrations, so that a schema change and its seed change are reviewed together.
28. As a backend developer, I want a backend test that applies every migration to an empty database and then loads the seed, so that a broken seed fails in the backend repository, not in a Tizen run.
29. As the owner, I want the existing live verification path removed once the pinned path works, so that there is one way to verify.
30. As the owner, I want the Real-Debrid account still used for real, so that playback and download captures prove the real provider path.

## Implementation Decisions

- **Three repositories.** The backend repository owns the instance command and the seed. The Sekai Tizen repository owns the verify skill wiring. The software-factory repository owns the run states and cleanup. Backend work follows `berry-development` from the backend repository.
- **Host.** The verify backend runs natively on the GL502 host, outside Docker. The owner chose this on 2026-11-22 and ruled out the Mac.
  - The host gets a Rust toolchain (rustup) and one native Postgres service. That Postgres listens only on localhost, on a port that is not 5432, and it is separate from every Postgres container.
  - Each instance creates its own database and drops it when it stops.
  - The live containers, the live database and the live compose project are never touched.
  - Instance state, the shared build output and the binary cache live under the Berry state root, outside the Syncthing source folders.
- **Reaching the instance.** The instance listens only on GL502 localhost. The verify skill on the Mac runs the instance command over SSH and opens an SSH local port forward to the instance port. The Vite proxy points at the forwarded localhost port. No instance port is open on the tailnet, so nobody can send a forged owner header to it.
- **Backend instance command.** It runs on GL502 and has two operations.
  - `up <commit>` resolves the commit in the GL502 backend repository and makes a clean Git worktree at it. It builds a debug binary, or reuses the binary cached for that commit. It creates a new database, runs the migrations and loads the seed. It starts the server on a free localhost port and waits for it to report ready. It prints one line with the port, the revision, the database name and the process ID.
  - `down <id>` stops the process, drops the database and removes the worktree. It also succeeds when the instance is already gone.
- **Builds.** Builds use the debug profile. The release profile uses thin LTO with one codegen unit, and verification does not need its runtime speed. All instance builds share one Cargo target folder, so builds of nearby commits are incremental. Binaries are cached by commit. The cache has a size limit, and when it passes the limit the oldest entries are removed.
- **Measured build cost.** These numbers are from the Mac (10 cores, 24 GB) at backend commit `f8568c0`. GL502 has 8 cores and 15 GB, so expect slower builds. Ticket 04 measures on GL502.
  - A cold debug build takes 97 s and 3.0 GB.
  - A rebuild after a touch of `main.rs` takes 1.5 s.
  - A rebuild after a touch of `playback.rs` takes 4.9 s.
- **Revision.** The running instance reports the commit it was built from. The verify skill compares it with the commit the ticket set names. A mismatch stops verification.
- **Seed.** The seed is test data that the backend repository owns, and it carries a version.
  - One owner.
  - One verify device, paired through the normal pairing flow.
  - A small fixed set of TMDB titles, with watch progress and watchlist rows.
  - A small catalog search subset.
  - No live data is copied.
- **Pairing.** The verify skill approves its own pairing code against the local instance. It sends the owner login header that the admin path checks, and it uses a verify-only pairing admin token. Live pairing is not changed.
- **Secrets.**
  - The verify instance reads the TMDB, indexer manifest, Real-Debrid and LLM gateway secrets from the existing secret files on GL502. Nothing is copied.
  - The signing, encryption and pairing keys are generated for verification only, on GL502, in a state folder with mode 700. They are not the live keys.
  - Live tokens never work against the verify instance, and verify tokens never work against live.
- **Ticket set input.** A ticket set can state the backend commit it needs, as a line in its spec. If no commit is stated, the factory pins the backend `main` commit when the run starts and records it. The commit is stored with the run, so a retry verifies against the same commit.
- **Verify skill.**
  - `launch` starts the backend instance before Vite and points the Vite proxy at the instance URL.
  - `stop` stops both.
  - `doctor` reports the instance revision, the seed version and the commit match.
  - Evidence records the backend commit and the seed version.
  - The rule that verification writes need approval is removed, because writes now go to a throwaway database. The Real-Debrid account is still real.
- **Factory run state.**
  - A new "blocked" state is added for a run that waits on the environment.
  - A verify skill that cannot start its instance exits with a distinct code and reason.
  - The factory records "blocked: <reason>", counts no review round and starts no fixer.
  - `factory retry` resumes a blocked run.
  - `factory status` shows the reason and the backend commit.
- **Worktree cleanup.** After landing, the factory removes the worktrees and merged branches of the landed tickets. A failed or blocked set keeps its worktrees.
- **One path.** When the pinned path works, the live backend proxy target is removed from verification.

## Testing Decisions

- A good test drives a public command and asserts what its user observes: exit status, printed line, HTTP responses and database presence. It never asserts internal steps or file layout.
- **Primary seam.** The backend instance command is the one new seam. Every other part uses it through its printed line.
- **Backend tests.**
  - `up` at a known commit gives a ready instance whose reported revision equals the commit.
  - A GraphQL read returns a seeded title.
  - A second `up` at the same commit does not rebuild.
  - `down` removes the database, and a second `down` succeeds.
  - An unknown commit fails with its exact reason.
  - A separate test applies every migration to an empty database and loads the seed.
  - Prior art: the backend's existing database tests and service tests.
- **Factory tests.**
  - A verify step that exits with the blocked code leaves the run blocked, with the reason, and adds no review round.
  - A retry resumes it.
  - Landing removes the ticket worktrees, and a failed set keeps them.
  - Prior art: `test/factory.test.sh` with its fake agents. The late-result case added on 2026-11-22 is one example.
- **Verify skill proof.**
  - The Source Review journeys run end to end against an instance at backend commit `dbb9a47`, with screenshots and transcripts.
  - `doctor` reports a mismatch when the instance runs a different commit.
  - Prior art: the existing feature journeys under the verify skill.

## Out of Scope

- Deploying any backend commit to GL502, or changing the live containers.
- Running any backend process, Postgres or backend secret on the Mac.
- Copying or snapshotting the live database.
- Verifying AVPlay, HDR, codecs or Tizen APIs. These still need the S95F.
- A separate Real-Debrid account for verification.
- Android client verification.

## Further Notes

- **History reconciled.** On 2026-11-22 the Mac commits were replayed onto GL502 `main` and pushed. The two checkouts and the bare remote now share `main` (`65e55d8`). See backend ticket 01.
- **Host change.** The first version of this spec put the instance on the Mac. On 2026-11-22 the owner moved it to GL502 native. A partial Mac attempt was removed: Homebrew Postgres was uninstalled and the copied secrets file was deleted.
- **Pending ticket.** Source Review ticket 01 is still open. Its last code finding is fixed in `fb89ab3`. Its live captures wait for this work. Its round count is above the limit, so its retry needs a round reset.
- **Unknown.** It is not verified that the Real-Debrid and indexer paths work with an empty database. The compose file suggests they do, because those credentials come from secret files.

## Ticket map

One factory run covers one repository, so the tickets live in three ticket sets with the same name, `pinned-backend-verify`. Blocking edges across repositories are kept by hand.

| Order | Repository | Ticket | Blocked by |
| --- | --- | --- | --- |
| 1 | sekai-backend | 01 Reconcile the Mac backend history with GL502 (done) | None |
| 2 | sekai-backend | 02 Start a pinned backend instance on GL502 | backend 01 |
| 3 | sekai-backend | 03 Seed the instance and pair without the admin desk | backend 02 |
| 4 | sekai-backend | 04 Reuse builds across pinned instances | backend 02 |
| 5 | software-factory | 01 Stop a run as blocked when its environment is not ready | None |
| 6 | software-factory | 02 Remove finished ticket worktrees after landing | None |
| 7 | Sekai-Tizen | 01 Verify against a pinned backend instance | backend 02, backend 03, software-factory 01 |
| 8 | Sekai-Tizen | 02 Prove Source Review on a pinned backend and land it | Sekai-Tizen 01 |
