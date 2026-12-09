# 0021. The sidebar lists only what it shows

- **Status**: Accepted
- **Date**: 2026-12-09

## Context

The page of a document loaded every document its user can read, with their
role on each, into a map: the sidebar drew from it its lists (recent, my
documents, shared with me), the tree of the open document and the
breadcrumb's menus. With 20,000 readable documents, on 1 CPU and 512 MB
(see [performance](../performance.md#the-sidebar-with-20000-documents)),
each page took 378 ms to list them through the recursive query of the
accesses, 148 ms to group them by parent, and held 39 MB per tab: at 5
users, 31 page loads out of 33 timed out.

## Decision

The sidebar's map holds only what the sidebar shows:

- the recent documents (15), as before;
- "My documents" and "Shared with me": the 50 last updated, 50 more for each
  "Show more" (`Document.list_own_documents/2`,
  `Document.list_shared_documents/2`);
- the open document, its ancestors with their roles, and the sub-documents
  of those and of the documents unfolded, read when unfolded
  (`Document.list_children/2`), each with whether it has sub-documents, for
  its arrow.

A sub-document's role is computed from its parent's, without the accesses'
query: it inherits the parent's accesses, so its role is the best of its
parent's, its owner's and its member's. "My documents" are those the user
owns, read without that query too.

## Options set aside

- **Only the documents at the root, all of them**: does not help when
  thousands are at the root, as in the measure.
- **The 50 last, then a link to the search**: simpler, but the list would
  stop short with nothing to go further.
- **Caching all the readable documents between pages**: the 39 MB per tab
  stays, and keeping it right as accesses change is the hard part.

## Consequences

- With 20,000 readable documents, a page lists the sidebar in about 80 ms
  (the recent ones 49 ms, the open document 30 ms, its ancestors and
  sub-documents under 1 ms) instead of over 500, and 5 users open pages
  without error.
- "Shared with me" still goes through the accesses' query, limited to 50:
  92 ms with 20,000 shared documents. So do the recent ones, and the open
  document.
- The move panel still lists all the documents the user can write, when
  opened; the search modal, all those of its scope.
- A document moved under one whose sub-documents are listed is read alone
  to show there; a sub-document created by another user still shows only
  on reload, as before.
