# Concepts

The rules of Padocs that using it does not always tell: who may do what, how
tags are shared, what becomes of an empty or deleted document, and what the
history keeps. How the server does it: [How it works](how-it-works.md).

## Roles and sharing

A document has three roles:

| Role | Read | Write (text, title, tags, sub-documents) | Share, move, trash |
|---|---|---|---|
| Owner | yes | yes | yes |
| Editor | yes | yes | no |
| Viewer | yes | no | no |

Whoever creates a document owns it, a sub-document included: an editor who
adds one under a shared document owns it.

**Sub-documents inherit.** A role on a document applies to all its
sub-documents, at any depth: sharing a document shares its whole tree. A user
with several roles on a document (given on it, and inherited from a parent)
has the best of them. The owner of a document is thus also owner of the
sub-documents others created under it, *by inheritance*: they may share,
move or trash them too.

**Sharing** is done by an owner, from the share panel, with someone who
already has an account, its address confirmed. The panel lists the members of
the document, and below them the accesses it inherits from its parents, which
are changed on those parents. The changes apply at once, also to the people
who have the document open: someone removed is sent away from it, someone who
becomes a viewer can no longer type.

**Links** (see [How it works](how-it-works.md#links-to-read-and-to-write),
and [ADR 0014](adr/0014-share-by-link.md)). Whoever can share a document
gives it, from the share panel's "Links" section, up to two links, each
created, copied, renewed or removed there:

- **The link to read** gives anyone with it the right to read the document,
  without an account, but not its sub-documents. A signed-in reader can save
  it to their "Shared with me"; it gives them no role.
- **The link to write** makes whoever opens it, signed in to an account, an
  editor of the document *and of its sub-documents*, as a role would. Signed
  out, they sign in or register first, then come back to the link. Those
  who already own or edit the document gain nothing. The editors through
  the link are not members: the panel lists them apart, and they find the
  document in "Shared with me", marked as reached through a link.

Renewing or removing a link takes back at once what it gave, also from the
people who have the document open; to exclude one editor through the link,
renew it and send the new one to the others. Someone who received a link
can leave the access it gave, from the document's "⋯" menu or from "Shared
with me", and keeps any role given otherwise; opening the link again brings
it back.

## Moving and ordering

- **Under another document**: whoever can share a document (its owner, maybe
  by inheritance) can move it under a document they can write. It then
  inherits the accesses of its new parent instead of the old one's, as do its
  sub-documents: moving changes who can read them.
- **To the root**: only its owner itself, not by inheritance, since an owner
  by inheritance would lose it there.
- **Among its siblings**: whoever can write the parent can reorder its
  sub-documents (drag and drop, before or after another). The accesses do not
  change. The documents at the root have no order.

A document cannot go under itself nor under one of its sub-documents.

## Tags

- **Shared by everyone.** A tag is a label: the same label is the same tag on
  every document carrying it, whoever put it there. Case does not count:
  "Urgent" and "urgent" are one tag. A label is trimmed, its inner spaces
  collapsed, and cut at 40 characters.
- **Seen through the documents.** A user only sees the tags of the documents
  they can read: in the suggestions, the search, the most used tags.
- **Its color comes from its label**, always the same, so that it tells
  nothing about who else uses the tag.
- **Who puts them**: whoever can write a document adds or removes its tags.
  A tag no document carries any more is deleted.
- **In the search**, clicking a tag lists the documents carrying it; the tags
  offered first are those the user searched the most, then those on the most
  documents.

## Life of a document

**An empty document goes away by itself.** A document with neither title,
text nor sub-document is deleted for good a few seconds after the last person
leaves it, without going to the trash: so that "New document" leaves nothing
behind when nothing is typed. The tree shows it while it is open (a cross
in a dotted ring), then while it is being deleted (a ring emptying). An empty
document with sub-documents is kept.

**The trash.**

- Its owner, maybe by inheritance, puts a document in the trash, from its "⋯"
  menu; its sub-documents go with it. Nobody reads them then, members and
  links included; restored, the links work again.
- The trash lists the documents a user owns, maybe by inheritance, deleted
  with none of their parents: a sub-document deleted along with its parent
  shows under it, not apart.
- **Restoring** a document brings back the sub-documents deleted with it, with
  their accesses. **Deleting for good** removes it, its sub-documents, their
  history and their images. The trash is never emptied automatically.
- **Images removed** from a document stay while a version of its history
  shows them, so that restoring it brings them back; once none does, they
  are deleted a day after the document's last edit, unless another document
  shows them too (copied there).
- The trash is one of the filters of the list of the documents (Trash); a
  document is restored or deleted for good there.

## History

Every edit is kept. The history shows points of time, coarser as they age: a
minute for the last hour, an hour for the last day, a day for the last 30
days, a week before. Whoever can read a document reads its history; a point is
shown in place of the document, read only.

**Restoring** a point, by whoever can write the document, puts its text back
as a new edit, synced to everyone: nothing is lost, the state before the
restoring stays in the history. The title and the tags are not part of it.

## Working offline

The documents opened are kept in the browser (IndexedDB), so that the edits
made without a connection are kept there and sent on reconnecting; Yjs merges
them with the others' without conflicts. A document read through a public
link is not kept.

The state of the sync follows the path in the bar ("Synced", the history
on a click); at the bottom of the screen, a message shows only when
something is wrong:

| Shown | Meaning |
|---|---|
| Offline | the connection is lost; the edits are kept on this device |
| Syncing | connected again, the missed edits being exchanged |
| The server does not answer | the document's server could not start; the page tries again by itself |
| Synced | for a moment, once all is well again |

## Finding documents

The page of a document has no sidebar: the document has the whole width (see
[ADR 0025](adr/0025-no-sidebar-lists-on-their-page.md)).

- **The list of the documents** (`/documents`: "P Documents" at the start
  of every bar, where signing in leads) shows the documents the user opened
  last, the last first, and searches them all. Its filters list their own
  documents, those shared with them (the last updated first, 50 at a time:
  "Show more" lists the next ones) or their trash, and its tags the
  documents carrying them; "New document" creates one, and the menu beside
  it imports (see below). A tag of a document,
  clicked, opens it on that tag.
- **The breadcrumb**, at the top of the document, gives the path to it,
  from its highest parent. Each › after a document lists that document's
  sub-documents, with "New sub-document" for those who can write it; after
  the open document, "…" lists its own sub-documents, or "+" creates the
  first one. A long path scrolls sideways.
- **The tree** of the open document, from its highest parent, opens on
  demand ("Show in the tree" in the breadcrumb's menus, `Ctrl+\`): beside the document on a large screen, where the
  browser keeps it open or closed; over it on a small one. It is the place
  to drag documents to move or reorder them.
- **The quick search** (the magnifier in the bar, `Ctrl+K`), over the
  document, looks through the titles, the text and the tags of the
  documents the user can read. Over a document of a tree, it looks in that
  tree first, from its highest document the user can read ("In “…”" in the
  field, the documents of the tree listed under it in its order, each
  sub-document under its parent); its ✕, or Backspace
  in the empty field, widens it to all the documents. Over a document alone,
  it opens on the documents opened last. Filters, tags and the trash are the
  list's ("All the documents", at its foot).

## Importing

The menu beside "New document", on the list of the documents, imports
files: Markdown, HTML, text and Word files, each one a document, and zip archives, each one a tree of
documents. It also imports a folder, as a zip of it would be: browsers pick
either files or a folder, hence two entries. The files are converted in the browser by BlockNote, the editor's
own parser: an imported document reads as if typed in the editor, and the
server needs no converter of its own. The tab must stay open until the
import ends.

The images an imported file links to on other sites (`![](https://…)`,
`<img src="https://…">`) are copied by the server, as images of the
document: its readers do not load them from there, which would tell that
site who reads it, and they stay when the site removes them. The server
only reaches public addresses, never its own network, and takes images
only, of 10 MB at most. One it cannot copy (unreachable, not an image)
stays a link. The message closing the import counts both.

An archive or a folder, such as an Obsidian vault, the export of a Notion
workspace, a Logseq graph, or any folder of documents:

- **One root.** Everything goes under one document: the folder alone at the
  top of the archive, or else a document named after the archive. Putting
  it in the trash removes the whole import at once.
- **Folders and files.** A folder holding documents becomes a parent
  document, each Markdown, HTML, text or Word file a document under it. A
  file and a folder of the same name side by side (`Page.md` and `Page/`,
  as Notion exports) make one document: the file's content, the folder's
  documents under it. The id Notion adds to names is dropped from titles.
  Sub-documents come by title.
- **Front matter.** The `title` and `tags` (or `tag`) of a file's YAML front
  matter, as Obsidian, Hugo or Jekyll write it, or of the properties opening
  a Logseq page (`title:: …`, `tags:: …`), give the document's title and
  tags; the rest is dropped. Only those two keys are read, as an inline
  list (`[a, "b c"]`), a dashed one, separated by commas, or as Logseq's
  links (`[[a]], [[b c]]`).
- **Images.** Those a Markdown or HTML file links to (`![](img/a.png)`,
  `![[a.png]]`, `<img src>`) are uploaded, when found in the archive, by
  their path relative to the file or else by their name. Each is uploaded
  once per document using it. The images of Word files are uploaded as for
  a Word file alone.
- **Left out.** Hidden and system files (`.obsidian/`, `.DS_Store`,
  `__MACOSX/`) silently; other formats, unsafe paths (`..`, absolute),
  files too large (2 MB, 10 MB for Word), and everything past 1,000
  documents are counted in the message closing the import, and listed in
  the browser's console. The archive takes at most 200 MB.
- **Links between files** become links to their documents: `[[Page]]`,
  `[[Page|text]]` and `[[Page#Heading]]` (Obsidian, Logseq), found by the
  file's name or the document's title, whatever the case;
  `[text](other.md)` and `<a href="other.html">` (Notion, any Markdown or
  HTML), by their path relative to the file, else by the file's name.
  Logseq's namespaces (`[[a/b]]`, the file `a___b.md`) are found too. The
  heading of a link is dropped: it leads to the document's top. A link to a
  file not in the archive stays as written. The links of Word files are
  not read.
- **Interrupted.** Images are uploaded just before their document is
  created. Those of an import stopped before (the tab closed) are deleted
  after an hour; until then they count in the 200 MB of images without
  document a user may hold, past which an import's images are refused.
