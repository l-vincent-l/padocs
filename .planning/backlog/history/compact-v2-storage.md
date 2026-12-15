# Compact v2 update storage

## Goal

Shrink stored Yjs updates and snapshots by ~30–50%.

## Technical direction

`y_ex` 0.13+ exposes `Yex.convert_update_format_v1_to_v2/1` and
`Yex.merge_updates_v2/1`.

## Blockers & dependencies

- `Files.mentioned_ids/1` and `mentioned_elsewhere?/2` currently scan raw v1
  binaries directly and would need to decode v2 updates or track file
  references separately.
- Verify migration / backwards compatibility with existing v1 rows stored in
  `documents` and `document_updates`.
