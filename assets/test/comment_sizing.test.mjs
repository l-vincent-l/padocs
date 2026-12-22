// Tests that BlockNote's floating comment composer and thread cards keep a
// fixed width (wrapping text instead of expanding horizontally as the user
// types) and cap vertical height with internal scrolling.
import {test, describe} from "node:test"
import assert from "node:assert/strict"
import {execFileSync} from "node:child_process"
import fs from "node:fs"
import os from "node:os"
import path from "node:path"
import {fileURLToPath, pathToFileURL} from "node:url"

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const blocknoteCssPath = path.resolve(__dirname, "../js/blocknote/blocknote.css")

// Resolves `@import` directives recursively from assets/js/blocknote/blocknote.css
// so the test runs against the source stylesheets without requiring a prior
// `mix assets.build`.
function bundleCss(filePath, seen = new Set()) {
  const real = fs.realpathSync(filePath)
  if (seen.has(real)) return ""
  seen.add(real)

  const dir = path.dirname(real)
  const css = fs.readFileSync(real, "utf8")
  return css.replace(/@import\s+(?:url\(\s*)?["']([^"']+)["']\s*\)?\s*;/g, (_, spec) => {
    let target
    if (spec.startsWith(".")) {
      target = path.resolve(dir, spec)
    } else {
      const resolvedUrl = import.meta.resolve(spec, pathToFileURL(real).href)
      target = fileURLToPath(resolvedUrl)
    }
    return bundleCss(target, seen)
  })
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

function measureInChrome(browser, html, {width = 1280, height = 800} = {}) {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "padocs-comment-css-"))
  const htmlPath = path.join(tmpDir, "fixture.html")
  try {
    fs.writeFileSync(htmlPath, html, "utf8")
    const dom = execFileSync(
      browser,
      [
        "--headless=new",
        "--no-sandbox",
        "--disable-gpu",
        `--window-size=${width},${height}`,
        "--dump-dom",
        pathToFileURL(htmlPath).href,
      ],
      {encoding: "utf8", maxBuffer: 10 * 1024 * 1024},
    )
    const match = dom.match(/<pre id="out">([\s\S]*?)<\/pre>/)
    assert.ok(match, "Expected measurement output in rendered DOM")
    return JSON.parse(match[1])
  } finally {
    fs.rmSync(tmpDir, {recursive: true, force: true})
  }
}

const browser = findBrowser()
const bundledCss = bundleCss(blocknoteCssPath)

// Matches the DOM rendered by BlockNote's FloatingComposer and Thread inside
// GenericPopover (`display: flex; position: absolute`), with Tailwind's
// border-box base and app.css reading-width token.
function buildFixtureHtml(scriptBody) {
  return `<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<style>
*, ::before, ::after { box-sizing: border-box; }
:root {
  --reading-width: calc(43rem + 108px);
  --reading-margin: auto;
  --font-reading: sans-serif;
  --font-mono: monospace;
  --color-base-100: #ffffff;
  --color-base-200: #eeeeea;
  --color-base-300: #e3e3dc;
  --color-base-content: #161614;
  --color-border-strong: #c4c4ba;
}
${bundledCss}
</style>
</head>
<body>
  <div class="bn-container bn-mantine bn-root" data-color-scheme="light">
    <div id="composer-popover" style="display: flex; position: absolute; left: 100px; top: 100px;">
      <div id="composer-thread" class="mantine-Card-root m_e615b15f bn-thread">
        <div class="bn-container bn-mantine bn-root bn-comment-editor">
          <div id="composer-editor" class="bn-editor bn-default-styles ProseMirror" contenteditable="true">
            <div class="bn-block-group">
              <div class="bn-block-outer">
                <div class="bn-block">
                  <div class="bn-block-content" data-content-type="paragraph">
                    <p id="composer-text" class="bn-inline-content"><br></p>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
        <div class="bn-comment-actions-wrapper"><button type="button">Enregistrer</button></div>
      </div>
    </div>

    <div id="reply-popover" style="display: flex; position: absolute; left: 100px; top: 450px;">
      <div id="reply-thread" class="mantine-Card-root m_e615b15f bn-thread selected">
        <div id="thread-comments" class="mantine-Card-section m_599a2148 bn-thread-comments">
          <div class="mantine-Group-root m_4081bf90 bn-thread-comment">
            <div class="mantine-Group-root m_4081bf90"><span>Alice</span></div>
            <div class="bn-container bn-mantine bn-root bn-comment-editor">
              <div id="saved-comment-editor" class="bn-editor bn-default-styles ProseMirror" contenteditable="false">
                <div class="bn-block-group">
                  <div class="bn-block-outer">
                    <div class="bn-block">
                      <div class="bn-block-content" data-content-type="paragraph">
                        <p id="saved-comment-text" class="bn-inline-content">Premier commentaire</p>
                      </div>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
        <div class="mantine-Card-section m_599a2148 bn-thread-composer">
          <div class="bn-container bn-mantine bn-root bn-comment-editor">
            <div id="reply-editor" class="bn-editor bn-default-styles ProseMirror" contenteditable="true">
              <div class="bn-block-group">
                <div class="bn-block-outer">
                  <div class="bn-block">
                    <div class="bn-block-content" data-content-type="paragraph">
                      <p id="reply-text" class="bn-inline-content"><br></p>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>
          <div class="bn-comment-actions-wrapper"><button type="button">Enregistrer</button></div>
        </div>
      </div>
    </div>
  </div>
  <pre id="out"></pre>
  <script>
    ${scriptBody}
  </script>
</body>
</html>`
}

describe("comment window sizing (blocknote.css)", {skip: !browser && "No headless Chrome/Chromium binary available"}, () => {
  test("floating comment composer keeps a fixed 350px width as text grows and scrolls when tall", () => {
    const html = buildFixtureHtml(`
      const thread = document.getElementById("composer-thread");
      const editor = document.getElementById("composer-editor");
      const p = document.getElementById("composer-text");
      const measure = () => {
        const rect = thread.getBoundingClientRect();
        const edRect = editor.getBoundingClientRect();
        const style = getComputedStyle(editor);
        return {
          width: Math.round(rect.width),
          height: Math.round(rect.height),
          editorHeight: Math.round(edRect.height),
          editorScrollHeight: editor.scrollHeight,
          editorClientHeight: editor.clientHeight,
          editorScrollWidth: editor.scrollWidth,
          editorClientWidth: editor.clientWidth,
          overflowY: style.overflowY,
        };
      };

      const results = {};
      results.empty = measure();

      p.textContent = "Court commentaire";
      results.short = measure();

      p.textContent =
        "Un commentaire beaucoup plus long pour vérifier que la fenêtre de commentaire garde une largeur fixe au lieu de s'agrandir horizontalement à chaque caractère tapé.";
      results.longSentence = measure();

      p.textContent = "https://example.com/" + "a".repeat(120);
      results.longUnbrokenWord = measure();

      p.textContent = Array.from(
        { length: 20 },
        (_, i) => "Ligne " + (i + 1) + " d'un long commentaire qui doit défiler verticalement."
      ).join("\\n");
      results.manyLines = measure();

      document.getElementById("out").textContent = JSON.stringify(results);
    `)

    const m = measureInChrome(browser, html, {width: 1280, height: 800})

    // Fixed width of 350px regardless of typed text
    assert.equal(m.empty.width, 350)
    assert.equal(m.short.width, 350)
    assert.equal(m.longSentence.width, 350)
    assert.equal(m.longUnbrokenWord.width, 350)
    assert.equal(m.manyLines.width, 350)

    // No horizontal overflow inside the comment editor, even for long unbroken tokens
    assert.ok(
      m.longUnbrokenWord.editorScrollWidth <= m.longUnbrokenWord.editorClientWidth + 1,
      `expected unbroken word to wrap without horizontal overflow, got scrollWidth=${m.longUnbrokenWord.editorScrollWidth} clientWidth=${m.longUnbrokenWord.editorClientWidth}`,
    )

    // Vertical growth adapts for wrapped text, then caps with internal scrolling
    assert.ok(
      m.longSentence.height > m.short.height,
      `expected wrapped multi-line sentence to grow vertically (${m.short.height} -> ${m.longSentence.height})`,
    )
    assert.equal(m.manyLines.overflowY, "auto")
    assert.ok(
      m.manyLines.editorScrollHeight > m.manyLines.editorClientHeight,
      `expected tall comment to scroll inside editor (scrollHeight=${m.manyLines.editorScrollHeight}, clientHeight=${m.manyLines.editorClientHeight})`,
    )
    assert.ok(
      m.manyLines.editorHeight <= 210,
      `expected editor height to be capped around 12rem (192px), got ${m.manyLines.editorHeight}px`,
    )
  })

  test("existing thread card keeps a fixed 350px width for long comments and replies", () => {
    const html = buildFixtureHtml(`
      const thread = document.getElementById("reply-thread");
      const saved = document.getElementById("saved-comment-text");
      const reply = document.getElementById("reply-text");
      const replyEditor = document.getElementById("reply-editor");

      const measure = () => ({
        width: Math.round(thread.getBoundingClientRect().width),
        replyScrollWidth: replyEditor.scrollWidth,
        replyClientWidth: replyEditor.clientWidth,
        replyHeight: Math.round(replyEditor.getBoundingClientRect().height),
        replyScrollHeight: replyEditor.scrollHeight,
        replyClientHeight: replyEditor.clientHeight,
      });

      const results = {};
      results.initial = measure();

      saved.textContent =
        "Un commentaire existant très long qui ne doit pas élargir la carte du fil de discussion ni déborder de la fenêtre.";
      reply.textContent =
        "Une réponse longue tapée dans le fil de discussion avec un lien interminable https://example.com/" +
        "z".repeat(100);
      results.withLongContent = measure();

      reply.textContent = Array.from({ length: 18 }, (_, i) => "Réponse ligne " + (i + 1)).join("\\n");
      results.withManyReplyLines = measure();

      document.getElementById("out").textContent = JSON.stringify(results);
    `)

    const m = measureInChrome(browser, html, {width: 1280, height: 800})

    assert.equal(m.initial.width, 350)
    assert.equal(m.withLongContent.width, 350)
    assert.equal(m.withManyReplyLines.width, 350)
    assert.ok(
      m.withLongContent.replyScrollWidth <= m.withLongContent.replyClientWidth + 1,
      `expected reply text to wrap without horizontal overflow`,
    )
    assert.ok(
      m.withManyReplyLines.replyScrollHeight > m.withManyReplyLines.replyClientHeight,
      `expected long reply to scroll internally`,
    )
  })

  test("comment window stays within narrow mobile viewports and drops document gutter padding", () => {
    const innerHtml = buildFixtureHtml(`
      const thread = document.getElementById("composer-thread");
      const editor = document.getElementById("composer-editor");
      const p = document.getElementById("composer-text");

      const measure = () => ({
        width: Math.round(thread.getBoundingClientRect().width),
        paddingLeft: parseFloat(getComputedStyle(editor).paddingLeft),
        paddingRight: parseFloat(getComputedStyle(editor).paddingRight),
      });

      const results = { viewportWidth: window.innerWidth };
      results.empty = measure();
      p.textContent =
        "Un commentaire tapé sur un petit écran mobile ne doit pas dépasser la largeur de la fenêtre.";
      results.long = measure();

      window.parent.document.getElementById("out").textContent = JSON.stringify(results);
    `)

    // Chrome clamps headless window-size to >= 500px on Linux; a 320px iframe
    // gives a genuine 320px viewport for `100vw` and `@media (max-width: 639px)`.
    const wrapperHtml = `<!DOCTYPE html>
<html>
<head><meta charset="utf-8"></head>
<body style="margin: 0">
  <iframe id="mobile" width="320" height="640" style="border: 0" srcdoc="${innerHtml
    .replaceAll("&", "&amp;")
    .replaceAll('"', "&quot;")}"></iframe>
  <pre id="out"></pre>
</body>
</html>`

    const m = measureInChrome(browser, wrapperHtml, {width: 800, height: 800})

    assert.equal(m.viewportWidth, 320)
    // 320px - 2rem (32px) = 288px, and stays fixed while typing
    assert.equal(m.empty.width, 288)
    assert.equal(m.long.width, 288)
    assert.equal(m.empty.paddingLeft, 0)
    assert.equal(m.empty.paddingRight, 0)
  })
})
