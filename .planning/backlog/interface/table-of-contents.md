# Table of contents of a document

## Goal

Show the headings of the open document, scrolling to a heading on click and
highlighting the heading currently being read as the page scrolls.

## Layout & behavior

- **Wide screens:** in the right margin, a short line per heading (longer for
  higher levels) that unfolds into the heading titles on hover or focus (as
  Notion does).
- **Narrow screens:** a button in the top bar opening the table of contents as
  a panel.
- **Data source:** read live from the editor (BlockNote's blocks, updating as
  anyone edits), with nothing required from the server.
- **Threshold:** only shown when the document has at least two or three
  headings.
- **Heading links:** could also provide "copy link to heading" directly from
  the table of contents.
