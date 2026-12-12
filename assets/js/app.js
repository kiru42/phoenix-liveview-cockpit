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
import {hooks as colocatedHooks} from "phoenix-colocated/cockpit"
import topbar from "../vendor/topbar"

// Turns notifications on/off on this device: subscribes with this instance's VAPID key, tells the server.
const urlKey = text => {
  const raw = atob((text + "=".repeat((4 - text.length % 4) % 4)).replace(/-/g, "+").replace(/_/g, "/"))
  return Uint8Array.from(raw, c => c.charCodeAt(0))
}
const Push = {
  mounted() {
    this.el.addEventListener("click", async e => {
      const what = e.target.closest("[data-push]")?.dataset.push
      if (!what) return
      if (!("serviceWorker" in navigator) || !("PushManager" in window)) return this.pushEvent("push-unsupported", {})
      const registration = await navigator.serviceWorker.register("/sw.js")
      await navigator.serviceWorker.ready
      if (what === "on") {
        const subscription = await registration.pushManager.subscribe({userVisibleOnly: true, applicationServerKey: urlKey(this.el.dataset.key)})
        const json = subscription.toJSON()
        this.pushEvent("push-subscribe", {endpoint: json.endpoint, p256dh: json.keys.p256dh, auth: json.keys.auth})
      } else {
        const subscription = await registration.pushManager.getSubscription()
        if (subscription) { await subscription.unsubscribe(); this.pushEvent("push-unsubscribe", {endpoint: subscription.endpoint}) }
      }
    })
  }
}

// The theme: the day palette, or the night palette while following a dark system. No inline script: here.
const applyTheme = () => {
  const html = document.documentElement
  const dark = window.matchMedia("(prefers-color-scheme: dark)").matches
  html.dataset.palette = html.dataset.follow === "1" && dark ? html.dataset.night : html.dataset.day
}
applyTheme()
window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", applyTheme)

// Offline: « Fait » clicked while the socket is down goes to a queue kept on this device, replayed in order on
// reconnect (each tick its own commit; a line that changed meanwhile is refused).
const OUTBOX = "cockpit-phoenix.outbox"
const readOutbox = () => { try { return JSON.parse(localStorage.getItem(OUTBOX) || "[]") } catch (_e) { return [] } }
const Outbox = {
  mounted() { this.replay() },
  reconnected() { this.replay() },
  replay() {
    const items = readOutbox()
    if (items.length === 0) return
    this.pushEvent("outbox-replay", {items}, () => localStorage.removeItem(OUTBOX))
  }
}
document.addEventListener("click", e => {
  const button = e.target.closest("button[phx-click=tick]")
  if (!button || window.liveSocket?.isConnected()) return
  e.preventDefault()
  e.stopImmediatePropagation()
  const items = readOutbox()
  items.push({id: button.getAttribute("phx-value-id"), hash: button.getAttribute("phx-value-hash")})
  localStorage.setItem(OUTBOX, JSON.stringify(items))
  button.closest("li, .todo-card")?.classList.add("is-done", "is-queued")
}, true)
if ("serviceWorker" in navigator) navigator.serviceWorker.register("/sw.js").catch(() => {})

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks, Push, Outbox},
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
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

