const { test } = require('node:test');
const assert = require('node:assert');
const { clampRegion, toPixels, regionNote } = require('./region');
const { STEPS, runDemo } = require('./demo');

test('clampRegion centres, clamps edges, enforces min size', () => {
  assert.deepEqual(clampRegion({ x: 500, y: 500, w: 300, h: 200 }),
    { x: 350, y: 400, w: 300, h: 200 });
  // Centre near the corner: region slides inside, never off-screen.
  const corner = clampRegion({ x: 0, y: 999, w: 300, h: 300 });
  assert.equal(corner.x, 0); assert.equal(corner.y + corner.h, 999);
  assert.equal(clampRegion({ x: 500, y: 500, w: 1, h: 1 }).w, 40);
  assert.deepEqual(clampRegion({}), { x: 350, y: 350, w: 300, h: 300 });
  assert.deepEqual(clampRegion({ x: 'junk' }), { x: 350, y: 350, w: 300, h: 300 });
});

test('toPixels maps 0-999 onto the bitmap, note keeps full-screen coords', () => {
  assert.deepEqual(toPixels({ x: 350, y: 400, w: 300, h: 200 }, 1280, 800),
    { x: 448, y: 320, width: 384, height: 160 });
  assert.match(regionNote({ x: 350, y: 400, w: 300, h: 200 }),
    /x 350\.\.\.650, y 400\.\.\.600.*still full-screen 0-999/);
});

test('demo runs only safe tools, in order, with captions', async () => {
  const ran = [], said = [];
  const out = await runDemo(
    async (name, args) => { ran.push(name); return 'ok'; },
    async () => {},
    (t) => said.push(t));
  assert.equal(out, 'demo complete');
  assert.deepEqual(ran, STEPS.map((s) => s.tool));
  // Safety contract: demo never clicks, types, or opens anything.
  for (const banned of ['click', 'type', 'open_app', 'navigate', 'hotkey', 'trash_file'])
    assert.ok(!ran.includes(banned), banned);
  assert.equal(ran[ran.length - 1], 'clear_annotations'); // leaves screen clean
  assert.ok(said.length >= 5);
});

test('demo stops early and surfaces step errors', async () => {
  let n = 0;
  const stopped = await runDemo(async () => { n++; return 'ok'; },
    async () => {}, null, () => n >= 2);
  assert.match(stopped, /demo stopped after 2 steps/);
  const failed = await runDemo(async () => 'error: overlay gone', async () => {});
  assert.match(failed, /^error: demo step failed/);
  // A throwing executor is an honest error + annotations cleared, not a crash.
  const calls = [];
  const threw = await runDemo(async (name) => {
    calls.push(name);
    if (name === 'write') throw new Error('overlay died');
    return 'ok';
  }, async () => {});
  assert.match(threw, /^error: demo step failed: error: overlay died/);
  assert.equal(calls[calls.length - 1], 'clear_annotations');
});

test('toPixels clamps inside the image', () => {
  const { toPixels } = require('./region');
  const r = toPixels({ x: 999, y: 999, w: 40, h: 40 }, 1280, 800);
  assert.ok(r.x < 1280 && r.y < 800 && r.width >= 1 && r.height >= 1);
  const nan = toPixels({ x: NaN, y: NaN, w: NaN, h: NaN }, 1280, 800);
  assert.ok([nan.x, nan.y, nan.width, nan.height].every(Number.isFinite));
});
