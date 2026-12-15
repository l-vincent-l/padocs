# Several nodes sharing a database

## Current state

The `fusion-snapshots` branch (not pushed, see its README) keeps `:syn` and
makes saves conditional, merging the saved snapshot on a conflict so no edit
is lost when a partition heals.

- The search index is in the database and shared by the nodes
  ([ADR 0020](../../../docs/adr/0020-search-with-fts5.md), superseded by
  [ADR 0024](../../../docs/adr/0024-bounded-search-index-batches.md)).
- The `durable-server` branch holds the lock-based alternative, set aside
  ([ADR 0008](../../../docs/adr/0008-no-durable-server.md)).

## Remaining work

- Rebase `fusion-snapshots` on `main` (trash, order, roles reloaded by the
  `DocServer`).
- Test the conditional `UPDATE` on libSQL / Bunny Database (`ecto_hrana`).
- Add a custom `:syn` conflict handler before running multiple nodes (see
  [security-and-maintenance/README.md](../security-and-maintenance/README.md#multi-node-syn-conflict-handler)).
