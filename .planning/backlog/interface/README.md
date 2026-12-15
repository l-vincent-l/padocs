# Interface

## Dedicated specs

- [Table of contents of a document](table-of-contents.md)
- [Sub-documents tree in the sidebar](sidebar-tree.md)
- [Confirmation modals, focus traps, and keyboard navigation](confirmation-modals-and-a11y.md)

## Bugs & visual fixes

### Document actions button turns blank when open

`#document-actions-button` sets
`aria-expanded:bg-primary aria-expanded:text-primary-content`, but the
button's background stays `bg-base-100`, making the `…` icon invisible while
the menu is open.

### Dark theme in BlockNote and matching topbar

`blocknote.tsx` passes `theme="light"` unconditionally to `<BlockNoteView>`
(leaving some Mantine and native controls in light scheme in dark mode), and
`topbar` in `app.js` still uses Phoenix's default `#29d` cyan instead of the
theme's `--color-primary`.

### Share modal public link and "(you)" label

In `#share-modal`, the public URL input and its three action buttons share one
row, truncating the URL; in inherited accesses, `(you)` has no leading space
and disappears when a long email truncates.

### Typography contrast and weight

`DM Mono` at `font-weight: 300` in `text-xs` with `/60` or `/50` opacity can
look thin and low-contrast on non-Retina screens and in dark mode: review
small muted text contrast and weights.

## Layout & mobile

### Reading margins and metadata row on mobile

`px-[54px]` on the document header and skeleton (and in `PublicDocumentLive`)
takes 108 px of horizontal padding on narrow screens: reduce it on small
viewports. Under the title on mobile, tags, the wrapped date, and `#viewers`
split onto up to four lines (leaving the avatar alone on the last line), and
the always-visible tag `×` buttons sit very close to the clickable tag labels.

### Tags under the title on mobile

Many tags take several lines: show the first ones, then `"+N"`, as in the
search results.

### Multi-line document title

`#document-title` is a single-line `<input>`, so even short titles (~30 chars
on desktop, ~15 on mobile) clip sideways instead of wrapping (unlike the
public page's `<h1>`): use an auto-growing `<textarea>`.

## Sidebar, editor & identity UX

### Remember the sidebar's list

The list picked (recent, my documents, shared with me, trash) resets to recent
documents on reload or when the open document goes to the trash: keep it in
the browser, as with the folding of the menu.

### Focus on the title of a new document

On "New document" (or a new sub-document), put focus in its title so the user
can type it at once, with `Enter` moving to the editor body; opening an
existing document keeps focus behavior as today.

### Filter in the move modal

`#move-modal` lists every writable destination without filtering, which does
not scale to large trees or imported vaults: add a search field at the top of
the list.

### Local dates and times

Timestamps (`#last-update`, history, version banner, search cards, trash) are
shown in raw UTC: format them in the browser's timezone (and optionally as
relative time with the exact date in `title`).

### Empty document deletion notice

The countdown icon (`deletion_mark`) only shows in `#tree-panel`, which is
hidden by default: an empty document left briefly can disappear without the
user seeing why. Show the mark in the sidebar's lists too, or explain it
discreetly while the empty document is open.

### Collaborator identity

`#viewers` and `#members` only show the first letter of the email, and the
editor's cursor color (`myColor` in `blocknote.tsx`) is random per load and
does not match the header avatar: derive a stable color per user and align
avatar and cursor colors.

## Auth page & flashes

### Sign-in page simplification and header spacing

`/sign-in` stacks two separate email inputs (`#password-sign-in` and
`#magic-link`): simplify the layout (one email field or tabs for password vs.
sign-in link). Also:
- use a non-breaking space before `?` in French (`"Pas encore de compte ?"`)
  so it does not wrap onto an orphan line;
- hide the redundant "Sign in" link in the navbar on `/sign-in`;
- give the unauthenticated mobile header breathing room between the logo and
  "Sign in".

### Auto-dismiss info flashes

Info toasts ("Signed in", "Public link created") stay pinned in the
bottom-right corner until clicked: dismiss non-error flashes automatically
after a few seconds (pausing on hover, or keeping those with an action link).
