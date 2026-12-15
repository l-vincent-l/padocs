# A link received among "Shared with me"

## Goal

When a signed-in user opens a shared link (read or write), remember the
document in their "Shared with me" list so they can return to it without
keeping the URL.

## Design notes

- Store separately from `document_memberships` (e.g. a table
  `(user, document, link)`):
  - renewing or removing the link automatically removes the document from
    those users' lists;
  - the owner does not see link visitors mixed in with explicit members.
- Optionally list them in the share panel under a separate "through the link"
  section.
