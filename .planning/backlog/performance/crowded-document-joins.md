# Joining a busy document

## Problem

With 10 writers and the others reading, 600 users hold, but at 800 joining
takes 4.5 s at p95 (while propagation is still 78 ms) as 200 users join in
5 s.

## Hypothesis

Each join and leave sends a presence diff to everyone in the document.

## Next steps

1. Measure the presence diff cost separately.
2. Batch or limit presence updates for a crowded document.
