# Mentions

## Mention a person

`/` → "Mention", or `@`, opens the same kind of inline suggestion field as
[inline tags](../tags-and-blocks/tags-in-content.md), offering the people who
can read the document.

- Atomic inline content displaying the person's name (same BlockNote
  "mentions" pattern as tags).
- Must be handled by every export and import.
- On each save, the server stores mentions in a table
  `(user, document, block)`, backing the person's mentions page (see
  [tags-and-blocks/README.md](../tags-and-blocks/README.md#a-page-of-the-mentions-of-a-person)).

## Notify the person mentioned

Later: notify in Padocs or by email (see
[docs/deployment/](../../../docs/deployment/)), once per mention rather than on
every save.
