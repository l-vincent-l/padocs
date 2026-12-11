# 0020. Search with SQLite's FTS5, in the database

- **Status**: Superseded by 0024
- **Date**: 2026-12-08

## Context

The search used [Tantivy](https://github.com/quickwit-oss/tantivy) through a
fork of `tantivy_ex`, one index of all the documents in memory
([0010](0010-one-search-index.md)). Of Tantivy, Padocs used BM25 over the
title and the body, a query parser, a prefix on the last word, snippets, and
above all its French analyzer (Snowball stems, accents folded). In
exchange:

- a fork and a NIF to maintain;
- an index in native memory (9 MB for 200 documents of 1,600 words, 57 MB
  for 20,000 of 200), plus the writer's 15 MB, rebuilt at each start, during
  which searches find fewer documents;
- the documents deleted with their parent left in it until the next start;
- an index per node, its changes broadcast to every node
  ([0019](0019-several-nodes.md));
- the readable documents passed as a list of ids, about 7 µs each: 140 ms
  at 20,000;
- the snippets, cut by going through the whole body, about 20 of the 34 ms
  of a search.

SQLite's FTS5 is compiled into the SQLite of `exqlite` (3.54) and of the
libSQL server (3.47, as Bunny Database runs). Its tokenizers know no French
stemming, and a tokenizer of our own would be a C extension, which cannot
be loaded on a remote libSQL server ([0005](0005-sqlite-adapter-and-libsql.md)).

## Decision

- The index is an FTS5 table in the database, `search_index`, contentless,
  of the stems of each document's title and body; `search_documents` keeps
  beside it the text of each body, for the snippets, and the `updated_at` of
  the document when indexed.
- The analysis is done in Elixir (`Search.analyze/1`): words lowercased,
  stemmed by the French Snowball stemmer of
  [`text_stemmer`](https://hex.pm/packages/text_stemmer) (compiled to Elixir,
  checked against Snowball's own corpus), then accents folded: the same
  stems as Tantivy's. FTS5 only splits the stems on spaces.
- A search is one SQL query: the MATCH, ranked by BM25 (a word of the
  title weighing five of the body), with a tag only among the documents
  carrying it, and the first 20 the user can read. FTS5 gives the matches
  best first, and SQLite checks each one by walking up its ancestors
  (`Document.readable/2`) until it has 20: the cost follows the matches
  read, not the documents the user can read.
- The snippets are cut in Elixir (`Snippet`): a regular expression finds
  the words starting like a stem of the query, accents aside, and only those
  are stemmed.
- `SearchIndex` still gathers the changes for 5 s, then indexes them in one
  transaction, the stems computed before it. At start, it indexes the
  documents changed since they were indexed, and removes those deleted.
- The transactions begin `IMMEDIATE`, on SQLite and libSQL
  (`SqliteRepo.default_options/1`): one that read before writing failed at
  once ("Database busy", "database is locked") when the index had written
  in between.

## Options set aside

- **Keep Tantivy.** It ranks better at large scales and offers fuzzy
  search, facets…, of which Padocs uses none; its costs are above.
- **Search in the browser** (an index per user, built from the documents
  they can read, with FlexSearch, MiniSearch, Orama or SQLite in wasm):
  only worth it for an offline mode. It downloads every readable text to
  each device, and keeps it there, a problem on a shared computer.
- **The `fts5-snowball` tokenizer**: a C extension, not loadable on a
  remote libSQL server.
- **Among the ids of the documents the user can read**, a subquery of the
  recursive query of the accesses: its cost grows with them, 90 of the
  140 ms of a search with 20,000 readable documents (25 ms walking up the
  ancestors of the matches). It is faster only for a user who can read few
  of the matches: 80 to 108 ms against 126 to 139 when they read none of
  20,000. The same query computing the ids alone, without the roles, saved
  nothing once written by Ecto.
- **The 200 best matches checked, then a fall back to the readable ids**:
  what SQLite does by itself above, with two paths in the code.
- **No stemming, a prefix on every word**: "statut*" finds "statuts", but
  "art*" finds "article", and "cheval" not "chevaux".

## Consequences

Measured with `loadtest/` on 1 CPU and 512 MB, Tantivy from `main` the same
days (see [performance](../performance.md#search-with-fts5)):

- 200 documents of 1,600 words: 240 users searching hold (p95 0.47 s),
  instead of 20; at 280, the container runs out of its 512 MB.
- 20,000 documents of about 170 words, all readable by the user: a search
  takes 25 ms instead of 356; at start, 0.13 s to check the index instead
  of 7.3 s to build it, searches incomplete meanwhile; the container at
  rest takes 61 MB instead of 94. Under load, the page of a document gives
  way first, at 10 users: it still reads the user's accesses through the
  recursive query.
- A user who can read few of many matching documents pays more: all the
  matches are checked, 130 ms for 20,000 none of which they read.
- On libSQL, the search runs in the database server, no longer in the
  application.
- Nothing to rebuild at start, no index in memory, no broadcast between
  nodes: nodes sharing the database share the index. A change is searchable
  up to 5 s later, as before.
- Indexing writes to the database: 200 documents of 1,600 words take 0.8 s
  (0.3 s with Tantivy), in one transaction. With libSQL, each statement is a
  round trip: a batch is four.
- The database holds a copy of the bodies' text and the index, a few MB
  for 200 documents.
- The query syntax is smaller: words (any of them), `"phrases"`, `-word`;
  no `AND`, `OR`, parentheses or `field:`, which the documentation never
  mentioned; no query is invalid any more.
- The ranking is BM25 over the whole row, the title weighted: to tune if
  results come in a surprising order.
- Worth revisiting if the search must find misspelled words (fuzzy), or the
  documents reach the hundreds of thousands.
