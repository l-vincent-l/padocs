# Performances

Results of the load tests of `loadtest/` (how to run them: its
[README](../loadtest/README.md)), against the production image on 1 CPU and
512 MB, as the Fly.io machine. What remains to do is in the
[planning](../.planning/backlog/performance/README.md).

## Current performance

The latest measure of each test, `--find-limit` with `--hold 30s`. A VU
(virtual user) is one simulated user, with its own connection, who opens a
document to write or read in it, or searches. A VU that writes types a word
every 0.5 to 1.5 s, one update per word (the editor sends one per keystroke).
"Held" is the last step under the thresholds of the scenario.

| Test | Measured | Held | Broke at | What broke |
|---|---|---|---|---|
| One document, every VU writing | 2026-12-11 | 100 VUs, propagation p95 9 ms | 150 | propagation p95 14.8 s (load test itself 100% busy; 200 broke on server before) |
| One document, 10 writers, the others reading | 2026-12-11 | 600 VUs, propagation p95 35 ms | 800 | joining p95 1.58 s |
| Documents of 5 writers, SQLite | 2026-12-11 | 1,000 VUs (200 documents), propagation p95 3 ms | 1,250 | SQLite pool of 3 dropping requests (`DBConnection.ConnectionError`, 138 HTTP 500) during simultaneous reconnects, compactions and FTS5 indexing |
| Documents of 5 writers, libSQL (Hrana) | 2026-12-11 | 1,000 VUs (200 documents), propagation p95 2 ms | 1,250 | joining p95 1.48 s (0 errors, 483 MB, CPU 98%) |
| Search, 200 documents of 1,600 words | 2026-12-11 | 200 VUs, next searches p95 0.11 s (under 44 ms up to 180) | 220 | SQLite pool of 3 dropping requests (147 HTTP 500, 250 MB) |

What limits each one now:

- **One document**: the document's `Yex.DocServer.Worker` broadcasts each
  edit to everyone else, one message per reader: with everyone writing, the
  messages grow as the square of the VUs.
- **Readers of a busy document**: joining slows down first; each join and
  leave sends a presence diff to everyone in the document.
- **Several documents**: on SQLite, the pool of 3 connections
  (`queue_target: 50 ms`) drops requests during bursts of reconnects,
  compactions and FTS5 indexing before memory runs out; the updates of all the
  documents are written by `Padocs.Document.UpdateWriter` in one `INSERT` a
  second. On libSQL (running in a container next to the application, without
  the network latency of Bunny Database), joining slows down near the CPU and
  512 MB memory limits with zero errors.
- **Search**: a search alone takes 10.4 ms mean / 14.0 ms p95 with FTS5 and
  the `memberships(user_id)` index (down from 15.5 ms / 22.1 ms); under load,
  the SQLite pool of 3 connections (`queue_target: 50 ms`) drops requests
  before hitting the 512 MB memory limit.

The details are in the history below.

## History

The measures as they were taken, kept to follow how each change moved the
limits. The numbers of a section may since have been beaten by a later one:
the current ones are in the table above.

### First measures

2026-11-09, 1 CPU, 512 MB, `--find-limit` with `--hold 30s`. A VU that
writes types a word every 0.5 to 1.5 s, one update per word (the editor sends one per keystroke). "Held"
is the last step under the thresholds of the scenario.

| Test | Held | Broke at | What broke |
|---|---|---|---|
| One document, every VU writing | 100 VUs, propagation p95 15 ms | 200 | propagation p95 4.6 s, CPU 100% |
| One document, 10 writers, the others reading | 600 VUs, propagation p95 37 ms | 800 | joining p95 4.5 s (propagation still 78 ms) |
| Documents of 5 writers, SQLite | 1,500 VUs (300 documents, 1,100 edits/s) | 1,750 | joining p95 2.2 s, CPU 100%, 422 MB |
| Documents of 5 writers, libSQL (Hrana) | 1,000 VUs (200 documents), the most tried | | joining p95 27 ms (SQLite: 14 ms) |
| Search, 200 documents of 1,600 words | 10 VUs, first search p95 0.5 s | 20 | first search p95 3.1 s, next ones 1 s, CPU 100% |

One document: the document's `Yex.DocServer.Worker` applies each edit and
broadcasts it to all the others (`broadcast_from`), one after the other: with
everyone writing, the messages grow as the square of the VUs, 34,000 a
second at 200, and its queue keeps growing (164, then 479, 670, 832 messages,
10 s apart). Applying an edit costs Yjs some 20 µs; the broadcast is the
cost. Merging the edits of a few tens of milliseconds into one broadcast, as
the DocServer already does for the awareness, would divide it.

Readers: joining slows down first, while 200 VUs join in 5 s: each join and
leave also sends a presence diff to everyone in the document (not measured
apart yet).

libSQL runs here in a container next to the application, without the
network latency of Bunny Database, which these numbers leave out: each join
reads the database several times.

Search: each opening of the search modal builds the user's own index of all
the documents they can read (0.5 s of CPU here, about 7 MB), and each search
cuts the snippets of its results.

### With the Yjs log and the history

2026-11-10, same machine and steps. Each document being edited now appends
its edits every second (one `INSERT`), saves its excerpt every 10 s, and is
compacted every 60 updates (see `Padocs.Document.History`), where it used to
rewrite its snapshot every 10 s.

| Test | Held | Broke at | What broke |
|---|---|---|---|
| One document, every VU writing | 100 VUs, propagation p95 11 ms | 200 | propagation p95 5.0 s |
| One document, 10 writers, the others reading | 600 VUs, propagation p95 28 ms | 800 | joining p95 1.7 s |
| Documents of 5 writers, SQLite | 1,250 VUs (250 documents) | 1,500 | joining p95 1.7 s, CPU 100%, 398 MB |
| Documents of 5 writers, libSQL (Hrana) | 750 VUs (150 documents) | 1,000 | propagation p95 4.3 s, pool of 10 saturated |
| Search, 200 documents of 1,600 words | 10 VUs, first search p95 0.5 s | 20 | first search p95 4.5 s, next ones 1.1 s |

One document and search: unchanged, the database is not their limit (the
first two ran with an earlier version of the log, two commits a second per
document; they write to a single document).

Several documents: one step lower on SQLite (1,250 VUs against 1,500), two on
libSQL (750 against at least 1,000). The writes went from one every 10 s to
one a second per document: 250 a second at 1,250 VUs. The DocServer waits
for them, and on libSQL each one is an HTTP round trip, through a pool of 10
connections: past that, the DocServers wait for the pool, propagation and
joining follow. On Bunny Database, with the network, the limit will come
sooner.

The first runs also found that a compaction or a merge of the history in a
transaction that reads then writes fails at once with `database is locked`
when another connection wrote meanwhile, which killed the DocServer: they
are now single conditional statements, and a failed write is logged and
tried again at the next flush.

### With one writer for all the documents

2026-11-10, same machine and steps. The DocServers hand their updates over
to `Padocs.Document.UpdateWriter`, without waiting, which appends those of
all the documents in one `INSERT` of many rows a second.

| Test | Held | Broke at | What broke |
|---|---|---|---|
| Documents of 5 writers, SQLite | 1,500 VUs (300 documents), propagation p95 10 ms | 1,750 | out of memory (512 MB), the container killed |
| Documents of 5 writers, libSQL (Hrana) | 1,000 VUs (200 documents), propagation p95 2 ms, the most tried | | |

Back to the limits before the log, and beyond: SQLite holds one step more
(1,500 VUs against 1,250 with the log, 1,500 before it), its limit now
memory rather than the database; libSQL holds the 1,000 VUs tried with a
propagation p95 of 2 ms (4.3 s at 1,000 with a write per document). The
write of all the updates of a second stayed under 200 ms but for 5 of them.
What the DocServers still wait for: the excerpt every 10 s and the
compaction every 60 updates (a few `Slow excerpt` and `Slow compact`
warnings, 200 ms to 1 s, on SQLite at 1,500 VUs).

### With one search index for all the documents

2026-11-13, same machine and steps. `Padocs.Document.SearchIndex` holds one
index of all the documents, built at start, and indexes again those whose
title, body or tags changed, every 5 s with one commit. A search runs in the
caller's process, among the ids of the documents the user can read
(`id: IN [...]`).

| Test | Held | Broke at | What broke |
|---|---|---|---|
| Search, 200 documents of 1,600 words | 40 VUs, first search p95 0.8 s, next ones 0.5 s | 60 | first search p95 3.3 s, next ones 2.7 s, CPU 100% |

At 20 VUs, the first search takes 100 ms at p95 (3.1 s before), as the
opening builds nothing any more; the container stays at 100 MB at rest.
What a search costs now, in the container: 34 ms, of which about 20 ms for
the snippets (0.8 ms each: the French tokenizer goes through the whole
body, about 0.5 µs a word), 2.6 ms for the readable ids and 2.8 ms to load
the documents found.

Measured apart (`tantivy_ex` alone, one core):

| | |
|---|---|
| One opening before: Yjs decode + text, `add_document`, `commit`, 200 documents | 75-120 ms, 8 ms, 180-200 ms |
| Filter by readable ids, per search | about 7 µs an id: 10 ms at 1,000, 38 ms at 5,000, 65 ms at 10,000, 140 ms at 20,000 |
| Memory of an index | 9 MB for 200 documents of 1,600 words (2.6 MB of text), 22-34 MB for 2,000 (24 MB), 57 MB for 20,000 of 200 words (30 MB); plus the writer's 15 MB budget |

Beyond some 5,000 documents readable by one user, the filter would cost
more than the rest of the search: filter by the tree instead (the ids of
each document's ancestors and their owners, indexed, against the user's
memberships).

### Search with FTS5

2026-12-08 and 09, same machine. The index is an FTS5 table in the database
([ADR 0020](adr/0020-search-with-fts5.md)), the French stems computed in
Elixir, the snippets cut in Elixir from the words found by a regular
expression. A search is one query: the matches come best first, and SQLite
keeps the first 20 the user can read, walking up the ancestors of each.
Tantivy measured the same days, from `main`.

`--find-limit --start 20 --step 20 --hold 30s`, 200 documents of 1,600
words, 20 accounts:

| Database | Tantivy | FTS5 |
|---|---|---|
| SQLite | 20 VUs (at 40: p95 0.94 s) | 240 VUs, p95 0.47 s (p95 under 50 ms up to 180); at 280, out of memory |
| libSQL | 20 VUs (at 40: p95 0.67 s) | 160 VUs, p95 0.28 s (at 180: 0.51 s), with the query among the readable ids below |

Past 200 VUs (`--start 40 --step 40 --up-to 600`): 200 VUs held with a p95
of 0.11 s, 240 with 0.47 s, the CPU at 100%; at 280 the container reached
its 512 MB and was killed, every page then failing. About 1.7 MB per VU,
each with its document's page and the search open. Starting at 200 VUs at
once fails instead: 537 HTTP 500 as they all join together, the pool
dropping the requests (see the TODO).

On libSQL, FTS5 searches in the libSQL server's container, which
`loadtest/app.sh` does not limit to 1 CPU: it shows that the search leaves
the application for the database, not what Bunny Database would hold.

A search alone, in the container (`loadtest/search_time.exs`, 320 searches
one at a time), and the index:

| | Tantivy | FTS5 |
|---|---|---|
| 200 documents of 1,600 words: search, mean / p95 | 29.4 ms / 47.9 ms | 15.5 ms / 22.1 ms, among the readable ids |
| 200 documents: index all | 0.3 s, in memory | 0.8 s, in the database |
| 20,000 documents of 170 words: search, mean / p95 | 356 ms / 409 ms | 25.1 ms / 27.6 ms |
| 20,000 documents: at start | index built in 7.3 s, searches incomplete meanwhile | index checked in 0.13 s |
| 20,000 documents: index all again | 8.2 s, in memory | 12 to 18 s, in the database |
| 20,000 documents: container at rest | 94 MB | 61 MB |

The 20,000 documents (`seed.exs` with 2 accounts and 3 paragraphs), all
readable by the second account, are the same database for both, a copy on
disk. The match and its BM25 over the 20,000 documents matching (the seed's
vocabulary has 24 words) take about 30 ms; checking the accesses adds
almost nothing when the first matches are readable.

Before, the search filtered the matches by the ids of the documents the
user can read, a subquery of the recursive query of the accesses: 140 ms a
search there, 90 of them for the ids. A measure of 45.7 ms taken then did
not come out again. That query is faster only for a user who reads few of
the matches: with 20,000 matches and none readable, 80 to 108 ms against
126 to 139 walking up the ancestors of each.

Under load, with 20,000 documents, 5 VUs hold (p95 49 ms) and 10 fail: the
page of a document, p95 2.5 s, which still reads the user's accesses
through the recursive query (the document, the recent ones, the ancestors;
see the TODO), the searches themselves at 44 ms (p50).

Earlier, with `--vus N --duration 1m` (every VU starting at once), FTS5 held
60 VUs and failed at 80: the joins crashed with `DBConnection.ConnectionError`,
the pool of 3 connections dropping the requests waiting more than about
100 ms (`queue_target`, 50 ms by default). With `queue_target: 500`, 80 VUs
ran without error, but the searches went on at 20 a second, as at 100 VUs:
the CPU's limit, against about 15 with Tantivy.

### The sidebar with 20,000 documents

2026-12-09. 20,000 documents of about 170 words (`seed.exs` with 2 accounts
and 3 paragraphs), all at the root and all readable by the second account,
a copy of the same database for both versions; `search.exs` from 5 VUs
(see [ADR 0021](adr/0021-sidebar-lists-what-it-shows.md)).

| | Before | After |
|---|---|---|
| Listing the sidebar, per page | 378 ms for all the readable documents, then 148 ms to group them by parent | 49 ms for the recent ones, under 1 ms for the ancestors and sub-documents |
| Memory of the sidebar, per tab | 39 MB | the documents shown |
| "My documents", "Shared with me", when picked | from the map above | 14 ms and 92 ms for 51 |
| 5 VUs | 31 page loads out of 33 time out | no error, page p50 119 ms |

The searches still failed at 5 VUs there: Tantivy takes 356 ms a search with
20,000 readable documents (see the search with FTS5 above).

### After access indexes, `y_ex` 0.14, and DocServer/LiveView hardening

2026-12-11, same machine (1 CPU, 512 MB), `--find-limit --hold 30s`, after
adding the `memberships(user_id)` and `documents(owner_id, updated_at)`
indexes + ancestor walk ([ADR 0023](adr/0023-walk-up-ancestors-for-access.md)),
`mode: :deferred` read transactions, `y_ex` 0.14 (`Yex.EventBuffer`,
`:hibernate`), dirty-only `:flush` on `DocServer`, and splitting
`Document`/`DocumentLive`.

| Test | Held | Broke at | What broke |
|---|---|---|---|
| One document, every VU writing | 100 VUs, propagation p95 9.1 ms | 150 (step 50) | propagation p95 14.8 s (load test 100% busy) |
| One document, 10 writers, the others reading | 600 VUs, join p95 56 ms, propagation p95 35 ms | 800 | joining p95 1.58 s |
| Documents of 5 writers, SQLite | 1,000 VUs (200 documents), join p95 10 ms, propagation p95 3 ms | 1,250 | 138 HTTP 500 (`DBConnection.ConnectionError` after 125–880 ms on pool of 3), 458 MB |
| Documents of 5 writers, libSQL (Hrana) | 1,000 VUs (200 documents), join p95 18 ms, propagation p95 2 ms | 1,250 | joining p95 1.48 s (0 errors, 483 MB, CPU 98%) |
| Search, 200 documents of 1,600 words (`--start 20 --step 20`) | 200 VUs, first p95 178 ms, next p95 106 ms (under 44 ms up to 180) | 220 | 147 HTTP 500 (`DBConnection.ConnectionError` on pool of 3), 250 MB |

Single-query benchmarks in the container on 200 documents of 1,600 words:

- `loadtest/search_time.exs` (320 searches): **mean 10.4 ms / p95 14.0 ms**
  (was 15.5 ms / 22.1 ms on 2026-12-09 — **33% faster** thanks to the
  `memberships(user_id)` index); full re-index 0.99 s, container at rest 103 MB.
- Individual DB calls: `get_document/2` 0.21 ms, `list_recent_documents/1`
  0.46 ms, `list_children/2` 0.22 ms, `opened/2` 0.17 ms, `top_tags/2` 0.34 ms,
  `search_tags/2` 0.21 ms, `access_rights/1` 0.17 ms.

Why the two SQLite ceiling steps moved slightly lower despite faster queries
and lower memory (~250 MB at 220 search VUs vs. OOM at 280 before):

- **Multi-document SQLite (1,000 vs. 1,500 VUs)**: the 2026-11-10 run used
  in-memory Tantivy (zero SQLite writes for indexing). With FTS5 in SQLite
  (ADR 0020), indexing writes every 5 s share the same 3-connection pool as
  compactions and reconnect waves (`t = 160 s`), hitting `DBConnection`'s
  queue drops (triggered around ~100 ms with the default `queue_target: 50 ms`)
  before memory runs out.
- **Search SQLite (200 vs. 240 VUs)**: same `DBConnection` pool-of-3 drop
  during simultaneous session reconnects (147 HTTP 500 at 220 VUs while RAM
  is only 250 MB / 512 MB). Raising `queue_target` (see
  [planning](../.planning/backlog/performance/README.md)) avoids dropping requests under bursty
  reconnects.

### Memory at rest (VM tables, allocators, Bandit acceptors)

2026-12-11, empty production container (`1 CPU`, `512 MB`). Sizing the BEAM
tables to a 512 MB instance (`+P 65536 +Q 8192 +t 131072` in `rel/vm.args.eex`),
tuning allocators (`+MBas aobf +MEas aobf +MHas aobf +MLmmbcs 1024 +MHmmbcs 512
+MMmcs 0`, `ERL_FULLSWEEP_AFTER=10`), and lowering ThousandIsland's acceptors
from 100 to 16 (`config/runtime.exs`) cut idle memory by a third:

| | Before | After |
|---|---|---|
| Container RSS at rest (`docker stats`) | 56.6 MiB | **38.3 MiB** (−32%) |
| `:erlang.memory(:total)` / `:processes` | 43.1 MB / 15.7 MB | **26.2 MB / 3.5 MB** |
| Idle processes | 524 | **273** |
| Peak RSS during 100-VU single-doc burst (30 s) | 122.7 MiB | **76.1 MiB** (propagation p95 13 ms) |
