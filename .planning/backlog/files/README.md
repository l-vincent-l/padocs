# Files

## Against real services

`S3Storage` works end to end on a local SeaweedFS (paste, reload, public link,
`.docx` import, purge deleting the object):
- try it on Tigris (`region: "auto"`);
- try `BunnyStorage` on a real storage zone.

See [docs/local-setup.md](../../../docs/local-setup.md) for the development
environment variables.

## External images beyond imports

External images of an import are copied by the server (`Padocs.Files.Fetch`,
[ADR 0018](../../../docs/adr/0018-copy-external-images.md)), but not:
- an image pasted by URL in the editor;
- an image inline in a paragraph (not a block).

The same guarded download would serve them.

## Bunny Storage pull zone

Bunny Storage currently sends image bytes through the application, because its
API has no signed URLs: serve them via a pull zone with token authentication
when image traffic grows.
