// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//
// If you have dependencies that try to import CSS, esbuild will generate a separate `app.css` file.
// To load it, simply add a second `<link>` to your `root.html.heex` file.

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/padocs"
import topbar from "../vendor/topbar"
import {DocumentEditor} from "./document_editor"
import {DocumentImport} from "./document_import"
import {ModalFocus} from "./modal_focus"
import {SearchNav} from "./search_nav"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks, DocumentEditor, DocumentImport, ModalFocus, SearchNav},
})

// Firefox closes the websocket as soon as a full page navigation starts
// (clicking a plain link), while LiveView only learns that the page is left on
// "pagehide", once the next page arrives. Meanwhile it takes the closed socket
// for a network error and shows the "Attempting to reconnect" flash. Flag the
// page as unloaded as soon as the navigation starts, as LiveView did before it
// moved to "pagehide". If the navigation is cancelled, LiveView reloads the
// page when the socket reconnects.
window.addEventListener("beforeunload", _e => { liveSocket.unloaded = true })

// A new version was deployed: the page's JavaScript and CSS are out of date
// (see PadocsWeb.StaticChanged). Reloaded, but not twice within a minute, in
// case the page itself came from a stale cache.
window.addEventListener("phx:static-changed", _e => {
  const key = "padocs:reloaded-at"
  let last = 0
  try { last = Number(sessionStorage.getItem(key)) || 0 } catch (_error) {}
  if (Date.now() - last < 60_000) return

  try { sessionStorage.setItem(key, String(Date.now())) } catch (_error) {}
  window.location.reload()
})

// Show progress bar in the active theme's ink color, without soft shadow
const topbarColor = () =>
  getComputedStyle(document.documentElement).getPropertyValue("--color-primary").trim() || "#250e51"

topbar.config({barColors: {0: topbarColor()}, shadowColor: "transparent", barThickness: 2})
window.addEventListener("phx:page-loading-start", _info => {
  topbar.config({barColors: {0: topbarColor()}})
  topbar.show(300)
})
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// connect if there are any LiveViews on the page
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// The lines below enable quality of life phoenix_live_reload
// development features:
//
//     1. stream server logs to the browser console
//     2. click on elements to jump to their definitions in your code editor
//
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", _e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}

