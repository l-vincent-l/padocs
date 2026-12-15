# State

Living status across sessions. Read this first when resuming work, and update
it when starting, pausing, or finishing a phase.

## Active phase

- **Phase:** _None_
- **Status:** Idle
- **Next action:** Pick the first phase from [ROADMAP.md](ROADMAP.md) /
  [backlog/](backlog/README.md) and create `phases/01-<slug>/PLAN.md`.

## Blockers / open questions

- None currently.

## Recently completed

- Completed layer boundaries and API cleanup: moved Gettext backend to
  `Padocs.Gettext`, broke the `Document` ↔ `Files` cycle via
  `Padocs.Files.Store`, renamed `Padocs.Document.DocServerSupervisor`, replaced
  the global `"documents"` PubSub topic with `Document.user_topic/1`,
  standardized actor-first `(user, ...)` signatures and `Document.changeset/2`,
  and cleaned up LiveView leftovers.
- Set up `.planning/` with `PROJECT.md`, `ROADMAP.md`, `STATE.md`, `phases/`,
  and migrated `TODO.md` into `backlog/` (16 topic directories).
