# Performance

From the load tests (`loadtest/`, results in
[docs/performance.md](../../../docs/performance.md)), on 1 CPU and 512 MB as the
Fly machine.

## Dedicated specs

- [Broadcast the edits of a document grouped](batched-edit-broadcast.md)
- [Joining a busy document](crowded-document-joins.md)

## Smaller items

### Search on Bunny Database

The FTS5 index ([ADR 0020](../../../docs/adr/0020-search-with-fts5.md)) works on
the libSQL server of `loadtest/` (3.47); check FTS5 and `contentless_delete`
on Bunny Database itself, and measure indexing there (four round trips per
batch, with the transaction held across them).

### The pool drops requests under load

At 80 VUs searching, the pool of 3 SQLite connections drops requests queued
for more than about 100 ms (`queue_target`, 50 ms by default), and joins
crash. With `queue_target: 500` they wait instead: no error, slower. To set,
after checking the other tests with it.

### Search: misspelled words

FTS5 has no fuzzy search: `"reunoin"` finds nothing. A `trigram` table of the
words of the index (a spellfix of our own) would suggest the nearest ones.

### The latency of Bunny Database

Locally, libSQL next to the application is as fast as SQLite (joining 27 ms
at p95 against 14 ms), without the network: each join reads the database
several times, an HTTP round trip each on Bunny. Count the queries of a join,
and measure against a copy of the Bunny deployment (not the real one).

### Load tests on the real hosts

Copies of the two deployments (a Fly app, a Magic Container with its own
database), suspension off on Fly, to measure the network and Bunny Database;
run the load from a laptop or a GitHub Actions runner.
