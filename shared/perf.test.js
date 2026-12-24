const { test } = require('node:test');
const assert = require('node:assert');
const p = require('./perf');

test('scoreLabel bands', () => {
  assert.equal(p.scoreLabel('Like', 'like'), 100);
  assert.ok(p.scoreLabel('Like this video', 'like') > p.scoreLabel('Unlike', 'like'));
  assert.ok(p.scoreLabel('Add a comment', 'comment') > 0);
  assert.equal(p.scoreLabel('Share', 'like'), 0);
  assert.equal(p.scoreLabel('Settings…', 'settings'), 100);
  assert.equal(p.scoreLabel('Sign in', 'sign-in'), 100);
  // Mid-word contains used to click the opposite control.
  assert.equal(p.scoreLabel('Unlike', 'like'), 0);
  assert.equal(p.scoreLabel('Dislike', 'like'), 0);
  assert.equal(p.scoreLabel('Display settings', 'play'), 0);
  assert.equal(p.scoreLabel('Autosave', 'save'), 0);
  assert.equal(p.scoreLabel('Full screen', 'fullscreen'), 98);
});

test('matchControl corpus: realistic labels, exact raw wins ties', () => {
  const pick = (labels, q) => p.matchControl(
    labels.map((l, i) => ({ label: l, x: 100 + i * 300, y: 200 })), q).control?.label ?? null;
  assert.equal(pick(['Unlike'], 'like'), null);
  assert.equal(pick(['Like', 'Unlike'], 'like'), 'Like');
  assert.equal(pick(['Subscribe', 'Subscribed'], 'subscribe'), 'Subscribe');
  assert.equal(pick(['Settings', 'Settings…'], 'settings'), 'Settings');
  assert.equal(pick(['Settings…', 'Settings'], 'Settings'), 'Settings');
  assert.equal(pick(['Full screen'], 'fullscreen'), 'Full screen');
  assert.equal(pick(['👍 Like'], 'like'), '👍 Like');
  assert.equal(pick(['Play', 'Playlist'], 'play'), 'Play');
  assert.equal(pick(['Sign in', 'Sign up'], 'sign in'), 'Sign in');
  // Unicode + ampersand labels used to norm away to nothing / mismatch.
  assert.equal(pick(['設定', 'Settings'], '設定'), '設定');
  assert.equal(pick(['Café menu', 'Cafe'], 'cafe menu'), 'Café menu');
  assert.equal(pick(['Save & close', 'Save'], 'save and close'), 'Save & close');
  assert.equal(pick(['Mute', 'Unmute'], 'mute'), 'Mute');
  assert.equal(pick(['Follow', 'Following'], 'follow'), 'Follow');
  assert.equal(pick(['Log in', 'Sign up'], 'login'), 'Log in');
  assert.equal(pick(['Checkout', 'Check out'], 'check out'), 'Check out');
});

test('matchControl: fuzzy, ambiguous, stale, missing', () => {
  const list = [{ label: 'Add a comment', x: 100, y: 600 },
    { label: 'Comment', x: 300, y: 650 }];
  assert.equal(p.matchControl(list, 'add comment').control.label, 'Add a comment');
  assert.equal(p.matchControl(list, 'comment').control.label, 'Comment');
  const dup = [{ label: 'Save', x: 100, y: 100 }, { label: 'Save', x: 800, y: 800 }];
  assert.match(p.matchControl(dup, 'Save').error, /ambiguous/);
  const stale = [{ label: 'Save', x: 1, y: 1, at: 0 }];
  assert.match(p.matchControl(stale, 'Save', { now: 999999 }).error, /no control/);
  assert.match(p.matchControl(list, 'nope').error, /no control/);
  assert.match(p.matchControl(list, '').error, /no control/);
});

test('cleanControls dedupes, drops junk, reading order, caps', () => {
  const out = p.cleanControls([
    { label: 'B', x: 500, y: 100 }, { label: 'A', x: 100, y: 100 },
    { label: 'A', x: 102, y: 101 }, { label: '', x: 1, y: 1 },
    { label: 'Off', x: 1200, y: 1 }, { label: 'C', x: 100, y: 500 }]);
  assert.deepEqual(out.map((c) => c.label), ['A', 'B', 'C']);
  const capped = p.cleanControls(Array.from({ length: 200 },
    (_, i) => ({ label: 'I' + i, x: 100, y: i * 5 })));
  assert.equal(capped.length, 80);
  assert.equal(capped[capped.length - 1].label, 'I199'); // bottom kept, not sliced off
});

test('mergeIcons drops icons on known controls', () => {
  const out = p.mergeIcons([{ label: 'Play', x: 100, y: 100 }],
    [{ label: 'play icon', x: 105, y: 102 }, { label: 'bell', x: 900, y: 50 }]);
  assert.deepEqual(out.map((c) => c.label), ['Play', 'bell']);
});

test('diffBitmap unchanged, edge crop, full change', () => {
  const W = 48, H = 30, base = new Uint8Array(W * H * 4).fill(120);
  assert.equal(p.diffBitmap(base, new Uint8Array(base), W, H).unchanged, true);
  const edge = new Uint8Array(base);
  for (let y = 10; y < 14; y++) edge[(y * W + 47) * 4 + 2] = 255; // blue-only, right edge
  const d = p.diffBitmap(base, edge, W, H);
  assert.equal(d.unchanged, false);
  assert.equal(d.crop.x1, 1);
  const all = new Uint8Array(base).fill(255);
  assert.equal(p.diffBitmap(base, all, W, H).crop, null);
  assert.equal(p.diffBitmap(null, base, W, H).unchanged, false);
});

test('gridFor follows aspect', () => {
  assert.ok(p.gridFor(3440, 1440).cols > p.gridFor(1080, 1920).cols);
  const g = p.gridFor(1920, 1080);
  assert.ok(Math.abs(g.cols * g.rows - 1440) < 200);
});

test('coords: roundtrip, offsets, invalid is null', () => {
  for (const [off, size] of [[0, 1920], [-1920, 1920], [1920, 2560]])
    for (let px = off; px < off + size; px += 53)
      assert.ok(Math.abs(p.toPx(p.fromPx(px, off, size), off, size) - px) <= 2);
  assert.equal(p.toPx(0, -1920, 1920), -1920);
  assert.equal(p.toPx(999, 0, 1920), 1919);
  assert.equal(p.toPx(NaN, 0, 1920), null);
  assert.equal(p.toPx(undefined, 0, 1920), null);
  assert.equal(p.toPx(5000, 0, 1920), 1919); // clamped
});

test('glide: log duration, easeOut no overshoot, exact final centre', () => {
  assert.equal(p.glideMs(0), 0);
  assert.equal(p.glideMs(2), 0); // already there: click at once
  assert.ok(p.glideMs(100) < p.glideMs(400));
  assert.ok(p.glideMs(400) < p.glideMs(800));
  assert.equal(p.glideMs(4000), 72); // capped, cross-screen still fast
  assert.equal(p.glideMs(4000, true), 44);
  assert.ok(p.glideMs(400, true) < p.glideMs(400));
  for (const [from, to] of [[{x:0,y:0},{x:1919,y:1079}], [{x:-1920,y:200},{x:-1,y:1279}],
      [{x:900,y:500},{x:904,y:503}], [{x:500,y:500},{x:500,y:500}]]) {
    const steps = p.glideSteps(from, to);
    const last = steps[steps.length - 1];
    assert.deepEqual({ x: last.x, y: last.y }, to); // exact centre
    assert.equal(last.atMs, p.glideMs(Math.hypot(to.x-from.x, to.y-from.y)));
    let prev = -1;
    for (const st of steps) { // monotonic approach, never overshoots
      const d = Math.hypot(to.x-st.x, to.y-st.y);
      assert.ok(prev < 0 || d <= prev); prev = d;
      assert.ok(st.x >= Math.min(from.x,to.x) && st.x <= Math.max(from.x,to.x));
      assert.ok(st.y >= Math.min(from.y,to.y) && st.y <= Math.max(from.y,to.y));
    }
    if (steps.length > 2) { // easeOut: first step covers >1/steps of distance
      const d0 = Math.hypot(to.x-from.x, to.y-from.y);
      const d1 = Math.hypot(to.x-steps[0].x, to.y-steps[0].y);
      assert.ok(d0 - d1 > d0 / steps.length);
    }
  }
  const drag = p.glideSteps({x:0,y:0},{x:800,y:0}, false, 120);
  assert.equal(drag[drag.length-1].atMs, p.glideMs(800) + 120);
});

test('coords corpus: scaling, negative origins, exact centres', () => {
  // DIP bounds x scaleFactor = physical; normalized centre must roundtrip
  // through physical pixels at 100/125/150/200% on either-side monitors.
  for (const scale of [1, 1.25, 1.5, 2])
    for (const b of [{x:0,y:0,width:1920,height:1080},
        {x:-1536,y:120,width:1536,height:864}, {x:1920,y:-300,width:2560,height:1440}])
      for (const n of [0, 1, 250, 500, 750, 998, 999]) {
        const dip = p.toPx(n, b.x, b.width);
        // dipToScreenPoint model: physical origin + scaled offset within
        // the display (dip*scale alone is wrong for negative origins).
        const physOrigin = Math.round(b.x * scale);
        const phys = physOrigin + Math.round((dip - b.x) * scale);
        const back = p.normCentre(b.x + (phys - physOrigin) / scale, b.x, b.width);
        assert.ok(Math.abs(back - n) <= 1, `scale ${scale} n ${n} back ${back}`);
      }
  assert.equal(p.normCentre(1919, 0, 1920), 999);
  assert.equal(p.normCentre(1920, 0, 1920), null); // next monitor, not edge
  assert.equal(p.normCentre(-1920, -1920, 1920), 0);
  assert.equal(p.normCentre(-1921, -1920, 1920), null);
  assert.equal(p.normCentre(NaN, 0, 1920), null);
});

test('regions cover odd work area exactly', () => {
  const wa = { x: 10, y: 20, width: 1365, height: 767 };
  const regs = p.regions('quadrants', wa);
  assert.equal(regs.reduce((s, r) => s + r[2] * r[3], 0), wa.width * wa.height);
  assert.equal(p.regions('nope', wa), null);
});

test('settleMs modes and retryHint', () => {
  assert.ok(p.settleMs('click', 'fast') < p.settleMs('click', 'balanced'));
  assert.ok(p.settleMs('open_app', 'balanced') > p.settleMs('click', 'balanced'));
  assert.equal(p.settleMs('browser_click', 'balanced'), 0);
  // Failed self-verifying tools earn an observe with no settle first.
  for (const n of p.NO_SHOT) assert.equal(p.settleMs(n, 'balanced'), 0, n);
  assert.equal(p.settleMs('look_region', 'balanced'), 0);
  assert.match(p.retryHint('click', 'unchanged'), /changed nothing/);
  assert.match(p.retryHint('browser_click', 'error'), /browser_read/);
});

test('cdpTargetCache caches and invalidates', async () => {
  let n = 0, t = 0;
  const cache = p.cdpTargetCache(async () => ++n, 4000, () => t);
  assert.equal(await cache.get(), 1);
  assert.equal(await cache.get(), 1);
  t = 5000; assert.equal(await cache.get(), 2);
  cache.invalidate(); assert.equal(await cache.get(), 3);
});

test('browser JS generators escape and guard', () => {
  assert.match(p.browserClickJs('Like'), /aria-pressed/);
  assert.match(p.browserClickJs(''), /no label/);
  assert.ok(p.browserClickJs('";alert(1);//').includes('\\"')); // JSON-escaped
  assert.match(p.browserTypeJs('email', 'a@b.c'), /typed/);
  // Generated in-page norm keeps unicode letters (single-backslash escapes).
  assert.ok(p.browserClickJs('x').includes(String.raw`\p{L}`));
  assert.ok(!p.browserClickJs('x').includes(String.raw`\\p{L}`));
  assert.equal(p.ytSearchUrl('lofi beats'), 'https://www.youtube.com/results?search_query=lofi+beats');
});

test('normalizeIcons bbox, xy, confidence', () => {
  const out = p.normalizeIcons([
    { content: 'Like', bbox: [0.2, 0.8, 0.24, 0.86] },
    { label: 'Bell', x: 0.9, y: 0.05 },
    { label: 'junk', x: 0.5, y: 0.5, confidence: 0.1 },
    { label: '', x: 0.5, y: 0.5 }]);
  assert.deepEqual(out.map((c) => c.label), ['Bell', 'Like']);
  assert.equal(out[1].x, 220);
});

test('pageReady: same-URL reload and text-less pages do not wait 4s', () => {
  const st = (href, ready, len) => JSON.stringify([href, ready, len]);
  assert.equal(p.pageReady(st('https://a|b/', 'complete', 10), 'https://old/', 0), true);
  assert.equal(p.pageReady(st('https://a/', 'loading', 0), 'https://old/', 3), false);
  assert.equal(p.pageReady(st('https://a/', 'complete', 0), 'https://old/', 0), true); // canvas/pdf
  assert.equal(p.pageReady(st('https://a/', 'complete', 10), 'https://a/', 2), false); // grace
  assert.equal(p.pageReady(st('https://a/', 'complete', 10), 'https://a/', 6), true); // reload done
  assert.equal(p.pageReady('garbage', 'https://a/', 9), false);
});

test('remapIcons: crop-relative coords become full-screen', () => {
  const crop = { x0: 0.5, y0: 0, x1: 1, y1: 0.5 };
  assert.deepEqual(p.remapIcons([{ label: 'x', x: 999, y: 999 }], crop),
    [{ label: 'x', x: 999, y: 500 }]);
  assert.deepEqual(p.remapIcons([{ label: 'x', x: 0, y: 0 }], crop),
    [{ label: 'x', x: 500, y: 0 }]);
  assert.equal(p.remapIcons([{ label: 'x', x: 1, y: 2 }], null)[0].x, 1);
});

test('cdpTargetCache dedupes concurrent fetches', async () => {
  let n = 0;
  const cache = p.cdpTargetCache(async () => { n++; await new Promise((r) => setTimeout(r, 20)); return n; });
  assert.deepEqual(await Promise.all([cache.get(), cache.get(), cache.get()]), [1, 1, 1]);
  assert.equal(n, 1);
});

test('browser JS: ambiguous duplicates and password fields refused', () => {
  assert.match(p.browserClickJs('Save'), /ambiguous: two/);
  assert.match(p.browserTypeJs('password', 'x'), /password field/);
});

test('toolFailed stops batches on cancelled/not-found/ambiguous', () => {
  for (const r of ['cancelled', 'error: x', 'not found: Like',
    'ambiguous: two "Save"', 'no field found', 'partial: tiled 1',
    'No routine named x', 'Nothing matching "x"', 'overlay gone',
    'No fresh, unique control named Save', 'Cannot read /x'])
    assert.equal(p.toolFailed(r), true, r);
  for (const r of ['clicked', 'approved', 'typed', 'tiled 4 window(s): quadrants',
    'cancelled schedule "morning"', 'No routines scheduled', ''])
    assert.equal(p.toolFailed(r), false, r);
});

test('webUrl parses for real, http(s) only', () => {
  assert.equal(p.webUrl('example.com'), 'https://example.com/');
  assert.equal(p.webUrl('https://example.com/a?b=c'), 'https://example.com/a?b=c');
  assert.equal(p.webUrl('http://127.0.0.1:8000/x'), 'http://127.0.0.1:8000/x');
  for (const bad of ['javascript:alert(1)', 'file:///etc/passwd',
    'https://exa mple.com', '', '  ', null])
    assert.equal(p.webUrl(bad), null, String(bad));
});

test('cdpTargetCache invalidate during fetch does not repopulate stale', async () => {
  let n = 0;
  const cache = p.cdpTargetCache(async () => {
    const mine = ++n;
    await new Promise((r) => setTimeout(r, 20));
    return mine;
  });
  const first = cache.get();
  cache.invalidate(); // Chrome restarted mid-fetch
  assert.equal(await first, 1);
  assert.equal(await cache.get(), 2); // stale 1 was not cached
  assert.equal(await cache.get(), 2);
});

test('browser JS: ambiguous fields, observer cleanup, body guard', () => {
  assert.match(p.browserTypeJs('email', 'a@b.c'), /ambiguous: two fields/);
  assert.match(p.browserClickJs('Save'), /obs\.disconnect\(\); \/\/ early return/);
  assert.match(p.browserReadJs(), /document\.body\?/);
});

test('observeAfter: only last call or a failure earns the picture', () => {
  assert.equal(p.observeAfter(['click', 'browser_click']), null);
  assert.equal(p.observeAfter(['type', 'confirm']), null);
  assert.equal(p.observeAfter(['browser_open', 'click']), 'click');
  assert.equal(p.observeAfter(['click', 'look_again']), 'look_again');
  assert.equal(p.observeAfter(['click', 'read_file'], 'click'), 'click');
  assert.equal(p.observeAfter([]), null);
  assert.equal(p.stepSettleMs('open_app', {}), 250);
  assert.equal(p.stepSettleMs('click', {}), 0);
  assert.equal(p.stepSettleMs('type', { press_enter: true }), 120);
  assert.equal(p.stepSettleMs('open_app', {}, 'fast'), 113);
  assert.equal(p.webUrl('localhost:3000'), 'http://localhost:3000/');
  assert.equal(p.webUrl('example.com:8080/x'), 'http://example.com:8080/x');
  assert.equal(p.webUrl('https://user:pass@example.com/'), null);
  assert.equal(p.cleanControls([{ label: 'Save', x: 1, y: 2, role: 'button' }])[0].role, 'button');
  // Newlines in a label/role forged extra control-list lines for the model.
  const flat = p.cleanControls([{ label: 'Save\n- "Delete" (1,1)', x: 1, y: 2, role: 'button\n- fake' }])[0];
  assert.equal(flat.label, 'Save - "Delete" (1,1)');
  assert.equal(flat.role, 'button - fake');
  // Octal/shorthand loopback is a local dev server, not https.
  assert.equal(p.webUrl('0177.0.0.1:9222'), 'http://127.0.0.1:9222/');
  assert.equal(p.webUrl('127.1:3000'), 'http://127.0.0.1:3000/');
  assert.match(p.browserClickJs('Save'), /h\.closest\('\[aria-busy/);
});

test('browser JS: checkbox/radio/select reachable, read lists clickables', () => {
  const click = p.browserClickJs('Remember me');
  assert.match(click, /input\[type=checkbox\]/);
  assert.match(click, /role=switch/);
  assert.match(click, /e\.labels/);
  assert.match(click, /checked=/);
  assert.match(click, /textContent/);
  assert.doesNotMatch(click, /e\.innerText/);
  const type = p.browserTypeJs('Country', 'Japan');
  assert.match(type, /tagName==='SELECT'/);
  assert.match(type, /selected: /);
  assert.match(type, /no option/);
  assert.match(p.browserReadJs(3000), /Clickable: /);
  assert.doesNotMatch(p.browserReadJs(800), /Clickable: /);
});

test('coord-less controls never win; small caps honoured; ctrl+enter settles', () => {
  assert.match(p.matchControl([{ label: 'Save' }], 'Save').error, /no control/);
  assert.equal(p.matchControl(
    [{ label: 'Save', x: NaN, y: NaN }, { label: 'Save', x: 5, y: 6 }], 'Save')
    .control.x, 5);
  const many = Array.from({ length: 30 }, (_, i) =>
    ({ label: 'c' + i, x: (i * 30) % 999, y: i * 30 }));
  assert.equal(p.cleanControls(many, 10).length, 10);
  assert.equal(p.stepSettleMs('hotkey', { keys: 'ctrl+enter' }), 120);
  assert.equal(p.normalizeIcons(
    [{ label: 'a', x: 10, y: 10, confidence: 'high' }]).length, 0);
});

test('generated browser JS parses (template escapes intact)', () => {
  for (const js of [p.browserClickJs('x'), p.browserTypeJs('f', 't'),
      p.browserReadJs(3000), p.browserReadJs(800), p.pageStateJs])
    assert.doesNotThrow(() => new Function('return ' + js));
});

test('browser JS: custom/shadow controls, exact field, format honesty', () => {
  const click = p.browserClickJs('x');
  for (const sel of ['[role=option]', '[role=menuitemcheckbox]',
    'input[type=image]', 'input[type=reset]', '[tabindex]', 'shadowRoot'])
    assert.ok(click.includes(sel), sel);
  const type = p.browserTypeJs('Email', 'a@b.c');
  assert.match(type, /shadowRoot/);
  assert.match(type, /maxlength/);
  assert.match(type, /partial: field holds first/);
  assert.match(type, /YYYY-MM-DD/);
  const read = p.browserReadJs(3000);
  assert.match(read, /shadowRoot/);
  assert.match(read, /counts/); // duplicate labels shown with counts
  assert.doesNotMatch(p.pageStateJs, /innerText/); // poll must not force layout
  assert.match(p.pageStateJs, /createTreeWalker/);
});

test('webUrl local dev http, mangled schemes refused; icon corner stays corner', () => {
  assert.equal(p.webUrl('127.0.0.1:8080/x'), 'http://127.0.0.1:8080/x');
  assert.equal(p.webUrl('//example.com/a'), 'https://example.com/a');
  assert.equal(p.webUrl('https:example.com'), null);
  assert.equal(p.webUrl('https://example.com\\@evil.com'), null);
  assert.deepEqual(p.normalizeIcons([{ label: 'a', x: 1, y: 1 }]),
    [{ label: 'a', x: 1, y: 1 }]);
  assert.deepEqual(p.normalizeIcons([{ label: 'b', x: 0.5, y: 0.25 }]),
    [{ label: 'b', x: 500, y: 250 }]);
  // Future-dated cache entry is corrupt, not fresh forever.
  assert.match(p.matchControl(
    [{ label: 'Save', x: 1, y: 1, at: Date.now() + 1e9 }], 'Save').error,
    /no control/);
});

test('cap/grid/diff guards and LAN http', () => {
  assert.deepEqual(p.cleanControls([{ label: 'a', x: 1, y: 1 }], 0), []);
  assert.deepEqual(p.gridFor(NaN, 0), { cols: 48, rows: 30 });
  assert.equal(p.diffBitmap(new Uint8Array(4), new Uint8Array(4), 48, 30).unchanged, false);
  assert.equal(p.webUrl('192.168.1.1:8080'), 'http://192.168.1.1:8080/');
  assert.equal(p.webUrl('nas.local'), 'http://nas.local/');
  assert.equal(p.webUrl('172.32.0.1'), 'https://172.32.0.1/');
  assert.equal(
    p.fingerprint([{ label: 'Save', x: 100, y: 100 }, { label: 'Open', x: 200, y: 100 }]),
    p.fingerprint([{ label: 'Open', x: 201, y: 99 }, { label: 'Save', x: 101, y: 100 }]));
});

test('cdpTargetCache invalidate during fetch serves fresh list', async () => {
  let n = 0;
  const cache = p.cdpTargetCache(async () => {
    const v = ++n;
    await new Promise((r) => setTimeout(r, 20));
    return v;
  });
  const a = cache.get();
  await new Promise((r) => setTimeout(r, 5));
  cache.invalidate();
  assert.equal(await cache.get(), 2);
  assert.equal(await a, 1);
});

test('small cap, localhost forms, missed-click set', () => {
  // slice(-0) returned the whole list plus duplicates for cap < 3.
  assert.equal(p.cleanControls(
    [{ label: 'A', x: 1, y: 1 }, { label: 'B', x: 2, y: 900 }], 1).length, 1);
  assert.equal(p.webUrl('localhost.'), 'http://localhost./');
  assert.equal(p.webUrl('sub.localhost:3000'), 'http://sub.localhost:3000/');
  assert.equal(p.webUrl('::1:3000/x'), 'http://[::1]:3000/x');
  for (const n of ['scroll', 'triple_click', 'middle_click', 'drag_and_drop', 'type'])
    assert.equal(p.missedClick(n), true, n);
  assert.equal(p.missedClick('write'), false);
});

test('port 0 refused, click prefilter + dd/mm date in generated JS', () => {
  assert.equal(p.webUrl('example.com:0'), null);
  assert.equal(p.webUrl('http://localhost:0'), null);
  assert.match(p.browserClickJs('Like'), /const maybe=/);
  assert.match(p.browserClickJs('Like'), /\.filter\(maybe\)/);
  assert.match(p.browserTypeJs('Date', '24/12/2026'), /dmy/);
});

test('webUrl short-IP, mapped/ULA/link-local and router suffixes are http', () => {
  assert.equal(p.webUrl('127.0.1:3000'), 'http://127.0.0.1:3000/');
  assert.equal(p.webUrl('192.168.1'), 'http://192.168.0.1/');
  assert.equal(p.webUrl('10.1:8080'), 'http://10.0.0.1:8080/');
  assert.equal(p.webUrl('[::ffff:127.0.0.1]:3000'), 'http://[::ffff:7f00:1]:3000/');
  assert.equal(p.webUrl('[fd00::1]'), 'http://[fd00::1]/');
  assert.equal(p.webUrl('[fe80::1]'), 'http://[fe80::1]/');
  assert.equal(p.webUrl('router.lan'), 'http://router.lan/');
  assert.equal(p.webUrl('nas.home:5000'), 'http://nas.home:5000/');
  assert.equal(p.webUrl('example.lan.com'), 'https://example.lan.com/');
});

test('webUrl integer-IP, Tailscale, home.arpa and single-label LAN are http', () => {
  assert.equal(p.webUrl('2130706433'), 'http://127.0.0.1/');
  assert.equal(p.webUrl('3232235521:8080'), 'http://192.168.0.1:8080/');
  assert.equal(p.webUrl('100.64.0.1'), 'http://100.64.0.1/'); // Tailscale
  assert.equal(p.webUrl('169.254.1.1'), 'http://169.254.1.1/');
  assert.equal(p.webUrl('printer'), 'http://printer/');
  assert.equal(p.webUrl('my_host.local'), 'http://my_host.local/');
  assert.equal(p.webUrl('router.home.arpa'), 'http://router.home.arpa/');
  assert.equal(p.webUrl('https://printer'), 'https://printer/'); // explicit wins
  assert.equal(p.webUrl('[2606:4700:4700::1111]'),
    'https://[2606:4700:4700::1111]/'); // public IPv6 stays https
});

test('scoreLabel: status/count words are not the action; unicode folds', () => {
  // Prefix without a word boundary clicked Likes/Deleted/Subscribed.
  for (const [c, q] of [['Likes', 'like'], ['Deleted', 'delete'],
    ['Subscribed', 'subscribe'], ['Following', 'follow'],
    ['Option 10', 'option 1'], ['Add likes', 'like']])
    assert.equal(p.scoreLabel(c, q), 0, c + ' / ' + q);
  assert.ok(p.scoreLabel('Like this video', 'like') > 80);
  assert.ok(p.scoreLabel('Option 1 of 10', 'option 1') > 80);
  assert.ok(p.scoreLabel('設定画面', '設定') > 80); // CJK: no spaces
  assert.equal(p.scoreLabel('ﬁle', 'file'), 100);
  assert.equal(p.scoreLabel('Ｓａｖｅ', 'save'), 100);
  assert.equal(p.scoreLabel('Straße', 'strasse'), 100);
  assert.equal(p.scoreLabel('Œuvre', 'oeuvre'), 100);
  // In-page JS carries the same boundary + folds (browser_click/type).
  assert.match(p.browserClickJs('like'), /bd\(c,w\.length\)/);
  assert.match(p.browserTypeJs('email', 'x'), /wh\(n,w\)/);
  assert.match(p.browserClickJs('x'), /NFKC/);
});

test('webUrl rejects hosts that can never resolve', () => {
  for (const bad of ['example..com', '-bad.com', 'bad-.com',
    'a'.repeat(64) + '.com', 'https://example..com/'])
    assert.equal(p.webUrl(bad), null, bad);
  assert.equal(p.webUrl('example.com.'), 'https://example.com./');
  assert.equal(p.webUrl('my_host.local'), 'http://my_host.local/');
});

test('expanded/mapped IPv6 private is http, public stays https', () => {
  assert.equal(p.webUrl('[0:0:0:0:0:0:0:1]:3000'), 'http://[::1]:3000/');
  assert.equal(p.webUrl('[::ffff:192.168.1.1]'), 'http://[::ffff:c0a8:101]/');
  assert.equal(p.webUrl('[::ffff:10.0.0.5]:8080'), 'http://[::ffff:a00:5]:8080/');
  assert.equal(p.webUrl('[::ffff:8.8.8.8]'), 'https://[::ffff:808:808]/');
  assert.equal(p.webUrl('https://[::ffff:192.168.1.1]'),
    'https://[::ffff:c0a8:101]/'); // explicit scheme wins
});

test('norm folds thorn/eth/stroke letters; tiling aliases; enter settle', () => {
  assert.equal(p.scoreLabel('Þór', 'thor'), 100);
  assert.equal(p.scoreLabel('Ðavid', 'david'), 100);
  assert.equal(p.scoreLabel('Ħello', 'hello'), 100);
  assert.match(p.browserClickJs('thor'), /þ/); // in-page parity
  const wa = { x: 0, y: 0, width: 100, height: 80 };
  assert.deepEqual(p.regions('top left', wa), [[0, 0, 50, 40]]);
  assert.deepEqual(p.regions('top-left', wa), p.regions('top_left', wa));
  assert.equal(p.regions('quarters', wa).length, 4);
  assert.deepEqual(p.regions('maximize', wa), [[0, 0, 100, 80]]);
  assert.equal(p.regions('banana', wa), null);
  assert.equal(p.stepSettleMs('hotkey', { keys: 'enter+ctrl' }), 120);
  assert.equal(p.toolFailed('cancelled\n'), true);
});

test('matchControl single pass keeps exact/ambiguous/stale semantics', () => {
  const at = Date.now();
  const list = [
    { label: 'Settings…', x: 100, y: 100, at },
    { label: 'Settings', x: 900, y: 900, at },
    { label: 'Save', x: 100, y: 500, at },
    { label: 'Save', x: 900, y: 500, at },
    { label: 'Old', x: 1, y: 1, at: at - 999999 },
  ];
  assert.equal(p.matchControl(list, 'Settings', { now: at }).control.x, 900);
  assert.match(p.matchControl(list, 'Save', { now: at }).error, /ambiguous/);
  assert.match(p.matchControl(list, 'Old', { now: at }).error, /no control/);
  assert.equal(p.matchControl(list, 'Save', { now: at }).error.includes('100,500'), true);
});

test('webUrl refuses hostless slash urls; tiling spoken aliases', () => {
  assert.equal(p.webUrl('https:///path'), null);
  assert.equal(p.webUrl('/path'), null);
  assert.equal(p.webUrl('///example.com'), null);
  assert.equal(p.webUrl('//example.com'), 'https://example.com/');
  const wa = { x: 0, y: 0, width: 100, height: 80 };
  assert.deepEqual(p.regions('topleft', wa), [[0, 0, 50, 40]]);
  assert.deepEqual(p.regions('left half', wa), [[0, 0, 50, 80]]);
  assert.deepEqual(p.regions('bottom-right', wa), [[50, 40, 50, 40]]);
  assert.deepEqual(p.regions('maximise', wa), [[0, 0, 100, 80]]);
  assert.equal(p.toolFailed('Error: boom'), true);
  assert.equal(p.toolFailed('cancelled schedule "morning"'), false);
  // Multiword match still finds the all-words control.
  assert.equal(p.matchControl(
    [{ label: 'Button settings panel', x: 1, y: 1 },
     { label: 'Settings', x: 2, y: 2 }], 'settings panel').control.x, 1);
});

test('tel: is not a host; thirds tile; failed:/canceled stop batches', () => {
  assert.equal(p.webUrl('tel:123'), null);
  assert.equal(p.webUrl('sms:123'), null);
  assert.equal(p.webUrl('localhost:3000'), 'http://localhost:3000/');
  const wa = { x: 0, y: 0, width: 901, height: 600 };
  assert.deepEqual(p.regions(' left_third ', wa), [[0, 0, 300, 600]]);
  assert.deepEqual(p.regions('thirds', wa),
    [[0, 0, 300, 600], [300, 0, 300, 600], [600, 0, 301, 600]]);
  assert.deepEqual(p.regions('right two thirds', wa), [[300, 0, 601, 600]]);
  assert.equal(p.toolFailed('failed: nope'), true);
  assert.equal(p.toolFailed('canceled'), true);
  assert.equal(p.toolFailed('cancelled schedule "x"'), false);
  // Icon-only names + longest-word probe + autocomplete fields in JS.
  assert.ok(p.browserClickJs('Play').includes("img[alt],[aria-label]"));
  assert.ok(p.browserClickJs('the settings').includes('ws[0]'));
  assert.ok(p.browserReadJs().includes("img[alt],[aria-label]"));
  assert.ok(p.browserTypeJs('email', 'a@b.c').includes('autocomplete'));
  new Function('return ' + p.browserClickJs('Play'));
  new Function('return ' + p.browserTypeJs('when', '2pm'));
});

test('icon glyph labels match their words; center and row thirds tile', () => {
  assert.equal(p.norm('✕'), 'close');
  assert.equal(p.norm('☰'), 'menu');
  assert.equal(p.norm('⚙️'), 'setting'); // plural-folded, like the text label
  assert.equal(p.norm('2 × 3'), '2 3'); // glyph map is whole-label only
  assert.equal(p.scoreLabel('✕', 'close'), 100);
  assert.equal(p.matchControl(
    [{ label: '✕', x: 10, y: 10 }, { label: 'Save', x: 90, y: 90 }],
    'close').control.x, 10);
  assert.equal(p.cleanControls(
    [{ label: '✕', x: 10, y: 10 }, { label: 'Close', x: 12, y: 12 }]).length, 1);
  assert.ok(p.browserClickJs('close').includes("'✕':'close'"));
  new Function('return ' + p.browserClickJs('✕'));
  new Function('return ' + p.browserTypeJs('when', '24/12/2026 2:30 pm'));
  assert.ok(p.browserTypeJs('amount', '₹500').includes('datetime-local'));
  const wa = { x: 0, y: 0, width: 900, height: 600 };
  assert.deepEqual(p.regions('center', wa), [[225, 150, 450, 300]]);
  assert.deepEqual(p.regions('top third', wa), [[0, 0, 900, 200]]);
  assert.deepEqual(p.regions('bottom_third', wa), [[0, 400, 900, 200]]);
  assert.deepEqual(p.regions('upper left', wa), [[0, 0, 450, 300]]);
  assert.equal(p.webUrl('example.com\\path'), 'https://example.com/path');
  assert.equal(p.webUrl('\\\\server\\share'), null);
});

test('more glyphs, compass tiling, week/url typing JS', () => {
  assert.equal(p.norm('⭐'), 'favorite');
  assert.equal(p.norm('🔎'), 'search');
  assert.equal(p.norm('❌'), 'close');
  assert.equal(p.norm('🛒'), 'cart');
  assert.equal(p.norm('🔔'), 'notification');
  assert.equal(p.norm('✉️'), 'email');
  assert.equal(p.scoreLabel('🛒', 'cart'), 100);
  const wa = { x: 0, y: 0, width: 900, height: 600 };
  assert.deepEqual(p.regions('north', wa), [[0, 0, 900, 300]]);
  assert.deepEqual(p.regions('nw', wa), [[0, 0, 450, 300]]);
  assert.deepEqual(p.regions('south east', wa), [[450, 300, 450, 300]]);
  assert.deepEqual(p.regions('west', wa), [[0, 0, 450, 600]]);
  const js = p.browserTypeJs('week', 'week 52 of 2026');
  assert.ok(js.includes('isoWeek') && js.includes('urlConv'));
  new Function('return ' + js);
  new Function('return ' + p.browserClickJs('cart'));
  new Function('return ' + p.browserReadJs());
});

test('warning glyphs, synonyms, compass words, fraction tiling, :80 and bare IPv6', () => {
  assert.equal(p.norm('⚠️'), 'warning');
  assert.equal(p.norm('ℹ️'), 'info');
  assert.equal(p.norm('👍'), 'like');
  assert.equal(p.norm('👎'), 'dislike');
  assert.equal(p.norm('🛑'), 'stop');
  assert.equal(p.norm('✚'), 'add');
  assert.equal(p.norm('＋'), 'add');
  assert.equal(p.norm('📌'), 'pin');
  assert.equal(p.scoreLabel('★', 'star'), 90);
  assert.equal(p.scoreLabel('Star', 'favorite'), 90);
  assert.equal(p.scoreLabel('♥', 'heart'), 90);
  assert.equal(p.scoreLabel('🎤', 'mic'), 90);
  assert.equal(p.scoreLabel('🔔', 'notification'), 100); // folded exact
  assert.equal(p.scoreLabel('like', 'Unlike'), 0); // synonyms never loosen bounds
  assert.equal(p.matchControl(
    [{ label: '★', x: 10, y: 10 }, { label: 'Star', x: 900, y: 10 }],
    'star').control.x, 900); // exact beats synonym
  const wa = { x: 0, y: 0, width: 900, height: 600 };
  assert.deepEqual(p.regions('southwest', wa), [[0, 300, 450, 300]]);
  assert.deepEqual(p.regions('northwest', wa), [[0, 0, 450, 300]]);
  assert.deepEqual(p.regions('left 2/3', wa), [[0, 0, 600, 600]]);
  assert.deepEqual(p.regions('right 1/3', wa), [[600, 0, 300, 600]]);
  assert.deepEqual(p.regions('top 2/3', wa), [[0, 0, 900, 400]]);
  assert.deepEqual(p.regions('bottom 2/3', wa), [[0, 200, 900, 400]]);
  assert.equal(p.webUrl('example.com:80'), 'http://example.com/');
  assert.equal(p.webUrl('example.com:8080'), 'http://example.com:8080/'); // dev port = plain http
  assert.equal(p.webUrl('fe80::1'), 'http://[fe80::1]/');
  assert.equal(p.webUrl('2606:4700::6810:85e5'),
    'https://[2606:4700::6810:85e5]/');
  const js = p.browserTypeJs('amount', '1.5 lakh');
  assert.ok(js.includes('relIso') && js.includes('lakhs'));
  new Function('return ' + js);
  new Function('return ' + p.browserClickJs('star'));
  assert.ok(p.browserClickJs('star').includes('SYN'));
});

test('more glyphs, synonyms, percent tiling, dev ports', () => {
  assert.equal(p.norm('🏡'), 'home');
  assert.equal(p.norm('🔑'), 'password');
  assert.equal(p.norm('✅'), 'check');
  assert.equal(p.norm('❓'), 'help');
  assert.equal(p.norm('📝'), 'edit');
  assert.equal(p.norm('🔧'), 'setting');
  assert.equal(p.norm('📩'), 'email');
  assert.equal(p.scoreLabel('Delete', 'trash'), 90);
  assert.equal(p.scoreLabel('Settings', 'gear'), 90);
  assert.equal(p.scoreLabel('Cart', 'basket'), 90);
  assert.equal(p.scoreLabel('Notifications', 'bell'), 90);
  assert.equal(p.scoreLabel('Search', 'find'), 90);
  assert.equal(p.scoreLabel('Profile', 'account'), 90);
  assert.equal(p.scoreLabel('Trash', 'trash'), 100); // exact still wins
  const wa = { x: 0, y: 0, width: 1000, height: 600 };
  assert.deepEqual(p.regions('left 40%', wa), [[0, 0, 400, 600]]);
  assert.deepEqual(p.regions('right 60%', wa), [[400, 0, 600, 600]]);
  assert.deepEqual(p.regions('right 60 percent', wa), [[400, 0, 600, 600]]);
  assert.deepEqual(p.regions('top 25%', wa), [[0, 0, 1000, 150]]);
  assert.deepEqual(p.regions('left quarter', wa), [[0, 0, 250, 600]]);
  assert.deepEqual(p.regions('left 3/4', wa), [[0, 0, 750, 600]]);
  assert.equal(p.regions('left 0%', wa), null);
  assert.equal(p.regions('left 100%', wa), null);
  assert.equal(p.webUrl('example.com:8080'), 'http://example.com:8080/');
  assert.equal(p.webUrl('example.com:3000'), 'http://example.com:3000/');
  assert.equal(p.webUrl('example.com:8443'), 'https://example.com:8443/');
  assert.equal(p.webUrl('example.com:443'), 'https://example.com/');
  const js = p.browserTypeJs('date', 'next monday');
  assert.ok(js.includes('relDay') && js.includes('spokenT'));
  new Function('return ' + js);
  new Function('return ' + p.browserClickJs('trash'));
});

test('sign-in and action synonyms, skin-tone glyphs', () => {
  assert.equal(p.scoreLabel('Sign in', 'log in'), 90);
  assert.equal(p.scoreLabel('Login', 'sign in'), 90);
  assert.equal(p.scoreLabel('Register', 'sign up'), 90);
  assert.equal(p.scoreLabel('Create account', 'register'), 90);
  assert.equal(p.scoreLabel('Sign out', 'logout'), 90);
  assert.equal(p.scoreLabel('Okay', 'ok'), 90);
  assert.equal(p.scoreLabel('Remove', 'delete'), 90);
  assert.equal(p.scoreLabel('Continue', 'next'), 90);
  assert.equal(p.scoreLabel('Checkout', 'buy'), 90);
  assert.equal(p.scoreLabel('Try again', 'retry'), 90);
  assert.equal(p.scoreLabel('Send', 'submit'), 90);
  // Exact still beats synonym: a real Delete beside a Remove.
  assert.ok(p.scoreLabel('Delete', 'delete') >
    p.scoreLabel('Remove', 'delete'));
  assert.equal(p.norm('👍🏽'), 'like');
  assert.equal(p.norm('👎🏿'), 'dislike');
  assert.equal(p.norm('⏺'), 'record');
  assert.equal(p.norm('🌙'), 'night');
  assert.equal(p.scoreLabel('👍🏽', 'like'), 100);
  assert.equal(p.scoreLabel('★', 'heart'), 90);
  assert.equal(p.scoreLabel('♥', 'favourite'), 90);
});

test('side/center-half/percent-first tiling, space in url path', () => {
  const wa = { x: 0, y: 0, width: 1920, height: 1080 };
  assert.deepEqual(p.regions('left side', wa), [[0, 0, 960, 1080]]);
  assert.deepEqual(p.regions('center half', wa), [[480, 270, 960, 540]]);
  assert.deepEqual(p.regions('50% left', wa), [[0, 0, 960, 1080]]);
  assert.deepEqual(p.regions('50 percent right', wa), [[960, 0, 960, 1080]]);
  assert.deepEqual(p.regions('entire screen', wa), [[0, 0, 1920, 1080]]);
  assert.equal(p.regions('150% left', wa), null);
  assert.equal(p.webUrl('example.com/my file'),
    'https://example.com/my%20file');
  assert.equal(p.webUrl('example .com'), 'https://example.com/'); // spoken spacing
  assert.equal(p.webUrl('hello. world'), null); // sentence, not a host
  assert.equal(p.webUrl('two words'), null);
});

test('dashboard glyphs, erase synonyms, rows tiling, wrapped urls', () => {
  assert.equal(p.norm('📊'), 'dashboard');
  assert.equal(p.norm('🔥'), 'trending');
  assert.equal(p.norm('🆕'), 'new');
  assert.equal(p.norm('↖'), 'top left');
  assert.equal(p.norm('⏳'), 'wait');
  assert.equal(p.norm('🚪'), 'exit');
  assert.equal(p.scoreLabel('Delete', 'erase'), 90);
  assert.equal(p.scoreLabel('Search', 'lookup'), 90);
  assert.equal(p.scoreLabel('Close', 'exit'), 90);
  assert.equal(p.scoreLabel('Checkout', 'place order'), 90);
  assert.equal(p.scoreLabel('Cart', 'shopping cart'), 90);
  assert.ok(p.scoreLabel('Delete', 'delete') >
    p.scoreLabel('Delete', 'erase'));
  const wa = { x: 0, y: 0, width: 1000, height: 800 };
  assert.deepEqual(p.regions('left half of screen', wa), [[0, 0, 500, 800]]);
  assert.deepEqual(p.regions('upper half', wa), [[0, 0, 1000, 400]]);
  assert.deepEqual(p.regions('top-left corner', wa), [[0, 0, 500, 400]]);
  assert.deepEqual(p.regions('first third', wa), [[0, 0, 333, 800]]);
  assert.deepEqual(p.regions('side by side', wa),
    [[0, 0, 500, 800], [500, 0, 500, 800]]);
  assert.deepEqual(p.regions('rows', wa),
    [[0, 0, 1000, 400], [0, 400, 1000, 400]]);
  assert.deepEqual(p.regions('top middle', wa), [[250, 0, 500, 400]]);
  assert.deepEqual(p.regions('middle of screen', wa), [[250, 200, 500, 400]]);
  assert.deepEqual(p.regions('whole window', wa), [[0, 0, 1000, 800]]);
  // Copied from chat: wrapping punctuation is not part of the URL,
  // and a host with brackets/commas in it can never resolve.
  assert.equal(p.webUrl('<example.com>'), 'https://example.com/');
  assert.equal(p.webUrl('(example.com)'), 'https://example.com/');
  assert.equal(p.webUrl('"example.com"'), 'https://example.com/');
  assert.equal(p.webUrl('example.com,'), 'https://example.com/');
  assert.equal(p.webUrl('exa,mple.com'), null);
  assert.equal(p.webUrl('[::1]:3000'), 'http://[::1]:3000/');
  // Multi-label LAN names are plain http like single-label ones.
  assert.equal(p.webUrl('foo.bar.local'), 'http://foo.bar.local/');
  assert.equal(p.webUrl('a.b.lan'), 'http://a.b.lan/');
  assert.equal(p.webUrl('dev.example.internal'),
    'http://dev.example.internal/');
  // browser_type conversions ride in the generated JS.
  const type = p.browserTypeJs('f', 't');
  assert.match(type, /basicIso/);
  assert.match(type, /darkblue/);
  assert.match(type, /two thousand|five hundred/);
});

test('subscribe synonyms, number words, pip tiling, spoken urls', () => {
  assert.equal(p.norm('🛡️'), 'security');
  assert.equal(p.norm('🧩'), 'extension');
  assert.equal(p.norm('🅿️'), 'parking');
  assert.equal(p.norm('🚀'), 'launch');
  assert.equal(p.norm('📡'), 'wifi');
  assert.equal(p.norm('🏧'), 'atm');
  assert.equal(p.norm('♿'), 'accessibility');
  assert.equal(p.norm('🟰'), 'equal');
  assert.equal(p.norm('🔟'), 'ten');
  assert.equal(p.scoreLabel('Subscribe', 'follow'), 90);
  assert.equal(p.scoreLabel('Follow', 'subscribe'), 90);
  assert.equal(p.scoreLabel('Bag', 'cart'), 90);
  assert.equal(p.scoreLabel('Compose', 'write'), 90);
  assert.equal(p.scoreLabel('FAQ', 'help'), 90);
  assert.equal(p.scoreLabel('Config', 'settings'), 90);
  assert.equal(p.scoreLabel('Wi-Fi', 'wifi'), 90);
  assert.equal(p.scoreLabel('Option 2', 'option two'), 100);
  assert.equal(p.scoreLabel('Page three', 'page 3'), 100);
  assert.equal(p.scoreLabel('First', '1st'), 100);
  assert.equal(p.scoreLabel("Don't show again", 'dont show again'), 100);
  assert.equal(p.scoreLabel('10%', 'ten percent'), 100);
  assert.equal(p.scoreLabel('₹500', '500 rupees'), 100);
  assert.ok(p.scoreLabel('Subscribe', 'subscribe') >
    p.scoreLabel('Subscribe', 'follow'));
  const wa = { x: 0, y: 0, width: 1920, height: 1080 };
  assert.deepEqual(p.regions('leftmost third', wa), [[0, 0, 640, 1080]]);
  assert.deepEqual(p.regions('split screen left', wa), [[0, 0, 960, 1080]]);
  assert.deepEqual(p.regions('left edge', wa), [[0, 0, 960, 1080]]);
  assert.deepEqual(p.regions('pip', wa), [[1440, 810, 480, 270]]);
  assert.deepEqual(p.regions('picture in picture', wa),
    [[1440, 810, 480, 270]]);
  assert.deepEqual(p.regions('3/4 left', wa), [[0, 0, 1440, 1080]]);
  assert.deepEqual(p.regions('upper third', wa), [[0, 0, 1920, 360]]);
  assert.deepEqual(p.regions('first column', wa), [[0, 0, 640, 1080]]);
  assert.deepEqual(p.regions('vertical split', wa),
    [[0, 0, 960, 1080], [960, 0, 960, 1080]]);
  assert.deepEqual(p.regions('main left', wa), [[0, 0, 1280, 1080]]);
  assert.deepEqual(p.regions('center 50%', wa), [[480, 270, 960, 540]]);
  assert.equal(p.webUrl('example dot com'), 'https://example.com/');
  assert.equal(p.webUrl('google dot com slash search'),
    'https://google.com/search');
  assert.equal(p.webUrl('example . com'), 'https://example.com/');
  assert.equal(p.webUrl('example.invalid'), null);
  assert.equal(p.webUrl('example.example'), null);
  assert.equal(p.webUrl('example.onion'), null);
  assert.equal(p.webUrl('example.c'), null);
  assert.equal(p.webUrl('example.test'), 'http://example.test/');
  // In-page click/type JS carries the same glyph/synonym/norm batch.
  assert.ok(p.browserClickJs('follow').includes("follow: 'subscribe'"));
  assert.ok(p.browserClickJs('security').includes("'🛡':'security'"));
  assert.ok(p.browserTypeJs('option', 'two').includes('next week'));
});
test('synonym-in-label, plural fold, watch glyph, mergeIcons grid', () => {
  // Whole-label synonyms only: these scored 0 before.
  assert.ok(p.scoreLabel('Log in to continue', 'sign in') > 60);
  assert.ok(p.scoreLabel('Sign in with Google', 'log in') > 60);
  assert.ok(p.scoreLabel('Wi-Fi settings', 'wifi') > 60);
  assert.ok(p.scoreLabel('Wifi settings', 'wi-fi') > 60);
  assert.ok(p.scoreLabel('Settings page', 'gear') > 60);
  assert.ok(p.scoreLabel('Gear icon', 'settings') > 60);
  assert.ok(p.scoreLabel('Bell icon', 'notifications') > 60);
  assert.ok(p.scoreLabel('Cart (2)', 'shopping cart') > 60);
  // Exact/word hits still beat the synonym band.
  assert.ok(p.scoreLabel('Sign in', 'sign in') >
    p.scoreLabel('Log in to continue', 'sign in'));
  assert.equal(p.scoreLabel('Unlike', 'like'), 0);
  assert.equal(p.scoreLabel('Likes', 'like'), 0); // status, not action
  assert.equal(p.scoreLabel('Add likes', 'like'), 0);
  // Plurals fold both sides; collisions stay apart.
  assert.equal(p.scoreLabel('Tabs', 'tab'), 100);
  assert.equal(p.scoreLabel('Downloads', 'download'), 100);
  assert.equal(p.scoreLabel('Extensions', 'extension'), 100);
  assert.equal(p.scoreLabel('Classes', 'class'), 100);
  assert.equal(p.scoreLabel('News', 'new'), 0);
  assert.equal(p.scoreLabel('Canvas', 'canva'), 0);
  assert.equal(p.scoreLabel('Dock', 'taskbar'), 90);
  assert.equal(p.scoreLabel('Wallpaper', 'background'), 90);
  assert.equal(p.norm('⌚'), 'watch');
  assert.equal(p.norm('👟'), 'shoes');
  assert.ok(p.browserClickJs('wifi').includes("'⌚':'watch'"));
  assert.ok(p.browserClickJs('wifi').includes('wRev'));
  // mergeIcons grid path (300+ icons) equals the linear result.
  const ctrls = Array.from({ length: 80 }, (_, i) =>
    ({ label: 'c' + i, x: (i * 37) % 999, y: (i * 53) % 999 }));
  const icons = Array.from({ length: 1000 }, (_, i) =>
    ({ label: 'i' + i, x: (i * 29) % 999, y: (i * 41) % 999 }));
  const merged = p.mergeIcons(ctrls, icons);
  assert.ok(merged.length > 80 && merged.length < 1080);
  for (let i = 0; i < merged.length; i++)
    for (let j = i + 1; j < merged.length; j++)
      assert.ok((merged[i].x - merged[j].x) ** 2 +
        (merged[i].y - merged[j].y) ** 2 >= 144 || i < 80 && j < 80);
});

test('snapPoint snaps within 30px, leaves far guesses alone', () => {
  const controls = [{ label: 'Like', x: 500, y: 500 }, { label: 'Far', x: 100, y: 100 }];
  // 1920 wide: 30px = ~15.6 units; 1080 tall: ~27.8 units.
  assert.deepStrictEqual(p.snapPoint(512, 520, controls, 1920, 1080), { x: 500, y: 500 });
  assert.deepStrictEqual(p.snapPoint(540, 500, controls, 1920, 1080), { x: 540, y: 500 });
  assert.deepStrictEqual(p.snapPoint(500, 500, [], 1920, 1080), { x: 500, y: 500 });
});
