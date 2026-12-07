const tauriCore = window.__TAURI__?.core;
const tauriEvent = window.__TAURI__?.event;
const tauriWindow = window.__TAURI__?.window;

export async function invokeCmd(name, args = {}) {
  if (!tauriCore?.invoke) {
    throw new Error(`Tauri IPC unavailable for ${name}`);
  }
  return tauriCore.invoke(name, args);
}

export async function listenEvent(eventName, handler) {
  if (!tauriEvent?.listen) {
    return () => {};
  }
  return tauriEvent.listen(eventName, (ev) => handler(ev.payload));
}

export async function startWindowDrag() {
  if (tauriWindow?.getCurrentWindow) {
    try {
      await tauriWindow.getCurrentWindow().startDragging();
    } catch {
      // Ignore drag failure when non-draggable context
    }
  }
}

export async function fetchCloudPlayerStats(serverBase, riotId, region = 'VN2') {
  const cleanBase = String(serverBase || '').replace(/\/+$/, '');
  if (!cleanBase || !riotId) return null;
  const resp = await fetch(`${cleanBase}/api/v1/player/${encodeURIComponent(riotId)}?region=${encodeURIComponent(region)}`);
  if (!resp.ok) return null;
  return resp.json();
}
