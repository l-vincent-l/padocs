// Shows the state of a document's sync with the server:
//
//   - `[data-sync-indicator]` (header pill, inside a `phx-update="ignore"`
//     wrapper so LiveView patches never overwrite `data-state`): always
//     reflects the live state (`synced`, `syncing`, `offline`, `server_down`);
//   - `[data-sync-status]` (bottom toast): hidden while all is well, shown only
//     when `offline` or `server_down` where a longer message helps.
import type { PhoenixChannelProvider } from "y-phoenix-channel";

type LiveState = "offline" | "syncing" | "server_down" | "synced";

/** Watches `provider` and updates any sync toast and header indicator; returns cleanup. */
export function watchSyncStatus(
  {
    toast,
    indicator,
  }: { toast: HTMLElement | null; indicator: HTMLElement | null },
  provider: PhoenixChannelProvider,
): () => void {
  const onlineAtMount = typeof navigator === "undefined" || navigator.onLine !== false;
  let connected = onlineAtMount && provider.channel?.state === "joined";
  let synced = false;
  let serverDown = false;
  let hasConnectedOnce = connected || !onlineAtMount;

  const current = (): LiveState => {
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

  const onStatus = ({ status }: { status: string }) => {
    connected = status === "connected";
    if (connected) {
      hasConnectedOnce = true;
      serverDown = false;
    } else if (status === "disconnected") {
      hasConnectedOnce = true;
    }
    render();
  };
  const onSync = (isSynced: boolean) => {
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
