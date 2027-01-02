# Architecture decision records

Each file here records one decision that shaped Padocs: the situation, what
was chosen, what was set aside and why, and what follows from it. They keep
the reasons that the code and the commits do not tell, so that a choice can
be revisited knowingly when its reasons stop holding.

## Writing one

- Copy [template.md](template.md) to the next number,
  `NNNN-short-title.md`, and add it to the list below.
- Write it with the change it records, in English, as the rest of `docs/`.
- A record is not rewritten once accepted. When a decision changes, write a
  new record, and mark the old one `Superseded by NNNN`.
- Statuses: `Proposed`, `Accepted`, `Rejected` (an option tried and set
  aside, worth recording so that it is not tried again blindly),
  `Superseded by NNNN`.

How a feature is used belongs in the other pages of `docs/`
([concepts](../concepts.md), [how it works](../how-it-works.md)); a record
says why it is built that way, and may link to them.

## Records

| # | Decision | Status | Date |
|---|---|---|---|
| [0001](0001-record-architecture-decisions.md) | Record architecture decisions | Accepted | 2026-11-23 |
| [0002](0002-one-application-one-sqlite-file.md) | One Phoenix application next to a SQLite file | Accepted | 2026-10 |
| [0003](0003-one-docserver-per-document.md) | Yjs and BlockNote, one DocServer per open document | Accepted | 2026-10 |
| [0004](0004-ecto-instead-of-ash.md) | Ecto written by hand instead of Ash | Accepted | 2026-10-26 |
| [0005](0005-sqlite-adapter-and-libsql.md) | ecto_sqlite3 for SQLite, ecto_hrana for libSQL | Accepted | 2026-10-21 |
| [0006](0006-access-rights-policy-in-docserver.md) | Access rights in one Policy, held live by the DocServer | Accepted | 2026-10-26 |
| [0007](0007-delete-empty-documents.md) | Delete empty documents when their DocServer stops | Accepted | 2026-10-14 |
| [0008](0008-no-durable-server.md) | Keep :syn, not durable_server, to place DocServers | Rejected | 2026-11-06 |
| [0009](0009-one-writer-for-updates.md) | One process writes the updates of all documents | Accepted | 2026-11-10 |
| [0010](0010-one-search-index.md) | One search index for all documents | Superseded by 0020 | 2026-11-13 |
| [0011](0011-image-storage.md) | Images on a local folder, generic S3 or Bunny Storage | Accepted | 2026-11-13 |
| [0012](0012-gettext-english-msgids.md) | Interface through Gettext, English msgids, French by default | Accepted | 2026-11-13 |
| [0013](0013-generic-code-in-own-namespaces.md) | Generic code kept in YPhoenix and YexBlockNote, not published | Accepted | 2026-10-13 |
| [0014](0014-share-by-link.md) | Share a document by link, to read or to write | Proposed | 2026-11-23 |
| [0015](0015-tags-in-the-content.md) | Tags in the content, apart from the document's tags | Proposed | 2026-11-18 |
| [0016](0016-archive-format.md) | Archive of a user's documents: front matter and a manifest | Proposed | 2026-11-23 |
| [0017](0017-administrator-role.md) | The administrator role comes from ADMIN_EMAILS, on a confirmed address | Accepted | 2027-01-02 |
| [0018](0018-copy-external-images.md) | Copy an import's external images, guarded against SSRF | Accepted | 2026-12-09 |
| [0019](0019-several-nodes.md) | Several nodes: conditional saves, then the log in an object store | Proposed | 2026-11-23 |
| [0020](0020-search-with-fts5.md) | Search with SQLite's FTS5, in the database | Superseded by 0024 | 2026-12-08 |
| [0021](0021-sidebar-lists-what-it-shows.md) | The sidebar lists only what it shows | Accepted | 2026-12-09 |
| [0022](0022-delete-images-no-version-uses.md) | Delete the images no version uses, a day after the last edit | Accepted | 2026-12-09 |
| [0023](0023-walk-up-ancestors-for-access.md) | Walk up ancestors for access checks, and keep read checks off the write lock | Accepted | 2026-12-11 |
| [0024](0024-bounded-search-index-batches.md) | Index search changes in bounded per-batch transactions | Accepted | 2026-12-11 |
| [0025](0025-no-sidebar-lists-on-their-page.md) | No sidebar: the lists of the documents on their own page | Superseded by 0026 | 2026-12-29 |
| [0026](0026-document-bar-holds-the-document.md) | The bar of a document holds the way around it and the document | Accepted | 2026-12-29 |
| [0027](0027-quick-search-looks-in-the-tree-first.md) | The quick search looks in the open tree first | Accepted | 2026-12-30 |
