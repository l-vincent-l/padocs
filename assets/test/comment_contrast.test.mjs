// Verifies that commented text (.bn-thread-mark) and selected/highlighted text
// (::selection / [data-show-selection]) have clear visual contrast in both
// light and dark modes of the Atelier Braun and Atelier Prune palettes.
import {test, describe} from "node:test"
import assert from "node:assert/strict"
import {execFileSync} from "node:child_process"
import fs from "node:fs"
import os from "node:os"
import path from "node:path"
import {fileURLToPath, pathToFileURL} from "node:url"

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const appCssPath = path.resolve(__dirname, "../css/app.css")
const blocknoteCssPath = path.resolve(__dirname, "../js/blocknote/blocknote.css")

function bundleBlocknoteCss(filePath, seen = new Set()) {
  const real = fs.realpathSync(filePath)
  if (seen.has(real)) return ""
  seen.add(real)

  const dir = path.dirname(real)
  const css = fs.readFileSync(real, "utf8")
  return css.replace(/@import\s+(?:url\(\s*)?["']([^"']+)["']\s*\)?\s*;/g, (_, spec) => {
    const target = spec.startsWith(".")
      ? path.resolve(dir, spec)
      : fileURLToPath(import.meta.resolve(spec, pathToFileURL(real).href))
    return bundleBlocknoteCss(target, seen)
  })
}

// Extracts the theme custom-property blocks and ::selection rule from app.css
// without needing Tailwind to compile @plugin/@import directives first.
function extractThemeCss() {
  const appCss = fs.readFileSync(appCssPath, "utf8")
  const blocks = []

  // Convert daisyUI theme blocks for light and dark into plain CSS selectors
  // so `--color-base-100` and `--color-base-content` resolve in standalone HTML.
  for (const match of appCss.matchAll(
    /@plugin\s+"daisyui\/packages\/bundle\/daisyui-theme"\s*\{([\s\S]*?)\n\}/g,
  )) {
    const body = match[1]
    const nameMatch = body.match(/name:\s*"(light|dark)"/)
    if (!nameMatch) continue
    const vars = body.match(/--[\w-]+:\s*[^;]+;/g) || []
    const selector =
      nameMatch[1] === "light" ? ':root, [data-theme="light"]' : '[data-theme="dark"]'
    blocks.push(`${selector} {\n${vars.join("\n")}\n}`)
  }

  // Include structural token blocks (:root, [data-theme=...], [data-palette="prune"])
  for (const match of appCss.matchAll(
    /(?:^|\n)((?::root,\s*\n)?\[data-theme="(?:light|dark)"\](?:\[data-palette="prune"\])?\s*\{[\s\S]*?\n\})/g,
  )) {
    blocks.push(match[1])
  }

  // Verify ::selection itself uses --color-selection-bg in app.css
  const selectionMatch = appCss.match(/::selection\s*\{[\s\S]*?\}/)
  assert.ok(selectionMatch, "::selection rule missing from app.css")
  assert.match(selectionMatch[0], /--color-selection-bg/)

  return blocks.join("\n\n")
}

function findBrowser() {
  const candidates = [
    process.env.CHROME_BIN,
    "google-chrome",
    "google-chrome-stable",
    "chromium",
    "chromium-browser",
  ].filter(Boolean)

  for (const bin of candidates) {
    try {
      execFileSync(bin, ["--version"], {stdio: "ignore"})
      return bin
    } catch {
      // try next candidate
    }
  }
  return null
}

function parseRgb(colorStr) {
  const srgb = colorStr.match(
    /color\(srgb\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)(?:\s*\/\s*([\d.]+))?\)/,
  )
  if (srgb) {
    return {
      r: Number(srgb[1]) * 255,
      g: Number(srgb[2]) * 255,
      b: Number(srgb[3]) * 255,
      a: srgb[4] === undefined ? 1 : Number(srgb[4]),
    }
  }
  const match = colorStr.match(
    /rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)(?:[,\s/]+([\d.]+))?\s*\)/,
  )
  assert.ok(match, `Could not parse color: ${colorStr}`)
  return {
    r: Number(match[1]),
    g: Number(match[2]),
    b: Number(match[3]),
    a: match[4] === undefined ? 1 : Number(match[4]),
  }
}

function compositeOver(fg, bg) {
  return {
    r: fg.r * fg.a + bg.r * (1 - fg.a),
    g: fg.g * fg.a + bg.g * (1 - fg.a),
    b: fg.b * fg.a + bg.b * (1 - fg.a),
    a: 1,
  }
}

function rgbDistance(c1, c2) {
  return Math.hypot(c1.r - c2.r, c1.g - c2.g, c1.b - c2.b)
}

function hueDegrees({r, g, b}) {
  const rn = r / 255
  const gn = g / 255
  const bn = b / 255
  const max = Math.max(rn, gn, bn)
  const min = Math.min(rn, gn, bn)
  const d = max - min
  if (d === 0) return 0
  let h
  if (max === rn) h = ((gn - bn) / d) % 6
  else if (max === gn) h = (bn - rn) / d + 2
  else h = (rn - gn) / d + 4
  return (h * 60 + 360) % 360
}

function hueDiff(c1, c2) {
  const diff = Math.abs(hueDegrees(c1) - hueDegrees(c2))
  return Math.min(diff, 360 - diff)
}

function relativeLuminance({r, g, b}) {
  const [rs, gs, bs] = [r, g, b].map(v => {
    const n = v / 255
    return n <= 0.03928 ? n / 12.92 : Math.pow((n + 0.055) / 1.055, 2.4)
  })
  return 0.2126 * rs + 0.7152 * gs + 0.0722 * bs
}

function contrastRatio(c1, c2) {
  const l1 = relativeLuminance(c1)
  const l2 = relativeLuminance(c2)
  return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05)
}

const browser = findBrowser()
const themeCss = extractThemeCss()
const blocknoteCss = bundleBlocknoteCss(blocknoteCssPath)

function measureVariant(theme, palette) {
  const paletteAttr = palette === "prune" ? ' data-palette="prune"' : ""
  const html = `<!DOCTYPE html>
<html data-theme="${theme}"${paletteAttr}>
<head>
<meta charset="utf-8">
<style>
${themeCss}
${blocknoteCss}
</style>
</head>
<body>
  <div id="sheet" class="bn-container bn-mantine bn-root" data-color-scheme="${theme}"
       style="background-color: var(--color-base-100); color: var(--color-document);">
    <span id="comment" class="bn-thread-mark">Texte commenté</span>
    <span class="bn-thread-mark"><span id="comment-selected" class="bn-thread-mark-selected">Commentaire actif</span></span>
    <span id="selection" data-show-selection="true">Texte surligné</span>
  </div>
  <pre id="out"></pre>
  <script>
    const sheet = getComputedStyle(document.getElementById("sheet"));
    const comment = getComputedStyle(document.getElementById("comment"));
    const commentSelected = getComputedStyle(document.getElementById("comment-selected"));
    const selection = getComputedStyle(document.getElementById("selection"));
    document.getElementById("out").textContent = JSON.stringify({
      sheetBg: sheet.backgroundColor,
      commentBg: comment.backgroundColor,
      commentFg: comment.color,
      commentBorderWidth: parseFloat(comment.borderBottomWidth),
      commentBorderColor: comment.borderBottomColor,
      commentSelectedBg: commentSelected.backgroundColor,
      commentSelectedFg: commentSelected.color,
      selectionBg: selection.backgroundColor,
      selectionFg: selection.color,
    });
  </script>
</body>
</html>`

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "padocs-comment-contrast-"))
  const htmlPath = path.join(tmpDir, "fixture.html")
  try {
    fs.writeFileSync(htmlPath, html, "utf8")
    const dom = execFileSync(
      browser,
      [
        "--headless=new",
        "--no-sandbox",
        "--disable-gpu",
        "--window-size=800,600",
        "--dump-dom",
        pathToFileURL(htmlPath).href,
      ],
      {encoding: "utf8", maxBuffer: 10 * 1024 * 1024},
    )
    const match = dom.match(/<pre id="out">([\s\S]*?)<\/pre>/)
    assert.ok(match, "Expected color measurement output in rendered DOM")
    return JSON.parse(match[1])
  } finally {
    fs.rmSync(tmpDir, {recursive: true, force: true})
  }
}

describe("comment vs selection contrast", {skip: !browser && "No headless Chrome/Chromium binary available"}, () => {
  for (const [theme, palette] of [
    ["light", "braun"],
    ["dark", "braun"],
    ["light", "prune"],
    ["dark", "prune"],
  ]) {
    test(`${palette} (${theme}) clearly separates commented text from selected text with accessible contrast`, () => {
      const m = measureVariant(theme, palette)
      const sheetBg = parseRgb(m.sheetBg)
      // Commented text may take its own colour (dark on the light highlighter
      // of the dark theme): measure the colour it is drawn in
      const commentFg = parseRgb(m.commentFg)
      const commentSelectedFg = parseRgb(m.commentSelectedFg)
      const commentBg = compositeOver(parseRgb(m.commentBg), sheetBg)
      const commentSelectedBg = compositeOver(parseRgb(m.commentSelectedBg), sheetBg)
      const selectionBg = compositeOver(parseRgb(m.selectionBg), sheetBg)
      const selectionFg = parseRgb(m.selectionFg)

      // Strong visual separation between comment highlight and text selection
      const dist = rgbDistance(commentBg, selectionBg)
      const hDiff = hueDiff(commentBg, selectionBg)
      assert.ok(
        dist >= 60,
        `${palette}/${theme}: expected RGB distance >= 60 between comment and selection, got ${dist.toFixed(1)}`,
      )
      assert.ok(
        hDiff >= 90,
        `${palette}/${theme}: expected hue separation >= 90° between comment and selection, got ${hDiff.toFixed(1)}°`,
      )

      // Commented text has a visible underline distinguishing it from plain highlights
      assert.ok(
        m.commentBorderWidth >= 2,
        `${palette}/${theme}: expected comment mark border-bottom >= 2px, got ${m.commentBorderWidth}px`,
      )
      assert.ok(
        parseRgb(m.commentBorderColor).a >= 0.8,
        `${palette}/${theme}: expected opaque comment underline color, got ${m.commentBorderColor}`,
      )

      // WCAG AA text contrast on all highlighted states
      assert.ok(
        contrastRatio(commentBg, commentFg) >= 4.5,
        `${palette}/${theme}: comment text contrast too low (${contrastRatio(commentBg, commentFg).toFixed(2)})`,
      )
      assert.ok(
        contrastRatio(commentSelectedBg, commentSelectedFg) >= 4.5,
        `${palette}/${theme}: selected comment text contrast too low (${contrastRatio(commentSelectedBg, commentSelectedFg).toFixed(2)})`,
      )
      assert.ok(
        contrastRatio(selectionBg, selectionFg) >= 4.5,
        `${palette}/${theme}: selection text contrast too low (${contrastRatio(selectionBg, selectionFg).toFixed(2)})`,
      )
    })
  }
})
