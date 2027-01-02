// Shows the state of a document's sync with the server:
//
//   - `[data-sync-indicator]` (header pill, inside a `phx-update="ignore"`
//     wrapper so LiveView patches never overwrite `data-state`): always
//     reflects the live state (`synced`, `syncing`, `offline`, `server-down`);
//   - `[data-sync-status]` (bottom toast): hidden while all is well, shown only
//     when `offline` or `server-down` where a longer message helps.

/**
 * @typedef {"offline" | "syncing" | "server-down" | "synced"} LiveState
 * @typedef {import("y-phoenix-channel").PhoenixChannelProvider} PhoenixChannelProvider
 */

const DEFAULT_CONNECT_TIMEOUT_MS = 5_000;

/**
 * Watches `provider` and updates any sync toast and header indicator; returns cleanup.
 * @param {{ toast: HTMLElement | null, indicator: HTMLElement | null }} elements
 * @param {PhoenixChannelProvider} provider
 * @param {{ connectTimeoutMs?: number }} [options]
 * @returns {() => void}
 */
export function watchSyncStatus(
  { toast, indicator },
  provider,
  { connectTimeoutMs = DEFAULT_CONNECT_TIMEOUT_MS } = {},
) {
  const isOnline = () => typeof navigator === "undefined" || navigator.onLine !== false;
  const channel = provider.channel;
  const socket = provider.socket ?? channel?.socket;

  const onlineAtMount = isOnline();
  let connected = onlineAtMount && channel?.state === "joined";
  let synced = provider.synced === true;
  let serverDown = false;
  let hasConnectedOnce = connected || !onlineAtMount;
  let stopped = false;
  /** @type {ReturnType<typeof setTimeout> | null} */
  let connectTimer = null;

  const clearConnectTimer = () => {
    if (connectTimer != null) {
      clearTimeout(connectTimer);
      connectTimer = null;
    }
  };

  const scheduleConnectTimeout = () => {
    clearConnectTimer();
    if (stopped || synced || !isOnline() || connectTimeoutMs <= 0) return;
    connectTimer = setTimeout(() => {
      connectTimer = null;
      if (stopped || synced) return;
      console.warn("Document sync timed out; WebSocket or channel did not sync");
      if (isOnline()) {
        serverDown = true;
      } else {
        hasConnectedOnce = true;
        connected = false;
      }
      render();
    }, connectTimeoutMs);
  };

  /** @returns {LiveState} */
  const current = () => {
    if (serverDown) return "server-down";
    if (!connected) return hasConnectedOnce ? "offline" : "syncing";
    if (!synced) return "syncing";
    return "synced";
  };

  const render = () => {
    if (stopped) return;
    const state = current();

    if (indicator) {
      indicator.dataset.state = state;
    }

    if (toast) {
      toast.dataset.state =
        state === "offline" || state === "server-down" ? state : "hidden";
    }
  };

  /** @param {{ status: string }} event */
  const onStatus = ({ status }) => {
    connected = status === "connected";
    if (connected) {
      hasConnectedOnce = true;
      serverDown = false;
      if (!synced) scheduleConnectTimeout();
    } else if (status === "disconnected") {
      hasConnectedOnce = true;
    }
    render();
  };
  /** @param {boolean} isSynced */
  const onSync = (isSynced) => {
    synced = isSynced;
    if (isSynced) {
      connected = true;
      hasConnectedOnce = true;
      serverDown = false;
      clearConnectTimer();
    }
    render();
  };
  // The browser knows it is offline before the socket's heartbeat does.
  const onOffline = () => {
    hasConnectedOnce = true;
    connected = false;
    serverDown = false;
    clearConnectTimer();
    render();
  };
  const onOnline = () => {
    connected = channel?.state === "joined";
    render();
  };

  provider.on("status", onStatus);
  provider.on("sync", onSync);
  window.addEventListener("offline", onOffline);
  window.addEventListener("online", onOnline);

  const serverDownRef = channel?.on("yjs_server_down", () => {
    serverDown = true;
    render();
  });

  // `y-phoenix-channel` only hooks `joinPush.receive("ok", …)`: without these,
  // a refused or timed-out channel join leaves the pill on "syncing" forever.
  channel?.joinPush?.receive("error", (reason) => {
    if (stopped) return;
    console.error("Failed to join document channel:", reason);
    connected = false;
    if (isOnline()) {
      serverDown = true;
    } else {
      hasConnectedOnce = true;
    }
    clearConnectTimer();
    render();
  });
  channel?.joinPush?.receive("timeout", () => {
    if (stopped) return;
    console.warn("Timed out joining document channel");
    connected = false;
    if (isOnline()) {
      serverDown = true;
    } else {
      hasConnectedOnce = true;
    }
    clearConnectTimer();
    render();
  });

  // Surface WebSocket transport failures (e.g. blocked or unreachable /socket)
  // instead of remaining silently in the initial "syncing" state.
  const socketErrorRef = socket?.onError?.((error) => {
    if (stopped) return;
    console.error("Document WebSocket error:", error);
    connected = false;
    if (isOnline()) {
      serverDown = true;
    } else {
      hasConnectedOnce = true;
    }
    clearConnectTimer();
    render();
  });

  scheduleConnectTimeout();

  render();

  return () => {
    stopped = true;
    clearConnectTimer();
    provider.off("status", onStatus);
    provider.off("sync", onSync);
    window.removeEventListener("offline", onOffline);
    window.removeEventListener("online", onOnline);
    channel?.off("yjs_server_down", serverDownRef);
    if (socketErrorRef != null) socket?.off?.([socketErrorRef]);
    if (indicator) indicator.dataset.state = "syncing";
    if (toast) toast.dataset.state = "hidden";
  };
}
