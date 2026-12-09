# Performances

Results of the load tests of `loadtest/` (how to run them: its
[README](../loadtest/README.md)), against the production image on 1 CPU and
512 MB, as the Fly.io machine. What remains to do is in the
[TODO](../TODO.md#performance).

## Current performance

The latest measure of each test, `--find-limit` with `--hold 30s`. A VU
(virtual user) is one simulated user, with its own connection, who opens a
document to write or read in it, or searches. A VU that writes types a word
every 0.5 to 1.5 s, one update per word (the editor sends one per keystroke).
"Held" is the last step under the thresholds of the scenario.

| Test | Measured | Held | Broke at | What broke |
|---|---|---|---|---|
| One document, every VU writing | 2026-11-10 | 100 VUs, propagation p95 11 ms | 200 | propagation p95 5.0 s |
| One document, 10 writers, the others reading | 2026-11-10 | 600 VUs, propagation p95 28 ms | 800 | joining p95 1.7 s |
| Documents of 5 writers, SQLite | 2026-11-10 | 1,500 VUs (300 documents), propagation p95 10 ms | 1,750 | out of memory (512 MB), the container killed |
| Documents of 5 writers, libSQL (Hrana) | 2026-11-10 | 1,000 VUs (200 documents), propagation p95 2 ms, the most tried | | |
| Search, 200 documents of 1,600 words | 2026-11-13 | 40 VUs, first search p95 0.8 s, next ones 0.5 s | 60 | first search p95 3.3 s, next ones 2.7 s, CPU 100% |

What limits each one now:

- **One document**: the document's `Yex.DocServer.Worker` broadcasts each
  edit to everyone else, one message per reader: with everyone writing, the
  messages grow as the square of the VUs.
- **Readers of a busy document**: joining slows down first; each join and
  leave sends a presence diff to everyone in the document.
- **Several documents**: on SQLite, memory rather than the database; the
  updates of all the documents are written by `Padocs.Document.UpdateWriter`
  in one `INSERT` a second. libSQL ran in a container next to the
  application, without the network latency of Bunny Database.
- **Search**: the CPU, of which the snippets take most (about 20 of the 34 ms
  of a search).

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

The searches still fail at 5 VUs there: Tantivy takes 356 ms a search with
20,000 readable documents (see the search with FTS5, not merged yet).
