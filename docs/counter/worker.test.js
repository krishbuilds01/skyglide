// node --test docs/counter/worker.test.js — handler with a fake KV store.
const test = require('node:test');
const assert = require('node:assert');

function fakeEnv() {
  const store = new Map();
  return {
    store,
    STATS_TOKEN: 'test-token', COUNTER_SALT: 'test-salt',
    COUNTER: {
      get: async (k) => store.get(k) ?? null,
      put: async (k, v) => { store.set(k, v); },
      list: async ({ prefix }) => ({
        list_complete: true,
        keys: [...store.keys()].filter((k) => k.startsWith(prefix)).map((name) => ({ name })),
      }),
    },
  };
}
const ping = (worker, env, body, country = 'IN') => {
  const req = new Request('https://counter.example/ping', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  Object.defineProperty(req, 'cf', { value: { country } });
  return worker.fetch(req, env);
};
const GOOD = { install_id: '123e4567-e89b-42d3-a456-426614174000', platform: 'linux',
  arch: 'x64', app_version: '1.7.1', os_version: '6.8.0' };

test('counts once per device per day, country from cf, no raw ID or IP stored', async () => {
  const worker = (await import('./worker.js')).default;
  const env = fakeEnv();
  assert.equal((await ping(worker, env, GOOD)).status, 204);
  assert.equal((await ping(worker, env, GOOD)).status, 204); // same day: deduped
  const keys = [...env.store.keys()];
  const counts = keys.filter((k) => k.startsWith('count:'));
  assert.equal(counts.length, 1);
  assert.ok(counts[0].endsWith(':linux:x64:1.7.1:6.8.0:IN'), counts[0]);
  assert.equal(env.store.get(counts[0]), '1');
  for (const k of keys) assert.ok(!k.includes(GOOD.install_id), 'raw id stored: ' + k);
});

test('rejects extra fields, bad platform, junk', async () => {
  const worker = (await import('./worker.js')).default;
  const env = fakeEnv();
  assert.equal((await ping(worker, env, { ...GOOD, email: 'a@b.c' })).status, 400);
  assert.equal((await ping(worker, env, { ...GOOD, platform: 'amiga' })).status, 400);
  assert.equal((await ping(worker, env, { install_id: 'x' })).status, 400);
  assert.equal(env.store.size, 0);
});

test('stats needs the token', async () => {
  const worker = (await import('./worker.js')).default;
  const env = fakeEnv();
  await ping(worker, env, GOOD, 'US');
  const no = await worker.fetch(new Request('https://counter.example/stats'), env);
  assert.equal(no.status, 401);
  const yes = await worker.fetch(new Request('https://counter.example/stats',
    { headers: { Authorization: 'Bearer test-token' } }), env);
  assert.equal(yes.status, 200);
  const counts = await yes.json();
  assert.deepEqual(Object.values(counts), [1]);
  assert.ok(Object.keys(counts)[0].endsWith(':US'));
});
