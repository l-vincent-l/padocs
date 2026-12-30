// Every BlockNote variable our theme sets (blocknote.css) must be one that
// BlockNote defines: an unknown custom property is silently ignored, and
// BlockNote 0.59 renamed them all (--bn-colors-* before), which left the
// editor white in the dark theme without any error.
import {test} from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import path from "node:path"
import {fileURLToPath} from "node:url"

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const ours = fs.readFileSync(path.resolve(__dirname, "../js/blocknote/blocknote.css"), "utf8")
const theirs = fs.readFileSync(
  path.resolve(__dirname, "../node_modules/@blocknote/react/src/editor/theme.css"),
  "utf8",
)

const defined = names => new Set([...names.matchAll(/(--bn-[\w-]+)\s*:/g)].map(m => m[1]))

test("the editor theme only sets variables BlockNote defines", () => {
  const known = defined(theirs)
  const set = [...defined(ours)]

  assert.ok(set.length > 0, "no BlockNote variable found in blocknote.css")
  assert.deepEqual(
    set.filter(name => !known.has(name)),
    [],
    "unknown to BlockNote (renamed in an upgrade?)",
  )
})

test("the editor background follows the page's theme", () => {
  assert.match(ours, /--bn-background-color-editor:\s*var\(--color-base-100\)/)
})
