// Tests the inline theme / palette / layout initializer script in
// lib/padocs_web/components/layouts/root.html.heex.
import {test, describe} from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import path from "node:path"
import vm from "node:vm"
import {fileURLToPath} from "node:url"

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const rootTemplatePath = path.resolve(
  __dirname,
  "../../lib/padocs_web/components/layouts/root.html.heex",
)
const template = fs.readFileSync(rootTemplatePath, "utf8")
const scriptMatch = template.match(/<script>\s*([\s\S]*?)\s*<\/script>/)
if (!scriptMatch) throw new Error("Inline preference script not found in root.html.heex")
const inlineScript = scriptMatch[1]

function makeButton(attrName, value) {
  const attrs = new Map()
  const key = attrName.replace(/^data-/, "").replace(/-([a-z])/g, (_, c) => c.toUpperCase())
  return {
    dataset: {[key]: value},
    setAttribute: (k, v) => attrs.set(k, String(v)),
    getAttribute: k => attrs.get(k) ?? null,
  }
}

function runRootScript({
  stored = {},
  darkMode = false,
  storageThrows = false,
} = {}) {
  const rootAttrs = new Map()
  const root = {
    hasAttribute: k => rootAttrs.has(k),
    getAttribute: k => rootAttrs.get(k) ?? null,
    setAttribute: (k, v) => rootAttrs.set(k, String(v)),
  }

  const buttons = {
    "[data-phx-theme]": [
      makeButton("data-phx-theme", "system"),
      makeButton("data-phx-theme", "light"),
      makeButton("data-phx-theme", "dark"),
    ],
    "[data-phx-palette]": [
      makeButton("data-phx-palette", "braun"),
      makeButton("data-phx-palette", "prune"),
    ],
    "[data-phx-layout]": [
      makeButton("data-phx-layout", "sheet"),
      makeButton("data-phx-layout", "full"),
    ],
  }

  const store = new Map(Object.entries(stored))
  const localStorage = {
    getItem(k) {
      if (storageThrows === true || storageThrows === "get") throw new Error("SecurityError")
      return store.has(k) ? store.get(k) : null
    },
    setItem(k, v) {
      if (storageThrows === true || storageThrows === "set") throw new Error("QuotaExceededError")
      store.set(k, String(v))
    },
    removeItem(k) {
      if (storageThrows === true || storageThrows === "remove") throw new Error("SecurityError")
      store.delete(k)
    },
  }

  const winListeners = new Map()
  const windowObj = {
    addEventListener(event, fn) {
      if (!winListeners.has(event)) winListeners.set(event, [])
      winListeners.get(event).push(fn)
    },
    dispatch(event, payload = {}) {
      for (const fn of winListeners.get(event) || []) fn(payload)
    },
  }

  let isDark = darkMode
  const mediaListeners = []
  const matchMedia = () => ({
    get matches() {
      return isDark
    },
    addEventListener(event, fn) {
      if (event === "change") mediaListeners.push(fn)
    },
  })

  const context = vm.createContext({
    document: {
      documentElement: root,
      querySelectorAll: selector => buttons[selector] || [],
    },
    window: windowObj,
    localStorage,
    matchMedia,
  })

  vm.runInContext(inlineScript, context)

  return {
    root,
    store,
    buttons,
    window: windowObj,
    setDarkMode(value) {
      isDark = value
      for (const fn of mediaListeners) fn()
    },
  }
}

describe("root.html.heex preference script", () => {
  test("initializes default theme, palette and layout and syncs aria-pressed", () => {
    const env = runRootScript({darkMode: false})

    assert.equal(env.root.getAttribute("data-theme"), "light")
    assert.equal(env.root.getAttribute("data-theme-source"), "system")
    assert.equal(env.root.getAttribute("data-palette"), "braun")
    assert.equal(env.root.getAttribute("data-layout"), "sheet")

    assert.equal(env.buttons["[data-phx-theme]"][0].getAttribute("aria-pressed"), "true")
    assert.equal(env.buttons["[data-phx-palette]"][0].getAttribute("aria-pressed"), "true")
    assert.equal(env.buttons["[data-phx-palette]"][1].getAttribute("aria-pressed"), "false")
    assert.equal(env.buttons["[data-phx-layout]"][0].getAttribute("aria-pressed"), "true")
    assert.equal(env.buttons["[data-phx-layout]"][1].getAttribute("aria-pressed"), "false")
  })

  test("restores saved values and sanitizes unknown palette/layout values", () => {
    const saved = runRootScript({
      stored: {"phx:theme": "dark", "phx:palette": "prune", "phx:layout": "full"},
    })
    assert.equal(saved.root.getAttribute("data-theme"), "dark")
    assert.equal(saved.root.getAttribute("data-theme-source"), "user")
    assert.equal(saved.root.getAttribute("data-palette"), "prune")
    assert.equal(saved.root.getAttribute("data-layout"), "full")

    const invalid = runRootScript({
      stored: {"phx:palette": "neon", "phx:layout": "wide"},
    })
    assert.equal(invalid.root.getAttribute("data-palette"), "braun")
    assert.equal(invalid.root.getAttribute("data-layout"), "sheet")
  })

  test("responds to phx:set-* events, storage events and system theme changes", () => {
    const env = runRootScript({darkMode: false})

    env.window.dispatch("phx:set-palette", {target: {dataset: {phxPalette: "prune"}}})
    assert.equal(env.root.getAttribute("data-palette"), "prune")
    assert.equal(env.store.get("phx:palette"), "prune")
    assert.equal(env.buttons["[data-phx-palette]"][1].getAttribute("aria-pressed"), "true")

    env.window.dispatch("phx:set-layout", {target: {dataset: {phxLayout: "full"}}})
    assert.equal(env.root.getAttribute("data-layout"), "full")
    assert.equal(env.store.get("phx:layout"), "full")
    assert.equal(env.buttons["[data-phx-layout]"][1].getAttribute("aria-pressed"), "true")

    env.setDarkMode(true)
    assert.equal(env.root.getAttribute("data-theme"), "dark")

    env.window.dispatch("storage", {key: "phx:palette", newValue: "braun"})
    env.window.dispatch("storage", {key: "phx:layout", newValue: "sheet"})
    assert.equal(env.root.getAttribute("data-palette"), "braun")
    assert.equal(env.root.getAttribute("data-layout"), "sheet")
  })

  test("still applies attributes and installs listeners when localStorage throws", () => {
    const env = runRootScript({storageThrows: "set"})

    assert.equal(env.root.getAttribute("data-theme"), "light")
    assert.equal(env.root.getAttribute("data-palette"), "braun")
    assert.equal(env.root.getAttribute("data-layout"), "sheet")

    // Listeners must still be registered and functional despite QuotaExceededError
    env.window.dispatch("phx:set-theme", {target: {dataset: {phxTheme: "dark"}}})
    env.window.dispatch("phx:set-palette", {target: {dataset: {phxPalette: "prune"}}})
    env.window.dispatch("phx:set-layout", {target: {dataset: {phxLayout: "full"}}})

    assert.equal(env.root.getAttribute("data-theme"), "dark")
    assert.equal(env.root.getAttribute("data-palette"), "prune")
    assert.equal(env.root.getAttribute("data-layout"), "full")
    assert.equal(env.buttons["[data-phx-theme]"][2].getAttribute("aria-pressed"), "true")
    assert.equal(env.buttons["[data-phx-palette]"][1].getAttribute("aria-pressed"), "true")
    assert.equal(env.buttons["[data-phx-layout]"][1].getAttribute("aria-pressed"), "true")

    // Even if every localStorage operation throws (e.g. blocked storage)
    const blocked = runRootScript({storageThrows: true})
    assert.equal(blocked.root.getAttribute("data-palette"), "braun")
    assert.equal(blocked.root.getAttribute("data-layout"), "sheet")
  })
})
