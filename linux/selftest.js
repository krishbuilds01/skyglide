// Live self-test: Xvfb + real Electron + mock Ollama + mock YouTube in a
// real Chromium (system Chrome, or a cached Playwright/Puppeteer Chromium
// shimmed onto PATH), no key, no network. Every step is timed; the summary
// line is the speed scoreboard to compare before/after a change.
// Run: node selftest.js   (spawns Xvfb itself when DISPLAY is unset)
// Real-Chrome and tiling sections only run under the Xvfb we spawned, so a
// developer's real Chrome/desktop is never hijacked.
// Prints one line per check with timings; exit 1 if any check fails.
const { spawn, spawnSync } = require('child_process');
const http = require('http'); const fs = require('fs'); const os = require('os'); const path = require('path');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let fails = 0, checks = 0;
function check(name, ok, detail) {
  checks++;
  console.log((ok ? 'ok   ' : 'FAIL ') + name + (detail ? ' — ' + detail : ''));
  if (!ok) fails++;
}
async function timed(name, fn) {
  const t = Date.now(); const v = await fn();
  console.log('time ' + name + ': ' + (Date.now() - t) + 'ms');
  return v;
}

// Mock Ollama on the real Ollama port, plus a mock YouTube for the CDP flow:
// search results -> video page -> Like -> comment -> file download.
let ollamaCalls = 0;
const mock = http.createServer((req, res) => {
  let body = ''; req.on('data', (c) => body += c); req.on('end', () => {
    if (req.url === '/api/tags') return res.end('{"models":[]}');
    if (req.url === '/api/chat') {
      ollamaCalls++;
      const j = JSON.parse(body || '{}');
      if (j.model === 'slow-model') // Esc/Stop must abort this, not sit 8 s
        return setTimeout(() => { try { res.end(JSON.stringify(
          { message: { content: '{"say":"slow done","tools":[],"done":true}' } })); } catch {} }, 8000);
      const sawShot = JSON.stringify(j).includes('"images"');
      const reply = ollamaCalls === 1
        ? { say: 'Copying', tools: [{ name: 'set_clipboard', args: { text: 'selftest-clip' } }], done: false }
        : { say: 'Done from local', tools: [], done: true };
      reply._sawShot = sawShot;
      return res.end(JSON.stringify({ message: { content: JSON.stringify(reply) } }));
    }
    res.setHeader('Content-Type', 'text/html');
    if (req.url.startsWith('/results'))
      return res.end('<title>mock search</title><input aria-label="Search" placeholder="Search">' +
        '<a href="/watch?v=1">Lo-fi beats to focus to</a><br>' +
        '<a href="/watch?v=2">Second video nobody clicks</a>');
    if (req.url.startsWith('/watch'))
      return res.end(`<title>Lo-fi beats - MockTube</title><h1>Lo-fi beats to focus to</h1>
        <button aria-label="Like" aria-pressed="false" onclick="this.textContent='Liked';
          this.setAttribute('aria-label','Liked');this.setAttribute('aria-pressed','true')">Like</button>
        <button onclick="document.getElementById('box').style.display='block'">Add a comment</button>
        <div id="box" style="display:none"><textarea placeholder="Add a comment..."></textarea>
        <button onclick="document.getElementById('comments').textContent=
          document.querySelector('textarea').value">Comment</button></div>
        <div id="comments"></div>
        <a href="/notes.txt" download="notes.txt">Download notes</a>
        <div style="height:3000px"></div>`);
    if (req.url === '/dup')
      return res.end('<meta charset="utf-8"><title>dup</title><button>Save</button>' +
        '<div style="height:300px"></div><button>Save</button>' +
        '<input type="password" aria-label="Password" placeholder="Password">' +
        '<div tabindex="0" onclick="this.textContent=\'Custom done\'">Custom Action</div>' +
        '<div role="option" aria-selected="false" onclick="this.setAttribute(\'aria-selected\',\'true\')">Blue Option</div>' +
        '<div id="sh"></div><script>sh.attachShadow({mode:"open"}).innerHTML=' +
        '"<button onclick=\\"this.textContent=\'Shadow done\'\\">Shadow Action</button>"</script>' +
        '<label for="em">Email</label><input id="em" type="email">' +
        '<label for="em2">Email address</label><input id="em2" type="email">' +
        '<label for="dt">Date</label><input id="dt" type="date">' +
        '<label for="cd">Code</label><input id="cd" maxlength="4">' +
        '<button onclick="this.textContent=\'Icon done\'">' +
        '<img alt="Play Icon" width="20" height="20"></button>' +
        '<input autocomplete="username">' +
        '<label for="tm">Time</label><input id="tm" type="time">' +
        '<button onclick="document.title=\'glyph closed\'">✕</button>' +
        '<button onclick="document.title=\'signed in\'">Sign in</button>' +
        '<button onclick="document.title=\'liked\'">👍🏽</button>' +
        '<button onclick="document.title=\'dash\'">📊</button>' +
        '<button onclick="document.title=\'sub\'">Subscribe</button>' +
        '<button onclick="document.title=\'sec\'">🛡️</button>' +
        '<button onclick="document.title=\'wifi\'">Wi-Fi settings</button>' +
        '<button onclick="document.title=\'dl\'">Downloads</button>' +
        '<button onclick="document.title=\'fs\'">Fullscreen</button>' +
        '<button onclick="document.title=\'watch\'">⌚</button>' +
        '<label for="when">When</label><input id="when" type="datetime-local">' +
        '<label for="amt">Amount</label><input id="amt" type="number">' +
        '<label for="col">Colour</label><input id="col" type="color">' +
        '<label for="wk">Week</label><input id="wk" type="week">' +
        '<label for="site">Website</label><input id="site" type="url">' +
        '<label for="pct">Percent</label><input id="pct" type="number">');
    if (req.url === '/notes.txt') {
      res.setHeader('Content-Type', 'text/plain');
      return res.end('skyglide notes file\n');
    }
    res.statusCode = 404; res.end('{}');
  });
});

// Mock counter endpoint: records every ping the app sends.
const counterPings = [];
const counterMock = http.createServer((req, res) => {
  let body = ''; req.on('data', (c) => body += c); req.on('end', () => {
    counterPings.push({ url: req.url, headers: req.headers, body: JSON.parse(body || '{}') });
    res.statusCode = 204; res.end();
  });
});

// System Chrome if present, else a cached Chromium from Playwright/Puppeteer.
function findChrome() {
  const sys = spawnSync('sh', ['-c',
    'command -v google-chrome || command -v google-chrome-stable || ' +
    'command -v chromium || command -v chromium-browser || command -v brave-browser'],
    { encoding: 'utf8' });
  if (sys.status === 0 && sys.stdout.trim()) return { bin: sys.stdout.trim(), system: true };
  const roots = [path.join(os.homedir(), '.cache', 'ms-playwright'),
    path.join(os.homedir(), '.cache', 'puppeteer')];
  for (const root of roots) {
    let dirs = []; try { dirs = fs.readdirSync(root); } catch { continue; }
    for (const d of dirs.sort().reverse()) {
      for (const rel of ['chrome-headless-shell-linux64/chrome-headless-shell',
        'chrome-linux/chrome', 'chrome-linux64/chrome']) {
        const p = path.join(root, d, rel);
        if (fs.existsSync(p)) return { bin: p, system: false };
      }
      // puppeteer layout: chrome/<rev>/chrome-linux64/chrome
      try {
        for (const rev of fs.readdirSync(path.join(root, d))) {
          const p = path.join(root, d, rev, 'chrome-linux64', 'chrome');
          if (fs.existsSync(p)) return { bin: p, system: false };
        }
      } catch {}
    }
  }
  return null;
}

async function main() {
  const tAll = Date.now();
  // Instant start with a fake partial-transcription stream: fires open
  // then search mid-utterance, once each, dedupes the model repeat.
  const instant = require('../shared/instant');
  const fired = new Map(), order = [];
  for (const partial of ['open', 'open you', 'open youtube', 'open youtube go mr beast'])
    for (const intent of instant.parseIntents(partial))
      if (!fired.has(intent.key)) { fired.set(intent.key, Date.now()); order.push(intent.key); }
  check('instant partial stream fires open+search',
    order.join('|') === 'nav:https://www.youtube.com|search:youtube:mr beast', order.join(','));
  check('instant dedupes model repeat',
    instant.isDupe({ name: 'browser_open', args: { url: 'https://www.youtube.com/feed' } }, fired));
  check('instant unclear partial waits',
    instant.parseIntents('open you').length === 0 && instant.parseIntents("don't open youtube").length === 0);
  await new Promise((r) => mock.listen(11434, '127.0.0.1', r));
  let xvfb = null, display = process.env.DISPLAY;
  if (!display) {
    display = ':' + (90 + process.pid % 9);
    xvfb = spawn('Xvfb', [display, '-screen', '0', '1280x800x24'], { stdio: 'ignore' });
    await sleep(700);
  }
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'skyglide-selftest-'));
  fs.mkdirSync(path.join(home, 'Downloads')); // headless Chrome won't create it
  const chrome = findChrome();
  fs.mkdirSync(path.join(home, 'bin'));
  // Fake app for the Gemini toolCall open_app check: proves the dispatch
  // really spawned something, via the marker file it writes.
  fs.writeFileSync(path.join(home, 'bin', 'skyglide-fakeapp'),
    '#!/bin/sh\ntouch "$HOME/fakeapp-opened"\n', { mode: 0o755 });
  let pathEnv = path.join(home, 'bin') + ':' + process.env.PATH;
  if (chrome && !chrome.system) // shim cached Chromium as google-chrome
    fs.symlinkSync(chrome.bin, path.join(home, 'bin', 'google-chrome'));
  console.log('info chrome: ' + (chrome ? chrome.bin : 'none found'));
  await new Promise((r) => counterMock.listen(0, '127.0.0.1', r));
  const counterUrl = 'http://127.0.0.1:' + counterMock.address().port + '/ping';
  const port = 19000 + process.pid % 900;
  const t0 = Date.now();
  const app = spawn(require('electron'), ['.', '--no-sandbox', '--disable-gpu',
    '--remote-debugging-port=' + port, '--user-data-dir=' + path.join(home, 'ud')],
    { cwd: __dirname, detached: true,
      env: { ...process.env, DISPLAY: display, HOME: home, PATH: pathEnv, SKYGLIDE_COUNTER_URL: counterUrl }, stdio: 'ignore' });
  const extraProcs = [];
  try {
    // Wait for the panel target, then talk CDP to it.
    const targets = async () =>
      (await (await fetch('http://127.0.0.1:' + port + '/json/list')).json());
    let page = null;
    for (let i = 0; i < 60 && !page; i++) {
      await sleep(250);
      try { page = (await targets()).find((t) => t.url.includes('panel.html')); } catch {}
    }
    check('panel launches', !!page, (Date.now() - t0) + 'ms to CDP target');
    if (!page) return;
    async function cdpClient(url) {
      const ws = new WebSocket(url);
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
      return { ws, cdp, ev };
    }
    const { ws, cdp, ev } = await cdpClient(page.webSocketDebuggerUrl);
    const inv = (n, a) => ev(`require('electron').ipcRenderer.invoke('tool',${JSON.stringify(n)},${JSON.stringify(a)})`);
    await timed('panel DOM ready', async () => {
      for (let i = 0; i < 40; i++) {
        if (await ev("document.getElementById('status')?.textContent")) break;
        await sleep(200);
      }
    });
    // Fresh profile has no key: panel says so (mic still off). Poll: the
    // key-get reply lands async and rewrites the static status line.
    let startStatus = '';
    for (let i = 0; i < 25; i++) {
      startStatus = await ev("document.getElementById('status')?.textContent || ''");
      if (/mic off|Add your Gemini key/.test(startStatus)) break;
      await sleep(200);
    }
    check('status starts disconnected, mic off',
      /mic off|Add your Gemini key/.test(startStatus), startStatus);
    const ver = await ev("require('electron').ipcRenderer.invoke('version')");
    check('version reported', /^\d+\.\d+\.\d+$/.test(ver), ver);
    check('fresh key field is empty', await ev("document.getElementById('key').value") === '',
      JSON.stringify(await ev("document.getElementById('key').value")));
    // Connect must actually start connecting: userStopped starts true and
    // the gen guard used to return before the socket was ever created.
    await ev("document.getElementById('key').value='test-key';document.getElementById('connect').click()");
    let connStatus = '';
    for (let i = 0; i < 25; i++) {
      connStatus = await ev("document.getElementById('status')?.textContent || ''");
      if (/Connecting|Connection failed|Reconnecting|check key/.test(connStatus)) break;
      await sleep(200);
    }
    check('Connect starts connecting (not dead on userStopped)',
      /Connecting|Connection failed|Reconnecting|check key/.test(connStatus), connStatus);
    await ev("disconnect();document.getElementById('key').value='';require('electron').ipcRenderer.invoke('key-set','')");

    // Live connect path against a fake Gemini Live socket: setup handshake,
    // pending typed command, toolCall -> toolResponse, cancellation,
    // interrupted, resumable handle + goAway reconnect, mic-blocked status.
    await ev(`window.__realWS=WebSocket;window.__realStartMic=startMic;window.__sockets=[];
      window.WebSocket=class{constructor(url){this.url=url;this.readyState=0;this.sent=[];window.__sockets.push(this);}
       send(d){this.sent.push(d);} close(){this.readyState=3;if(this.onclose)this.onclose();}
       open(){this.readyState=1;this.onopen&&this.onopen();}
       msg(o){this.onmessage&&this.onmessage({data:JSON.stringify(o)});}};`);
    await ev("document.getElementById('key').value='test-key';startMic=()=>{};" +
      "document.getElementById('connect').click();document.getElementById('connect').click()");
    await sleep(300);
    check('double-click Connect = one socket, second click cancels',
      await ev("window.__sockets.length") === 1 &&
      /mic off/.test(await ev("document.getElementById('status').textContent")),
      'sockets=' + await ev("window.__sockets.length") + ' status=' +
      await ev("document.getElementById('status').textContent"));
    await ev("document.getElementById('connect').click()");
    await sleep(300);
    await ev("window.__sockets[1].open()");
    const setup = await ev("window.__sockets[1].sent[0] || ''");
    check('setup sent with model + tools', /gemini-4-live/.test(setup) && /functionDeclarations/.test(setup));
    await ev("require('electron').ipcRenderer.send('command','hello sky')");
    await sleep(200);
    await ev("window.__sockets[1].msg({setupComplete:{}})");
    await sleep(300);
    check('setupComplete -> Connected + pending command sent',
      await ev("document.getElementById('status').textContent") === 'Connected' &&
      /hello sky/.test(await ev("window.__sockets[1].sent.join(' ')")));
    await ev("window.__sockets[1].msg({toolCall:{functionCalls:[{id:'1',name:'set_clipboard',args:{text:'gemini-clip'}}]}})");
    let toolResp = '';
    for (let i = 0; i < 20 && !/toolResponse/.test(toolResp); i++) {
      await sleep(200); toolResp = await ev("window.__sockets[1].sent.join(' ')");
    }
    check('toolCall runs and replies toolResponse', /toolResponse/.test(toolResp) &&
      (await inv('get_clipboard', {})) === 'gemini-clip');
    // The Windows failure shape: voice reply, nothing opening. One fake
    // Gemini batch — open_app + click + browser_open — must really act:
    // fake app spawned (marker file), click sent, page text read back,
    // all reported in the single toolResponse.
    const sentMark = await ev("window.__sockets[1].sent.length");
    await ev("window.__sockets[1].msg({toolCall:{functionCalls:[" +
      "{id:'a1',name:'open_app',args:{name:'skyglide-fakeapp'}}," +
      "{id:'a2',name:'click',args:{x:500,y:500}}," +
      "{id:'a3',name:'browser_open',args:{url:'http://127.0.0.1:11434/results?search_query=lofi'}}]}})");
    let batchResp = '';
    for (let i = 0; i < 75 && !/a3/.test(batchResp); i++) {
      await sleep(200);
      batchResp = await ev(`window.__sockets[1].sent.slice(${sentMark}).join(' ')`);
    }
    check('gemini batch open_app really spawns the app',
      fs.existsSync(path.join(home, 'fakeapp-opened')) &&
      /opening skyglide-fakeapp/.test(batchResp), batchResp.slice(0, 160));
    check('gemini batch click executes', /clicked/.test(batchResp),
      batchResp.slice(0, 160));
    check('gemini batch browser_open reads the page back',
      chrome ? /Lo-fi beats to focus to/.test(batchResp)
        : /error: no Chrome/.test(batchResp), batchResp.slice(0, 200));
    const sentBefore = await ev("window.__sockets[1].sent.length");
    await ev("window.__sockets[1].msg({toolCall:{functionCalls:[" +
      "{id:'2',name:'wait',args:{seconds:1}},{id:'3',name:'set_clipboard',args:{text:'cancelled-clip'}}]}});" +
      "window.__sockets[1].msg({toolCallCancellation:{ids:['3']}})");
    await sleep(1800);
    check('cancelled toolCall never runs, no reply',
      (await inv('get_clipboard', {})) === 'gemini-clip' &&
      await ev("window.__sockets[1].sent.length") === sentBefore);
    await ev("play(btoa('x'.repeat(48000)))");
    const playing = await ev("!!playCtx");
    await ev("window.__sockets[1].msg({serverContent:{interrupted:true}})");
    check('interrupted stops queued voice', playing && await ev("playCtx") === null);
    await ev("window.__sockets[1].msg({sessionResumptionUpdate:{resumable:false,newHandle:'bad-handle'}});" +
      "window.__sockets[1].msg({sessionResumptionUpdate:{resumable:true,newHandle:'good-handle'}});" +
      "window.__sockets[1].msg({goAway:{timeLeft:'5s'}})");
    for (let i = 0; i < 20 && await ev("window.__sockets.length") < 3; i++) await sleep(200);
    await ev("window.__sockets[2] && window.__sockets[2].open()");
    await sleep(200);
    const setup2 = await ev("window.__sockets[2]?.sent[0] || ''");
    check('goAway reconnects with resumable handle only',
      /good-handle/.test(setup2) && !/bad-handle/.test(setup2), setup2.slice(0, 120));
    await ev("window.__sockets[2].msg({setupComplete:{}});disconnect();startMic=window.__realStartMic;" +
      "navigator.mediaDevices.getUserMedia=async()=>{throw new Error('denied')};" +
      "document.getElementById('connect').click()");
    await sleep(300);
    await ev("window.__sockets[3].open();window.__sockets[3].msg({setupComplete:{}})");
    await sleep(600);
    check('mic blocked status is shown, not overwritten',
      /Microphone blocked/.test(await ev("document.getElementById('status').textContent")),
      await ev("document.getElementById('status').textContent"));
    // Decl required is per-tool (label/path were optional everywhere),
    // dictate refuses while Gemini's mic is open, end_call hangs up
    // after replying (Mac parity).
    const declJson = JSON.parse(await ev("JSON.stringify(decl)"));
    const reqOf = (n) => declJson.find((d) => d.name === n).parameters.required;
    check('decl required: label/path/seconds required, optionals stay optional',
      reqOf('click_named').includes('label') && reqOf('trash_file').includes('path') &&
      reqOf('wait').includes('seconds') && !reqOf('type').includes('x') &&
      !reqOf('find_files').includes('path') && !!declJson.find((d) => d.name === 'end_call'));
    await ev("startMic=()=>{};document.getElementById('connect').click()");
    await sleep(300);
    await ev("window.__sockets[4].open();window.__sockets[4].msg({setupComplete:{}})");
    await sleep(300);
    await ev("document.getElementById('localSpeech').checked=true;paintSpeech();" +
      "document.getElementById('dictate').click()");
    await sleep(200);
    check('dictate while connected refused (no double-hear)',
      /just talk/.test(await ev("document.getElementById('status').textContent")),
      await ev("document.getElementById('status').textContent"));
    await ev("window.__sockets[4].msg({toolCall:{functionCalls:[{id:'9',name:'end_call',args:{}},{id:'10',name:'set_clipboard',args:{text:'after-goodbye'}}]}})");
    await sleep(600);
    check('end_call replies then hangs up, later steps do not run',
      /toolResponse/.test(await ev("window.__sockets[4].sent.join(' ')")) &&
      /call ended/.test(await ev("window.__sockets[4].sent.join(' ')")) &&
      /mic off|Listening/.test(await ev("document.getElementById('status').textContent")),
      await ev("document.getElementById('status').textContent"));
    await ev("disconnect();window.WebSocket=window.__realWS;" +
      "document.getElementById('key').value='';require('electron').ipcRenderer.invoke('key-set','');location.reload()");
    await sleep(1200);

    // Anonymous counter: off by default, exact detail text, no ping and no
    // install ID until the user turns it on; ID deleted on turn-off.
    const counterFile = path.join(home, '.skyglide-counter.json');
    const counterState = () => JSON.parse(fs.readFileSync(counterFile, 'utf8'));
    const waitPings = async (n) => {
      for (let i = 0; i < 20 && counterPings.length < n; i++) await sleep(150);
      return counterPings.length;
    };
    check('stats toggle off by default',
      await ev("document.getElementById('stats').checked") === false);
    check('stats detail says exactly what is sent',
      (await ev("document.getElementById('stats').parentElement.parentElement.textContent"))
        .includes('Share anonymous usage statsOnce a day: random install ID, platform, arch, ' +
          'app version, OS version. Country from IP; IP not stored.'));
    await sleep(600);
    check('no ping while off, no ID created',
      counterPings.length === 0 && !fs.existsSync(counterFile));
    await ev("document.getElementById('stats').click()");
    check('turning on pings once', await waitPings(1) === 1);
    const ping1 = counterPings[0];
    check('ping payload has exactly the five fields',
      JSON.stringify(Object.keys(ping1.body)) ===
        JSON.stringify(['install_id', 'platform', 'arch', 'app_version', 'os_version']) &&
      ping1.body.platform === 'linux' && ping1.body.arch === process.arch &&
      /^\d+\.\d+\.\d+$/.test(ping1.body.app_version) && !!ping1.body.os_version,
      JSON.stringify(ping1.body));
    check('ping ID matches state file (mode 600), plain UA',
      ping1.body.install_id === counterState().install_id &&
      (fs.statSync(counterFile).mode & 0o777) === 0o600 &&
      ping1.headers['user-agent'] === 'Skyglide/' + ping1.body.app_version,
      ping1.headers['user-agent']);
    await ev("require('electron').ipcRenderer.invoke('counter-set',true)");
    await sleep(600);
    check('no second ping same day', counterPings.length === 1);
    await ev("document.getElementById('stats').click()");
    await sleep(300);
    check('turning off deletes the ID',
      counterState().install_id === null && counterState().last_ping === 0 &&
      counterPings.length === 1);
    await ev("document.getElementById('stats').click()");
    check('turning back on is a fresh ID and pings', await waitPings(2) === 2 &&
      counterPings[1].body.install_id !== ping1.body.install_id);
    await ev("document.getElementById('stats').click()");
    await sleep(300);
    check('off again deletes the new ID', counterState().install_id === null);

    // Endpoint unset (the shipped default): toggle on, still no ping.
    {
      const home2 = fs.mkdtempSync(path.join(os.tmpdir(), 'skyglide-selftest-unset-'));
      const env2 = { ...process.env, DISPLAY: display, HOME: home2, PATH: pathEnv };
      delete env2.SKYGLIDE_COUNTER_URL;
      const port2 = port + 1;
      const app2 = spawn(require('electron'), ['.', '--no-sandbox', '--disable-gpu',
        '--remote-debugging-port=' + port2, '--user-data-dir=' + path.join(home2, 'ud')],
        { cwd: __dirname, detached: true, env: env2, stdio: 'ignore' });
      try {
        let page2 = null;
        for (let i = 0; i < 60 && !page2; i++) {
          await sleep(250);
          try {
            const list = await (await fetch('http://127.0.0.1:' + port2 + '/json/list')).json();
            page2 = list.find((x) => x.url.includes('panel.html'));
          } catch {}
        }
        check('unset-endpoint app launches', !!page2);
        if (page2) {
          const c2 = await cdpClient(page2.webSocketDebuggerUrl);
          for (let i = 0; i < 25; i++) { // target can precede DOM
            if (await c2.ev("!!document.getElementById('stats')")) break;
            await sleep(200);
          }
          await c2.ev("document.getElementById('stats').click()");
          await sleep(800);
          const st2 = JSON.parse(fs.readFileSync(
            path.join(home2, '.skyglide-counter.json'), 'utf8'));
          check('no ping when endpoint unset', counterPings.length === 2 && !!st2.install_id);
          await c2.ev("document.getElementById('stats').click()");
          await sleep(300);
          check('unset app: off deletes ID', JSON.parse(fs.readFileSync(
            path.join(home2, '.skyglide-counter.json'), 'utf8')).install_id === null);
          c2.ws.close();
        }
      } finally {
        try { process.kill(-app2.pid, 'SIGKILL'); } catch { app2.kill('SIGKILL'); }
        fs.rmSync(home2, { recursive: true, force: true });
      }
    }
    if (!chrome) { // browser tools must fail fast, not poll 10 s
      const t = Date.now();
      const r = await inv('browser_read', {});
      check('browser tool fails fast without Chrome',
        String(r).startsWith('error: no Chrome') && Date.now() - t < 3000,
        (Date.now() - t) + 'ms: ' + r);
    }
    // Guards: bad args error honestly instead of acting on a wrong target.
    check('click without coords errors', String(await inv('click', {})).startsWith('error:'));
    check('drag without destination errors',
      String(await inv('drag_and_drop', { x: 1, y: 1 })).startsWith('error:'));
    check('scroll bad direction errors',
      String(await inv('scroll', { direction: 'banana' })).startsWith('error:'));
    check('navigate empty url errors', String(await inv('navigate', {})).startsWith('error:'));
    check('browser_click empty label errors',
      String(await inv('browser_click', { label: '' })).startsWith('error:'));
    check('browser_open empty url errors',
      String(await inv('browser_open', {})).startsWith('error:'));
    check('partial coords error, not centre/focus guess',
      String(await inv('type', { text: 'x', x: 100 })).startsWith('error:') &&
      String(await inv('scroll', { direction: 'down', y: 100 })).startsWith('error:'));
    check('navigate tel: refused',
      String(await inv('navigate', { url: 'tel:123' })).startsWith('error:'));

    // Screenshot of the panel itself + the app's own screen capture.
    const shot = await timed('CDP screenshot', () => cdp('Page.captureScreenshot', { format: 'png' }));
    const png = Buffer.from(shot.result.data, 'base64');
    fs.writeFileSync(path.join(os.tmpdir(), 'skyglide-panel.png'), png);
    check('panel screenshot', png.length > 5000, png.length + ' bytes -> /tmp/skyglide-panel.png');
    const cap = await timed('observe (screenshot+omni probe)',
      () => ev("require('electron').ipcRenderer.invoke('observe',{})"));
    check('screen capture returns jpeg', !!cap.shot && cap.shot.length > 1000,
      cap.shot ? Math.round(cap.shot.length * 3 / 4) + ' bytes' : 'none');
    const cap2 = await timed('observe again (diff path)',
      () => ev("require('electron').ipcRenderer.invoke('observe',{})"));
    check('second observe ok', !!cap2.shot || /unchanged|Controls/.test(cap2.text || ''),
      cap2.shot ? 'shot' : (cap2.text || '').slice(0, 60));
    // Missed click: observe must force the picture (or exact controls),
    // never a hint alone that leaves the model retrying blind.
    // scroll is in the shared missedClick set too (Windows/Mac drifted).
    const cap3 = await ev("require('electron').ipcRenderer.invoke('observe',{acted:'scroll'})");
    check('missed-scroll observe forces picture or controls',
      !!cap3.shot || /Controls/.test(cap3.text || ''),
      cap3.shot ? 'shot' : (cap3.text || '').slice(0, 60));

    // Real xdotool input into the panel: click the key field, type, hotkey.
    const ptFor = async (id) => ev(`(()=>{const r=document.getElementById('${id}').getBoundingClientRect();
      return {x:Math.round((screenX+r.left+r.width/2)/1279*999),
              y:Math.round((screenY+r.top+r.height/2)/799*999),
              l:Math.round((screenX+r.left+6)/1279*999),
              r:Math.round((screenX+r.right-6)/1279*999)};})()`);
    await ev("document.getElementById('keyRow').click()"); await sleep(300); // key field lives in a drawer now
    const pt = await ptFor('key');
    await timed('tool click', () => inv('click', pt));
    await sleep(200);
    check('click focuses key field', await ev("document.activeElement.id") === 'key');
    const typeRes = await timed('tool type', () => inv('type', { text: 'hello-skyglide' }));
    check('typed text lands', await ev("document.getElementById('key').value") === 'hello-skyglide',
      typeRes + ' focus=' + await ev('document.activeElement.id'));
    await inv('hotkey', { keys: 'ctrl+a' });
    await inv('type', { text: 'replaced' });
    check('ctrl+a + type replaces', await ev("document.getElementById('key').value") === 'replaced');
    // One-shot type: click + clear + type + enter in a single xdotool run.
    const tType2 = Date.now();
    await inv('type', { x: pt.x, y: pt.y, clear_first: true, text: 'one-shot', press_enter: false });
    check('type click+clear+text one-shot',
      (await ev("document.getElementById('key').value")) === 'one-shot',
      (Date.now() - tType2) + 'ms');
    // Drag selects text in the field; double/triple/right/move/keys act.
    await inv('hotkey', { keys: 'ctrl+a' });
    await inv('type', { text: 'drag-select-me' });
    const dragT = Date.now();
    const dragRes = await inv('drag_and_drop',
      { x: pt.l, y: pt.y, destination_x: pt.r, destination_y: pt.y });
    const sel = await ev("(()=>{const k=document.getElementById('key');return k.selectionEnd-k.selectionStart;})()");
    check('drag selects text', dragRes === 'dragged' && sel > 0,
      (Date.now() - dragT) + 'ms selected=' + sel);
    check('double_click ok', (await inv('double_click', pt)) === 'clicked');
    check('triple_click ok', (await inv('triple_click', pt)) === 'clicked');
    check('right_click ok', (await inv('right_click', pt)) === 'clicked');
    await inv('press_key', { key: 'escape' });
    check('move ok', (await inv('move', { x: 100, y: 100 })) === 'moved');
    // Glide from far corner lands exact centre and clicks on arrival.
    await inv('move', { x: 950, y: 900 });
    const glideT = Date.now();
    await inv('click', pt);
    check('glide click lands exact centre fast',
      await ev("document.activeElement.id") === 'key' && Date.now() - glideT < 600,
      (Date.now() - glideT) + 'ms');
    check('press_key tab ok', (await inv('press_key', { key: 'tab' })) === 'pressed');
    check('hotkey ctrl+shift+t ok', (await inv('hotkey', { keys: 'ctrl+shift+t' })) === 'pressed');
    const bad = await inv('hotkey', { keys: 'banana' });
    check('unknown key errors honestly', String(bad).startsWith('error:'), bad);
    // Mac-parity tools: honest errors, screenshot file really lands.
    check('system_key bad key errors',
      String(await inv('system_key', { key: 'banana' })).startsWith('error:'));
    const shotFile = await inv('save_screenshot', { left: 0, top: 0, right: 500, bottom: 500 });
    check('save_screenshot writes PNG', String(shotFile).startsWith('Saved screenshot to ')
      && fs.existsSync(String(shotFile).slice('Saved screenshot to '.length)), shotFile);
    for (const [n, a] of [['go_back', {}], ['key_down', { key: 'shift' }],
        ['key_up', { key: 'shift' }], ['mouse_down', {}], ['mouse_up', {}]])
      check(n + ' known tool', !String(await inv(n, a)).startsWith('error: unknown tool'));
    // Scroll really scrolls: make the panel tall, wheel over it, read scrollY.
    await ev("const p=document.querySelector('.panel');p.style.height='300px';p.insertAdjacentHTML('beforeend','<div style=height:2000px></div>');p.scrollTop=0");
    const panelPt = await ev(`(()=>{const r=document.querySelector('.panel').getBoundingClientRect();
      return {x:Math.round((screenX+r.left+r.width/2)/1280*999),
              y:Math.round((screenY+r.top+80)/800*999)};})()`);
    const scroll = await timed('tool scroll', () =>
      inv('scroll', { x: panelPt.x, y: panelPt.y, direction: 'down', amount: 500 }));
    await sleep(300);
    const scrollY = await ev("document.querySelector('.panel').scrollTop");
    check('scroll tool scrolls panel', scroll === 'scrolled' && scrollY > 0, 'scrollY=' + scrollY);
    await ev("location.reload()"); await sleep(1000);

    // Voice preview must stay clickable with no cache (it fetches on click).
    await ev("document.getElementById('key').value='';localStorage.clear();location.reload()");
    await sleep(1200);
    await ev("document.getElementById('voiceHead').click()"); await sleep(200);
    check('preview button enabled without cache',
      await ev("!!document.querySelector('.prev') && !document.querySelector('.prev').disabled"));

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
    const clip = await inv('get_clipboard', {});
    check('local tool actually ran (clipboard)', clip === 'selftest-clip', clip);

    // One agent at a time: a typed command during a Gemini batch queues
    // instead of interleaving local tools, then drains when it ends.
    await ev("batchRunning=1;runLocal('copy the thing')");
    check('local command queues during Gemini batch',
      (await ev("document.getElementById('status').textContent")).includes('Queued')
      && await ev("localQueue.length") === 1);
    await ev("batchRunning=0;drainLocalQueue()");
    let qStatus = '';
    for (let i = 0; i < 40; i++) {
      await sleep(250);
      qStatus = await ev("document.getElementById('status').textContent");
      if (qStatus.includes('Done from local')) break;
    }
    check('queued local task drains after batch', qStatus.includes('Done from local'), qStatus);
    check('set_clipboard huge text refused',
      String(await inv('set_clipboard', { text: 'x'.repeat(50001) })).startsWith('error: set_clipboard'));
    check('trash home refused',
      String(await inv('trash_file', { path: '~' })).includes('refusing to trash'));

    // History + undo: clipboard change is logged and reversible.
    const hist = await inv('history', {});
    check('history lists actions', String(hist).includes('copied'), String(hist).slice(0, 90));
    await inv('set_clipboard', { text: 'undo-me' });
    const undid = await inv('undo', {});
    check('undo restores clipboard', String(undid).startsWith('undid')
      && (await inv('get_clipboard', {})) === 'selftest-clip', String(undid));

    // File tools: make/list/move/trash + undo brings the trashed file back.
    const docsDir = path.join(home, 'docs');
    check('make_folder', String(await inv('make_folder', { path: docsDir })).startsWith('Created'));
    fs.writeFileSync(path.join(home, 'report.txt'), 'quarterly');
    check('move_file into folder', String(await inv('move_file',
      { from: path.join(home, 'report.txt'), to: docsDir })).startsWith('Moved to'));
    check('list_files sees it', String(await inv('list_files', { path: docsDir })).includes('report.txt'));
    check('read_file', (await inv('read_file', { path: path.join(docsDir, 'report.txt') })) === 'quarterly');
    check('trash_file recoverable', String(await inv('trash_file',
      { path: path.join(docsDir, 'report.txt') })).includes('to Trash (recoverable) at'));
    check('undo untrashes', String(await inv('undo', {})).startsWith('undid')
      && fs.existsSync(path.join(docsDir, 'report.txt')));

    // Regression: quota-meter removal once left a dangling if that gated
    // every Gemini tool call in both panels.
    for (const plat of ['linux', 'windows']) {
      const html = fs.readFileSync(path.join(__dirname, '..', plat, 'panel.html'), 'utf8');
      check(plat + ' tool calls not gated by usageMetadata',
        !html.includes('usageMetadata') && html.includes('if(m.toolCall)runBatch'));
    }
    // browser_open must refuse javascript:/file: before touching Chrome.
    for (const url of ['javascript:alert(1)', 'file:///etc/passwd']) {
      const r = await inv('browser_open', { url });
      check('browser_open refuses ' + url.split(':')[0] + ':', String(r).startsWith('error: only http'), r);
    }
    check('navigate refuses space host',
      String(await inv('navigate', { url: 'https://exa mple.com' })).startsWith('error: only http'));
    check('type empty errors', String(await inv('type', { text: '' })).startsWith('error: type needs'));
    check('set_clipboard missing text errors',
      String(await inv('set_clipboard', {})).startsWith('error: set_clipboard'));
    // Routines / smart memory: round-trip, list, fuzzy, overwrite, disk,
    // corrupt-file recovery, honest errors on missing name/steps.
    check('routine save', (await inv('save_routine', { name: 'morning', steps: 'open mail' })) === 'saved: morning');
    check('routine get', (await inv('get_routine', { name: 'morning' })) === 'open mail');
    check('routine list', String(await inv('list_routines', {})).includes('morning'));
    check('routine fuzzy get', String(await inv('get_routine', { name: 'morning mail' })).includes('open mail'));
    check('routine overwrite', (await inv('save_routine', { name: 'morning', steps: 'open mail and calendar' })) === 'saved: morning'
      && (await inv('get_routine', { name: 'morning' })) === 'open mail and calendar');
    const memFile = path.join(home, '.skyglide-memory.json');
    check('routine file on disk', JSON.parse(fs.readFileSync(memFile, 'utf8')).morning === 'open mail and calendar');
    check('routine missing name errors', String(await inv('save_routine', { steps: 'x' })).startsWith('error:'));
    check('routine missing steps errors', String(await inv('save_routine', { name: 'x' })).startsWith('error:'));
    fs.writeFileSync(memFile, 'not json{{{');
    check('routine corrupt file honest', String(await inv('get_routine', { name: 'morning' })).includes('No routine'));
    check('routine save recovers corrupt file',
      (await inv('save_routine', { name: 'morning', steps: 'open mail' })) === 'saved: morning');
    const tOpen = Date.now();
    const noApp = await inv('open_app', { name: 'skyglide-no-such-app-xyz' });
    check('open_app unknown app errors honestly', String(noApp).startsWith('error: no app'),
      (Date.now() - tOpen) + 'ms: ' + noApp);

    // Canvas / guide mode: write + highlight land on the overlay, clear wipes.
    const overlayTarget = (await targets()).find((t) => t.url.includes('overlay.html'));
    check('overlay target exists', !!overlayTarget);
    if (overlayTarget) {
      const ov = await cdpClient(overlayTarget.webSocketDebuggerUrl);
      const tCanvas = Date.now();
      await inv('write', { text: 'Step 1: click Like', x: 200, y: 200, color: 'blue' });
      await inv('write', { text: 'Step 2: comment', x: 200, y: 320, size: 'big' });
      await inv('highlight', { x: 500, y: 400, width: 200, height: 80 });
      await sleep(300);
      const boards = await ov.ev("document.querySelectorAll('.board').length");
      const boxes = await ov.ev("document.querySelectorAll('.box').length");
      const boardText = await ov.ev("document.querySelector('.board')?.textContent");
      check('canvas write+highlight on overlay', boards === 2 && boxes === 1 && boardText.includes('Step 1'),
        (Date.now() - tCanvas) + 'ms boards=' + boards + ' boxes=' + boxes);
      const ovShot = await ov.cdp('Page.captureScreenshot', { format: 'png' });
      const ovPng = Buffer.from(ovShot.result.data, 'base64');
      fs.writeFileSync(path.join(os.tmpdir(), 'skyglide-overlay.png'), ovPng);
      check('overlay screenshot', ovPng.length > 3000, ovPng.length + ' bytes -> /tmp/skyglide-overlay.png');
      await inv('clear_annotations', {});
      await sleep(200);
      check('clear_annotations wipes canvas',
        (await ov.ev("document.querySelectorAll('.board,.box').length")) === 0);
      ov.ws.close();
    }

    // Confirm: native dialog, default is Cancel; Left+Enter approves.
    if (xvfb) {
      const xkey = (...keys) => spawnSync('xdotool', ['key', ...keys],
        { env: { ...process.env, DISPLAY: display } });
      for (const [label, keys, want] of [['Cancel', ['Return'], 'cancelled'],
          ['Approve', ['Left', 'Return'], 'approved']]) {
        await ev(`window._c=null;require('electron').ipcRenderer.invoke('tool','confirm',
          {message:'post the comment?'}).then(r=>window._c=r);'started'`);
        await sleep(800);
        xkey(...keys);
        let got = null;
        for (let i = 0; i < 25 && !got; i++) { await sleep(200); got = await ev('window._c'); }
        check('confirm ' + label, got === want, String(got));
      }
    }

    // Overlay Stop button aborts a hung local wait; Esc does too.
    await ev("document.getElementById('localModel').value='slow-model'");
    if (overlayTarget) {
      const ov = await cdpClient(overlayTarget.webSocketDebuggerUrl);
      const tStop = Date.now();
      await ev("require('electron').ipcRenderer.send('command','slow task')");
      await sleep(900);
      const stopShown = await ov.ev("document.getElementById('stop').style.display");
      await ov.ev("document.getElementById('stop').click()");
      let s = '';
      for (let i = 0; i < 20; i++) {
        await sleep(200);
        s = await ev("document.getElementById('status').textContent");
        if (s.includes('Stopped')) break;
      }
      check('overlay Stop aborts local wait', stopShown === 'block' && s.includes('Stopped'),
        s + ' (' + (Date.now() - tStop) + 'ms)');
      ov.ws.close();
    }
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

    // Empty/non-string commands never reach the model (it improvised a task).
    const statusBefore = await ev("document.getElementById('status').textContent");
    await ev("require('electron').ipcRenderer.send('command','   ');" +
      "require('electron').ipcRenderer.send('command',123)");
    await sleep(600);
    check('empty command ignored', await ev("document.getElementById('status').textContent") === statusBefore,
      statusBefore);

    // Wake race: stopping detector #1 (slow to die) and starting #2 at once
    // used to let #1's late exit orphan #2 and report wake-unavailable.
    fs.mkdirSync(path.join(home, '.local', 'bin'), { recursive: true });
    fs.writeFileSync(path.join(home, '.local', 'bin', 'skyglide-wake'),
      '#!/bin/sh\n' +
      'n=$(cat "$HOME/wake-count" 2>/dev/null || echo 0); n=$((n+1)); echo $n > "$HOME/wake-count"\n' +
      'if [ "$n" = 1 ]; then trap "sleep 1; exit 0" TERM; while :; do sleep 0.2; done\n' +
      'else sleep 1.5; echo WAKE; while :; do sleep 0.2; done; fi\n', { mode: 0o755 });
    await ev("document.getElementById('wake').click()"); // on: detector 1
    await sleep(400);
    await ev("document.getElementById('wake').click()"); // off: kill 1 (dies in 1s)
    await ev("document.getElementById('wake').click()"); // on: detector 2
    let wakeStatus = '';
    for (let i = 0; i < 25; i++) {
      wakeStatus = await ev("document.getElementById('status').textContent");
      if (/Local ready|Wake word unavailable/.test(wakeStatus)) break;
      await sleep(200);
    }
    check('wake restart survives old detector exit',
      /Local ready/.test(wakeStatus) && await ev("document.getElementById('wake').checked"),
      wakeStatus);
    await ev("if(document.getElementById('wake').checked)document.getElementById('wake').click()");
    await sleep(300);

    // Caption pill: text shows, empty caption hides it (no empty pill).
    if (overlayTarget) {
      const ov = await cdpClient(overlayTarget.webSocketDebuggerUrl);
      await ev("require('electron').ipcRenderer.send('caption','hello caption')");
      await sleep(300);
      const shown = await ov.ev("document.getElementById('caption').style.display + ':' +" +
        "document.getElementById('caption').textContent");
      await ev("require('electron').ipcRenderer.send('caption','')");
      await sleep(300);
      const hidden = await ov.ev("document.getElementById('caption').style.display");
      check('caption shows text, empty hides pill', shown === 'block:hello caption' && hidden === 'none',
        shown + ' -> ' + hidden);
      ov.ws.close();
    }

    // Secure key: saved via main, survives reload, never in localStorage,
    // file mode 600.
    await ev(`['Charon','Orus','Puck','Kore','Aoede','Zephyr']
      .forEach(n=>localStorage['preview_'+n]='AAAA');
      require('electron').ipcRenderer.invoke('key-set','test-key-123')`);
    const keyFile = path.join(home, 'ud', 'gemini-key.bin');
    check('key file mode 600', fs.existsSync(keyFile)
      && (fs.statSync(keyFile).mode & 0o777) === 0o600,
      fs.existsSync(keyFile) ? (fs.statSync(keyFile).mode & 0o777).toString(8) : 'missing');
    await ev("location.reload()");
    await sleep(1500);
    check('key restored from secure storage after reload',
      (await ev("document.getElementById('key').value")) === 'test-key-123',
      JSON.stringify(await ev("document.getElementById('key').value")));
    check('key not in localStorage',
      (await ev("localStorage.getItem('key')")) === null);
    await ev("require('electron').ipcRenderer.invoke('key-set','')");

    // Panel light + dark screenshots (prefers-color-scheme emulation).
    const schemeShot = async (scheme) => {
      await cdp('Emulation.setEmulatedMedia',
        { features: [{ name: 'prefers-color-scheme', value: scheme }] });
      await sleep(250);
      const color = await ev("getComputedStyle(document.querySelector('.panel')).color");
      const s = await cdp('Page.captureScreenshot', { format: 'png' });
      const buf = Buffer.from(s.result.data, 'base64');
      fs.writeFileSync(path.join(os.tmpdir(), 'skyglide-panel-' + scheme + '.png'), buf);
      return { color, bytes: buf.length };
    };
    const light = await schemeShot('light');
    const dark = await schemeShot('dark');
    check('panel light/dark differ', light.color !== dark.color && light.bytes > 5000 && dark.bytes > 5000,
      'light ' + light.color + ' ' + light.bytes + 'B, dark ' + dark.color + ' ' + dark.bytes + 'B');
    await cdp('Emulation.setEmulatedMedia', { features: [] });

    // Mock YouTube in real Chromium via the browser tools, timed end to end:
    // search -> first video -> Like -> comment -> download a file.
    if (chrome && xvfb) {
      spawnSync('pkill', ['-f', 'skyglide-chrome']); // stale profile from a prior run
      await sleep(300);
      const tFlow = Date.now();
      const opened = await timed('browser_open search', () =>
        inv('browser_open', { url: 'http://127.0.0.1:11434/results?search_query=lofi' }));
      check('search page read back', String(opened).includes('Lo-fi beats to focus to'),
        String(opened).slice(0, 80));
      const vid = await timed('browser_click video', () =>
        inv('browser_click', { label: 'Lo-fi beats to focus to' }));
      check('video page opens', String(vid).includes('MockTube'), String(vid).slice(0, 80));
      const like = await timed('browser_click Like', () => inv('browser_click', { label: 'Like' }));
      check('Like verified in page text', String(like).includes('Liked'), String(like).slice(0, 80));
      await timed('browser_click Add a comment', () => inv('browser_click', { label: 'Add a comment' }));
      const typed = await timed('browser_type comment', () =>
        inv('browser_type', { field: 'comment', text: 'great video from skyglide' }));
      check('comment typed', String(typed).includes('great video'), String(typed).slice(0, 80));
      const posted = await timed('browser_click Comment', () => inv('browser_click', { label: 'Comment' }));
      check('comment posted verified', String(posted).includes('great video from skyglide'),
        String(posted).slice(0, 120));
      const read = await timed('browser_read', () => inv('browser_read', {}));
      check('browser_read sees title+comment',
        String(read).includes('MockTube') && String(read).includes('great video'));
      await timed('browser_click Download notes', () => inv('browser_click', { label: 'Download notes' }));
      let dl = '';
      for (let i = 0; i < 20 && !dl; i++) {
        await sleep(200);
        const f = path.join(home, 'Downloads', 'notes.txt');
        if (fs.existsSync(f)) dl = fs.readFileSync(f, 'utf8');
      }
      check('file task: download lands on disk', dl.includes('skyglide notes'), JSON.stringify(dl));
      console.log('time mock YouTube flow total: ' + (Date.now() - tFlow) + 'ms');
      // Same-URL reopen used to burn the full 4s poll; grace finishes ~350ms.
      const tRe = Date.now();
      await inv('browser_open', { url: 'http://127.0.0.1:11434/watch?v=1' });
      check('browser_open same URL fast', Date.now() - tRe < 2000, (Date.now() - tRe) + 'ms');
      await inv('browser_open', { url: 'http://127.0.0.1:11434/dup' });
      const amb = await inv('browser_click', { label: 'Save' });
      check('browser_click duplicate Save ambiguous', String(amb).startsWith('ambiguous'), String(amb).slice(0, 80));
      const pw = await inv('browser_type', { field: 'password', text: 'hunter2' });
      check('browser_type password refused', String(pw).includes('password field'), String(pw).slice(0, 80));
      const cust = await inv('browser_click', { label: 'Custom Action' });
      check('browser_click tabindex custom', String(cust).startsWith('clicked'), String(cust).slice(0, 60));
      const opt = await inv('browser_click', { label: 'Blue Option' });
      check('browser_click role=option', String(opt).startsWith('clicked'), String(opt).slice(0, 60));
      const sh = await inv('browser_click', { label: 'Shadow Action' });
      check('browser_click shadow DOM', String(sh).startsWith('clicked'), String(sh).slice(0, 60));
      const em = await inv('browser_type', { field: 'Email', text: 'a@b.com' });
      check('browser_type exact Email wins', String(em).startsWith('typed'), String(em).slice(0, 60));
      const dt = await inv('browser_type', { field: 'Date', text: '24 Dec 2026' });
      check('browser_type date words convert', String(dt).includes('2026-12-24'), String(dt).slice(0, 60));
      const cd = await inv('browser_type', { field: 'Code', text: '123456' });
      check('browser_type maxlength partial', String(cd).startsWith('partial:'), String(cd).slice(0, 60));
      const rd = await inv('browser_read', {});
      check('browser_read duplicate count', String(rd).includes('Save \u00d72'), String(rd).slice(-160));
      check('browser_read lists icon button by img alt',
        String(rd).includes('Play Icon'), String(rd).slice(-200));
      const ic = await inv('browser_click', { label: 'Play Icon' });
      check('browser_click icon-only button', String(ic).startsWith('clicked'), String(ic).slice(0, 60));
      const un = await inv('browser_type', { field: 'username', text: 'krish' });
      check('browser_type autocomplete-only field', String(un).startsWith('typed'), String(un).slice(0, 60));
      const tm2 = await inv('browser_type', { field: 'Time', text: '2pm' });
      check('browser_type 2pm converts', String(tm2).includes('14:00'), String(tm2).slice(0, 60));
      const wh = await inv('browser_type', { field: 'When', text: '24/12/2026 2:30 pm' });
      check('browser_type datetime converts', String(wh).includes('2026-12-24T14:30'), String(wh).slice(0, 60));
      const amt = await inv('browser_type', { field: 'Amount', text: '₹1,00,000' });
      check('browser_type rupee amount converts', String(amt).includes('100000'), String(amt).slice(0, 60));
      const col = await inv('browser_type', { field: 'Colour', text: 'red' });
      check('browser_type colour name converts', String(col).includes('#ff0000'), String(col).slice(0, 60));
      const wk = await inv('browser_type', { field: 'Week', text: '24 Dec 2026' });
      check('browser_type week from date', String(wk).includes('2026-W52'), String(wk).slice(0, 60));
      const site = await inv('browser_type', { field: 'Website', text: 'example.com' });
      check('browser_type url bare domain', String(site).includes('https://example.com'), String(site).slice(0, 60));
      const pct = await inv('browser_type', { field: 'Percent', text: '50 percent' });
      check('browser_type percent word', String(pct).includes('50'), String(pct).slice(0, 60));
      const lakh = await inv('browser_type', { field: 'Amount', text: '1.5 lakh' });
      check('browser_type lakh amount', String(lakh).includes('150000'), String(lakh).slice(0, 60));
      const noon = await inv('browser_type', { field: 'Time', text: 'noon' });
      check('browser_type noon converts', String(noon).includes('12:00'), String(noon).slice(0, 60));
      const spoken = await inv('browser_type', { field: 'Email', text: 'john at gmail dot com' });
      check('browser_type spoken email', String(spoken).includes('john@gmail.com'), String(spoken).slice(0, 60));
      const tmr = await inv('browser_type', { field: 'Date', text: 'tomorrow' });
      const want = new Date(Date.now() + 864e5).toISOString().slice(0, 10);
      const wantLocal = (() => { const d = new Date(); d.setDate(d.getDate() + 1);
        return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') +
          '-' + String(d.getDate()).padStart(2, '0'); })();
      check('browser_type tomorrow date',
        String(tmr).includes(wantLocal) || String(tmr).includes(want),
        String(tmr).slice(0, 60) + ' want ' + wantLocal);
      const halfPast = await inv('browser_type', { field: 'Time', text: 'half past 2' });
      check('browser_type half past converts', String(halfPast).includes('02:30'), String(halfPast).slice(0, 60));
      const fracAmt = await inv('browser_type', { field: 'Amount', text: '1/2' });
      check('browser_type fraction amount', String(fracAmt).includes('0.5'), String(fracAmt).slice(0, 60));
      const inDays = await inv('browser_type', { field: 'Date', text: 'in 3 days' });
      const want3 = (() => { const d = new Date(); d.setDate(d.getDate() + 3);
        return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') +
          '-' + String(d.getDate()).padStart(2, '0'); })();
      check('browser_type in 3 days date', String(inDays).includes(want3),
        String(inDays).slice(0, 60) + ' want ' + want3);
      const gl = await inv('browser_click', { label: 'close' });
      check('browser_click glyph button by word', String(gl).startsWith('clicked'), String(gl).slice(0, 60));
      const si = await inv('browser_click', { label: 'log in' });
      check('browser_click sign in by synonym', String(si).startsWith('clicked'), String(si).slice(0, 60));
      const lk = await inv('browser_click', { label: 'like' });
      check('browser_click skin-tone glyph', String(lk).startsWith('clicked'), String(lk).slice(0, 60));
      const dash = await inv('browser_click', { label: 'dashboard' });
      check('browser_click dashboard glyph', String(dash).startsWith('clicked'), String(dash).slice(0, 60));
      const words = await inv('browser_type', { field: 'Amount', text: 'two thousand' });
      check('browser_type word number amount', String(words).includes('2000'), String(words).slice(0, 60));
      const dblue = await inv('browser_type', { field: 'Colour', text: 'dark blue' });
      check('browser_type dark blue colour', String(dblue).includes('#00008b'), String(dblue).slice(0, 60));
      const bracket = await inv('browser_type', { field: 'Email', text: 'john [at] gmail [dot] com' });
      check('browser_type bracket email', String(bracket).includes('john@gmail.com'), String(bracket).slice(0, 60));
      const halfTwo = await inv('browser_type', { field: 'Time', text: 'half past two' });
      check('browser_type half past two', String(halfTwo).includes('02:30'), String(halfTwo).slice(0, 60));
      const basic = await inv('browser_type', { field: 'Date', text: '20261224' });
      check('browser_type basic iso date', String(basic).includes('2026-12-24'), String(basic).slice(0, 60));
      const fol = await inv('browser_click', { label: 'follow' });
      check('browser_click subscribe by follow synonym', String(fol).startsWith('clicked'), String(fol).slice(0, 60));
      const sec = await inv('browser_click', { label: 'security' });
      check('browser_click security glyph', String(sec).startsWith('clicked'), String(sec).slice(0, 60));
      const wifiB = await inv('browser_click', { label: 'wifi' });
      check('browser_click wifi in Wi-Fi settings', String(wifiB).startsWith('clicked'), String(wifiB).slice(0, 60));
      const dlB = await inv('browser_click', { label: 'download' });
      check('browser_click Downloads by download', String(dlB).startsWith('clicked'), String(dlB).slice(0, 60));
      const fsB = await inv('browser_click', { label: 'full screen' });
      check('browser_click Fullscreen by full screen', String(fsB).startsWith('clicked'), String(fsB).slice(0, 60));
      const watchB = await inv('browser_click', { label: 'watch' });
      check('browser_click watch glyph', String(watchB).startsWith('clicked'), String(watchB).slice(0, 60));
      const hund = await inv('browser_type', { field: 'Amount', text: 'a hundred' });
      check('browser_type a hundred amount', String(hund).includes('100'), String(hund).slice(0, 60));
      const pctW = await inv('browser_type', { field: 'Amount', text: 'fifty percent' });
      check('browser_type fifty percent amount', String(pctW).includes('50'), String(pctW).slice(0, 60));
      const nextWk = await inv('browser_type', { field: 'Date', text: 'next week' });
      const want7 = (() => { const d = new Date(); d.setDate(d.getDate() + 7);
        return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') +
          '-' + String(d.getDate()).padStart(2, '0'); })();
      check('browser_type next week date', String(nextWk).includes(want7),
        String(nextWk).slice(0, 60) + ' want ' + want7);
      spawnSync('pkill', ['-f', 'skyglide-chrome']);
    } else {
      console.log('skip mock YouTube CDP flow — ' + (chrome ? 'real DISPLAY, not hijacking Chrome' : 'no Chromium found'));
    }

    // Tiling: openbox + 4 xterms under our Xvfb, quadrants via wmctrl.
    const has = (bin) => spawnSync('sh', ['-c', 'command -v ' + bin]).status === 0;
    if (xvfb && has('openbox') && has('xterm')) {
      const env = { ...process.env, DISPLAY: display, HOME: home };
      extraProcs.push(spawn('openbox', [], { env, stdio: 'ignore' }));
      await sleep(900);
      for (let i = 1; i <= 4; i++)
        extraProcs.push(spawn('xterm', ['-T', 'Tile' + i, '-e', 'sleep', '60'], { env, stdio: 'ignore' }));
      await sleep(1200);
      const tTile = Date.now();
      const tiled = await inv('tile_windows', { layout: 'quadrants', app: 'Tile' });
      await sleep(600);
      const list = spawnSync('wmctrl', ['-lG'], { env, encoding: 'utf8' }).stdout;
      const wins = list.split('\n').filter((l) => /Tile\d/.test(l)).map((l) => {
        const m = l.match(/^\S+\s+-?\d+\s+(-?\d+)\s+(-?\d+)\s+(\d+)\s+(\d+)/);
        return m ? { x: +m[1], y: +m[2], w: +m[3], h: +m[4] } : null;
      }).filter(Boolean);
      const quads = new Set(wins.map((w) => (w.x > 320 ? 'R' : 'L') + (w.y > 200 ? 'B' : 'T')));
      check('tile quadrants under openbox',
        String(tiled).startsWith('tiled 4') && wins.length === 4 && quads.size === 4
          && wins.every((w) => w.w > 500 && w.w < 760 && hOk(w)),
        (Date.now() - tTile) + 'ms ' + tiled + ' ' + JSON.stringify(wins));
      function hOk(w) { return w.h > 280 && w.h < 520; }
      const halves = await inv('tile_windows', { layout: 'halves', app: 'Tile' });
      check('tile halves partial honest', String(halves).startsWith('tiled 2'), String(halves));
    } else {
      console.log('skip tiling — ' + (!xvfb ? 'real DISPLAY' : 'openbox/xterm not installed'));
    }

    // Browser CDP timing against a local mock search page (panel window).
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
    for (const p of extraProcs) try { p.kill('SIGKILL'); } catch {}
    spawnSync('pkill', ['-f', 'skyglide-chrome']);
    try { process.kill(-app.pid, 'SIGKILL'); } catch { app.kill('SIGKILL'); }
    if (xvfb) xvfb.kill(); mock.close(); counterMock.close();
    fs.rmSync(home, { recursive: true, force: true });
  }
  console.log('summary ' + checks + ' checks, ' + fails + ' failed, ' +
    (Date.now() - tAll) + 'ms total');
  console.log(fails ? fails + ' check(s) FAILED' : 'all checks passed');
  process.exit(fails ? 1 : 0);
}
main().catch((e) => { console.error('selftest crashed:', e.message); process.exit(1); });
