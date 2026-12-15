# Visual diff between versions

## Goal

Highlight insertions and deletions between two history points in the document
history panel.

## Technical direction

`y_ex` 0.14 adds byte-compatible Yjs snapshots (`Yex.Snapshot.encode_v1/1`)
and `Yex.XmlText.to_delta/3` with `"ychange"` marks, which could highlight
insertions and deletions between two history points.

## Trade-offs & open questions

- Requires `skip_gc: true` on documents, trading off larger snapshots and
  stored state.
- Measure snapshot size growth and decide how to handle existing documents
  created with GC enabled.
