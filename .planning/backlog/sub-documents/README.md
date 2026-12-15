# Sub-documents

## Dedicated specs

- [Live sidebar for other users](live-sidebar.md)

## Smaller items

### Hierarchy in the lists

The search results and the sidebar's lists (my documents, shared with me,
recent) are flat: show the titles of the parents under each, as in the move
panel.

### Performance

Rights on "Shared with me" and the move panel still come from the top-down
recursive CTE (`readable_by/1`), plus one query per user concerned on a member
change (`move_document/4` now computes role diffs over the moved subtree in
O(1) queries).

`get_document/2`, `list_ancestors/2`, `list_recent_documents/2`, and
`last_opened/1` now walk up ancestors instead
([ADR 0023](../../../docs/adr/0023-walk-up-ancestors-for-access.md)), and
`SearchModal`'s scopes are capped at 50; measure again on large trees.
