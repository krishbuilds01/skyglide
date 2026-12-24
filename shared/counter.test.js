// node --test shared/counter.test.js
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs'); const os = require('os'); const path = require('path');
const { createCounter, validEndpoint, DETAIL } = require('./counter');

function setup(extra = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'skyglide-counter-'));
  const calls = [];
  let t = 1_700_000_000_000, n = 0;
  const counter = createCounter({
    file: path.join(dir, 'counter.json'),
    endpoint: 'https://counter.example/ping',
    platform: 'linux', arch: 'x64', appVersion: '1.7.1', osVersion: '6.8.0',
    now: () => t,
    randomUUID: () => '00000000-0000-4000-8000-' + String(++n).padStart(12, '0'),
    fetchFn: async (url, init) => { calls.push({ url, init }); return { ok: true, status: 204 }; },
    ...extra,
  });
  return { counter, calls, dir, advance: (ms) => { t += ms; } };
}
const state = (dir) => JSON.parse(fs.readFileSync(path.join(dir, 'counter.json'), 'utf8'));

test('off by default: no ID, no ping', async () => {
  const { counter, calls, dir } = setup();
  assert.equal(counter.enabled(), false);
  assert.deepEqual(await counter.maybePing(), { sent: false, reason: 'off' });
  assert.equal(calls.length, 0);
  assert.equal(fs.existsSync(path.join(dir, 'counter.json')), false);
});

test('unset or non-https endpoint: opted in but never pings', async () => {
  for (const endpoint of ['', 'http://counter.example/ping', 'not a url']) {
    const { counter, calls } = setup({ endpoint });
    counter.setEnabled(true);
    assert.equal((await counter.maybePing()).sent, false, endpoint);
    assert.equal(calls.length, 0, endpoint);
  }
  assert.equal(validEndpoint('http://127.0.0.1:9999/ping'), 'http://127.0.0.1:9999/ping');
  assert.equal(validEndpoint('https://counter.example/ping'), 'https://counter.example/ping');
});

test('exact payload keys, once a day, ID lifecycle', async () => {
  const { counter, calls, dir, advance } = setup();
  counter.setEnabled(true);
  const id1 = state(dir).install_id;
  assert.ok(id1);
  assert.deepEqual(await counter.maybePing(), { sent: true });
  assert.equal(calls.length, 1);
  const body = JSON.parse(calls[0].init.body);
  assert.deepEqual(Object.keys(body),
    ['install_id', 'platform', 'arch', 'app_version', 'os_version']);
  assert.deepEqual(body, { install_id: id1, platform: 'linux', arch: 'x64',
    app_version: '1.7.1', os_version: '6.8.0' });
  assert.equal(calls[0].init.headers['User-Agent'], 'Skyglide/1.7.1');
  // Same day: no second ping. Next day: one more, same ID.
  assert.equal((await counter.maybePing()).reason, 'not due');
  advance(24 * 60 * 60 * 1000);
  assert.deepEqual(await counter.maybePing(), { sent: true });
  assert.equal(JSON.parse(calls[1].init.body).install_id, id1);
  // Off deletes the ID; on again is a fresh install that pings at once.
  counter.setEnabled(false);
  assert.equal(state(dir).install_id, null);
  assert.equal(state(dir).last_ping, 0);
  assert.equal((await counter.maybePing()).sent, false);
  counter.setEnabled(true);
  assert.notEqual(state(dir).install_id, id1);
  assert.deepEqual(await counter.maybePing(), { sent: true });
});

test('failed ping does not burn the day', async () => {
  let fail = true;
  const { counter } = setup({
    fetchFn: async () => fail ? { ok: false, status: 500 } : { ok: true, status: 204 },
  });
  counter.setEnabled(true);
  assert.equal((await counter.maybePing()).sent, false);
  fail = false;
  assert.deepEqual(await counter.maybePing(), { sent: true });
});

test('detail text names exactly what is sent', () => {
  for (const word of ['install ID', 'platform', 'arch', 'app version', 'OS version',
    'Country from IP', 'IP not stored'])
    assert.ok(DETAIL.includes(word), word);
});
