# Export all of a user's documents

See [ADR 0016](../../../docs/adr/0016-archive-format.md) for the archive format
and rationale.

## Goal

From Preferences, let a user export a `.zip` of all documents they own:
- folders following the document tree;
- each document in Markdown alongside its images;
- YAML front matter (`title`, `tags`, `id`, `created`, `updated`), following
  the Obsidian/Hugo/Jekyll convention so the archive is usable elsewhere,
  individual files keep their tags when moved, and tags containing spaces can
  be quoted (no separate tags file unreadable by other tools).

## Manifest & lossless re-import

Include a JSON manifest holding what front matter does not:
- parents by `id`;
- order of sub-documents;
- path of each Yjs state (if included).

When importing a Padocs archive back (see
[import/README.md](../import/README.md#import-a-padocs-archive)), the
manifest takes precedence over path inference.

Maybe include the Yjs state of each document too, so re-importing is lossless
(Markdown loses some blocks and styles).

## Inline tags convention

Tags in the content (see [tags-and-blocks/tags-in-content.md](../tags-and-blocks/tags-in-content.md))
are written `#tag`, or `#[[two words]]` as in Logseq — not in the front
matter, which holds only the document's own tags.

## Execution & scope

- Build the archive in a background task, giving the user a link (or an email)
  when ready, since an account may hold thousands of documents.
- Documents shared with the user stay out by default, or are included via an
  option.
