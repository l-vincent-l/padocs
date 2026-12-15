# Project: Padocs

## Vision

Collaborative documents that are light to host: real-time editing, document
trees, full-text search, history, sharing, and import/export — all running as
a **single Elixir/Phoenix application** next to a SQLite file (or a remote
libSQL database).

## Stack

- **Backend:** Elixir 1.17+ / OTP, Phoenix 1.8, Phoenix LiveView, Bandit,
  Ecto (`ecto_sqlite3` or `ecto_hrana` for libSQL/Bunny Database).
- **Real-time collaboration:** Yjs (`y_ex` / `yrs` NIF) with one supervised
  `YPhoenix.DocServer` per open document, `Phoenix.PubSub`, `Phoenix.Presence`,
  and `:syn`.
- **Editor & frontend:** BlockNote (React/TypeScript) embedded inside LiveView
  hooks, Tailwind CSS v4 + daisyUI v5 (custom brutalist theme).
- **Exports & search:** Typst (`typst` NIF) for PDF, BlockNote XL exporters
  for DOCX/ODT, SQLite FTS5 + Snowball French stemmer (`text_stemmer`).
- **Storage & auth:** Local folder / S3 / Bunny Storage for images, password /
  magic-link / GitHub / GitLab OAuth (`assent`), Swoosh for email.

## Architectural constraints & non-goals

- **Stay light to host:** reference target is 1 shared CPU and 512 MB RAM
  (currently ~38–84 MB at rest), with zero mandatory external infrastructure
  (no Redis, PostgreSQL, or separate collaboration server required).
- **Optional extras via env vars:** S3/Bunny Storage, OAuth providers,
  Litestream, or remote libSQL are opt-in.
- **No Ash framework:** Ecto schemas, queries, and policies are written
  explicitly ([ADR 0004](../docs/adr/0004-ecto-instead-of-ash.md)).
- **Interface i18n:** Gettext with English msgids and French as default
  ([ADR 0012](../docs/adr/0012-gettext-english-msgids.md)).
- **Documented decisions:** architectural choices and rejected options live in
  [docs/adr/](../docs/adr/README.md); see [AGENTS.md](../AGENTS.md) for
  coding and Phoenix conventions.
