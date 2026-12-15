# An object store for the log

## Idea

Store document logs in a local folder by default, or S3 if configured, under
`doc/<id>/<n>`:
- Conditional writes (`If-None-Match`, `If-Match`) play the part of the
  conditional `UPDATE`.
- The object store acts as the backup.
- The database keeps only the relational data.

## Scope

- Define a storage interface for the log.
- Implement local and S3 adapters (using `Req`).
- Provide a migration path for existing logs.

## Explicit non-goals

Not a SQLite file per document, nor rewriting Litestream in Elixir (see
[ADR 0019](../../../docs/adr/0019-several-nodes.md)).
