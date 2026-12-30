# 0027. The quick search looks in the open tree first

- **Status**: Accepted
- **Date**: 2026-12-30

## Context

Since [ADR 0025](0025-no-sidebar-lists-on-their-page.md), `Ctrl+K` over a
document switches to another one: the documents opened last, then a search
of all the documents. The list of the documents searches them all too, with
more (filters, tags, the trash): over a document, the modal said the same
thing with less. Yet searching a tree (an assembly's minutes and their
appendices, a project and its notes) had no place: `Ctrl+F` searches one
page, the list every document.

## Decision

Over a document of a tree (it has a parent or sub-documents), the quick
search looks in that tree first: its root is that of the tree panel, the
highest document of it the user can read, and the search covers the root and
all its documents out of the trash. "In “…”" shows it in the field, like a
filter; under the empty field, the documents of the tree in its order (as
in the tree panel), each sub-document under its parent, indented by depth:
the tree's contents at a glance, rather than recent documents again.

Its ✕, or Backspace in the empty field, widens the search to all the
documents, the documents opened last listed again: `Ctrl+K` still switches
to any document, one key further. Over a document alone, the search covers
all the documents at once, as before. Backspace removes the last filter
shown in the field on the list's search too.

`Padocs.Document.in_subtree/2` narrows a query to the tree (the recursive
`live_subtree` CTE already used to move documents); the full-text search
(`Search.search/4`) and the list of the tree's documents use it, after
`readable/2`, so a document of the tree the user cannot read stays out.

## Options set aside

- **The tree only**: a search limited to it, the list for the rest. Simpler,
  but `Ctrl+K` would no longer switch to any document, its usual job in
  editors, and over a document alone it would search one page.
- **Keeping it as it was**: a search of every document, which the list
  already makes, with its filters.
- **A filter "this tree" on the list**: the list would need to know a
  document it is not about; the modal knows it.

## Consequences

- Over a tree, a document elsewhere takes one key more (Backspace) or "All
  the documents".
- The widening lasts while the modal is open; opened again, it looks in the
  tree again.
