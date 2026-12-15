# Export a whole instance

Status: **Hesitating.**

## Context

Documents are not encrypted: whoever runs the server can already read them all
in the database, so an instance export adds no new access.

For a mere backup, the database (Litestream or a copy of the SQLite file) and
the files storage are already enough.

## Proposed shape (if built)

Rather than a web page (there is no administrator role in the application
today), provide a release command (`bin/padocs eval`) or Mix task writing one
archive per user in the format defined in [user-archive.md](user-archive.md),
to migrate to another Padocs instance or leave Padocs altogether.
