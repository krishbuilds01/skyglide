// Run: node --test windows/ps.test.js
// Fake PowerShell (a small node script) speaks the same stdin protocol as
// the real bootstrap loop, so queue/marker/error logic is tested anywhere.
// On Windows (CI windows-latest) the real powershell.exe runs too: the
// old `-Command -` stdin REPL silently never executed multi-line scripts,
// and only a real-process test can catch that class of bug.
const { test } = require('node:test');
const assert = require('node:assert');
const { spawn } = require('child_process');
const { createPs, bootstrap } = require('./ps');

const FAKE = `
let buf = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (d) => {
  buf += d;
  let i;
  while ((i = buf.indexOf('\\n')) >= 0) {
    const line = buf.slice(0, i); buf = buf.slice(i + 1);
    const sp = line.indexOf(' ');
    const marker = line.slice(0, sp);
    const script = Buffer.from(line.slice(sp + 1), 'base64').toString('utf8');
    if (script.includes('HANG')) continue;
    if (script.includes('BOOM')) console.log('__SKY_ERR__bang happened');
    else if (script.includes('ECHO')) console.log('hello');
    else if (script.includes('UNICODE')) console.log(script.match(/UNICODE.*/)[0]);
    console.log(marker);
  }
});
`;
let lastArgs = null;
const fakeSpawn = (cmd, args) => { lastArgs = [cmd, args]; return spawn('node', ['-e', FAKE]); };

test('spawns the bootstrap loop, never the -Command - stdin REPL', async () => {
  const ps = createPs('INIT-MARKER', { spawnFn: fakeSpawn });
  assert.strictEqual(await ps('ECHO one'), 'hello'); ps.close();
  const [cmd, args] = lastArgs;
  assert.strictEqual(cmd, 'powershell');
  assert.ok(!args.includes('-'), 'no -Command - pseudo-interactive stdin');
  const boot = Buffer.from(args[args.indexOf('-EncodedCommand') + 1], 'base64')
    .toString('utf16le');
  assert.ok(boot.includes('INIT-MARKER'), 'init runs inside the bootstrap');
  assert.ok(boot.includes('[ScriptBlock]::Create'), 'scripts run as scriptblocks');
  assert.ok(!boot.includes('Invoke-Expression'),
    'return in a tool script must not exit the loop');
  assert.strictEqual(boot, bootstrap('INIT-MARKER'));
});

test('multi-line and unicode scripts survive the wire intact', async () => {
  const ps = createPs('', { spawnFn: fakeSpawn });
  const script = "try {\n  Write-Output 'UNICODE héllo ✓'\n} catch {}";
  assert.strictEqual(await ps(script), "UNICODE héllo ✓'"); ps.close();
});

test('runs scripts in order', async () => {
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

// Real powershell.exe, exactly the shapes main.js sends: a multi-line
// here-string INIT, a multi-line try/catch tool script, a top-level
// return (tile_windows), unicode output, and Start-Process open_app.
test('real PowerShell executes multi-line tool scripts', {
  skip: process.platform !== 'win32' && 'real powershell only on Windows',
  timeout: 60000,
}, async () => {
  const init = [
    'Add-Type @"',
    'using System; using System.Runtime.InteropServices;',
    'public class In { [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y); }',
    '"@',
    "$ErrorActionPreference = 'Stop'",
  ].join('\n');
  const ps = createPs(init, { timeoutMs: 30000 });
  try {
    assert.strictEqual(await ps("Write-Output 'héllo ✓'"), 'héllo ✓');
    assert.strictEqual(await ps('[void][In]::SetCursorPos(10,10); Write-Output "clicked"'), 'clicked');
    // return ends the script, not the loop: the next call still answers.
    assert.strictEqual(await ps("Write-Output 'before'; return; Write-Output 'after'"), 'before');
    assert.strictEqual(await ps("Write-Output 'still alive'"), 'still alive');
    assert.match(await ps('throw "bang"'), /^error: bang/);
    assert.strictEqual(await ps("Start-Process 'cmd' -ArgumentList '/c','exit'; Write-Output 'opening'"),
      'opening');
  } finally { ps.close(); }
});
