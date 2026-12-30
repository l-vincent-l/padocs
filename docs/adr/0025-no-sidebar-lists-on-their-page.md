# 0025. No sidebar: the lists of the documents on their own page

- **Status**: Superseded by [0026](0026-document-bar-holds-the-document.md)
- **Date**: 2026-12-29

## Context

The page of a document had a sidebar beside it: a rail of icons (new or
import, search, the tree, recent, my documents, shared with me, trash,
preferences) and a column showing one of those lists, resizable and
foldable. Most of the time it showed the tree of the open document, from
its highest parent, which said again what the breadcrumb above the document
already says: the path to it, and the sub-documents of each level (its ›
menus). The other lists were also in the search (`Ctrl+K`), as its filters,
with the same documents. The sidebar took a column of the screen from the
writing, its drawer on a phone, and kept a second way to reach each list,
with its own state and paging to keep in step with the search's.

`/documents` itself had no page: it opened the document opened last (else
a new one), so there was no place to see one's documents without opening
one first.

## Decision

The page of a document has no sidebar. Its bar starts with the way back to
the documents, the root of the breadcrumb ("P Documents ›", the mark alone
on a phone), then the path; on the right, the "+" menu (new document,
sub-document, import), the tree's button, the search, the sync state,
sharing, the "⋯" menu and the preferences.

- **One mark, saying where it leads**: the "P" starts every bar, followed
  by "Documents" when signed in (left out on the list itself, where it is
  the current page) and by the product's name when signed out. The pixel
  "PADOCS" wordmark beside a "P" elsewhere made two logos, and a bare "P"
  did not tell that it led to the documents.

- **The breadcrumb is the navigation** in a tree: the path, and each
  level's sub-documents in its menus.
- **The tree is a panel on demand** (its button, the breadcrumb's menus,
  `Ctrl+\`): beside the document on a large screen, kept open or closed in
  the browser; over it on a small one, closed by Escape, its backdrop or a
  document picked. It is where documents are dragged to be moved or
  ordered. It is always rendered, hidden by CSS, so that its drag and drop
  hook stays live.
- **`/documents` is a page, to find and sort out**: the search
  (`PadocsWeb.SearchModal` with `layout: :page`), opened on the documents
  opened last, with its filters (my documents and shared with me 50 at a
  time, "Show more" listing the next ones; the trash) and tags, and "New
  document". Signing in, leaving a document put in the trash or whose access
  was removed lead there. `?scope=`, `?search=trash` and `?tag=` open it on
  a filter; a tag of a document, clicked, leads there.
- **`Ctrl+K` only switches documents**: the same component as a modal over
  the document, with the field, the documents opened last and the results,
  and a link to the list; no filter, tag or trash, which are the list's, so
  that the two do not say the same thing twice. Escape goes back to the
  document without reloading it. No permanent list of recent documents.

The data loaded follows [ADR 0021](0021-sidebar-lists-what-it-shows.md),
narrowed further: the page of a document holds only the open document, its
ancestors and the sub-documents unfolded, for the breadcrumb and the tree.

## Options set aside

- **Keeping the sidebar, the tree removed from it**: the lists stayed
  duplicates of the search's filters, for a column of the screen.
- **A recent column, always shown**: a list most people glance at only to
  switch documents, which `Ctrl+K` does with the same list and a search.
- **The lists in a modal**: the search is that modal already; a page gives
  them an address (a link to the trash, a bookmark), the back button, and
  a place to land after signing in.
- **The page alone, `Ctrl+K` leading to it**: one surface, but every search
  would leave the document, and going back would load its editor again.
- **The modal and the page the same**, as first built: two ways to the
  same filters, tags and trash, with nothing telling which to use.
- **`/documents` opening the last document**, as before: fast to resume,
  but no way to see one's documents first; the search's recent list is one
  keystroke away from any document.

## Consequences

- The document has the whole width; on a phone there is no drawer.
- Reaching another list from a document takes a step: the logo, or
  `Ctrl+K` and a filter.
- Resuming work takes a click on the list's first document rather than
  none.
- On a phone the preferences are reached from the list of the documents,
  and the tree from the breadcrumb's menus, the bar of a document having no
  room for their buttons; at 320 px the current title in the breadcrumb
  shows only a few letters, the full title being just below.
- A tag of a document, clicked, leaves the document for the list.
- If people miss a permanent list of recent documents, the tree panel is
  the place to grow one, rather than bringing back the rail.
