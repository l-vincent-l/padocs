# Import

## Open what is imported

An imported file becomes a document, listed in "My documents" but neither
opened nor among the recent ones: open it (the last one, when importing
several files), or list the imported documents in the flash.

## Import a Padocs archive

Paired with [Export all of a user's documents](../export/user-archive.md): use
its manifest to restore the tree, order, tags, and Yjs state when present,
taking precedence over what the folder paths say.

## Import on the server

Run imports in a background task so the browser tab can close. The server
would need its own Markdown and HTML parser writing BlockNote's Yjs structure,
and would not read Word files. Worth it for very large archives only.

## Progress of an archive or folder import

Importing a zip or a folder currently only sets `aria-busy` on the
new-document button (a small spinner in place of the chevron): show how many
documents have been imported out of the plan, and let the user cancel.
