// Converts a file's content to the Yjs state of a document, as the editor
// (blocknote.tsx) stores it: BlockNote parses it into blocks, written into the
// editor's XML fragment. A Word file is first converted to HTML by mammoth,
// its images uploaded to the server. The images linked on other sites are
// copied by the server (copyImage), so that readers do not load them from
// there.
// Loaded on demand by the DocumentImport hook (document_import.js).
import { BlockNoteEditor } from "@blocknote/core";
import { blocksToYDoc } from "@blocknote/core/yjs";
import * as Y from "yjs";
import { copyImage, uploadFile } from "./upload";

// The fragment the editor syncs (see withCollaboration in blocknote.tsx, and
// Padocs.Document.Body on the server).
const FRAGMENT = "document-store";

export type ImportFormat = "markdown" | "html" | "docx";

/**
 * The Yjs state of a document holding `content`: Markdown (or plain text) or
 * HTML as a string, a Word file (.docx) as its bytes. The images of a Word
 * file are uploaded to the server, without document until the import
 * creates it: `fileIds` are theirs, `missingImages` counts those left out
 * (refused by the server, e.g. too large or of a type it does not take).
 * The images on other sites are copied the same way: `copiedImages` counts
 * those copied, `uncopiedImages` those left as links (not reachable, not
 * an image…).
 */
export async function toYjsState(
  content: string | ArrayBuffer,
  format: ImportFormat,
): Promise<{
  state: Uint8Array;
  fileIds: string[];
  missingImages: number;
  copiedImages: number;
  uncopiedImages: number;
}> {
  // Not mounted: only its schema and parsers are used.
  const editor = BlockNoteEditor.create();
  let fileIds: string[] = [];
  let missingImages = 0;
  let blocks;

  if (format === "docx") {
    const html = await docxToHtml(content as ArrayBuffer);
    ({ fileIds, missingImages } = html);
    blocks = await editor.tryParseHTMLToBlocks(html.html);
  } else if (format === "html") {
    blocks = await editor.tryParseHTMLToBlocks(content as string);
  } else {
    blocks = await editor.tryParseMarkdownToBlocks(content as string);
  }

  const copied = await copyExternalImages(blocks);
  fileIds = fileIds.concat(copied.fileIds);

  const ydoc = blocksToYDoc(editor, blocks, FRAGMENT);
  const state = Y.encodeStateAsUpdate(ydoc);
  ydoc.destroy();
  return {
    state,
    fileIds,
    missingImages,
    copiedImages: copied.copied,
    uncopiedImages: copied.uncopied,
  };
}

// Images copied at once, and total time spent copying external images for one
// document (far below the server's 1-hour pending-file cleanup window).
const COPY_CONCURRENCY = 4;
const COPY_BUDGET_MS = 5 * 60 * 1000;

type Block = { type: string; props?: Record<string, unknown>; children?: Block[] };

// Points the image blocks of `blocks` (and their children) linking to
// another site to their copy on the server; one not copied keeps its link.
// A URL found several times is copied once.
async function copyExternalImages(
  blocks: Block[],
): Promise<{ fileIds: string[]; copied: number; uncopied: number }> {
  const images: Block[] = [];
  const walk = (list: Block[]) =>
    list.forEach((block) => {
      const url = block.props?.url;
      if (block.type === "image" && typeof url === "string" && /^https?:\/\//i.test(url)) {
        images.push(block);
      }
      walk(block.children ?? []);
    });
  walk(blocks);

  const urls = [...new Set(images.map((block) => block.props!.url as string))];
  const copies = new Map<string, { id: string; url: string } | null>();
  const deadline = Date.now() + COPY_BUDGET_MS;
  let next = 0;

  const worker = async () => {
    while (next < urls.length) {
      const url = urls[next++];
      const remaining = deadline - Date.now();
      if (remaining <= 0) {
        copies.set(url, null);
        continue;
      }
      try {
        copies.set(url, await copyImage(url, AbortSignal.timeout(remaining)));
      } catch (error) {
        console.warn(`image ${url} not copied`, error);
        copies.set(url, null);
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(COPY_CONCURRENCY, urls.length) }, worker));

  for (const block of images) {
    const copy = copies.get(block.props!.url as string);
    if (copy) block.props!.url = copy.url;
  }

  const done = [...copies.values()];
  return {
    fileIds: done.filter((copy) => copy !== null).map((copy) => copy!.id),
    copied: done.filter((copy) => copy !== null).length,
    uncopied: done.filter((copy) => copy === null).length,
  };
}

// The HTML of a Word file, its images uploaded to the server and linked by
// their URL. One left out is removed, rather than inlined as a data URL,
// which would swell the document past what the server accepts.
async function docxToHtml(
  bytes: ArrayBuffer,
): Promise<{ html: string; fileIds: string[]; missingImages: number }> {
  const { default: mammoth } = await import("mammoth");
  const fileIds: string[] = [];
  let missingImages = 0;

  const { value } = await mammoth.convertToHtml(
    { arrayBuffer: bytes },
    {
      convertImage: mammoth.images.imgElement(async (image) => {
        try {
          const { id, url } = await uploadFile("/files", await image.readAsArrayBuffer());
          fileIds.push(id);
          return { src: url };
        } catch (error) {
          console.warn("image left out of the import", image.contentType, error);
          missingImages++;
          return { src: "" };
        }
      }),
    },
  );

  const doc = new DOMParser().parseFromString(value, "text/html");
  doc.querySelectorAll('img[src=""]').forEach((img) => img.remove());
  return { html: doc.body.innerHTML, fileIds, missingImages };
}
