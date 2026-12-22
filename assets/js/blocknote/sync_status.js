// Shows the state of a document's sync with the server:
//
//   - `[data-sync-indicator]` (header pill, inside a `phx-update="ignore"`
//     wrapper so LiveView patches never overwrite `data-state`): always
//     reflects the live state (`synced`, `syncing`, `offline`, `server_down`);
//   - `[data-sync-status]` (bottom toast): hidden while all is well, shown only
//     when `offline` or `server_down` where a longer message helps.

/**
 * @typedef {"offline" | "syncing" | "server_down" | "synced"} LiveState
 * @typedef {import("y-phoenix-channel").PhoenixChannelProvider} PhoenixChannelProvider
 */

/**
 * Watches `provider` and updates any sync toast and header indicator; returns cleanup.
 * @param {{ toast: HTMLElement | null, indicator: HTMLElement | null }} elements
 * @param {PhoenixChannelProvider} provider
 * @returns {() => void}
 */
export function watchSyncStatus({ toast, indicator }, provider) {
  const onlineAtMount = typeof navigator === "undefined" || navigator.onLine !== false;
  let connected = onlineAtMount && provider.channel?.state === "joined";
  let synced = false;
  let serverDown = false;
  let hasConnectedOnce = connected || !onlineAtMount;

  /** @returns {LiveState} */
  const current = () => {
    if (serverDown) return "server_down";
    if (!connected) return hasConnectedOnce ? "offline" : "syncing";
    if (!synced) return "syncing";
    return "synced";
  };

  const render = () => {
    const state = current();

    if (indicator) {
      indicator.dataset.state = state;
    }

    if (toast) {
      toast.dataset.state =
        state === "offline" || state === "server_down" ? state : "hidden";
    }
  };

  /** @param {{ status: string }} event */
  const onStatus = ({ status }) => {
    connected = status === "connected";
    if (connected) {
      hasConnectedOnce = true;
      serverDown = false;
    } else if (status === "disconnected") {
      hasConnectedOnce = true;
    }
    render();
  };
  /** @param {boolean} isSynced */
  const onSync = (isSynced) => {
    synced = isSynced;
    if (isSynced) hasConnectedOnce = true;
    render();
  };
  // The browser knows it is offline before the socket's heartbeat does.
  const onOffline = () => {
    hasConnectedOnce = true;
    connected = false;
    render();
  };
  const onOnline = () => {
    connected = provider.channel?.state === "joined";
    render();
  };

  provider.on("status", onStatus);
  provider.on("sync", onSync);
  window.addEventListener("offline", onOffline);
  window.addEventListener("online", onOnline);

  const channel = provider.channel;
  const serverDownRef = channel?.on("yjs_server_down", () => {
    serverDown = true;
    render();
  });

  render();

  return () => {
    provider.off("status", onStatus);
    provider.off("sync", onSync);
    window.removeEventListener("offline", onOffline);
    window.removeEventListener("online", onOnline);
    channel?.off("yjs_server_down", serverDownRef);
    if (indicator) indicator.dataset.state = "syncing";
    if (toast) toast.dataset.state = "hidden";
  };
}
