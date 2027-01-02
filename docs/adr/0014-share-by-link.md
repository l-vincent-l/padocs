# 0014. Share a document by link, to read or to write

- **Status**: Accepted
- **Date**: 2027-01-02 (proposed 2026-11-23)

## Context

The public link (`/p/<token>`) let anyone read a document live, without an
account, but not its sub-documents. An owner created, renewed or removed
it; its token was a column of `documents`. Sharing with a role takes someone
who already has a confirmed account (see
[concepts](../concepts.md#roles-and-sharing)).

Two needs were not covered:

- **inviting people to write** without first asking them to create an
  account and then adding them by email;
- **finding a document again**: a signed-in user who opens a link has to
  keep the link to come back.

## Decision

1. **Two links per document, in a table of their own.** `share_links`
   holds at most one link per document and role: `viewer`, the link to
   read (`/p/<token>`, the former public link), and `editor`, the link to
   write (`/w/<token>`). Whoever may share the document (its owner, or the
   owner of an ancestor) creates, renews or removes each one from the share
   panel. The tokens of the public links are copied into `share_links` by a
   migration; `documents.public_token` is no longer read.
2. **An account to write.** Opening `/w/<token>` signed out leads to sign-in
   or registration, then back to the link; signed in, a confirmation page
   (`POST /w/<token>`) makes the user an editor. The history and the
   cursors keep saying who wrote, and the instance is not opened to
   anonymous writers.
3. **The link to write reaches the sub-documents**, as a member's role does
   ([0006](0006-access-rights-policy-in-docserver.md)): one link shares a
   whole tree. The link to read still shares exactly the page opened.
4. **Receptions, apart from the members.** `received_links` records
   (user, link) when a user joins a link to write, or saves a link to read
   from the public page. A reception of a link to write is a third source of
   the editor role, besides the owner and the members: `Queries.ranks/1`,
   `readable/2` and `role_up/3` walk it up the ancestors like the
   memberships (`Padocs.Document.AccessSQL`). A saved link to read gives no
   role; the document only shows in "Shared with me", opened through its
   public page. Joining gives nothing to who already owns or edits the
   document.
5. **Renewing or removing a link takes back what it gave.** The receptions
   reference the link and are deleted with it, in the same transaction;
   `{:access_reloaded, id}` is broadcast to the DocServers of the subtree
   (for a link to write), which read their rights again and stop the
   channels that lost them, and `{:share_links_changed, id}` to the pages
   showing the links. The share panel lists the editors through the link
   (not the members nor the owners); to exclude one of them, the link is
   renewed and the new one sent to the others.
6. **Leaving.** A user leaves the access a link gave them, from the
   document's menu or from "Shared with me"; they keep a role given
   otherwise. Opening the link again brings it back.

## Options set aside

- **Writing without an account** ("Guest" with a typed name): opens the
  instance to anyone who finds the link, and the history names people the
  instance does not know.
- **Receptions as memberships**: renewing the link could not tell its
  editors from the members added by email, and the owner would see as
  members people they never chose.
- **A link to write limited to the page opened**: a tree would need one
  link per page, and its sub-documents created later would not be shared.
- **Keeping the token in `documents`**: a second column for the link to
  write, and nothing for the receptions to reference.

## Consequences

- The Policy is unchanged, but the role of a user now comes from the owner,
  the memberships and the receptions of links to write, in SQL (`ranks/1`,
  `readable/2`, `role_up/3`, the tree's listings and the moves of
  documents).
- Moving a document out of a tree shared by link drops the inherited write
  link access of the old parent and inherits the new parent's, just as it
  does for memberships; any write link placed directly on the moved document
  stays with it.
- Unconfirmed accounts may join a write link (so a newly registered invitee
  can collaborate right away), and are badged `unconfirmed` in the share
  panel; owners should be aware that an unconfirmed email address has not yet
  been verified, and that link editors see member emails in presence and
  comment resolution and keep ownership of sub-documents they create.
- The token of a link is a secret: `token` is filtered from Phoenix
  parameters, `/p/*` and `/w/*` paths are omitted from HTTP request logs
  (`PadocsWeb.Endpoint.log_level/1`), `/w/<token>` sends
  `referrer-policy: no-referrer`, and `:return_to` lives only in the
  encrypted session cookie and is checked by `PadocsWeb.ReturnTo`.
- `documents.public_token` stays in the database schema for one release so
  that rolling back the migration remains possible (`copy_down/1` restores
  read links and removes only `:viewer` rows) without an immediate
  `DROP COLUMN`; because there is no dual-writing, this release deploys via a
  single-node restart rather than mixed old/new nodes, and the next release
  drops the column.
- Known limits: saved read-link bookmarks are excluded from full-text search
  and tag filters; joining or leaving a link does not live-update "Shared
  with me" in another open tab (same known gap as [0006](0006-access-rights-policy-in-docserver.md));
  magic-link sign-in preserves `:return_to` only in the same browser session.
- Later evolutions, not built: an optional anonymous-editing Stage 2
  (`ADD COLUMN require_account` on `share_links`), sub-documents on read
  links, an expiry date on a link, a link to comment, a limit on the number
  of editors through a link, removing one editor through the link without
  renewing it.
