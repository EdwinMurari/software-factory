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

From the project's clean main checkout, start the agreed ticket set in a detached tmux session:

```sh
tmux new-session -d -s factory-feature 'factory run .scratch/<feature>'
factory status .scratch/<feature>
```

Use the viewer to follow the run, or use `factory status` in the terminal. After fixing a failure, retry the affected tickets, or `set` for a failed set stage:

```sh
factory retry .scratch/<feature> <id>|set...
```

The factory merges each finished ticket into one integration branch, verifies the set one time, and lands it on local `main` in one fast-forward. It does not push, release, or deploy.
