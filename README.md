# Software factory

Design the outcome with the user. Brainstorm, then use `grill-with-docs`, `to-spec`, and `to-tickets`. Agree the tickets and their order before starting the factory.

On Berry, install `factory` from the permanent main checkout and link that checkout as the `software-factory` skill:

```sh
ln -sfn /srv/appdata/berry/projects/services/software-factory/bin/factory ~/.local/bin/factory
```

The project's main checkout needs a `.factory.env` file naming its verify skill folder:

```sh
VERIFY_SKILL=.claude/skills/verify-project
```

The verify skill folder contains `SKILL.md` and an executable `verify.sh` with `check` and `test` commands. If the project has no verify skill, use `create-verification-skill` first.

From the project's clean main checkout on Berry, start the agreed ticket set in a detached tmux session:

```sh
tmux new-session -d -s factory-feature 'factory run .scratch/<feature>'
factory status .scratch/<feature>
```

Use the viewer to follow the run, or use `factory status` in the terminal. After fixing a failure, retry the affected tickets:

```sh
factory retry .scratch/<feature> <id>...
```

The factory lands completed tickets on local `main`. It does not push, release, or deploy.
