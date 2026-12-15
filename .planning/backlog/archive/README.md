# Archive

## Archive a document

From a document's menu, beside "Move to trash":
- The document leaves the sidebar's lists (my documents, shared with me,
  recent) and search results by default.
- It stays readable by its members and at its links, and is never deleted
  (unlike the trash).
- It moves together with its sub-documents, as with the trash.
- An "Archived" list in the sidebar (like the trash) gives it back
  ("Unarchive").
- Search can still find it via a filter.

## Open decisions

Decide before implementing:
1. **Read-only vs editable:** does an archived document become read-only (the
   `DocServer` refusing edits, as for a reader), or stay editable and only
   hidden?
2. **Permissions:** who may archive a document — only its owners, or its
   editors too?
3. **Scope:** does archiving apply to every member, or only to the current
   user as a personal "hide from my lists"?
