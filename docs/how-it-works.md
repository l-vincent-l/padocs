# How it works

## Real-time editing

Each open document has a server process (`Yex.DocServer`) holding its Yjs
state. The browsers join it over a Phoenix channel and send their edits; the
server applies them, sends them to the others and appends them to the
document's history (`Padocs.Document.History`), compacted from time to time.
Edits made offline are kept in the browser (IndexedDB) and sent on
reconnecting; Yjs merges them without conflicts.

## Links to read and to write

A document has at most one link of each kind, in `share_links` (see
`Padocs.Document.ShareLink` and [ADR 0014](adr/0014-share-by-link.md)).
A new link replaces the previous one, which stops working; a link can be
removed.

- **To read**, `/p/<token>`: anyone with it reads the document live, without
  an account, but not its sub-documents. Its readers join
  `y_doc_public:<id>`, where the document's server sends its updates but not
  the editors' awareness (their cursors and addresses). A signed-in reader
  can save it to "Shared with me". See `PadocsWeb.PublicDocumentLive`.
- **To write**, `/w/<token>`: a confirmation page, then `POST /w/<token>`,
  records a reception in `received_links`, which gives the editor role on
  the document and its sub-documents. Signed out, the path is kept in the
  session and the sign-in and registration pages bring back to it. See
  `PadocsWeb.ShareLinkController`.

Renewing or removing a link deletes its receptions in the same transaction,
then tells the DocServers of the documents concerned to read their rights
again (`{:access_reloaded, id}` on `Padocs.Document.members_topic/1`): the
channels that lost the right to write become read-only or stop. Tokens are
filtered from the logs.

## Export

From a document's "⋯" menu:

| Format | Made by |
|---|---|
| PDF | the server: the document as [Typst](https://typst.app) (`YexBlockNote.to_typst/2`), compiled by the `typst` package (a NIF) |
| Markdown, Typst | the server, from the saved snapshot |
| Word (.docx), OpenDocument (.odt) | the browser, from the editor, with BlockNote's `@blocknote/xl-docx-exporter` and `@blocknote/xl-odt-exporter` |

The server exports read the saved snapshot, which can miss the last seconds of
edits (see `Padocs.Document.YPersistence`).
