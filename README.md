# Padocs

**Collaborative documents that are light to host.** Write together in real
time, organize documents in a tree, find them with full-text search, and share
them with your team or by a link, to read or to write. It all runs as a single Elixir
application next to a SQLite file.

![A document in Padocs: the recent documents, its sub-documents shown beside them, tags, a checklist and a table](docs/images/document.png)

## Why Padocs

[La Suite numérique's Docs](https://github.com/suitenumerique/docs) is a great
collaborative editor, but hosting it yourself means running a Django backend,
a Next.js frontend, a Node server for the real-time collaboration, PostgreSQL,
Redis, S3 storage and an OIDC provider. That is a lot for a team, an
association or a small organization that just wants to write together.

Padocs keeps what makes Docs pleasant, the [BlockNote](https://www.blocknotejs.org)
editor and [Yjs](https://yjs.dev) for conflict-free collaboration, and puts
everything else in one [Phoenix](https://www.phoenixframework.org) application:

- **One process, one file.** The documents, accounts and history live in a
  SQLite database. [Litestream](https://litestream.io) can stream it to S3,
  so a crash costs about a second of edits.
- **Small machines.** The reference deployment is one shared CPU and 512 MB of
  memory, suspended when no one is connected.
- **Optional extras.** S3 or Bunny Storage for the images, GitHub or GitLab
  sign-in, a remote libSQL database: each one is turned on by a few
  environment variables.

## Features

- **Real-time editing**: everyone's edits and cursors live, with the people
  who have the document open shown next to its title.
- **Offline**: edits made without a connection are kept in the browser and
  merged when it comes back.
- **Sub-documents**: a tree opened from the document, or shown beside it,
  reordered by drag and drop. Access is inherited from the parents.
- **A list of the documents**: the recent ones, your own, those shared with
  you or the trash, on their own page; the document itself keeps the whole
  width.
- **Search**: full-text search with snippets, with filters (recent, mine,
  shared with me, trash) and tags on the list of the documents, and `Ctrl+K`
  over a document to switch to another.
- **Sharing**: viewer and editor roles per document; a link to read for
  people without an account, and a link to write that makes whoever opens
  it, signed in, an editor of the document and its sub-documents. Renewing
  a link takes back what it gave.
- **History**: every change kept, grouped by minute, then by hour, day and
  week. Any version can be viewed and restored.
- **Trash**: deleted documents come back with their sub-documents.
- **Import and export**: import Markdown, HTML, text and Word files, or a
  folder or a zip of them (an Obsidian vault, a Logseq graph, a Notion
  export…) as a tree of documents, with their images, their tags and the
  links between them. Export to
  PDF (made with [Typst](https://typst.app)), Word, OpenDocument, Markdown and
  Typst.
- **Images**: pasted or dropped in the editor, stored locally, on S3 or on
  Bunny Storage, without their metadata (a photo's GPS position, its camera).
- **Sign-in**: password, a link sent by email, GitHub or GitLab.
- **In French and English**, with a light and a dark theme.

| Search across documents | Share with people or by a link |
|---|---|
| ![The search, with highlighted snippets and tags](docs/images/search.png) | ![The share panel: a member with the editor role and a public link](docs/images/share.png) |

![A sub-document in the dark theme](docs/images/dark.png)

## Try it locally

**With Docker**, nothing else to install:

```sh
git clone <this repository> padocs && cd padocs
HOST_UID=$(id -u) HOST_GID=$(id -g) docker compose up --build
```

The first start takes a few minutes (it compiles the dependencies); the next
ones are quick. The code is mounted in the container:
edit it on your machine, the page reloads.

**Without Docker**, you need Elixir and Node.js:

```sh
npm ci --prefix assets
mix setup
mix phx.server
```

Either way, open [localhost:4000](http://localhost:4000) and create an account. The
emails sent while developing are at [localhost:4000/dev/mailbox](http://localhost:4000/dev/mailbox).
See the [local setup guide](docs/local-setup.md) for the details.

## Documentation

- [Local setup](docs/local-setup.md): prerequisites, first run, tests, sign-in
  with GitHub or GitLab, a libSQL database.
- [Deployment](docs/deployment/README.md): with Docker, Podman, Coolify,
  Kamal or Dokku, on Render, on Fly.io with Litestream, on Bunny; the
  storage of images, emails.
- [Configuration](docs/configuration.md): the environment variables.
- [Concepts](docs/concepts.md): roles and sharing, moving, tags, empty and
  deleted documents, history, offline, finding documents, importing.
- [How it works](docs/how-it-works.md): links to read and to write, exports.
- [Performance](docs/performance.md): the current results of the load
  tests, and their history.
- [Architecture decisions](docs/adr/README.md): why Padocs is built the way
  it is, and the options set aside.
- [Planning](.planning/README.md): what comes next.

## License

Padocs is released under the [MIT license](LICENSE).

The JavaScript served to the browser also bundles BlockNote's "XL" exporters
(`@blocknote/xl-*`), licensed under the GPL-3.0 (or a commercial license):
that bundle as a whole is distributed under the terms of the GPL-3.0, and its
complete source is this repository. BlockNote itself (`@blocknote/core`,
`react`, `mantine`) is under the MPL-2.0.

The fonts in `priv/static/fonts` (DM Mono, IBM Plex Sans, Silkscreen) are under
the SIL Open Font License.
