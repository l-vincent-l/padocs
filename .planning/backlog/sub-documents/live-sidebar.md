# Live sidebar for other users

## Problem

When another user adds or moves a sub-document of the open document, or when a
user gains or loses access to documents (a member changed on an ancestor, a
document moved), the sidebar's lists and the tree of sub-documents only change
on reload: only the open document reacts.

## Proposed approach

Broadcast on a per-user topic that their documents changed, so subscribed
LiveViews can refresh the affected sidebar lists and sub-document tree in real
time.

## Notes

- Coordinates with [Layer boundaries and API cleanup](../security-and-maintenance/layer-boundaries-and-cleanup.md)
  (which also aims to avoid broadcasting all document lifecycle events on a
  global `"documents"` PubSub topic).
