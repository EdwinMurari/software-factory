---
name: software-factory
description: Use when the user wants to design a ticket set and run the software factory on it.
---

# Software factory

Brainstorm the outcome with the user, then use `grill-with-docs`, `to-spec`, and `to-tickets`. Agree the tickets and their order with the user before starting the factory.

In the project's main checkout, start `factory run .scratch/<feature>` in a detached tmux session. On Berry, that checkout must be under `/srv/appdata/berry/projects`, or the run viewer cannot list it. For a separate clone, use `/srv/appdata/berry/projects/<group>/<project>-<feature>`, never `work/`. Follow the run with `factory status .scratch/<feature>` or the viewer. After fixing a failure, use `factory retry .scratch/<feature> <id>...`, or `factory retry .scratch/<feature> set` for a failed set stage. Run Berry projects on Berry. The Mac runs Mac-only repositories only: the factory refuses a Syncthing copy of a Berry project.
