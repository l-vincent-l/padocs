# 0022. Delete the images no version uses, a day after the last edit

- **Status**: Accepted
- **Date**: 2026-12-09

## Context

An image removed from a document stayed stored until the document was
deleted for good ([0011](0011-image-storage.md)): its history may still show
it, and restoring a version must not bring back a broken image. But the
history is thinned out with age (`History.thin/2`): an image inserted then
removed within one range of time is shown by no version once the range is
merged, and its file is kept for nothing.

Three things make deleting it delicate:

- **Undo.** The editor's undo puts an image back with the same URL, from the
  browser, long after the edit: its file must still be there.
- **Copy and paste.** An image copied from one document to another keeps its
  URL: the file belongs to the first document, but the second shows it.
- **Yjs keeps everything.** The updates of the log, even merged, still hold
  the content deleted since; only a state replayed in a `Yex.Doc`, whose
  garbage collection drops it, tells what a point of the history shows.

## Decision

`Padocs.Files.Sweeper` checks, every 15 minutes, up to 20 documents left for
a day and changed since their files were last checked
(`documents.files_checked_at`, claimed by a conditional write, so that two
nodes do not check the same document). For each (`Files.delete_unused/1`):

1. the history is replayed update by update (`History.reduce_states/3`), and
   the ids of `/files/<id>` found in each state are gathered: those of every
   point of the history, and more;
2. a file of the document found in none of them is deleted, rows and bytes,
3. unless the raw log of another document holds its URL (`instr` on
   `document_updates.data`): there, even what was deleted since counts.

## Options set aside

- **At each compaction**, while the document is being edited: an undo could
  then find its image deleted, and the replay would weigh on the DocServer.
- **Only the current state**: restoring a version would bring back broken
  images.
- **A table of the files each document mentions**, kept at each compaction:
  cheaper to query, but one more thing to keep right, and empty for the
  documents never compacted since it was added.
- **Moving a copied image's file to the document it is pasted into**: it may
  be pasted in several.

## Consequences

- An image shown by no version goes about a day after the document's last
  edit; an image copied to another document stays, even once removed from
  both (a leak, never a broken image).
- An undo in a tab left open more than a day, of an image inserted and
  removed within the same range of time, brings back a broken image.
- The search of other documents' logs reads the whole `document_updates`
  table, once per image to delete: rare, but to revisit if the table grows
  large.
- Each document is replayed once per day of rest after edits: its cost grows
  with the number of points of its history, which thinning keeps bounded.
