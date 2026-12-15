# A link to write

See [ADR 0014](../../../docs/adr/0014-share-by-link.md).

## Goal

In the share panel, beside the read-only public link, offer a second link
granting the `editor` role — renewable or removable by an owner just like the
read link.

Removing the link immediately disconnects/downgrades its active editors, just
like removing a member.

## Open decisions

1. **Account requirement:** does writing via link require signing in (so
   history and cursors attribute edits to a real user), or can anonymous
   visitors edit as a "Guest" after typing a display name on first visit
   (leaving the instance open to anyone holding the link)?
2. **Sub-document scope:** does the write link cascade to sub-documents (like
   a member's role), or apply only to the single document (like the public
   read link)?
