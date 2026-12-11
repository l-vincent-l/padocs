# 0018. Copy an import's external images on the server, guarded against SSRF

- **Status**: Accepted
- **Date**: 2026-12-09 (proposed 2026-11-23)

## Context

An imported file's `![](https://…)` stays an external link: each reader then
loads it from a third party, which sees their address (a tracking pixel),
and the image goes when the site removes it. The browser cannot download
them itself: most sites refuse CORS.

## Decision

The server downloads them during the import into `Padocs.Files`
([0011](0011-image-storage.md)), and the closing message tells the user
("12 external images copied, 2 not reachable"). The download is guarded:

- only `http` and `https`;
- the host resolved once, and refused when private, loopback or
  link-local: no internal services, no cloud metadata;
- the request made to the IP resolved, against DNS rebinding;
- each redirect checked again;
- a size limit and a timeout;
- the type checked by its bytes, as for an upload.

The browser, which parses the imported file, asks the server for each
image block linking to `http(s)://` (`POST /files/copy`, the URL as the
body), at most four at a time, each URL once, and within a 5-minute total
budget per imported document so an import full of slow or dead hosts cannot
block document creation indefinitely (far below the server's 1-hour pending
file cleanup window); the server stores the copy as a file without document,
like the images of a Word file, until the import creates the document
(`Padocs.Files.copy/3`). One not copied — or left past the budget — keeps
its link.

The download (`Padocs.Files.Fetch`) goes through Mint rather than Req: to
connect to the address checked while naming the host for TLS and `Host`,
Req starts a connection pool per host name, kept forever.

Maybe for images pasted by URL in the editor too.

## Options set aside

- **Downloading in the browser**: most sites refuse CORS.
- **Copying after the import, on the server, by reading the document**: the
  browser already holds the blocks, and would have to wait for the document
  to be rewritten under the user's eyes.
- **Req with `connect_options: [hostname: …]`**: a pool per host, never
  freed.

## Consequences

- The server makes requests chosen by users: the guards above are what keep
  it from reaching its own network, and must be tested as such.
- The same guarded download would serve the images embedded in the PDF
  export.
- Only image blocks are copied: an image inline in a paragraph, which
  BlockNote does not make a block, stays a link.
- A user can have the server fetch any public URL: each response is cut at
  10 MB and 15 s, and the copies count in the 200 MB of files without
  document a user may hold.
