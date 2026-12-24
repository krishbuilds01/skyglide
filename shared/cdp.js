// One reused CDP socket for browser tools (Linux/Windows; Mac mirrors it
// in Swift). Calls made while the socket is still connecting queue on it —
// the old per-platform copies closed the connecting socket and failed the
// in-flight call. A page exception is an honest error, never fake "done".
function createCdp(WS, timeoutMs = 10000) {
  let ws = null, id = 0;
  const pending = new Map();
  function run(url, expr) {
    return new Promise((resolve) => {
      const mine = ++id;
      const entry = { resolve, bail: null, dead: false };
      entry.bail = setTimeout(() => {
        entry.dead = true; pending.delete(mine);
        resolve('error: browser timeout');
      }, timeoutMs);
      pending.set(mine, entry); // so a dying socket fails it fast
      const send = () => {
        if (entry.dead) return;
        pending.set(mine, entry);
        ws.send(JSON.stringify({ id: mine, method: 'Runtime.evaluate',
          params: { expression: expr, returnByValue: true, awaitPromise: true } }));
      };
      if (ws && ws.url === url && ws.readyState === 1) return send();
      if (ws && ws.url === url && ws.readyState === 0) {
        const open = ws.onopen;
        ws.onopen = () => { if (open) open(); send(); };
        return;
      }
      // Replacing the socket (Chrome restarted / new tab): calls still
      // pending on the old one can never answer — fail them now instead
      // of leaving them to the 10s bail.
      for (const [pid, p] of pending) {
        if (pid === mine) continue;
        pending.delete(pid); clearTimeout(p.bail);
        p.resolve('error: browser error');
      }
      try { ws && ws.close(); } catch {}
      const sock = new WS(url);
      ws = sock;
      sock.onopen = send;
      sock.onmessage = (m) => {
        let j; try { j = JSON.parse(m.data); } catch { return; }
        const p = pending.get(j.id);
        if (!p) return;
        pending.delete(j.id); clearTimeout(p.bail);
        p.resolve(j.result?.exceptionDetails
          ? 'error: page script failed — browser_read to see the page'
          : j.result?.result?.value ?? 'done');
      };
      const failAll = () => {
        if (ws !== sock) return; // a replaced socket dying late is not news
        ws = null;
        for (const p of pending.values()) {
          clearTimeout(p.bail); p.resolve('error: browser error');
        }
        pending.clear();
      };
      sock.onerror = failAll;
      sock.onclose = failAll; // Chrome died: fail now, not at the bail
    });
  }
  return run;
}

module.exports = { createCdp };
