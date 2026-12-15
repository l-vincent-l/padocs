# Tags and blocks (from Logseq)

Ideas from [Logseq](https://logseq.com), where tags and links point to blocks,
not only to pages. BlockNote has nested blocks (`Tab` indents a block under
the previous one: its `children`, read by `YexBlockNote.to_blocks/1`), and
each block has a stable id (the `id` of its `blockContainer`), which these
features build on.

See [ADR 0015](../../../docs/adr/0015-tags-in-the-content.md) for the design
choices on tags in content.

## Dedicated specs

- [Tags in the content](tags-in-content.md)
- [A page per tag (and tag document)](tag-pages.md)
- [Deep links to blocks and block pages](deep-links-and-block-pages.md)

## Smaller items

### A page of the mentions of a person

Like the tag list page: show the documents and blocks mentioning a person (see
[mentions/](../mentions/README.md)), filtered to those the reader can read;
add a "My mentions" entry in the sidebar.

### References

Logseq's `((block))` embeds a block inside another (edited in either place);
`[[page]]` links a document, and the linked page lists backlinks referencing
it. Consider after [block pages](deep-links-and-block-pages.md), if they hold
up.
