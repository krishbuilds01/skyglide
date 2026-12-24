// Live self-test: Xvfb + real Electron + mock Ollama, no key, no network.
// Run: node selftest.js   (spawns Xvfb itself when DISPLAY is unset)
// Prints one line per check with timings; exit 1 if any check fails.
const { spawn } = require('child_process');
const http = require('http'); const fs = require('fs'); const os = require('os'); const path = require('path');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let fails = 0;
function check(name, ok, detail) {
  console.log((ok ? 'ok   ' : 'FAIL ') + name + (detail ? ' — ' + detail : ''));
  if (!ok) fails++;
}
async function timed(name, fn) {
  const t = Date.now(); const v = await fn();
  console.log('time ' + name + ': ' + (Date.now() - t) + 'ms');
  return v;
}

// Mock Ollama on the real Ollama port, plus a mock search page for CDP timing.
let ollamaCalls = 0;
const mock = http.createServer((req, res) => {
  let body = ''; req.on('data', (c) => body += c); req.on('end', () => {
    if (req.url === '/api/tags') return res.end('{"models":[]}');
    if (req.url === '/api/chat') {
      ollamaCalls++;
      const j = JSON.parse(body || '{}');
      if (j.model === 'slow-model') // Esc must abort this wait, not sit 8 s
        return setTimeout(() => res.end(JSON.stringify(
          { message: { content: '{"say":"slow done","tools":[],"done":true}' } })), 8000);
      const sawShot = JSON.stringify(j).includes('"images"');
      const reply = ollamaCalls === 1
        ? { say: 'Copying', tools: [{ name: 'set_clipboard', args: { text: 'selftest-clip' } }], done: false }
        : { say: 'Done from local', tools: [], done: true };
      reply._sawShot = sawShot;
      return res.end(JSON.stringify({ message: { content: JSON.stringify(reply) } }));
    }
    if (req.url.startsWith('/results')) {
      res.setHeader('Content-Type', 'text/html');
      return res.end('<title>mock search</title><input aria-label="Search" placeholder="Search">' +
        '<button>First video</button><button>Like</button>');
    }
    res.statusCode = 404; res.end('{}');
  });
});

async function main() {
  await new Promise((r) => mock.listen(11434, '127.0.0.1', r));
  let xvfb = null, display = process.env.DISPLAY;
  if (!display) {
    display = ':' + (90 + process.pid % 9);
    xvfb = spawn('Xvfb', [display, '-screen', '0', '1280x800x24'], { stdio: 'ignore' });
    await sleep(700);
  }
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'skyglide-selftest-'));
  const port = 19000 + process.pid % 900;
  const t0 = Date.now();
  const app = spawn(require('electron'), ['.', '--no-sandbox', '--disable-gpu',
    '--remote-debugging-port=' + port, '--user-data-dir=' + path.join(home, 'ud')],
    { cwd: __dirname, detached: true,
      env: { ...process.env, DISPLAY: display, HOME: home }, stdio: 'ignore' });
  try {
    // Wait for the panel target, then talk CDP to it.
    let page = null;
    for (let i = 0; i < 60 && !page; i++) {
      await sleep(250);
      try {
        const list = await (await fetch('http://127.0.0.1:' + port + '/json/list')).json();
        page = list.find((t) => t.url.includes('panel.html'));
      } catch {}
    }
    check('panel launches', !!page, (Date.now() - t0) + 'ms to CDP target');
    if (!page) return;
    const ws = new WebSocket(page.webSocketDebuggerUrl);
    await new Promise((r) => ws.onopen = r);
    let id = 0; const pending = new Map();
    ws.onmessage = (m) => { const j = JSON.parse(m.data); const p = pending.get(j.id);
      if (p) { pending.delete(j.id); p(j); } };
    const cdp = (method, params = {}) => new Promise((r) => {
      const i = ++id; pending.set(i, r);
      ws.send(JSON.stringify({ id: i, method, params }));
    });
    const ev = async (expr) => {
      const j = await cdp('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true });
      if (j.result?.exceptionDetails) throw new Error(JSON.stringify(j.result.exceptionDetails).slice(0, 300));
      return j.result?.result?.value;
    };
    await timed('panel DOM ready', async () => {
      for (let i = 0; i < 40; i++) {
        if (await ev("document.getElementById('status')?.textContent")) break;
        await sleep(200);
      }
    });
    check('status starts disconnected, mic off',
      (await ev("document.getElementById('status').textContent")).includes('mic off'));
    check('version shown', /^v\d/.test(await ev("document.getElementById('ver').textContent")),
      await ev("document.getElementById('ver').textContent"));
    check('fresh key field is empty', await ev("document.getElementById('key').value") === '',
      JSON.stringify(await ev("document.getElementById('key').value")));
    // No Chrome in this VM: browser tools must fail fast, not poll 10 s.
    const { spawnSync } = require('child_process');
    if (spawnSync('sh', ['-c', 'command -v google-chrome || command -v chromium || command -v chromium-browser || command -v brave-browser']).status !== 0) {
      const t = Date.now();
      const r = await ev("require('electron').ipcRenderer.invoke('tool','browser_read',{})");
      check('browser tool fails fast without Chrome',
        String(r).startsWith('error: no Chrome') && Date.now() - t < 3000,
        (Date.now() - t) + 'ms: ' + r);
    }

    // Screenshot of the panel itself + the app's own screen capture.
    const shot = await timed('CDP screenshot', () => cdp('Page.captureScreenshot', { format: 'png' }));
    const png = Buffer.from(shot.result.data, 'base64');
    fs.writeFileSync(path.join(os.tmpdir(), 'skyglide-panel.png'), png);
    check('panel screenshot', png.length > 5000, png.length + ' bytes -> /tmp/skyglide-panel.png');
    const cap = await timed('observe (screenshot+omni probe)',
      () => ev("require('electron').ipcRenderer.invoke('observe',{})"));
    check('screen capture returns jpeg', !!cap.shot && cap.shot.length > 1000,
      cap.shot ? Math.round(cap.shot.length * 3 / 4) + ' bytes' : 'none');

    // Real xdotool input into the panel: click the key field, type, hotkey.
    const pt = await ev(`(()=>{const r=document.getElementById('key').getBoundingClientRect();
      return {x:Math.round((screenX+r.left+r.width/2)/1280*999),
              y:Math.round((screenY+r.top+r.height/2)/800*999)};})()`);
    await timed('tool click', () => ev(
      `require('electron').ipcRenderer.invoke('tool','click',${JSON.stringify(pt)})`));
    await sleep(200);
    check('click focuses key field', await ev("document.activeElement.id") === 'key');
    const typeRes = await timed('tool type', () => ev(
      "require('electron').ipcRenderer.invoke('tool','type',{text:'hello-skyglide'})"));
    console.log('     type result:', typeRes);
    check('typed text lands', await ev("document.getElementById('key').value") === 'hello-skyglide', JSON.stringify(await ev("document.getElementById('key').value")) + ' focus=' + await ev('document.activeElement.id'));
    await ev("require('electron').ipcRenderer.invoke('tool','hotkey',{keys:'ctrl+a'})");
    await ev("require('electron').ipcRenderer.invoke('tool','type',{text:'replaced'})");
    check('ctrl+a + type replaces', await ev("document.getElementById('key').value") === 'replaced');
    const scroll = await timed('tool scroll', () => ev(
      "require('electron').ipcRenderer.invoke('tool','scroll',{x:500,y:500,direction:'down',amount:200})"));
    check('scroll tool ok', scroll === 'scrolled', scroll);
    const bad = await ev("require('electron').ipcRenderer.invoke('tool','hotkey',{keys:'banana'})");
    check('unknown key errors honestly', String(bad).startsWith('error:'), bad);

    // Voice preview must stay clickable with no cache (it fetches on click).
    await ev("document.getElementById('key').value='';localStorage.clear();location.reload()");
    await sleep(1200);
    check('preview button enabled without cache',
      await ev("!document.getElementById('preview').disabled"));

    // Local LLM hybrid path against the mock Ollama: typed command runs a
    // tool, then the done status must survive (not be overwritten).
    await ev(`document.getElementById('provider').value='local';
      document.getElementById('provider').dispatchEvent(new Event('change'));
      document.getElementById('localUrl').value='http://127.0.0.1:11434';`);
    const tLocal = Date.now();
    await ev("require('electron').ipcRenderer.send('command','copy the thing')");
    let status = '';
    for (let i = 0; i < 40; i++) {
      await sleep(250);
      status = await ev("document.getElementById('status').textContent");
      if (status.includes('Done from local')) break;
    }
    check('local LLM task completes, status kept', status.includes('Done from local'),
      status + ' (' + (Date.now() - tLocal) + 'ms, ' + ollamaCalls + ' model calls)');
    const clip = await ev("require('electron').ipcRenderer.invoke('tool','get_clipboard',{})");
    check('local tool actually ran (clipboard)', clip === 'selftest-clip', clip);

    // Regression: quota-meter removal once left a dangling if that gated
    // every Gemini tool call in both panels.
    for (const plat of ['linux', 'windows']) {
      const html = fs.readFileSync(path.join(__dirname, '..', plat, 'panel.html'), 'utf8');
      check(plat + ' tool calls not gated by usageMetadata',
        !html.includes('usageMetadata') && html.includes('if(m.toolCall)runBatch'));
    }
    // browser_open must refuse javascript:/file: before touching Chrome.
    for (const url of ['javascript:alert(1)', 'file:///etc/passwd']) {
      const r = await ev(`require('electron').ipcRenderer.invoke('tool','browser_open',{url:${JSON.stringify(url)}})`);
      check('browser_open refuses ' + url.split(':')[0] + ':', String(r).startsWith('error: only http'), r);
    }
    // Routines round-trip + honest errors on missing name/steps.
    const inv = (n, a) => ev(`require('electron').ipcRenderer.invoke('tool',${JSON.stringify(n)},${JSON.stringify(a)})`);
    check('routine save', (await inv('save_routine', { name: 'morning', steps: 'open mail' })) === 'saved: morning');
    check('routine get', (await inv('get_routine', { name: 'morning' })) === 'open mail');
    check('routine missing name errors', String(await inv('save_routine', { steps: 'x' })).startsWith('error:'));
    check('routine missing steps errors', String(await inv('save_routine', { name: 'x' })).startsWith('error:'));
    // History + undo: clipboard change is logged and reversible.
    await inv('set_clipboard', { text: 'hist-a' });
    await inv('set_clipboard', { text: 'hist-b' });
    const hist = await inv('history', {});
    check('history logs actions', String(hist).includes('copied 6 chars to clipboard (undoable)'), String(hist).split('\n')[0]);
    check('undo restores clipboard', String(await inv('undo', {})).startsWith('undid:')
      && (await inv('get_clipboard', {})) === 'hist-a');
    const tOpen = Date.now();
    const noApp = await inv('open_app', { name: 'skyglide-no-such-app-xyz' });
    check('open_app unknown app errors honestly', String(noApp).startsWith('error: no app'),
      (Date.now() - tOpen) + 'ms: ' + noApp);

    // Esc aborts a hung local-model wait fast.
    await ev("document.getElementById('localModel').value='slow-model'");
    const tEsc = Date.now();
    await ev("require('electron').ipcRenderer.send('command','slow task')");
    await sleep(700);
    await ev("document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape'}))");
    let escStatus = '';
    for (let i = 0; i < 20; i++) {
      await sleep(200);
      escStatus = await ev("document.getElementById('status').textContent");
      if (escStatus.includes('Stopped')) break;
    }
    check('Esc aborts local wait', escStatus.includes('Stopped') && Date.now() - tEsc < 4000,
      escStatus + ' (' + (Date.now() - tEsc) + 'ms)');
    await ev("document.getElementById('localModel').value='qwen2.5vl'");

    // Secure key: saved via main, survives reload, never in localStorage.
    // Cache fake previews first so reload does not fetch TTS with a fake key.
    await ev(`['Charon','Orus','Puck','Kore','Aoede','Zephyr']
      .forEach(n=>localStorage['preview_'+n]='AAAA');
      require('electron').ipcRenderer.invoke('key-set','test-key-123')`);
    await ev("location.reload()");
    await sleep(1500);
    check('key restored from secure storage after reload',
      (await ev("document.getElementById('key').value")) === 'test-key-123',
      JSON.stringify(await ev("document.getElementById('key').value")));
    check('key not in localStorage',
      (await ev("localStorage.getItem('key')")) === null);
    await ev("require('electron').ipcRenderer.invoke('key-set','')");

    // Browser CDP timing against a local mock search page (YouTube-shaped).
    const tCdp = Date.now();
    await ev("location.href='http://127.0.0.1:11434/results?search_query=test'");
    let title = '';
    for (let i = 0; i < 40; i++) {
      await sleep(100);
      title = await ev('document.title').catch(() => '');
      if (title === 'mock search') break;
    }
    check('CDP page load (mock search)', title === 'mock search', (Date.now() - tCdp) + 'ms');
    ws.close();
  } finally {
    try { process.kill(-app.pid, 'SIGKILL'); } catch { app.kill('SIGKILL'); }
    if (xvfb) xvfb.kill(); mock.close();
    fs.rmSync(home, { recursive: true, force: true });
  }
  console.log(fails ? fails + ' check(s) FAILED' : 'all checks passed');
  process.exit(fails ? 1 : 0);
}
main().catch((e) => { console.error('selftest crashed:', e.message); process.exit(1); });
