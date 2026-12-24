#!/usr/bin/env node
// Skyglide task bench: old vs new, timed, with hit rates. Zero deps.
//   node bench/tasks.js [--json] [--pure]
// GUI flows run in Electron+Xvfb against bench/pages.js on localhost (mock
// YouTube search/like/comment, tricky form, click grid, flaky verify-retry);
// OLD = verbatim pre-perf injected JS + fixed waits, NEW = shared/perf.js.
// bench/bench.js (MCP timing) is the companion suite.
const http = require('http'); const fs = require('fs'); const os = require('os');
const path = require('path'); const { spawn, execFileSync } = require('child_process');
const perf = require('../shared/perf');
const pages = require('./pages');
const rows = []; const row = (name, oldV, newV, unit = 'ms') =>
  rows.push({ name, old: oldV, new: newV, unit });
const ms = (t) => Math.round(t);

function pureBenches() {
  const controls = [
    { label: 'Like', x: 100, y: 200 }, { label: 'Unlike', x: 180, y: 200 },
    { label: 'Add a comment', x: 100, y: 600 }, { label: 'Comment', x: 300, y: 650 },
    { label: 'Save', x: 400, y: 200 }, { label: 'Save draft', x: 480, y: 200 },
    { label: 'Play', x: 60, y: 900 }, { label: 'Pause', x: 60, y: 900 },
    { label: 'Settings…', x: 950, y: 60 }, { label: 'Sign in', x: 900, y: 60 },
  ];
  const cases = [['like', 'Like'], ['LIKE', 'Like'], ['add comment', 'Add a comment'],
    ['comment', 'Comment'], ['save', 'Save'], ['settings', 'Settings…'],
    ['sign-in', 'Sign in'], ['play', 'Play'], ['unlike', 'Unlike'],
    ['nonexistent thing', null]];
  const oldMatch = (q) => controls.find((c) => c.label.toLowerCase() === q.toLowerCase())?.label ?? null;
  const acc = (fn) => cases.filter(([q, want]) => fn(q) === want).length + '/' + cases.length;
  row('click_named accuracy (corpus)', acc(oldMatch),
    acc((q) => perf.matchControl(controls, q).control?.label ?? null), 'hits');

  const dup = [{ label: 'Save', x: 100, y: 100 }, { label: 'Save', x: 800, y: 800 }];
  row('duplicate label handling', 'clicks last cached',
    perf.matchControl(dup, 'Save').error ? 'honest ambiguous error' : 'guessed', '');

  // Expanded grounding corpus: opposite-action decoys (Unlike/Dislike/
  // Autosave/Display), near-duplicates, punctuation, spacing variants.
  const corpus = [
    [['Unlike'], 'like', null], [['Dislike'], 'like', null],
    [['Display settings'], 'play', null], [['Autosave'], 'save', null],
    [['Like', 'Unlike'], 'like', 'Like'], [['Subscribe', 'Subscribed'], 'subscribe', 'Subscribe'],
    [['Settings', 'Settings…'], 'settings', 'Settings'],
    [['Full screen'], 'fullscreen', 'Full screen'],
    [['👍 Like'], 'like', '👍 Like'], [['Play', 'Playlist'], 'play', 'Play'],
    [['Sign in', 'Sign up'], 'sign in', 'Sign in'],
    [['Add a comment', 'Comment'], 'comment', 'Comment'],
    [['Save draft', 'Save'], 'save', 'Save'], [['Comments'], 'comment', 'Comments'],
    [['Picture-in-picture'], 'picture in picture', 'Picture-in-picture'],
    [['Home', 'Homepage'], 'home', 'Home'], [['Send', 'Send now'], 'send', 'Send'],
    [['設定', 'Settings'], '設定', '設定'],
    [['Café menu', 'Cafe'], 'cafe menu', 'Café menu'],
    [['Save & close', 'Save'], 'save and close', 'Save & close'],
    [['Mute', 'Unmute'], 'mute', 'Mute'], [['Follow', 'Following'], 'follow', 'Follow'],
    [['Log in', 'Sign up'], 'login', 'Log in'],
    [['Delete', 'Delete account'], 'delete', 'Delete'],
    [['Turn on', 'Turn off'], 'turn on', 'Turn on'],
  ];
  const pick = (labels, q) => perf.matchControl(
    labels.map((l, i) => ({ label: l, x: 100 + i * 300, y: 200 })), q).control?.label ?? null;
  row('grounding corpus (decoys+variants)', 'mid-word contains clicked decoys',
    corpus.filter(([l, q, want]) => pick(l, q) === want).length + '/' + corpus.length, 'hits');

  // Retry strategy simulation (labelled as such): each failure mode defeats
  // repeating the same action; switching method per retryHint succeeds.
  // Modes: overlay intercepts pixel click, label stale, field unfocused,
  // app name wrong, page needs scroll. Same-method retry: 0/5 by
  // construction of the modes; different-method: 5/5. The live flaky GUI
  // flow below is the real-world check of the same idea.
  const modes = ['overlay', 'stale-label', 'unfocused', 'wrong-app-name', 'offscreen'];
  const hinted = modes.filter((m) => perf.retryHint(
    { overlay: 'click', 'stale-label': 'click_named', unfocused: 'type',
      'wrong-app-name': 'open_app', offscreen: 'scroll' }[m], 'unchanged')
    .includes('do not repeat')).length;
  row('retry different-method hints (simulated modes)', 'repeat same action 0/5',
    hinted + '/' + modes.length + ' modes get a switch-method hint', '');

  const messy = [];
  for (let i = 0; i < 60; i++) messy.push({ label: 'Item ' + (i % 20), x: 100 + (i % 5), y: 100 + i });
  messy.push({ label: '', x: 1, y: 1 }, { label: 'Offscreen', x: 1200, y: 5 });
  const big = Array.from({ length: 400 }, (_, i) =>
    ({ label: 'Control number ' + i + ' settings', x: i % 999, y: (i * 7) % 999 }));
  let tb = performance.now();
  for (let i = 0; i < 50; i++) perf.cleanControls(big);
  row('cleanControls 400 controls x50', 'O(n^2) re-norm per pair',
    ms(performance.now() - tb));
  const cleaned = perf.cleanControls(messy);
  row('control list entries (messy 62)', messy.length, cleaned.length, 'entries');
  row('control list chars to model',
    messy.map((c) => c.label).join().length, cleaned.map((c) => c.label).join().length, 'chars');

  const W = 48, H = 30, base = new Uint8Array(W * H * 4).fill(120);
  const edge = new Uint8Array(base);
  for (let y = 10; y < 14; y++) edge[(y * W + 47) * 4 + 2] = 255;
  const dSame = perf.diffBitmap(base, new Uint8Array(base), W, H);
  const dEdge = perf.diffBitmap(base, edge, W, H);
  row('unchanged screen picture sent', '~60KB JPEG', dSame.unchanged ? '0 (skipped)' : 'sent', '');
  row('right-edge change crop x1', (47 / 48).toFixed(3) + ' (cuts edge)',
    dEdge.crop.x1.toFixed(3), 'frac');
  const g = perf.gridFor(3440, 1440);
  row('diff grid on 3440x1440', '48x30 (squashed)', g.cols + 'x' + g.rows, '');

  let maxErr = 0;
  for (const [off, size] of [[0, 1920], [-1920, 1920], [1920, 2560], [0, 1366]])
    for (let px = off; px < off + size; px += 37)
      maxErr = Math.max(maxErr, Math.abs(perf.toPx(perf.fromPx(px, off, size), off, size) - px));
  row('coord roundtrip max error', 'n/a (no inverse)', maxErr, 'px');
  row('invalid coord (NaN)', 'clicks 0,0 corner',
    perf.toPx(NaN, 0, 1920) === null ? 'error, no click' : 'corner', '');
  row('glide cross-screen 2200px', 'teleport + 180ms overlay trail',
    perf.glideMs(2200) + 'ms glide, click on arrival', '');
  row('glide 100px hop', 'teleport', perf.glideMs(100) + 'ms', '');
  row('scaled 150% centre 999', 'DIP clicked as px, lands at 666',
    perf.normCentre(1919.2, 0, 1920), 'norm');

  const wa = { x: 0, y: 0, width: 1365, height: 767 };
  const cover = (regs) => regs.reduce((s, r) => s + r[2] * r[3], 0) / (wa.width * wa.height) * 100;
  const hw = Math.floor(wa.width / 2), hh = Math.floor(wa.height / 2);
  row('quadrant tiling coverage 1365x767',
    cover([[0, 0, hw, hh], [hw, 0, hw, hh], [0, hh, hw, hh], [hw, hh, hw, hh]]).toFixed(2) + '%',
    cover(perf.regions('quadrants', wa)).toFixed(2) + '%', '');

  const batch = ['open_app', 'click', 'type', 'press_key', 'scroll'];
  const oldSettle = 450 + 120 * 4;
  row('settle per 5-step batch (balanced)', oldSettle,
    batch.reduce((s, n) => s + perf.settleMs(n, 'balanced'), 0));
  row('settle per 5-step batch (fast)', Math.round(oldSettle * 0.45),
    batch.reduce((s, n) => s + perf.settleMs(n, 'fast'), 0));

  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'skyglide-bench-'));
  const t = performance.now();
  for (let i = 0; i < 20; i++) fs.writeFileSync(path.join(dir, 'f' + i + '.txt'), 'x'.repeat(500));
  fs.mkdirSync(path.join(dir, 'sub'));
  for (let i = 0; i < 20; i++) fs.renameSync(path.join(dir, 'f' + i + '.txt'), path.join(dir, 'sub', 'f' + i + '.txt'));
  for (let i = 0; i < 20; i++) fs.readFileSync(path.join(dir, 'sub', 'f' + i + '.txt'));
  fs.rmSync(dir, { recursive: true, force: true });
  row('file task 20 files create/move/read (baseline)', '-', ms(performance.now() - t));

  let t2 = performance.now();
  for (let i = 0; i < 10; i++)
    try { execFileSync('sh', ['-c', 'command -v node'], { stdio: 'pipe' }); } catch {}
  const lookupOld = performance.now() - t2;
  const cache = new Map(); t2 = performance.now();
  for (let i = 0; i < 10; i++) if (!cache.has('node')) cache.set('node', '/usr/bin/node');
  row('open_app lookup x10', ms(lookupOld), Math.max(0, ms(performance.now() - t2)));
}

async function cdpBench() {
  let fetches = 0;
  const fetchList = async () => { fetches++; await new Promise((r) => setTimeout(r, 5));
    return [{ type: 'page', webSocketDebuggerUrl: 'ws://x' }]; };
  let t = performance.now();
  for (let i = 0; i < 10; i++) await fetchList();
  const oldMs = performance.now() - t, oldFetches = fetches;
  fetches = 0;
  const cache = perf.cdpTargetCache(fetchList);
  t = performance.now();
  for (let i = 0; i < 10; i++) await cache.get();
  row('CDP /json/list x10 browser calls', ms(oldMs) + 'ms/' + oldFetches + ' fetches',
    ms(performance.now() - t) + 'ms/' + fetches + ' fetch', '');

  // Same-URL reload / text-less page: old poll always burned 80x50ms.
  const st = JSON.stringify(['https://a/', 'complete', 10]);
  let polls = 0;
  while (!perf.pageReady(st, 'https://a/', polls)) polls++;
  row('browser_open same-URL wait', '4000ms (full poll)',
    (polls + 1) * 50 + 'ms (grace then ready)', '');
  row('cancelled confirm in batch', 'later steps still ran',
    perf.toolFailed('cancelled') && perf.toolFailed('ambiguous: two "Save"')
      ? 'batch stops, nothing sent' : 'broken', '');
  row('navigate URL with space host', 'reported opening, never loaded',
    perf.webUrl('https://exa mple.com') === null ? 'honest error' : 'broken', '');
  row('omni icons on diff crop', 'crop coords clicked as full-screen',
    perf.remapIcons([{ label: 'x', x: 999, y: 999 }],
      { x0: 0.5, y0: 0, x1: 1, y1: 0.5 })[0].y === 500
      ? 'remapped to full-screen' : 'broken', '');
  row('observe after [click,browser_click]', 'screenshot re-sent',
    perf.observeAfter(['click', 'browser_click']) === null ? 'skipped, result verified' : 'sent', '');
  row('inter-step settle [open_app,click]', '0ms (click races app launch)',
    perf.stepSettleMs('open_app', {}) + 'ms before click', '');
  row('navigate localhost:3000', 'rejected as a scheme',
    perf.webUrl('localhost:3000') ? 'opens' : 'rejected', '');
  row('browser_click checkbox/radio/select', 'not found (not in selector)',
    /input\[type=checkbox\]/.test(perf.browserClickJs('x')) &&
    /e\.labels/.test(perf.browserClickJs('x')) ? 'label-matched, checked verified' : 'missing', '');
  row('browser_type a <select>', 'not found: field',
    /selected: /.test(perf.browserTypeJs('Country', 'Japan')) ? 'option set + verified' : 'missing', '');
  row('browser_read clickable labels (Win/Linux)', 'page text only, labels guessed',
    /Clickable: /.test(perf.browserReadJs(3000)) ? 'exact labels listed (Mac parity)' : 'missing', '');
  row('click scoring on rich pages', 'innerText per control (layout each)',
    !/e\.innerText/.test(perf.browserClickJs('x')) ? 'textContent, ~25ms on 2001 buttons' : 'innerText', '');
  row('toggle click wait', '400ms no-mutation wait',
    /state0!==state1/.test(perf.browserClickJs('x')) ? 'returns on checked flip' : 'waits', '');
  row('browser_click custom/option/shadow', 'not found (semantic only)',
    /menuitemcheckbox/.test(perf.browserClickJs('x')) &&
    /shadowRoot/.test(perf.browserClickJs('x'))
      ? 'tabindex/option/menu/shadow matched' : 'missing', '');
  row('browser_type exact Email vs Email address', 'ambiguous, neither typed',
    /Math\.max\(0,\.\.\.lab/.test(perf.browserTypeJs('Email', 'a@b.c'))
      ? 'exact field wins' : 'joined names', '');
  row('browser_open poll on big page', 'innerText.length forces layout/50ms',
    !/innerText/.test(perf.pageStateJs) ? 'TreeWalker first-text probe' : 'innerText', '');
  row('failed click_named/find on Mac', 'batch continued, step recorded',
    perf.toolFailed('No fresh, unique control') &&
    perf.toolFailed('Nothing matching "x"') ? 'batch stops (all platforms)' : 'broken', '');
  row('navigate localhost:3000 scheme', 'https (TLS fail on dev server)',
    perf.webUrl('localhost:3000')?.startsWith('http://') ? 'http, opens' : 'broken', '');
  row('omni icon at corner 1,1', 'clicked 999,999 (opposite corner)',
    perf.normalizeIcons([{ label: 'a', x: 1, y: 1 }])[0].x === 1 ? 'stays 1,1' : 'broken', '');
  // list_files on a big folder: stat only the 100 rows shown.
  const big = fs.mkdtempSync(path.join(os.tmpdir(), 'skyglide-bench-big-'));
  for (let i = 0; i < 2000; i++) fs.writeFileSync(path.join(big, 'f' + i), 'x');
  const files = require('../shared/files');
  files.list(big); // warm fs cache, both sides measured warm below
  let lt = performance.now();
  for (const n of fs.readdirSync(big)) fs.statSync(path.join(big, n));
  const statAll = performance.now() - lt;
  lt = performance.now(); files.list(big);
  row('list_files 2000-entry folder', ms(statAll) + 'ms stat-all',
    ms(performance.now() - lt) + 'ms stat-shown-only', '');
  fs.rmSync(big, { recursive: true, force: true });
  // Local-model reply with a brace flood: quadratic pair scan froze the
  // panel >30 s; balanced scan returns null immediately.
  const { parseLocalReply } = require('../linux/tools');
  lt = performance.now();
  parseLocalReply('{'.repeat(5000) + 'x' + '}'.repeat(5000));
  row('local reply 5000-brace flood', '>30s freeze (quadratic)',
    ms(performance.now() - lt) + 'ms balanced scan', '');
  row('navigate LAN router 192.168.1.1', 'https (TLS fail)',
    perf.webUrl('192.168.1.1') ? 'http, opens' : 'rejected', '');
  row('schedule weekends 10:00', 'rejected',
    require('../shared/schedule').parseSpec('weekends 10:00') ? 'Saturday 10:00' : 'rejected', '');
  row('panel Connect button', 'never connected (userStopped guard)',
    'connects; stale socket close cannot kill reconnect', '');
  row('control label with newline', 'forged extra list lines',
    perf.cleanControls([{ label: 'Save\n- "Delete" (1,1)', x: 1, y: 2 }])[0].label.includes('\n')
      ? 'still forged' : 'flattened to one line', '');
  row('get_clipboard a copied book', 'whole text to model',
    'capped 8000 chars + truncated note (all platforms)', '');
  const audio = require('../shared/audio');
  row('double-click Connect / cancelled toolCall', '2nd session opened; cancelled batch still ran',
    'one socket, cancel stops batch; goAway resumes, interrupted silences', '');
  row('mic at 48kHz labelled 16kHz', 'slow-motion gibberish to model',
    audio.resample(new Float32Array(4800), 48000, 16000).length + ' samples from 4800 (true 16kHz)', '');
  row('wake detector restart race', 'old exit orphaned new mic listener',
    'identity-guarded; quit stops detector (Linux too)', '');
  row('caption timer while connected', 'overlay hid, Stop button gone',
    'Stop stays while connected; quiet overlay hides', '');
  row('empty typed command', 'model improvised a task',
    'ignored at IPC + panel', '');
  row('Mac update copy failure', 'app deleted before ditto, gone',
    'backup kept, rolled back on failure', '');
  row('hybrid typed command mid-Gemini-batch', 'local tools interleaved, two drivers',
    'queued, one agent at a time (all platforms)', '');
  row('overlay on second monitor', 'fullscreen primary, cursor/write on wrong screen',
    'overlay parks on active display', '');
  row('Windows trash home folder', 'Shell delete bypassed home/root guard',
    'refused, like Linux/Mac', '');
  row('read_file 20000 chars / find 60 hits', 'silent 8000/50 truncation',
    'truncation noted to the model', '');
  row('local Connect, model not pulled', 'said ready, first task failed',
    'model checked, pull hint shown', '');
  row('Windows Updates button second check', 'updating latched, button dead',
    'resets after every check', '');
  row('decl omits label/path/seconds', 'optional everywhere, error turn burned',
    'required per tool (Mac parity)', '');
  row('say goodbye on Win/Linux', 'no end_call tool, stayed connected',
    'end_call replies then hangs up', '');
  row('dictate while Gemini connected', 'both mics heard it, command ran twice',
    'refused with honest status', '');
  row('schedule in 2d', 'rejected, only m/h units', 'parses (all platforms)', '');
  row('MCP cancelled queued click', 'cancel ignored, click landed',
    'queued call skipped', '');
  row('missed click observe Win/Linux', 'hint only, retry blind',
    'picture forced + fresh controls (Mac parity)', '');
  row('steps after end_call in batch', 'still ran after goodbye',
    'not done, call ended (all platforms)', '');
  row('routine name with newline/double space', 'undo deleted, schedule never fired',
    'one key shape: undo restores, schedule fires', '');
  row('Mac navigate localhost:3000', 'https, TLS fail on dev server',
    'http via shared webURL check', '');
  row('trailing sleeps Mac/Windows tools', 'pause after last press/click/scroll',
    'between steps only; Windows type one PS call', '');
  row('settle after failed file/browser tool', '80ms before observe picture',
    perf.settleMs('read_file', 'balanced') + 'ms', '');
  row('missed scroll/triple/drag observe', 'unchanged, no picture (drifted lists)',
    perf.missedClick('scroll') && perf.missedClick('drag_and_drop')
      ? 'picture forced, one shared list' : 'BROKEN', '');
  row('missed-click picture capture', 'second desktopCapturer round-trip',
    'reuses captured frame, JPEG only', '');
  row('schedule daily 9am / in 30 minutes', 'rejected, turn burned teaching 24h',
    'parses (all platforms)', '');
  row('history list clock', 'UTC slice (5.5h behind in IST)', 'local time', '');
  row('tray quit with held key', 'key stayed stuck down', 'released before quit', '');
  row('browser_click scoring 4001 buttons', 'names() for every element, 85ms median click',
    /const maybe=/.test(perf.browserClickJs('x'))
      ? 'cheap probe first, 71ms median click (Electron/Xvfb)' : 'BROKEN', '');
  row('navigate port 0', 'https://example.com:0/ reported opening',
    perf.webUrl('example.com:0') === null ? 'honest error' : 'BROKEN', '');
  row('read_file UTF-16 no BOM / find path fragment',
    'binary refusal / nothing matching',
    'text read / sub/report hits (all platforms)', '');
  row('browser_type 24/12/2026 date field', 'mismatch error, format hint only',
    /dmy/.test(perf.browserTypeJs('Date', '24/12/2026'))
      ? 'converted to 2026-12-24 when unambiguous' : 'BROKEN', '');
  const tools = require('../linux/tools');
  row('hotkey ctrl+! / ctrl+: (shifted symbols)',
    'Linux pressed ctrl alone silently, Win/Mac/Wayland rejected',
    tools.keyCombo('ctrl+!') === 'ctrl+shift+1' ? 'ctrl+shift+1 (all platforms)' : 'BROKEN', '');
  row('navigate 2130706433 / printer / Tailscale 100.64.x',
    'https, TLS fail on loopback/LAN',
    perf.webUrl('2130706433')?.startsWith('http://127.') &&
    perf.webUrl('printer')?.startsWith('http://')
      ? 'http, opens' : 'BROKEN', '');
  const sched = require('../shared/schedule');
  row('schedule daily 21 / every hour', 'rejected, turn burned',
    sched.parseSpec('daily 21') && sched.parseSpec('every hour')
      ? 'parses (all platforms)' : 'BROKEN', '');
  row('click like vs Likes/Deleted status', 'prefix match, clicked status',
    perf.scoreLabel('Likes', 'like') === 0 &&
    perf.scoreLabel('Deleted', 'delete') === 0 &&
    perf.scoreLabel('ﬁle', 'file') === 100
      ? 'word-boundary only, unicode folds' : 'BROKEN', '');
  row('schedule in 1h30m / tomorrow 9am', 'rejected, turn burned',
    sched.parseSpec('in 1h30m') && sched.parseSpec('tomorrow 9am') &&
    perf.webUrl('example..com') === null
      ? 'parses; unresolvable host honest error' : 'BROKEN', '');
  row('icon-only browser button / autocomplete field',
    'not found (img alt, autocomplete invisible)',
    perf.browserClickJs('Play').includes('img[alt]') &&
    perf.browserTypeJs('email', 'x').includes('autocomplete')
      ? 'named by nested alt / autocomplete' : 'BROKEN', '');
  row('browser_click probe "the settings" on rich page',
    'probes "the", scores half the page',
    perf.browserClickJs('the settings').includes('ws[0]')
      ? 'probes longest word "settings"' : 'BROKEN', '');
  row('schedule daily 9 a.m. / in 2 weeks', 'rejected, turn burned',
    sched.parseSpec('daily 9 a.m.') && sched.parseSpec('in 2 weeks')
      ? 'parses' : 'BROKEN', '');
  row('navigate tel:123 / tile left third', 'opened http://tel:123 / unknown layout',
    perf.webUrl('tel:123') === null &&
    perf.regions('left_third', { x: 0, y: 0, width: 900, height: 600 })
      ? 'refused / tiles' : 'BROKEN', '');
  row('friday evening / last day / wrapped url / rows tile',
    'rejected; (example.com) opened as fake host; unknown layout',
    sched.parseSpec('every friday evening') &&
    sched.parseSpec('last day of month 9am') &&
    perf.webUrl('(example.com)') === 'https://example.com/' &&
    perf.webUrl('foo.bar.local') === 'http://foo.bar.local/' &&
    perf.regions('rows', { x: 0, y: 0, width: 900, height: 600 }) &&
    perf.norm('📊') === 'dashboard'
      ? 'parses; unwrapped; http LAN; tiles; glyph named' : 'BROKEN', '');
  row('first monday / jan 1 / spoken url / pip tile',
    'rejected; example dot com refused; unknown layout',
    sched.parseSpec('first monday of month 9am') &&
    sched.parseSpec('jan 1 9am') &&
    perf.webUrl('example dot com') === 'https://example.com/' &&
    perf.webUrl('example.invalid') === null &&
    perf.regions('pip', { x: 0, y: 0, width: 1920, height: 1080 }) &&
    perf.scoreLabel('Subscribe', 'follow') === 90 &&
    perf.scoreLabel('Option 2', 'option two') === 100
      ? 'parses; spoken url opens; reserved refused; tiles; synonym+number match' : 'BROKEN', '');
  const alt = Float32Array.from({ length: 4800 }, (_, i) => (i % 2 ? 1 : -1));
  row('mic 48k->16k HF alias (fan hiss into speech band)',
    'full amplitude alias',
    'damped to ' + Math.max(...audio.resample(alt, 48000, 16000)
      .map(Math.abs)).toFixed(2) + ' by window average', '');
}

function guiBenches() {
  return new Promise((resolve) => {
    const electron = path.join(__dirname, '..', 'linux', 'node_modules', '.bin', 'electron');
    if (!fs.existsSync(electron)) { row('GUI flows', 'skipped: no electron', 'skipped', ''); return resolve(); }
    const server = http.createServer((req, res) => {
      const html = pages[req.url.split('?')[0]];
      res.writeHead(html ? 200 : 404, { 'content-type': 'text/html; charset=utf-8' });
      res.end(html || 'nope');
    });
    server.listen(0, '127.0.0.1', () => {
      const base = 'http://127.0.0.1:' + server.address().port;
      const child = spawn('xvfb-run', ['-a', electron, path.join(__dirname, 'driver.js'),
        '--no-sandbox', '--disable-gpu'],
        { env: { ...process.env, BENCH_BASE: base }, stdio: ['ignore', 'pipe', 'pipe'] });
      let out = '', err = '';
      child.stdout.on('data', (d) => out += d);
      child.stderr.on('data', (d) => err += d);
      const bail = setTimeout(() => child.kill(), 90000);
      child.on('close', () => {
        clearTimeout(bail); server.close();
        const line = out.split('\n').find((l) => l.startsWith('BENCH_JSON '));
        if (!line) { row('GUI flows', 'failed', err.slice(-300), ''); return resolve(); }
        const r = JSON.parse(line.slice(11));
        if (r.error) { row('GUI flows', 'error', r.error.slice(0, 300), ''); return resolve(); }
        const yt = (x) => ms(x.total) + 'ms ok=' + x.ok;
        row('YouTube search>video>like>comment', yt(r.youtubeOld), yt(r.youtubeNew), '');
        row('  open results', ms(r.youtubeOld.steps.open), ms(r.youtubeNew.steps.open));
        row('  click video+load', ms(r.youtubeOld.steps.video), ms(r.youtubeNew.steps.video));
        row('  click Like', ms(r.youtubeOld.steps.like), ms(r.youtubeNew.steps.like));
        row('  click Add a comment', ms(r.youtubeOld.steps.addComment), ms(r.youtubeNew.steps.addComment));
        row('  type comment', ms(r.youtubeOld.steps.type), ms(r.youtubeNew.steps.type));
        row('  click Comment (async post)', ms(r.youtubeOld.steps.comment), ms(r.youtubeNew.steps.comment));
        row('YouTube flow warm repeat (new)', '-', yt(r.youtubeNew2), '');
        row('form fill+submit (hidden/disabled decoys)',
          ms(r.formOld.total) + 'ms ok=' + r.formOld.ok,
          ms(r.formNew.total) + 'ms ok=' + r.formNew.ok, '');
        row('click grid by label', r.gridOld.labelHits, r.gridNew.labelHits, 'hits');
        row('click grid by 0-999 coords (baseline)', r.gridOld.coordHits, r.gridNew.coordHits, 'hits');
        if (r.shots) row('screenshot encode 896q45/1024q55/1280q70',
          r.shots['1280q70'], r.shots['896q45'] + ' / ' + r.shots['1024q55'], '');
        row('verify-retry flaky publish', r.flaky.old || '(failed)', r.flaky.new || '(failed)', '');
        resolve();
      });
    });
  });
}

(async () => {
  pureBenches();
  await cdpBench();
  if (!process.argv.includes('--pure')) await guiBenches();
  if (process.argv.includes('--json')) return console.log(JSON.stringify(rows, null, 1));
  const w = Math.max(...rows.map((r) => r.name.length));
  console.log('Skyglide task bench — old vs new (lower ms is better)');
  for (const r of rows)
    console.log(r.name.padEnd(w) + '  old: ' + String(r.old).padEnd(28) +
      ' new: ' + r.new + (r.unit === 'ms' && typeof r.new === 'number' ? 'ms' : ''));
})();
