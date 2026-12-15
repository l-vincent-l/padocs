# Export

## Dedicated specs

- [Export all of a user's documents](user-archive.md)
- [Export a whole instance](instance-export.md)

## Smaller items

### Images in the PDF

Images are currently links, not embedded:
- those stored by `Padocs.Files` could be read from storage and embedded;
- external ones could be downloaded through `Padocs.Files.Fetch`, guarded as
  for an import.

### Up-to-date server exports

PDF, Markdown, and Typst exports read the saved snapshot, which can miss the
last few seconds of edits: ask the running `DocServer` for its state, or flush
it first.

### Fonts in the Word file

The DOCX exporter's embedded fonts (Inter, Geist Mono) are left out because
its `Buffer` polyfill is missing once bundled. Embed them by loading the font
files ourselves.

### Accessible PDF

The `typst` package only offers PDF/A standards, not PDF/UA-1, which Typst
0.15 supports.
