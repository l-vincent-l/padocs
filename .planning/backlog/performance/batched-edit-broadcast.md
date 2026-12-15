# Broadcast the edits of a document grouped

## Problem

The document's `Yex.DocServer.Worker` applies each edit and broadcasts it to
everyone else at once (`broadcast_from`): with everyone writing, messages grow
as the square of the users, and 200 writers in one document saturate the CPU
(34,000 messages/s; 100 hold with propagation 15 ms at p95).

Applying an edit costs Yjs about 20 µs: the broadcast is the real cost.

## Proposed approach

Merge the edits of a few tens of milliseconds (`Yex.merge_updates`) into one
broadcast, as the `DocServer` already does for awareness (`:flush_awareness`).

## Constraints & verification

- The sender must still not receive its own edit back.
- Measure before and after with `loadtest/editing.exs`.
