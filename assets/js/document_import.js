// Hook of the file input of a document's menu: each chosen file (Markdown, HTML,
// plain text or Word) is converted to a document by BlockNote, in the browser, and its
// Yjs state sent to the server, which creates the document. A zip is imported
// as a tree of documents (see archive_import.js), and so is a folder, chosen
// by an input with `webkitdirectory`. One file, zip or folder imported alone
// is opened once done (`open_imported`, the server checking it): leaving the
// page sooner would cut the imports still running.
// The BlockNote bundle is only loaded on the first import.
import {toBase64} from "./base64"
import {importArchive, importFolder} from "./archive_import"
import {uploadFile} from "./blocknote/upload"
import {MAX_BYTES, MAX_DOCX_BYTES} from "./import_limits"

export const DocumentImport = {
  mounted() {
    this.el.addEventListener("change", () => this.importFiles([...this.el.files]))
  },

  async importFiles(files) {
    // so that choosing the same file again triggers a change
    this.el.value = ""
    if (files.length === 0) return

    // the menu it was chosen from closes, the whole stays busy until done
    const menu = this.el.closest("[data-import-menu]")
    if (menu) this.js().hide(menu)
    const card = this.el.closest("[data-import]")
    const trigger = card?.querySelector("[aria-expanded]")
    if (trigger) this.js().setAttribute(trigger, "aria-expanded", "false")
    this.js().setAttribute(card, "aria-busy", "true")
    // the documents to open: each file's, each zip's or the folder's root
    const ids = []
    const folder = this.el.hasAttribute("webkitdirectory")

    try {
      const {toYjsState} = await import("./blocknote/convert")

      if (folder) {
        const reply = await importFolder(this, files, {toYjsState, uploadFile})
        if (reply?.root_id) ids.push(reply.root_id)
      } else {
        for (const file of files) {
          const reply = /\.zip$/i.test(file.name)
            ? await importArchive(this, file, {toYjsState, uploadFile})
            : await this.importFile(file, toYjsState)
          const id = reply?.root_id || reply?.id
          if (id) ids.push(id)
        }
      }
    } finally {
      this.js().removeAttribute(card, "aria-busy")
    }

    if ((folder || files.length === 1) && ids.length === 1) {
      this.pushEvent("open_imported", {id: ids[0]})
    }
  },

  async importFile(file, toYjsState) {
    const format = importFormat(file.name)
    const maxBytes = format === "docx" ? MAX_DOCX_BYTES : MAX_BYTES

    if (file.size > maxBytes) {
      return this.push("import_failed", {name: file.name, reason: "too_large", max_bytes: maxBytes})
    }

    try {
      const content = format === "docx" ? await file.arrayBuffer() : await file.text()
      const {state, fileIds, missingImages, copiedImages, uncopiedImages} = await toYjsState(content, format)

      return await this.push("import_document", {
        name: file.name,
        state: toBase64(state),
        file_ids: fileIds,
        missing_images: missingImages,
        copied_images: copiedImages,
        uncopied_images: uncopiedImages,
      })
    } catch (error) {
      console.error(error)
      return this.push("import_failed", {name: file.name, reason: "unreadable"})
    }
  },

  push(event, payload) {
    return new Promise(resolve => this.pushEvent(event, payload, reply => resolve(reply || {})))
  },
}

function importFormat(name) {
  if (/\.docx$/i.test(name)) return "docx"
  if (/\.html?$/i.test(name)) return "html"
  return "markdown"
}

