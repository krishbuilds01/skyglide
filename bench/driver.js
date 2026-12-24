// Electron driver for bench/: runs the mock-page flows twice — OLD (verbatim
// pre-perf injected JS + fixed 400ms/200ms waits) vs NEW (shared/perf.js).
// Prints one BENCH_JSON line; bench.js renders the table.
const { app, BrowserWindow } = require('electron');
const perf = require('../shared/perf');
const BASE = process.env.BENCH_BASE;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let win;
const js = (expr) => win.webContents.executeJavaScript(expr)
  .catch((e) => { throw new Error(e.message + ' @ ' + String(expr).slice(0, 80)); });
const now = () => performance.now();

// --- OLD behaviour, copied from windows/linux main.js before perf.js ---
const oldClickJs = (label) => `(()=>{const w=${JSON.stringify(label.toLowerCase())};
  const els=[...document.querySelectorAll('a,button,[role=button],input[type=submit]')]
    .filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&r.height>0;});
  const n=e=>(e.innerText||e.getAttribute('aria-label')||e.value||'').trim().toLowerCase();
  const h=els.find(e=>n(e)===w)||els.find(e=>n(e).startsWith(w))||els.find(e=>n(e).includes(w));
  if(!h)return 'not found: '+${JSON.stringify(label)};
  h.scrollIntoView({block:'center'});h.click();return 'clicked '+n(h)})()`;
const oldTypeJs = (field, text) => `(()=>{const w=${JSON.stringify(field.toLowerCase())};
  let f=document.activeElement;
  if(w){const els=[...document.querySelectorAll('input,textarea,[contenteditable]')];
    const n=e=>(e.getAttribute('aria-label')||e.placeholder||e.name||'').toLowerCase();
    f=els.find(e=>n(e).includes(w))||f;}
  if(!f||f===document.body)return 'no field found';
  f.focus();document.execCommand('selectAll');
  document.execCommand('insertText',false,${JSON.stringify(text)});
  return 'typed: '+String(f.value??f.innerText??'').slice(0,120)})()`;

async function oldOpen(path) { // poll readyState every 200ms, then read
  const t = now(); win.loadURL(BASE + path);
  for (let i = 0; i < 20; i++) {
    await sleep(200);
    if (await js(`document.readyState==='complete'&&location.pathname===${JSON.stringify(path.split('?')[0])}`).catch(() => false)) break;
  }
  await js(perf.browserReadJs(3000));
  return now() - t;
}
async function newOpen(path) { // poll 50ms, interactive + body text is enough
  const t = now(); win.loadURL(BASE + path);
  for (let i = 0; i < 80; i++) {
    await sleep(50);
    const ok = await js(`document.readyState!=='loading'&&location.pathname===${JSON.stringify(path.split('?')[0])}&&!!document.body&&document.body.innerText.length>0`)
      .catch(() => false);
    if (ok) break;
  }
  await js(perf.browserReadJs(3000));
  return now() - t;
}
async function oldClick(label) { // click, fixed 400ms, second eval to read
  const t = now(); const r = await js(oldClickJs(label)).catch(() => 'clicked (navigating)');
  if (!String(r).startsWith('not found')) {
    await sleep(400);
    await js(`document.title+' | '+location.href+'\\n'+document.body.innerText.slice(0,800)`)
      .catch(() => '');
  }
  return { ms: now() - t, r };
}
async function newClick(label) {
  const t = now(); const r = await js(perf.browserClickJs(label)).catch(() => 'clicked (navigating)');
  return { ms: now() - t, r };
}
async function waitLoad() { // navigation may not have started yet: poll DOM
  for (let i = 0; i < 60; i++) {
    const ok = await js(`location.pathname==='/watch'&&!!document.getElementById('like')`)
      .catch(() => false);
    if (ok) return;
    await sleep(50);
  }
}

async function youtube(mode) {
  const click = mode === 'old' ? oldClick : newClick;
  const open = mode === 'old' ? oldOpen : newOpen;
  const steps = {}; const t0 = now();
  steps.open = await open('/results?search_query=lofi+beats');
  let t = now();
  steps.videoClick = (await click('lofi hip hop radio — beats to relax to')).r;
  await waitLoad(); steps.video = now() - t;
  steps.like = (await click('Like')).ms;
  const liked = await js(`document.getElementById('like')?.getAttribute('aria-pressed')+' @ '+location.href`);
  steps.addComment = (await click('Add a comment')).ms;
  t = now();
  const typeR = mode === 'old'
    ? await js(oldTypeJs('Add a comment', 'great mix, thanks'))
    : await js(perf.browserTypeJs('Add a comment', 'great mix, thanks'));
  steps.type = now() - t;
  const commentClick = await click('Comment');
  steps.comment = commentClick.ms;
  steps.commentVerifiedInResult = String(commentClick.r).includes('great mix, thanks');
  await sleep(250); // let the async post land before judging either mode
  const posted = await js(`document.querySelector('.comment')?.textContent||''`);
  return { total: now() - t0, steps, ok: String(liked).startsWith('true') && posted === 'great mix, thanks',
    liked, posted, typeR };
}

async function form(mode) {
  await newOpen('/form');
  const t0 = now(); const out = {};
  if (mode === 'old') {
    out.email = await js(oldTypeJs('email', 'krish@example.com'));
    out.name = await js(oldTypeJs('name', 'Krishna'));
    out.submit = (await oldClick('Submit')).r;
  } else {
    out.email = await js(perf.browserTypeJs('email', 'krish@example.com'));
    out.name = await js(perf.browserTypeJs('name', 'Krishna'));
    out.submit = (await newClick('Submit')).r;
  }
  await sleep(60);
  out.done = await js(`document.getElementById('done').textContent`);
  out.visibleEmail = await js(`document.getElementById('em').value`);
  return { total: now() - t0, ...out,
    ok: out.done === 'submitted krish@example.com Krishna' };
}

async function grid(mode) {
  await newOpen('/grid');
  let hits = 0; const t0 = now();
  for (let i = 1; i <= 20; i++) {
    await js(`document.getElementById('hit').textContent=''`);
    if (mode === 'old') await js(oldClickJs('Target ' + i));
    else await js(perf.browserClickJs('Target ' + i));
    if (await js(`document.getElementById('hit').textContent`) === String(i)) hits++;
  }
  // Coordinate clicks: centre -> 0-999 -> pixels -> real input event.
  let coordHits = 0;
  const rects = await js(`[...document.querySelectorAll('.t')].slice(0,20).map(b=>{
    const r=b.getBoundingClientRect();
    return {n:b.dataset.n,x:r.x+r.width/2,y:r.y+r.height/2};})`);
  const [W, H] = win.getContentSize();
  for (const r of rects) {
    await js(`document.getElementById('hit').textContent=''`);
    const x = perf.toPx(perf.fromPx(r.x, 0, W), 0, W);
    const y = perf.toPx(perf.fromPx(r.y, 0, H), 0, H);
    win.webContents.sendInputEvent({ type: 'mouseDown', x, y, button: 'left', clickCount: 1 });
    win.webContents.sendInputEvent({ type: 'mouseUp', x, y, button: 'left', clickCount: 1 });
    await sleep(15);
    if (await js(`document.getElementById('hit').textContent`) === r.n) coordHits++;
  }
  return { total: now() - t0, labelHits: hits + '/20', coordHits: coordHits + '/20' };
}

async function flaky() {
  // Old: repeat the same coordinate click. New: retryHint method (keyboard).
  const run = async (mode) => {
    await newOpen('/flaky');
    const c = await js(`(()=>{const r=document.getElementById('go').getBoundingClientRect();
      return {x:Math.round(r.x+r.width/2),y:Math.round(r.y+r.height/2)};})()`);
    const clickAt = async () => {
      win.webContents.sendInputEvent({ type: 'mouseDown', ...c, button: 'left', clickCount: 1 });
      win.webContents.sendInputEvent({ type: 'mouseUp', ...c, button: 'left', clickCount: 1 });
      await sleep(40);
    };
    await clickAt(); // hits overlay, nothing happens (verify sees unchanged)
    if (mode === 'old') await clickAt(); // same way again: overlay gone, works but slow path
    else await js(perf.browserClickJs('Publish')); // different method: DOM click_named
    return js(`document.getElementById('out').textContent`);
  };
  return { old: await run('old'), new: await run('new') };
}

app.whenReady().then(async () => {
  win = new BrowserWindow({ width: 1280, height: 800, show: false,
    webPreferences: { sandbox: true } });
  win.webContents.on('console-message', (...a) => console.log('PAGE', a[1], a[2]));
  const out = {};
  await win.loadURL(BASE + '/watch');
  { // Screenshot encode tradeoff: bytes the model upload pays vs ms here.
    const img = await win.webContents.capturePage();
    out.shots = {};
    for (const side of [896, 1024, 1280]) for (const q of [45, 55, 70]) {
      const t = now();
      const buf = img.resize({ width: side }).toJPEG(q);
      out.shots[side + 'q' + q] = Math.round(buf.length / 1024) + 'KB/' +
        Math.round(now() - t) + 'ms';
    }
  } // warm renderer, like Chrome already open
  for (const [key, fn] of [['youtubeOld', () => youtube('old')],
      ['youtubeNew', () => youtube('new')],
      ['youtubeNew2', () => youtube('new')], // warm repeat, steadier number
      ['formOld', () => form('old')], ['formNew', () => form('new')],
      ['gridOld', () => grid('old')], ['gridNew', () => grid('new')],
      ['flaky', flaky]]) {
    try { out[key] = await fn(); }
    catch (e) { out[key] = { error: key + ': ' + String(e && e.message || e) }; }
  }
  const bad = Object.values(out).find((v) => v && v.error);
  if (bad) out.error = bad.error;
  console.log('BENCH_JSON ' + JSON.stringify(out));
  app.quit();
});
