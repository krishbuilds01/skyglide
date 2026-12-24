// Run: node --test windows/ps.test.js
// Uses a fake PowerShell (a small node script) so the queue/marker/error
// logic is tested anywhere; the real powershell only exists on Windows.
const { test } = require('node:test');
const assert = require('node:assert');
const { spawn } = require('child_process');
const { createPs } = require('./ps');

const FAKE = `
let buf = '';
process.stdin.on('data', (d) => {
  buf += d;
  let m;
  while ((m = buf.match(/Write-Output '(__SKY_DONE_[A-Za-z0-9_]+__)'/))) {
    const script = buf.slice(0, m.index);
    buf = buf.slice(m.index + m[0].length);
    if (script.includes('HANG')) continue;
    if (script.includes('BOOM')) console.log('__SKY_ERR__bang happened');
    else if (script.includes('ECHO')) console.log('PS C:\\\\> hello');
    console.log(m[1]);
  }
});
`;
const fakeSpawn = () => spawn('node', ['-e', FAKE]);

test('runs scripts in order and strips the prompt', async () => {
  const ps = createPs('', { spawnFn: fakeSpawn });
  const [a, b] = await Promise.all([ps('ECHO one'), ps('ECHO two')]);
  assert.strictEqual(a, 'hello');
  assert.strictEqual(b, 'hello'); ps.close();
});

test('surfaces PowerShell errors instead of fake success', async () => {
  const ps = createPs('', { spawnFn: fakeSpawn });
  assert.strictEqual(await ps('BOOM'), 'error: bang happened');
  // The same process keeps working after an error.
  assert.strictEqual(await ps('ECHO again'), 'hello'); ps.close();
});

test('times out and respawns for the next call', async () => {
  // 300ms also had to cover the respawn's node startup: under load that
  // alone is >600ms and the second call timed out on a healthy respawn.
  const ps = createPs('', { spawnFn: fakeSpawn, timeoutMs: 2000 });
  assert.strictEqual(await ps('HANG'), 'error: timed out');
  assert.strictEqual(await ps('ECHO back'), 'hello'); ps.close();
});
