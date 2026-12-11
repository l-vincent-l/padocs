# 0024. Index search changes in bounded per-batch transactions

- **Status**: Accepted
- **Date**: 2026-12-11

## Context

[ADR 0020](0020-search-with-fts5.md) decided that `SearchIndex` gathers changes
for 5 s and indexes all pending documents in a single transaction, computing
stems before opening it. That works well for normal editing, where a handful of
documents change per cycle, but breaks down during bulk operations (large
imports, tree purges, or crash recovery):

- Computing stems for all pending documents at once keeps every body and stem
  list in memory simultaneously on a 512 MB container.
- Committing thousands of FTS5 rows in one `BEGIN IMMEDIATE` transaction holds
  SQLite's single write lock for a long stretch, starving concurrent edits and
  readers waiting on writes.
- A transient failure near the end rolls back the entire backlog instead of
  making forward progress.

## Decision

Supersede [ADR 0020](0020-search-with-fts5.md) on the `SearchIndex` transaction
boundary while keeping all other FTS5 decisions from ADR 0020 (schema, Snowball
analysis, BM25 query, snippets, and `BEGIN IMMEDIATE`) in force:

- `SearchIndex` indexes pending document ids in bounded batches of at most 100
  documents (`@batch_size 100`), with one `Search.index_documents/1`
  transaction per batch.
- During periodic updates (`:update`), `SearchIndex` commits one batch and
  immediately reschedules itself (`0 ms`) while more pending ids remain, so the
  GenServer stays responsive and releases SQLite's write lock between batches.
- During `sync/0`, `SearchIndex` drains all currently pending ids sequentially,
  one batch transaction at a time.
- Committed batch ids are removed from the pending set after each successful
  batch. If a later batch fails, earlier batches stay committed, `sync/0`
  returns `:error`, and the remaining ids stay pending for the next retry.

## Options set aside

- **Keep one transaction for all pending ids.** Unbounded memory during stem
  computation and unbounded SQLite write-lock duration on large purges or
  imports.
- **Chunk SQL statements inside a single transaction.** Still holds SQLite's
  write lock for the entire backlog and still buffers all stems in memory if
  prepared upfront.

## Consequences

- Memory usage and write-lock duration during search indexing stay bounded per
  batch even when thousands of documents change or are purged at once.
- `sync/0` is no longer all-or-nothing across batches: when a batch after the
  first fails, already-committed batches remain indexed while the failed batch
  and remaining ids are retried on the next cycle.
- Worth revisiting if batch size needs tuning for remote libSQL latency (each
  batch performs a small fixed number of SQL statements).
