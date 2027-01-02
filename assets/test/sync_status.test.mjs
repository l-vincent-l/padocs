// Tests the live sync indicator + toast state machine (js/blocknote/sync_status.js).
import {test, describe, beforeEach, afterEach} from "node:test"
import assert from "node:assert/strict"
import {watchSyncStatus} from "../js/blocknote/sync_status.js"

function fakeProvider({channelState = "joining"} = {}) {
  const listeners = new Map()
  const channelListeners = new Map()
  const joinReceivers = new Map()
  const socketErrorListeners = new Map()
  let nextRef = 1

  const socket = {
    onError(fn) {
      const ref = `sock-${nextRef++}`
      socketErrorListeners.set(ref, fn)
      return ref
    },
    off(refs) {
      for (const ref of refs) socketErrorListeners.delete(ref)
    },
    emitError(err) {
      for (const fn of socketErrorListeners.values()) fn(err)
    },
    errorListenerCount() {
      return socketErrorListeners.size
    },
  }

  const joinPush = {
    receive(status, fn) {
      if (!joinReceivers.has(status)) joinReceivers.set(status, [])
      joinReceivers.get(status).push(fn)
      return joinPush
    },
    trigger(status, payload) {
      for (const fn of joinReceivers.get(status) || []) fn(payload)
    },
  }

  const channel = {
    state: channelState,
    joinPush,
    socket,
    on(event, fn) {
      const ref = nextRef++
      if (!channelListeners.has(event)) channelListeners.set(event, new Map())
      channelListeners.get(event).set(ref, fn)
      return ref
    },
    off(event, ref) {
      channelListeners.get(event)?.delete(ref)
    },
    emit(event, payload) {
      for (const fn of channelListeners.get(event)?.values() || []) fn(payload)
    },
    listenerCount(event) {
      return channelListeners.get(event)?.size || 0
    },
  }

  return {
    socket,
    channel,
    on(event, fn) {
      if (!listeners.has(event)) listeners.set(event, new Set())
      listeners.get(event).add(fn)
    },
    off(event, fn) {
      listeners.get(event)?.delete(fn)
    },
    emit(event, payload) {
      for (const fn of listeners.get(event) || []) fn(payload)
    },
    listenerCount(event) {
      return listeners.get(event)?.size || 0
    },
  }
}

function fakeWindow() {
  const listeners = new Map()
  return {
    addEventListener(event, fn) {
      if (!listeners.has(event)) listeners.set(event, new Set())
      listeners.get(event).add(fn)
    },
    removeEventListener(event, fn) {
      listeners.get(event)?.delete(fn)
    },
    dispatch(event) {
      for (const fn of listeners.get(event) || []) fn()
    },
    listenerCount(event) {
      return listeners.get(event)?.size || 0
    },
  }
}

const el = (state = "syncing") => ({dataset: {state}})

describe("watchSyncStatus", () => {
  let originalWindow
  let originalNavigatorDesc
  let win

  beforeEach(() => {
    originalWindow = globalThis.window
    originalNavigatorDesc = Object.getOwnPropertyDescriptor(globalThis, "navigator")
    win = fakeWindow()
    globalThis.window = win
    Object.defineProperty(globalThis, "navigator", {
      value: {onLine: true},
      configurable: true,
    })
  })

  afterEach(() => {
    globalThis.window = originalWindow
    if (originalNavigatorDesc) {
      Object.defineProperty(globalThis, "navigator", originalNavigatorDesc)
    } else {
      delete globalThis.navigator
    }
  })

  test("starts syncing with toast hidden while connecting, then becomes synced", () => {
    const indicator = el("syncing")
    const toast = el("hidden")
    const provider = fakeProvider({channelState: "joining"})

    const stop = watchSyncStatus({indicator, toast}, provider)
    assert.equal(indicator.dataset.state, "syncing")
    assert.equal(toast.dataset.state, "hidden")

    provider.emit("status", {status: "connected"})
    assert.equal(indicator.dataset.state, "syncing")
    assert.equal(toast.dataset.state, "hidden")

    provider.emit("sync", true)
    assert.equal(indicator.dataset.state, "synced")
    assert.equal(toast.dataset.state, "hidden")

    stop()
  })

  test("shows offline on both indicator and toast when mounted offline", () => {
    Object.defineProperty(globalThis, "navigator", {
      value: {onLine: false},
      configurable: true,
    })
    const indicator = el()
    const toast = el("hidden")
    const provider = fakeProvider({channelState: "joined"})

    const stop = watchSyncStatus({indicator, toast}, provider)
    assert.equal(indicator.dataset.state, "offline")
    assert.equal(toast.dataset.state, "offline")
    stop()
  })

  test("transitions through disconnect, reconnect (syncing), and resync", () => {
    const indicator = el()
    const toast = el("hidden")
    const provider = fakeProvider({channelState: "joined"})

    const stop = watchSyncStatus({indicator, toast}, provider)
    provider.emit("sync", true)
    assert.equal(indicator.dataset.state, "synced")
    assert.equal(toast.dataset.state, "hidden")

    // Browser goes offline before socket heartbeat notices
    win.dispatch("offline")
    assert.equal(indicator.dataset.state, "offline")
    assert.equal(toast.dataset.state, "offline")

    // Browser back online, channel still rejoining
    provider.channel.state = "joining"
    win.dispatch("online")
    assert.equal(indicator.dataset.state, "offline")

    // Channel reconnects, sync not yet finished
    provider.emit("sync", false)
    provider.emit("status", {status: "connected"})
    assert.equal(indicator.dataset.state, "syncing")
    assert.equal(toast.dataset.state, "hidden")

    // Sync completes
    provider.emit("sync", true)
    assert.equal(indicator.dataset.state, "synced")
    assert.equal(toast.dataset.state, "hidden")

    // Socket disconnect marks offline
    provider.emit("status", {status: "disconnected"})
    assert.equal(indicator.dataset.state, "offline")
    assert.equal(toast.dataset.state, "offline")

    stop()
  })

  test("shows server_down on yjs_server_down and recovers on connected", () => {
    const indicator = el()
    const toast = el("hidden")
    const provider = fakeProvider({channelState: "joined"})

    const stop = watchSyncStatus({indicator, toast}, provider)
    provider.emit("sync", true)

    provider.channel.emit("yjs_server_down")
    assert.equal(indicator.dataset.state, "server-down")
    assert.equal(toast.dataset.state, "server-down")

    provider.emit("status", {status: "connected"})
    assert.equal(indicator.dataset.state, "synced")
    assert.equal(toast.dataset.state, "hidden")

    stop()
  })

  test("works with null indicator or null toast and cleans up all listeners", () => {
    const toast = el("hidden")
    const provider = fakeProvider({channelState: "joined"})

    const stop = watchSyncStatus({indicator: null, toast}, provider)
    provider.channel.emit("yjs_server_down")
    assert.equal(toast.dataset.state, "server-down")

    stop()
    assert.equal(toast.dataset.state, "hidden")
    assert.equal(provider.listenerCount("status"), 0)
    assert.equal(provider.listenerCount("sync"), 0)
    assert.equal(provider.channel.listenerCount("yjs_server_down"), 0)
    assert.equal(provider.socket.errorListenerCount(), 0)
    assert.equal(win.listenerCount("offline"), 0)
    assert.equal(win.listenerCount("online"), 0)
  })

  test("surfaces server-down on join error or timeout and recovers on sync", () => {
    const indicator = el("syncing")
    const toast = el("hidden")
    const provider = fakeProvider({channelState: "joining"})

    const origError = console.error
    const origWarn = console.warn
    const logged = []
    console.error = (...args) => logged.push(["error", ...args])
    console.warn = (...args) => logged.push(["warn", ...args])

    try {
      const stop = watchSyncStatus({indicator, toast}, provider, {connectTimeoutMs: 0})

      provider.channel.joinPush.trigger("error", {reason: "unauthorized"})
      assert.equal(indicator.dataset.state, "server-down")
      assert.equal(toast.dataset.state, "server-down")
      assert.equal(logged.length, 1)

      provider.emit("status", {status: "connected"})
      assert.equal(indicator.dataset.state, "syncing")
      assert.equal(toast.dataset.state, "hidden")

      provider.channel.joinPush.trigger("timeout")
      assert.equal(indicator.dataset.state, "server-down")
      assert.equal(toast.dataset.state, "server-down")
      assert.equal(logged.length, 2)

      provider.emit("sync", true)
      assert.equal(indicator.dataset.state, "synced")
      assert.equal(toast.dataset.state, "hidden")

      stop()
      // Late join error after cleanup is ignored
      provider.channel.joinPush.trigger("error", {reason: "late"})
      assert.equal(indicator.dataset.state, "syncing")
      assert.equal(logged.length, 2)
    } finally {
      console.error = origError
      console.warn = origWarn
    }
  })

  test("surfaces server-down on WebSocket error when online, offline when offline", () => {
    const indicator = el("syncing")
    const toast = el("hidden")
    const provider = fakeProvider({channelState: "joining"})

    const origError = console.error
    console.error = () => {}
    try {
      const stop = watchSyncStatus({indicator, toast}, provider, {connectTimeoutMs: 0})

      provider.socket.emitError(new Event("error"))
      // Channel disconnect following a socket error keeps server-down
      provider.emit("status", {status: "disconnected"})
      assert.equal(indicator.dataset.state, "server-down")
      assert.equal(toast.dataset.state, "server-down")

      // Explicit browser offline switches to offline message
      win.dispatch("offline")
      assert.equal(indicator.dataset.state, "offline")
      assert.equal(toast.dataset.state, "offline")

      stop()
    } finally {
      console.error = origError
    }
  })

  test("surfaces server-down if initial sync times out", async () => {
    const indicator = el("syncing")
    const toast = el("hidden")
    const provider = fakeProvider({channelState: "joining"})

    const origWarn = console.warn
    console.warn = () => {}
    try {
      const stop = watchSyncStatus({indicator, toast}, provider, {connectTimeoutMs: 20})
      assert.equal(indicator.dataset.state, "syncing")

      await new Promise((r) => setTimeout(r, 40))
      assert.equal(indicator.dataset.state, "server-down")
      assert.equal(toast.dataset.state, "server-down")

      provider.emit("sync", true)
      assert.equal(indicator.dataset.state, "synced")
      assert.equal(toast.dataset.state, "hidden")
      stop()
    } finally {
      console.warn = origWarn
    }
  })

  test("keeps offline when join fails or times out while navigator is offline", () => {
    Object.defineProperty(globalThis, "navigator", {
      value: {onLine: false},
      configurable: true,
    })
    const indicator = el("syncing")
    const toast = el("hidden")
    const provider = fakeProvider({channelState: "joining"})

    const origError = console.error
    const origWarn = console.warn
    console.error = () => {}
    console.warn = () => {}
    try {
      const stop = watchSyncStatus({indicator, toast}, provider, {connectTimeoutMs: 0})
      assert.equal(indicator.dataset.state, "offline")
      assert.equal(toast.dataset.state, "offline")

      provider.channel.joinPush.trigger("timeout")
      assert.equal(indicator.dataset.state, "offline")
      assert.equal(toast.dataset.state, "offline")

      provider.channel.joinPush.trigger("error", {reason: "offline"})
      assert.equal(indicator.dataset.state, "offline")
      assert.equal(toast.dataset.state, "offline")

      stop()
    } finally {
      console.error = origError
      console.warn = origWarn
    }
  })

  test("re-arms sync timeout after reconnecting without completing sync", async () => {
    const indicator = el("syncing")
    const toast = el("hidden")
    const provider = fakeProvider({channelState: "joining"})

    const origError = console.error
    const origWarn = console.warn
    console.error = () => {}
    console.warn = () => {}
    try {
      const stop = watchSyncStatus({indicator, toast}, provider, {connectTimeoutMs: 25})

      provider.socket.emitError(new Event("error"))
      assert.equal(indicator.dataset.state, "server-down")

      provider.emit("status", {status: "connected"})
      assert.equal(indicator.dataset.state, "syncing")
      assert.equal(toast.dataset.state, "hidden")

      await new Promise((r) => setTimeout(r, 50))
      assert.equal(indicator.dataset.state, "server-down")
      assert.equal(toast.dataset.state, "server-down")

      stop()
    } finally {
      console.error = origError
      console.warn = origWarn
    }
  })
})
