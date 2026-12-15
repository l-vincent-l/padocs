# Tags in the content

See [ADR 0015](../../../docs/adr/0015-tags-in-the-content.md).

## Editor UX

- `/` → "Tag" opens a small field at the cursor (like the link popover),
  offering the user's tags (`Document.search_tags/2`) as they type.
- The tag name is typed inside that field, not raw in the text, so it may
  contain spaces.
- `Enter` inserts the chosen tag, or creates it (`Create "…"` offered first
  when it does not exist).
- `Escape` or a click elsewhere cancels and leaves nothing.
- Do **not** use `#` as the trigger: BlockNote turns `# ` at the start of a
  block into a heading, and a field capturing what follows would break it.
  Consider a keyboard shortcut instead (one free in BlockNote and browsers).

## BlockNote representation

- Custom atomic inline content: a chip matching the title's tags, deleted at
  once with `Backspace`, opening the tag's page when clicked.
- Built following BlockNote's "mentions" example: custom inline content +
  suggestion menu.
- No parsing of `#tag` in plain typed text, avoiding false positives (`#1`,
  `#fff`) or misplaced tags.

## Persistence, search & exports

- Every export (Word, ODT, Markdown, Typst, PDF) and the import must handle
  inline tag nodes.
- On each save, the server extracts tags per block via `YexBlockNote` (keeping
  block IDs) and stores them in a table `(tag, document, block)`.

## Separation from document tags

A tag in the text is **not** added to the document's tags (under the title):
- Document tags describe what the whole document is about; a block tag
  describes what that block is about (matching Logseq's split between
  `tags::` and block `#tag`).
- Copying them into document tags would make removal ambiguous, clutter the
  header, and blur the two sections of the tag page.
- They share the same tag entities (one `"budget"` tag), stored separately:
  - the search tag filter finds both (documents carrying it first, then
    documents carrying it in a block, using the block as snippet);
  - the tag's page shows them separately;
  - optionally, show a discreet `"In the text: budget, client"` line under
    the title (excluding tags already on the document) linking to the blocks.
