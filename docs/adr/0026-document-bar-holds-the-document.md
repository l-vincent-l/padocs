# 0026. The bar of a document holds the way around it and the document

- **Status**: Accepted
- **Date**: 2026-12-29

## Context

With the sidebar gone ([ADR 0025](0025-no-sidebar-lists-on-their-page.md)),
everything it held came to the right of a document's bar: the "+" menu (a
new document, a sub-document, an import), the tree's button, the search,
the sync state, the people viewing it, sharing, the "⋯" menu and the
preferences' cog. Eight controls of four kinds (creating, going elsewhere,
this document, the account) side by side, the user's own initial among the
viewers next to the cog that was their account too. And the preferences
always came back to the list of the documents, wherever they had been
opened from.

## Decision

The bar holds, from left to right, where one is and in what state, then
what one can do:

- **On the left, where one is**: "P Documents ›", the path, and right
  after it the state of the sync: a quiet text ("Synced") while all is
  well, a tinted badge when offline or the server is down. It is a state,
  not a control, so it is not drawn like the buttons; a click on it still
  opens the history. The tree has no button of its own: it opens from the
  breadcrumb's menus ("Show in the tree") and with `Ctrl+\`. A button for
  it, after the path, moved with the length of the title; before "P", it
  took a place in every bar for a panel opened now and then, to
  reorganize.
- **On the right, the actions**: the search, set apart; then the other
  people viewing the document, "Share", the "⋯" menu; and at the end the
  user's avatar, their account, opening the preferences. The user is no
  longer among the viewers.
- **Creating and importing go to the list of the documents**: "New
  document", with the imports (files, a folder) in the menu of its arrow
  (`PadocsWeb.DocumentsLive.Import` handles the `DocumentImport` hook's
  events there). A sub-document is created from the "⋯" menu, the
  breadcrumb's "+" or the tree.
- **The preferences come back where they were opened from**: their link
  carries `?return_to=`, a document or the list with its filter; "Back to
  the document" (or "the documents") leads there. Only addresses under
  `/documents` are taken, so the link cannot lead off the site; it survives
  a change of language, which reloads the page with its query.

## Options set aside

- **The "+" menu kept, on the left after "P Documents"**: creating or
  importing from any document, but one more control that has nothing to do
  with the document open.
- **The preferences in the "⋯" menu**: that menu is about the document;
  the account is not.
- **Coming back with the browser's history** (the back button): a change
  of language reloads the preferences, so "back" would land on them again.

## Consequences

- Creating a document unrelated to the one open takes a step: the list,
  then "New document". `Ctrl+K` and "P Documents" are one step away.
- Importing is done from the list: a single file imported opens, an
  archive opens its root.
- At 320 px the current title in the breadcrumb still shows only a few
  letters, the full title being just below.
