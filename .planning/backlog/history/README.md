# History

Ideas from [y/hub](https://github.com/yjs/yhub), Yjs's own server (Redis,
PostgreSQL, S3: too heavy to adopt, see its `API.md`), to build on the
`DocServer` and SQLite.

## Dedicated specs

- [Visual diff between versions](visual-diff.md)
- [Compact v2 update storage](compact-v2-storage.md)

## Smaller items

### Named versions

Let a user name a point of the history ("sent to the client"), to find it
again and compare with it (y/hub's versions).

### Suggestions

A copy of the document where a user proposes changes, accepted or not by an
editor, then merged (y/hub's branches).

### Who wrote what

y/hub's attributions (who inserted or deleted each piece, when) and the undo
of one user's changes need Yjs 14: wait until `yrs` (`y_ex`) and BlockNote
support it.
