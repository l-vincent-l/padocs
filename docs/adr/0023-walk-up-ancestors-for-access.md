# 0023. Walk up ancestors for access checks, and keep read checks off the write lock

- **Status**: Accepted
- **Date**: 2026-12-11

## Context

After [ADR 0020](0020-search-with-fts5.md) and
[ADR 0021](0021-sidebar-lists-what-it-shows.md), the search and the sidebar no
longer loaded every document a user can read, but opening a document still hit
`readable_by/1` (a top-down recursive CTE enumerating every accessible
document) multiple times per page: in `get_document/2`, `list_ancestors/2`,
`list_recent_documents/2`, and `last_opened/1`. With 20,000 readable
documents, the page of a document gave way first under load (49 ms for the
recent list, 30 ms for `get_document/2`).

In addition, `SqliteRepo.default_options(:transaction)` begins every
transaction `IMMEDIATE` so SQLite and libSQL do not fail on lock upgrades
([ADR 0020](0020-search-with-fts5.md)). Because `Document.authorized/4`
wrapped every check in `Repo.transact/1`, read-only operations
(`list_versions/2`, `version_state/3`, `list_members/2`,
`list_inherited_accesses/2`, `public_link_token/2`) acquired the single global
write lock — in `version_state/3`, holding it while replaying Yjs updates in
the `Yex` NIF. Meanwhile, `memberships(user_id)` and
`documents(owner_id, updated_at)` had no indexes, forcing full table scans
when `ranks/1` or `list_own_documents/2` ran.

## Decision

- **Walk up ancestors for single-document and small-set access checks.**
  Extending `Document.readable/2` from [ADR 0020](0020-search-with-fts5.md):
  - `get_document/2` walks up the document's ancestors in one query
    (`role_up/2`), computing the best role along the chain (`O(depth)` instead
    of `O(readable documents)`).
  - `list_ancestors/2` walks up from `parent_id` and computes inherited roles
    from the root down in one query.
  - `list_recent_documents/2` scans the user's `document_visits` by
    `opened_at desc`, filtering with `readable/2` and computing roles with
    `role_up/2` only for the rows returned.
  - `last_opened/1` checks `user.last_document_id` via `get_document/2` first,
    falling back to `readable_by/1` only when it is unset or no longer
    readable.
- **Keep read-only authorization off `BEGIN IMMEDIATE`, with snapshot isolation.**
  `authorized_read/4` runs `get_document/2`, `Policy.can?/2`, and the follow-up
  reads inside a `mode: :deferred` read-only transaction (supported by both
  `ecto_sqlite3` and `ecto_hrana`), giving a consistent MVCC snapshot without
  acquiring SQLite's write lock. `list_versions/2`, `list_members/2`, and
  `list_inherited_accesses/2` use it; `version_state/3` reads the update rows
  in `authorized_read/4` and replays them in the `Yex` NIF after the read
  transaction closes; `public_link_token/2` checks the role and reads
  `public_token` in a single atomic query. `authorized/4` remains an
  `IMMEDIATE` write transaction for mutations.
- **Index the hot access and listing paths.**
  Add indexes on `memberships(user_id)`, `documents(owner_id, updated_at)`,
  and `documents(parent_id, position)`.
- **Cut redundant work on hot paths.**
  Batch `put_position/3` into a single `UPDATE ... CASE` statement; read only
  `[:id, :title, :deleted_at]` via `Document.get_metadata/1` in
  `YPersistence.unbind/3` instead of decoding the full Yjs snapshot; read
  `History.state_at/2` in one query; stop re-indexing FTS5 when tags change
  (FTS5 queries `documents_tags` at search time); short-circuit empty-list
  helpers; bound `SearchModal`'s `:own`/`:shared` lists to 50 documents, move
  `Document.with_tags/1` into `start_async`, pass explicit assigns to preserve
  LiveView change tracking, and patch instead of navigating when opening a
  search result.

## Options set aside

- **Materialized access closure table (`document_access`).** Would make
  "Shared with me" a direct lookup too, at the cost of maintaining transitive
  rows across every move, share, role change, trash and restore.
- **Caching readable document sets in ETS per user.** Reintroduces memory
  pressure per user and cross-event invalidation bugs.

## Consequences

- Opening a document, reading its ancestors and recent list, and previewing a
  version no longer scale with the total number of readable documents or hold
  SQLite's write lock during read-only work.
- "Shared with me" and the move panel still go through `readable_by/1`, now
  backed by indexes on `memberships(user_id)` and
  `documents(owner_id, updated_at)`.
- Reordering siblings writes once per chunk instead of once per sibling, which
  reduces HTTP round trips on libSQL (`ecto_hrana`).
- Since [0014](0014-share-by-link.md), the walk up the ancestors also looks
  at the links to write received (`received_links`, joined to
  `share_links`), through the macros of `Padocs.Document.AccessSQL`;
  `public_link_token/2` gave way to `share_links/2` and `read_link_token/1`.
