// Skyglide for Windows: same voice agent, same tools, Windows input via PowerShell.
const { app, BrowserWindow, Tray, Menu, ipcMain, desktopCapturer, screen, globalShortcut, shell } = require('electron');
const { execFile, spawn } = require('child_process');
const path = require('path'); const fs = require('fs');

let panel, overlay, tray;
const ps = (script) => new Promise((res) => {
  execFile('powershell', ['-NoProfile', '-Command', script], () => res('done'));
});
const INPUT = `
Add-Type @"
using System; using System.Runtime.InteropServices;
public class In {
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,int x,int y,uint d,IntPtr e);
 [DllImport("user32.dll")] public static extern void keybd_event(byte k,byte s,uint f,IntPtr e);
}
"@
`;
const VK = { enter: 13, tab: 9, escape: 27, backspace: 8, space: 32, up: 38, down: 40, left: 37, right: 39, ctrl: 17, alt: 18, shift: 16, win: 91, cmd: 91 };
const esc = (s) => s.replace(/'/g, "''");

async function tool(name, a) {
  const d = screen.getPrimaryDisplay().bounds;
  const X = (v) => Math.round(v / 1000 * d.width), Y = (v) => Math.round(v / 1000 * d.height);
  switch (name) {
    case 'click': case 'double_click': case 'right_click': {
      const btn = name === 'right_click' ? [8, 16] : [2, 4];
      const clicks = name === 'double_click' ? 2 : 1;
      await ps(INPUT + `[In]::SetCursorPos(${X(a.x)},${Y(a.y)}); Start-Sleep -m 120; ` +
        `1..${clicks} | % { [In]::mouse_event(${btn[0]},0,0,0,0); [In]::mouse_event(${btn[1]},0,0,0,0); Start-Sleep -m 80 }`);
      return 'clicked';
    }
    case 'type':
      // Clipboard paste: exact text, no SendKeys escaping bugs.
      await ps(`Set-Clipboard -Value '${esc(a.text)}'; Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.SendKeys]::SendWait('^v')`);
      return 'typed';
    case 'hotkey': case 'press_key': {
      const keys = (a.keys || a.key).toLowerCase().split('+').map(k => VK[k.trim()] || k.trim().toUpperCase().charCodeAt(0));
      await ps(INPUT + keys.map(k => `[In]::keybd_event(${k},0,0,0);`).join('') +
        [...keys].reverse().map(k => `[In]::keybd_event(${k},0,2,0);`).join(''));
      return 'pressed';
    }
    case 'scroll':
      await ps(INPUT + `[In]::SetCursorPos(${X(a.x ?? 500)},${Y(a.y ?? 500)}); [In]::mouse_event(2048,0,0,${(a.amount || 5) * (a.direction === 'up' ? 120 : -120)},0)`);
      return 'scrolled';
    case 'open_app':
      spawn('cmd', ['/c', 'start', '', a.name], { detached: true }); return 'opening ' + a.name;
    case 'navigate':
      shell.openExternal(a.url.startsWith('http') ? a.url : 'https://' + a.url); return 'opening';
    case 'write': case 'highlight':
      if (!overlay || overlay.isDestroyed()) return 'overlay gone'; overlay.webContents.send(name, a); overlay.showInactive();
      setTimeout(() => overlay.hide(), name === 'write' ? 15000 : 6000); return 'shown';
    case 'browser_open': case 'browser_read': case 'browser_click': case 'browser_type':
      return browser(name, a);
    case 'save_routine': case 'get_routine': case 'list_routines': {
      const file = path.join(app.getPath('home'), '.skyglide-memory.json');
      let all = {}; try { all = JSON.parse(fs.readFileSync(file, 'utf8')); } catch {}
      if (name === 'save_routine') { all[a.name.toLowerCase()] = a.steps; fs.writeFileSync(file, JSON.stringify(all)); return 'saved: ' + a.name; }
      if (name === 'list_routines') return Object.keys(all).join(', ') || 'No routines saved yet';
      return all[a.name.toLowerCase()] || 'No routine named ' + a.name;
    }
    case 'wait': await new Promise(r => setTimeout(r, (a.seconds || 1) * 1000)); return 'waited';
    default: return 'unknown tool';
  }
}

// Chrome DevTools Protocol, same as Mac.
async function browser(name, a) {
  const list = async () => { try { return await (await fetch('http://127.0.0.1:9222/json/list')).json(); } catch { return null; } };
  let targets = await list();
  if (!targets) {
    spawn('cmd', ['/c', 'start', 'chrome', '--remote-debugging-port=9222',
      '--user-data-dir=' + path.join(app.getPath('home'), '.skyglide-chrome'), '--no-first-run'], { detached: true });
    for (let i = 0; i < 20 && !targets; i++) { await new Promise(r => setTimeout(r, 500)); targets = await list(); }
  }
  const page = targets?.find(t => t.type === 'page');
  if (!page) return 'Chrome did not open';
  const js = {
    browser_open: `location.href=${JSON.stringify(a.url)};'opening'`,
    browser_read: `document.title+' | '+location.href+'\\n'+document.body.innerText.slice(0,3000)`,
    browser_click: `(()=>{const w=${JSON.stringify((a.label || '').toLowerCase())};const els=[...document.querySelectorAll('a,button,[role=button]')];const n=e=>(e.innerText||e.getAttribute('aria-label')||'').trim().toLowerCase();const h=els.find(e=>n(e)===w)||els.find(e=>n(e).includes(w));if(!h)return 'not found';h.scrollIntoView({block:'center'});h.click();return 'clicked '+n(h)})()`,
    browser_type: `(()=>{const f=document.activeElement;if(!f)return 'no field';document.execCommand('selectAll');document.execCommand('insertText',false,${JSON.stringify(a.text || '')});return 'typed'})()`,
  }[name];
  return new Promise((resolve) => {
    const ws = new WebSocket(page.webSocketDebuggerUrl);
    ws.onopen = () => ws.send(JSON.stringify({ id: 1, method: 'Runtime.evaluate', params: { expression: js, returnByValue: true, awaitPromise: true } }));
    ws.onmessage = (m) => { const j = JSON.parse(m.data); if (j.id === 1) { ws.close(); resolve(j.result?.result?.value || 'done'); } };
    ws.onerror = () => resolve('browser error');
    setTimeout(() => resolve('browser timeout'), 10000);
  }).then(async (r) => {
    if (name === 'browser_open') { await new Promise(s => setTimeout(s, 2500)); return browser('browser_read', {}); }
    if (name === 'browser_click') await new Promise(s => setTimeout(s, 1200));
    return r;
  });
}

ipcMain.handle('tool', async (_, name, args) => {
  const result = await tool(name, args || {});
  await new Promise(r => setTimeout(r, 700));
  const d = screen.getPrimaryDisplay().size;
  const scale = Math.min(1, 1280 / Math.max(d.width, d.height));
  const sources = await desktopCapturer.getSources({ types: ['screen'], thumbnailSize: { width: Math.round(d.width * scale), height: Math.round(d.height * scale) } });
  return { result, screenshot: sources[0].thumbnail.toJPEG(65).toString('base64') };
});
ipcMain.handle('version', () => app.getVersion());
ipcMain.handle('openExternal', (_, url) => shell.openExternal(url));

app.whenReady().then(() => {
  panel = new BrowserWindow({ width: 340, height: 520, frame: false, transparent: true, resizable: false, show: false,
    webPreferences: { nodeIntegration: true, contextIsolation: false } });
  panel.loadFile('panel.html');
  panel.on('close', (e) => { if (!app.quitting) { e.preventDefault(); panel.hide(); } });
  const d = screen.getPrimaryDisplay().workArea;
  panel.setPosition(d.x + d.width - 360, d.y + d.height - 540);
  overlay = new BrowserWindow({ fullscreen: true, frame: false, transparent: true, alwaysOnTop: true, focusable: false, show: false,
    webPreferences: { nodeIntegration: true, contextIsolation: false } });
  overlay.setIgnoreMouseEvents(true);
  overlay.loadFile('overlay.html');
  overlay.on('close', (e) => { if (!app.quitting) { e.preventDefault(); overlay.hide(); } });
  tray = new Tray(path.join(__dirname, 'icon.png'));
  tray.setToolTip('Skyglide');
  tray.on('click', () => { if (!panel || panel.isDestroyed()) return; panel.isVisible() ? panel.hide() : panel.show(); });
  tray.setContextMenu(Menu.buildFromTemplate([{ label: 'Show Skyglide', click: () => panel.show() }, { label: 'Quit', click: () => { app.quitting = true; app.quit(); } }]));
  globalShortcut.register('Alt+Shift+Space', () => { if (!panel || panel.isDestroyed()) return; panel.isVisible() ? panel.hide() : panel.show(); });
  panel.show();
});
app.on('window-all-closed', () => {});
