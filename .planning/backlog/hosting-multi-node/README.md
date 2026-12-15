# Hosting and several nodes

See [ADR 0019](../../../docs/adr/0019-several-nodes.md) for the background and
architectural direction.

## Dedicated specs

- [Several nodes sharing a database](shared-database.md)
- [An object store for the log](object-store-log.md)

## Smaller items

### Updates of the other node

Each document has a Yjs log (`Document.History`): two `DocServer`s of a
document, on two nodes, cannot lose each other's edits. Still, a `DocServer`
that only appends does not read the other node's updates until it reloads.
