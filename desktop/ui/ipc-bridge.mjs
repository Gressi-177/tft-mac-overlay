export function formatErr(err) {
  if (typeof err === 'string' && err.trim()) return err.trim();
  if (err?.message && String(err.message).trim()) return String(err.message).trim();
  try {
    const text = typeof err === 'object' && err !== null ? JSON.stringify(err) : String(err ?? '');
    if (text && text !== '{}' && text !== 'undefined' && text !== 'null') return text;
  } catch {
    // Ignore circular serialization failures
  }
  return 'IPC request blocked or failed';
}

export async function invokeCmd(name, args = {}) {
  const invoke = window.__TAURI__?.core?.invoke || window.__TAURI_INTERNALS__?.invoke;
  if (!invoke) {
    throw new Error(`Tauri IPC unavailable for ${name}`);
  }
  try {
    return await invoke(name, args);
  } catch (err) {
    throw new Error(`[${name}] ${formatErr(err)}`);
  }
}

export async function listenEvent(eventName, handler) {
  const listen = window.__TAURI__?.event?.listen;
  if (!listen) {
    return () => {};
  }
  return listen(eventName, (ev) => handler(ev.payload));
}

export async function startWindowDrag() {
  const getCurrentWindow = window.__TAURI__?.window?.getCurrentWindow;
  if (getCurrentWindow) {
    try {
      await getCurrentWindow().startDragging();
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
