# Deep links to blocks and block pages

## Phase 1: Deep links to blocks

- Add "Copy block link" to the block menu (beside the drag handle).
- Opening `/documents/<id>#<block-id>` opens the document scrolled to that
  block and highlights it.

## Phase 2: Single-block page (editing a block & its sub-blocks)

A dedicated page focusing on one block and its nested children.

### Technical challenge

BlockNote and `y-prosemirror` bind an editor to a whole `Y.XmlFragment`, not
to a single block inside it.

Options to explore:
1. An editor whose changes sync bidirectionally with the block's subtree in
   the document's `Y.Doc`.
2. A full editor hiding all other blocks.
3. As a pragmatic first step, render blocks read-only on tag pages and block
   pages, with a link to edit them in their parent document.
