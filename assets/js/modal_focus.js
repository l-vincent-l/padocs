// Keeps keyboard Tab navigation inside an open modal/drawer dialog and
// restores focus to the trigger element when the dialog closes.
const FOCUSABLE = [
  "a[href]",
  "button:not([disabled])",
  "input:not([disabled]):not([type='hidden'])",
  "select:not([disabled])",
  "textarea:not([disabled])",
  "[tabindex]:not([tabindex='-1'])",
].join(",")

export const ModalFocus = {
  mounted() {
    this.previousFocus = document.activeElement
    if (this.el.getAttribute("aria-modal") !== "true") return

    this.onKeyDown = event => {
      if (event.key !== "Tab") return

      const focusables = [...this.el.querySelectorAll(FOCUSABLE)].filter(
        el => el.offsetParent !== null
      )
      if (focusables.length === 0) return

      const first = focusables[0]
      const last = focusables[focusables.length - 1]
      const active = document.activeElement

      if (event.shiftKey) {
        if (active === first || !this.el.contains(active)) {
          event.preventDefault()
          last.focus()
        }
      } else if (active === last || !this.el.contains(active)) {
        event.preventDefault()
        first.focus()
      }
    }
    this.el.addEventListener("keydown", this.onKeyDown)
  },

  destroyed() {
    if (this.onKeyDown) this.el.removeEventListener("keydown", this.onKeyDown)
    if (
      this.previousFocus instanceof HTMLElement &&
      this.previousFocus.isConnected &&
      this.previousFocus.offsetParent !== null
    ) {
      this.previousFocus.focus()
    }
  },
}
