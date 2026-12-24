// Skyglide for Linux: same voice agent, same tools, X11 input via xdotool.
// Wayland note: xdotool only drives X11/XWayland windows; native Wayland
// apps need ydotool (daemon + uinput). We say so instead of failing silently.
const { app, BrowserWindow, Tray, Menu, ipcMain, desktopCapturer, screen, globalShortcut, shell, clipboard, dialog, safeStorage } = require('electron');
const { spawn, execFile } = require('child_process');
const path = require('path'); const fs = require('fs');
const { keyCombo, toPx, clickArgs, scrollArgs, regions } = require('./tools');
// History+undo is shared with Windows; if packaging ever drops it, the app
// still runs, just without history (never crash over a log file).
let history = null;
try {
  history = require('../shared/history')
    .createHistory(path.join(require('os').homedir(), '.skyglide-history.json'));
} catch {}

let panel, overlay, tray, bar, overlayTimer, connected = false, speedSide = 1024;
let controlCache = new Map(), lastThumb = null, omniFailedAt = 0;

// Run a helper, never throw: an "error: ..." result is shown to the model so
// it retries a different way instead of believing a click that never happened.
function run(cmd, args, input) {
  return new Promise((resolve) => {
    const child = execFile(cmd, args, { timeout: 15000 }, (err, stdout, stderr) => {
      if (err) {
        const hint = err.code === 'ENOENT'
          ? cmd + ' not installed — install it (e.g. sudo apt install ' + cmd + ') for mouse/keyboard control'
          : String(stderr || err.message).trim().slice(0, 200);
        resolve('error: ' + hint);
      } else resolve(String(stdout || '').trim());
    });
    // A helper that exits before reading stdin EPIPEs here; unhandled, that
    // reached the error dialog and froze the app mid-task.
    child.stdin.on('error', () => {});
    child.stdin.end(input || '');
  });
}
const xdo = (args, input) => run('xdotool', args, input);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function showCursor(x, y) {
  if (!overlay || overlay.isDestroyed() || x == null || y == null) return;
  overlay.webContents.send('cursor', { x, y });
  overlay.showInactive();
  clearTimeout(overlayTimer);
  overlayTimer = setTimeout(() => {
    if (overlay && !overlay.isDestroyed()) { overlay.webContents.send('cursor-hide'); overlay.hide(); }
  }, 5000);
}

// Capture what an undo would need to put back, before the tool runs.
async function captureBefore(name, a) {
  try {
    if (name === 'set_clipboard') return { clipboard: clipboard.readText() };
    if (name === 'save_routine' && a.name) {
      const file = path.join(app.getPath('home'), '.skyglide-memory.json');
      const all = JSON.parse(fs.readFileSync(file, 'utf8'));
      return { routineSteps: all[String(a.name).toLowerCase()] ?? null };
    }
    if (name === 'type' && a.clear_first) {
      // Read the field we are about to replace: select-all + copy, then put
      // the user's clipboard back. The type tool re-selects before typing.
      const saved = clipboard.readText();
      if (a.x != null && a.y != null) {
        const d = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).bounds;
        await xdo(clickArgs(toPx(a.x, d.x, d.width), toPx(a.y, d.y, d.height), 1, 1));
      }
      await xdo(['key', 'ctrl+a']); await sleep(60);
      await xdo(['key', 'ctrl+c']); await sleep(60);
      const fieldText = clipboard.readText();
      clipboard.writeText(saved);
      return { fieldText };
    }
  } catch {}
  return {};
}

// Perform one undo descriptor from shared/history.js.
async function performUndo(u) {
  switch (u.kind) {
    case 'clipboard': clipboard.writeText(u.text); return 'clipboard restored';
    case 'routine': {
      const file = path.join(app.getPath('home'), '.skyglide-memory.json');
      let all = {}; try { all = JSON.parse(fs.readFileSync(file, 'utf8')); } catch {}
      if (u.steps == null) delete all[u.name]; else all[u.name] = u.steps;
      fs.writeFileSync(file, JSON.stringify(all));
      return 'routine restored';
    }
    case 'backspace': {
      const r = await xdo(['key', '--repeat', String(Math.min(10000, u.count)),
        '--delay', '0', 'BackSpace']);
      return r.startsWith('error:') ? r : 'typed text deleted';
    }
    case 'restore_text': {
      const saved = clipboard.readText();
      clipboard.writeText(u.text);
      await xdo(['key', 'ctrl+a']); await sleep(60);
      const r = await xdo(['key', 'ctrl+v']); await sleep(60);
      clipboard.writeText(saved);
      return r.startsWith('error:') ? r : 'field text restored';
    }
    case 'move_back':
      try {
        if (fs.existsSync(u.to)) return 'error: ' + u.to + ' exists again, not overwriting';
        fs.renameSync(u.from, u.to); return 'moved back to ' + u.to;
      } catch (e) { return 'error: ' + e.message; }
    case 'remove_empty_folder':
      try { fs.rmdirSync(u.path); return 'folder removed'; }
      catch (e) { return 'error: ' + e.message; }
    default: return 'error: cannot undo ' + u.kind;
  }
}

async function tool(name, a) {
  if (name === 'history') return history ? history.list(a.count) : 'error: history unavailable';
  if (name === 'undo') return history ? history.undoLast(performUndo) : 'error: history unavailable';
  const before = history ? await captureBefore(name, a) : {};
  const result = await toolInner(name, a);
  if (history) history.record(name, a, result, before);
  return result;
}

async function toolInner(name, a) {
  if (['click','double_click','triple_click','right_click','middle_click','move','scroll','drag_and_drop'].includes(name)) showCursor(a.x, a.y);
  if (name === 'type' && a.x != null) showCursor(a.x, a.y);
  const d = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).bounds;
  const X = (v) => toPx(v, d.x, d.width), Y = (v) => toPx(v, d.y, d.height);
  const ok = (r, msg) => (r.startsWith('error:') ? r : msg);
  switch (name) {
    case 'click': case 'double_click': case 'triple_click': case 'right_click': case 'middle_click': {
      const btn = name === 'right_click' ? 3 : name === 'middle_click' ? 2 : 1;
      const clicks = name === 'double_click' ? 2 : name === 'triple_click' ? 3 : 1;
      return ok(await xdo(clickArgs(X(a.x), Y(a.y), btn, clicks)), 'clicked');
    }
    case 'click_named': {
      // No AT-SPI control list on Linux yet (too heavy to do well); only
      // OmniParser-named icons land in the cache. Honest error otherwise.
      const c = controlCache.get(String(a.label || '').toLowerCase());
      if (!c || Date.now() - c.at > 600000) return 'error: no control named "' + a.label + '" on Linux — look_again and click by coordinates';
      showCursor(c.x, c.y);
      return ok(await xdo(clickArgs(X(c.x), Y(c.y), 1, 1)), 'clicked ' + c.label);
    }
    case 'move': return ok(await xdo(['mousemove', String(X(a.x)), String(Y(a.y))]), 'moved');
    case 'drag_and_drop': {
      const r = await xdo(['mousemove', String(X(a.x)), String(Y(a.y)), 'mousedown', '1']);
      if (r.startsWith('error:')) return r;
      await sleep(120);
      await xdo(['mousemove', String(X(a.destination_x)), String(Y(a.destination_y))]);
      await sleep(120);
      return ok(await xdo(['mouseup', '1']), 'dragged');
    }
    case 'type': {
      if (a.x != null && a.y != null) {
        const r = await xdo(clickArgs(X(a.x), Y(a.y), 1, 1));
        if (r.startsWith('error:')) return r;
      }
      if (a.clear_first) await xdo(['key', 'ctrl+a']);
      // xdotool type is exact text; --clearmodifiers avoids stuck modifiers.
      let r = await xdo(['type', '--clearmodifiers', '--delay', '0', '--', String(a.text ?? '')]);
      if (!r.startsWith('error:') && a.press_enter) r = await xdo(['key', 'Return']);
      return ok(r, 'typed');
    }
    case 'hotkey': case 'press_key': {
      const combo = keyCombo(a.keys || a.key);
      if (!combo) return 'error: unknown key in "' + (a.keys || a.key) + '"';
      const times = Math.min(50, Math.max(1, a.times || 1));
      const args = ['key', '--repeat', String(times), '--delay', '30', combo];
      return ok(await xdo(args), 'pressed');
    }
    case 'scroll':
      return ok(await xdo(scrollArgs(X(a.x ?? 500), Y(a.y ?? 500), a.direction || 'down', a.amount)), 'scrolled');
    case 'tile_windows': return tileWindows(String(a.layout || 'quadrants').toLowerCase(), String(a.app || ''));
    case 'open_app': {
      // PATH binary first, then a .desktop id via gtk-launch. Verify one
      // exists instead of reporting "opening" for an app that never starts.
      const name = String(a.name || '').trim();
      if (!name) return 'error: no app name given';
      const inPath = await run('sh', ['-c', 'command -v -- "$1"', 'sh', name]);
      if (inPath && !inPath.startsWith('error:')) {
        spawn(name, [], { detached: true, stdio: 'ignore' }).on('error', () => {}).unref();
        return 'opening ' + name;
      }
      const launched = await run('gtk-launch', [name]);
      if (!launched.startsWith('error:')) return 'opening ' + name;
      return 'error: no app "' + name + '" found — use its binary or .desktop name (e.g. firefox, org.gnome.Nautilus)';
    }
    case 'navigate': {
      if (/^[a-z][a-z0-9+.-]*:/i.test(a.url) && !/^https?:\/\//i.test(a.url)) return 'error: only http and https links can be opened';
      const url = /^https?:\/\//i.test(a.url) ? a.url : 'https://' + a.url;
      if (!/^https?:\/\/[^/\s]+/i.test(url)) return 'error: only http and https links can be opened';
      shell.openExternal(url);
      return 'opening ' + url;
    }
    case 'write': case 'highlight': case 'clear_annotations':
      if (!overlay || overlay.isDestroyed()) return 'overlay gone';
      overlay.webContents.send(name, a); overlay.showInactive();
      clearTimeout(overlayTimer);
      overlayTimer = setTimeout(() => { if (overlay && !overlay.isDestroyed()) { overlay.webContents.send('cursor-hide'); overlay.hide(); } }, 30000);
      return name === 'clear_annotations' ? 'cleared' : 'shown';
    case 'confirm': {
      const r = await dialog.showMessageBox(panel, { type: 'question', title: 'Skyglide review',
        message: 'Review before I continue', detail: String(a.message || ''),
        buttons: ['Approve', 'Cancel'], defaultId: 1, cancelId: 1, noLink: true });
      return r.response === 0 ? 'approved' : 'cancelled';
    }
    case 'look_again': return 'looking';
    case 'get_clipboard': return clipboard.readText() || 'Clipboard has no text';
    case 'set_clipboard': clipboard.writeText(String(a.text)); return 'Copied';
    case 'browser_open': case 'browser_read': case 'browser_click': case 'browser_type':
      return browser(name, a);
    case 'save_routine': case 'get_routine': case 'list_routines': {
      const file = path.join(app.getPath('home'), '.skyglide-memory.json');
      let all = {}; try { all = JSON.parse(fs.readFileSync(file, 'utf8')); } catch {}
      if (name !== 'list_routines' && !String(a.name || '').trim())
        return 'error: routine needs a name';
      if (name === 'save_routine') {
        if (!String(a.steps || '').trim()) return 'error: routine needs steps';
        all[a.name.toLowerCase()] = a.steps; fs.writeFileSync(file, JSON.stringify(all)); return 'saved: ' + a.name; }
      if (name === 'list_routines') return Object.keys(all).join(', ') || 'No routines saved yet';
      if (all[a.name.toLowerCase()]) return all[a.name.toLowerCase()];
      const q = new Set(String(a.name).toLowerCase().split(/[^a-z]+/).filter(Boolean));
      let best = null, bestScore = 0;
      for (const [key, value] of Object.entries(all)) {
        const words = new Set((key + ' ' + value).toLowerCase().split(/[^a-z]+/).filter(Boolean));
        const score = [...q].filter((w) => words.has(w)).length / Math.max(1, q.size);
        if (score > bestScore) { bestScore = score; best = [key, value]; }
      }
      return best && bestScore > 0.35
        ? `Closest saved routine '${best[0]}': ${best[1]}`
        : 'No routine named ' + a.name + '. Saved: ' + Object.keys(all).join(', ');
    }
    case 'wait': await sleep(Math.min(10, Math.max(0.5, a.seconds || 1)) * 1000); return 'waited';
    default: return 'error: unknown tool ' + name;
  }
}

// Split screen via wmctrl: list windows, move/resize into regions.
async function tileWindows(layout, appName) {
  const wa = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea;
  const regs = regions(layout, wa);
  if (!regs) return 'error: unknown layout ' + layout;
  const list = await run('wmctrl', ['-lG']);
  if (list.startsWith('error:')) return list;
  const wins = list.split('\n').filter(Boolean).map((line) => {
    const m = line.match(/^(\S+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(\d+)\s+(\d+)\s+\S+\s+(.*)$/);
    return m ? { id: m[1], title: m[7] } : null;
  }).filter((w) => w && !/skyglide/i.test(w.title) &&
    (!appName || w.title.toLowerCase().includes(appName.toLowerCase())));
  if (!wins.length) return 'error: no windows found to tile' + (appName ? ' for ' + appName : '');
  const n = Math.min(wins.length, regs.length);
  for (let i = 0; i < n; i++) {
    const [x, y, w, h] = regs[i];
    await run('wmctrl', ['-i', '-r', wins[i].id, '-e', `0,${x},${y},${w},${h}`]);
  }
  return n < regs.length
    ? `partial: tiled ${n} window(s) into ${layout}; ${regs.length - n} more window(s) needed - open them (ctrl+n) and tile again`
    : `tiled ${n} window(s): ${layout}`;
}

// Chrome DevTools Protocol, same as Mac/Windows.
let cdpWs = null, cdpId = 0;
const cdpPending = new Map();
function cdpRun(url, expr) {
  return new Promise((resolve) => {
    const id = ++cdpId;
    const bail = setTimeout(() => { cdpPending.delete(id); resolve('error: browser timeout'); }, 10000);
    const send = () => {
      cdpPending.set(id, { resolve, bail });
      cdpWs.send(JSON.stringify({ id, method: 'Runtime.evaluate', params: { expression: expr, returnByValue: true, awaitPromise: true } }));
    };
    if (cdpWs && cdpWs.readyState === 1 && cdpWs.url === url) return send();
    try { cdpWs && cdpWs.close(); } catch {}
    cdpWs = new WebSocket(url);
    cdpWs.onopen = send;
    cdpWs.onmessage = (m) => {
      const j = JSON.parse(m.data); const p = cdpPending.get(j.id);
      if (p) { cdpPending.delete(j.id); clearTimeout(p.bail); p.resolve(j.result?.result?.value ?? 'done'); }
    };
    cdpWs.onerror = () => {
      for (const p of cdpPending.values()) { clearTimeout(p.bail); p.resolve('error: browser error'); }
      cdpPending.clear();
    };
  });
}
async function browser(name, a) {
  if (name === 'browser_open') {
    if (/^[a-z][a-z0-9+.-]*:/i.test(a.url || '') && !/^https?:\/\//i.test(a.url || ''))
      return 'error: only http and https links can be opened';
    const url = /^https?:\/\//i.test(a.url || '') ? a.url : 'https://' + a.url;
    if (!/^https?:\/\/[^/\s]+/i.test(url)) return 'error: only http and https links can be opened';
    a = { ...a, url };
  }
  const list = async () => { try { return await (await fetch('http://127.0.0.1:9222/json/list')).json(); } catch { return null; } };
  let targets = await list();
  if (!targets) {
    // Fail fast when no Chromium-family browser exists instead of polling
    // a dead port for 10 s while the user waits.
    const bin = await run('sh', ['-c',
      'command -v google-chrome || command -v google-chrome-stable || ' +
      'command -v chromium || command -v chromium-browser || command -v brave-browser']);
    if (!bin || bin.startsWith('error:'))
      return 'error: no Chrome/Chromium found for browser tools — install chromium, or use navigate + keyboard';
    const args = ['--remote-debugging-port=9222',
      '--user-data-dir=' + path.join(app.getPath('home'), '.skyglide-chrome'), '--no-first-run'];
    spawn(bin.split('\n')[0], args, { detached: true, stdio: 'ignore' }).unref();
    for (let i = 0; i < 20 && !targets; i++) { await sleep(500); targets = await list(); }
  }
  const page = targets?.find((t) => t.type === 'page');
  if (!page) return 'error: Chrome/Chromium did not open';
  const js = {
    browser_open: `location.href=${JSON.stringify(a.url)};'opening'`,
    browser_read: `document.title+' | '+location.href+'\\n'+document.body.innerText.slice(0,3000)`,
    browser_click: `(()=>{const w=${JSON.stringify((a.label || '').toLowerCase())};
      const els=[...document.querySelectorAll('a,button,[role=button],input[type=submit]')]
        .filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&r.height>0;});
      const n=e=>(e.innerText||e.getAttribute('aria-label')||e.value||'').trim().toLowerCase();
      const h=els.find(e=>n(e)===w)||els.find(e=>n(e).startsWith(w))||els.find(e=>n(e).includes(w));
      if(!h)return 'not found: '+${JSON.stringify(a.label || '')};
      h.scrollIntoView({block:'center'});h.click();return 'clicked '+n(h)})()`,
    browser_type: `(()=>{const w=${JSON.stringify((a.field || '').toLowerCase())};
      let f=document.activeElement;
      if(w){const els=[...document.querySelectorAll('input,textarea,[contenteditable]')];
        const n=e=>(e.getAttribute('aria-label')||e.placeholder||e.name||'').toLowerCase();
        f=els.find(e=>n(e).includes(w))||f;}
      if(!f||f===document.body)return 'no field found';
      f.focus();document.execCommand('selectAll');
      document.execCommand('insertText',false,${JSON.stringify(a.text || '')});return 'typed: '+String(f.value??f.innerText??'').slice(0,120)})()`,
  }[name];
  const runJs = (expr) => cdpRun(page.webSocketDebuggerUrl, expr);
  const result = await runJs(js);
  if (name === 'browser_open') {
    for (let i = 0; i < 20; i++) {
      await sleep(200);
      if (await runJs('document.readyState') === 'complete') break;
    }
    return browser('browser_read', {});
  }
  if (name === 'browser_click' && !String(result).startsWith('not found')) {
    await sleep(400);
    const page2 = await runJs("document.title+' | '+location.href+'\\n'+document.body.innerText.slice(0,800)");
    return result + '\n' + page2;
  }
  return result;
}

// Screenshot + diff crop, like Windows. No AT-SPI control list yet, so the
// picture is the observation; OmniParser icons still merge into click_named.
async function screenshot() {
  const display = screen.getDisplayNearestPoint(screen.getCursorScreenPoint());
  const scale = Math.min(1, (speedSide || 1024) / Math.max(display.size.width, display.size.height));
  const sources = await desktopCapturer.getSources({
    types: ['screen'],
    thumbnailSize: { width: Math.round(display.size.width * scale), height: Math.round(display.size.height * scale) },
  });
  const source = sources.find((x) => String(x.display_id) === String(display.id)) || sources[0];
  if (!source) return null;
  const thumb = source.thumbnail, size = thumb.getSize();
  const small = thumb.resize({ width: 48, height: 30 }).toBitmap();
  let note = '', shot = thumb;
  if (lastThumb && lastThumb.length === small.length) {
    let minX = 48, minY = 30, maxX = -1, maxY = -1;
    for (let y = 0; y < 30; y++) for (let x = 0; x < 48; x++) {
      const i = (y * 48 + x) * 4;
      if (Math.abs(small[i] - lastThumb[i]) > 24 || Math.abs(small[i + 1] - lastThumb[i + 1]) > 24 || Math.abs(small[i + 2] - lastThumb[i + 2]) > 24) {
        minX = Math.min(minX, x); maxX = Math.max(maxX, x);
        minY = Math.min(minY, y); maxY = Math.max(maxY, y);
      }
    }
    if (maxX >= 0) {
      const x0 = Math.max(0, minX - 3) / 48, y0 = Math.max(0, minY - 3) / 30;
      const x1 = Math.min(47, maxX + 3) / 48, y1 = Math.min(29, maxY + 3) / 30;
      if ((x1 - x0) * (y1 - y0) < 0.6) {
        shot = thumb.crop({ x: Math.round(x0 * size.width), y: Math.round(y0 * size.height),
          width: Math.max(1, Math.round((x1 - x0) * size.width)),
          height: Math.max(1, Math.round((y1 - y0) * size.height)) });
        note = `[Screen update crop: region x ${Math.round(x0 * 999)}...${Math.round(x1 * 999)}, ` +
          `y ${Math.round(y0 * 999)}...${Math.round(y1 * 999)} of the full screen; coordinates still 0-999.]`;
      }
    }
  }
  lastThumb = small;
  return { shot: shot.toJPEG(55).toString('base64'), note };
}
async function omniElements(shotBase64) {
  if (Date.now() - omniFailedAt < 60000 || !shotBase64) return [];
  try {
    const r = await fetch('http://127.0.0.1:8000/parse', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ image: shotBase64 }),
      signal: AbortSignal.timeout(1500),
    });
    const j = await r.json();
    return (j.elements || []).slice(0, 60).flatMap((e) => {
      const label = e.label || e.content;
      if (!label || e.x == null || e.y == null) return [];
      const x = e.x <= 1 ? e.x * 999 : e.x, y = e.y <= 1 ? e.y * 999 : e.y;
      return [{ label: String(label).slice(0, 60),
        x: Math.round(Math.min(999, Math.max(0, x))),
        y: Math.round(Math.min(999, Math.max(0, y))) }];
    });
  } catch { omniFailedAt = Date.now(); return []; }
}
async function observe() {
  const pic = await screenshot();
  let text = pic?.note || '';
  const icons = await omniElements(pic?.shot);
  if (icons.length) {
    controlCache = new Map(icons.map((c) => [c.label.toLowerCase(), { ...c, at: Date.now() }]));
    text += (text ? '\n' : '') + 'Icons on screen (click_named by label):\n' +
      icons.map((c) => '- ' + c.label + ' (' + c.x + ',' + c.y + ')').join('\n');
  }
  return { text, shot: pic?.shot || null };
}
ipcMain.handle('observe', async () => {
  try { return await observe(); }
  catch { const p = await screenshot().catch(() => null); return { text: p?.note || '', shot: p?.shot || null }; }
});
ipcMain.handle('tool', async (_, name, args) => {
  try { return await tool(name, args || {}); }
  catch (e) { return 'error: ' + e.message; }
});
ipcMain.handle('shot', async () => (await screenshot())?.shot || null);
ipcMain.handle('version', () => app.getVersion());
ipcMain.handle('openExternal', (_, url) => shell.openExternal(url));
// Gemini key encrypted at rest (DPAPI on Windows, keyring on Linux), never
// plaintext localStorage. No keyring -> 'plain:' file, mode 600, still out
// of the renderer's storage; it re-encrypts on the next save if one appears.
const keyFile = () => path.join(app.getPath('userData'), 'gemini-key.bin');
ipcMain.handle('key-get', () => {
  try {
    const buf = fs.readFileSync(keyFile());
    if (buf.subarray(0, 6).toString() === 'plain:') return buf.subarray(6).toString();
    return safeStorage.decryptString(buf);
  } catch { return ''; }
});
ipcMain.handle('key-set', (_, key) => {
  try {
    if (!key) { fs.rmSync(keyFile(), { force: true }); return true; }
    fs.mkdirSync(app.getPath('userData'), { recursive: true });
    const data = safeStorage.isEncryptionAvailable()
      ? safeStorage.encryptString(String(key)) : Buffer.from('plain:' + key);
    fs.writeFileSync(keyFile(), data, { mode: 0o600 });
    return true;
  } catch { return false; }
});

// Wake word: no free on-device engine wired on Linux yet. The toggle stays
// honest — turning it on reports unavailable instead of listening silently.
ipcMain.on('wake', (_, on) => {
  if (on && panel && !panel.isDestroyed()) panel.webContents.send('wake-unavailable');
});
ipcMain.on('state', (_, isConnected) => {
  connected = !!isConnected;
  if (overlay && !overlay.isDestroyed()) {
    if (connected) overlay.showInactive();
    overlay.webContents.send('stop-show', connected);
    if (!connected) overlay.setIgnoreMouseEvents(true, { forward: true });
  }
});
ipcMain.on('overlay-clickable', (_, on) => {
  if (overlay && !overlay.isDestroyed()) overlay.setIgnoreMouseEvents(!on, { forward: true });
});
ipcMain.on('stop', () => { if (panel && !panel.isDestroyed()) panel.webContents.send('stop'); });

if (!app.requestSingleInstanceLock()) app.quit();
app.on('second-instance', () => { if (panel && !panel.isDestroyed()) panel.show(); });
process.on('uncaughtException', (e) => {
  try { fs.appendFileSync(path.join(app.getPath('userData'), 'launch.log'), new Date().toISOString() + ' ' + e.stack + '\n'); } catch {}
  try { dialog.showErrorBox('Skyglide hit a problem', String(e.message || e)); } catch {}
});
app.whenReady().then(() => {
  panel = new BrowserWindow({ width: 340, height: 740, frame: false, transparent: true, resizable: false, show: false,
    webPreferences: { nodeIntegration: true, contextIsolation: false } });
  panel.loadFile(path.join(__dirname, 'panel.html'));
  panel.on('close', (e) => { if (!app.quitting) { e.preventDefault(); panel.hide(); } });
  const d = screen.getPrimaryDisplay().workArea;
  panel.setPosition(Math.max(d.x, d.x + d.width - 360), Math.max(d.y, d.y + d.height - 760));
  overlay = new BrowserWindow({ fullscreen: true, frame: false, transparent: true, alwaysOnTop: true, focusable: false, show: false,
    webPreferences: { nodeIntegration: true, contextIsolation: false } });
  overlay.setIgnoreMouseEvents(true);
  overlay.loadFile(path.join(__dirname, 'overlay.html'));
  overlay.on('close', (e) => { if (!app.quitting) { e.preventDefault(); overlay.hide(); } });
  bar = new BrowserWindow({ width: 600, height: 92, frame: false, transparent: true, resizable: false,
    alwaysOnTop: true, skipTaskbar: true, show: false,
    webPreferences: { nodeIntegration: true, contextIsolation: false } });
  bar.loadFile(path.join(__dirname, 'commandbar.html'));
  bar.on('close', (e) => { if (!app.quitting) { e.preventDefault(); bar.hide(); } });
  panel.show();
  panel.focus();
  try {
    tray = new Tray(path.join(__dirname, 'icon.png'));
    tray.setToolTip('Skyglide');
    tray.on('click', () => { if (!panel || panel.isDestroyed()) return; panel.isVisible() ? panel.hide() : panel.show(); });
    tray.setContextMenu(Menu.buildFromTemplate([{ label: 'Show Skyglide', click: () => panel.show() }, { label: 'Quit', click: () => { app.quitting = true; app.quit(); } }]));
  } catch {}
  try { globalShortcut.register('Alt+Shift+Space', toggleBar); } catch {}
});
function toggleBar() {
  if (!bar || bar.isDestroyed()) return;
  if (bar.isVisible()) { bar.hide(); return; }
  const d = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea;
  bar.setPosition(d.x + Math.round((d.width - 600) / 2), d.y + d.height - 150);
  bar.show(); bar.focus();
  bar.webContents.send('focus');
}
ipcMain.on('hide-bar', () => { if (bar && !bar.isDestroyed()) bar.hide(); });
ipcMain.on('command', (_, text) => {
  if (bar && !bar.isDestroyed()) bar.hide();
  if (panel && !panel.isDestroyed()) panel.webContents.send('command', String(text));
});
ipcMain.on('speed', (_, mode) => {
  speedSide = mode === 'deliberate' ? 1280 : mode === 'fast' ? 896 : 1024;
});
ipcMain.on('cursor-color', (_, name) => {
  if (overlay && !overlay.isDestroyed()) overlay.webContents.send('cursor-color', String(name));
});
ipcMain.on('caption', (_, text) => {
  if (!overlay || overlay.isDestroyed()) return;
  overlay.showInactive();
  overlay.webContents.send('caption', String(text));
  clearTimeout(overlayTimer);
  overlayTimer = setTimeout(() => { if (overlay && !overlay.isDestroyed()) { overlay.webContents.send('cursor-hide'); overlay.hide(); } }, 12000);
});
ipcMain.on('speaking', (_, level) => {
  if (!overlay || overlay.isDestroyed()) return;
  if (level > 0) { overlay.showInactive(); clearTimeout(overlayTimer); }
  overlay.webContents.send('speaking', level);
});
app.on('window-all-closed', () => {});
