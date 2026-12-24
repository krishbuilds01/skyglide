// Run: node --test windows/util.test.js
const { test } = require('node:test');
const assert = require('node:assert');
const { parseLocalReply, isOllama, isNewer, pickWindowsAsset, updateScript } = require('./util');

test('parseLocalReply takes outermost JSON and validates tools', () => {
  const r = parseLocalReply('sure ```json {"say":"hi","tools":[{"name":"click","args":{"x":1}},{"name":2},{"name":"wait"}],"done":false} ```');
  assert.deepStrictEqual(r, { say: 'hi', tools: [{ name: 'click', args: { x: 1 } }, { name: 'wait', args: {} }], done: false });
  assert.strictEqual(parseLocalReply('no json'), null);
  assert.strictEqual(parseLocalReply('{"broken"'), null);
  assert.deepStrictEqual(parseLocalReply('{"done":true}'), { say: '', tools: [], done: true });
});

test('isOllama by port or /api suffix', () => {
  assert.ok(isOllama('http://127.0.0.1:11434'));
  assert.ok(isOllama('http://127.0.0.1:9999/api'));
  assert.ok(!isOllama('http://127.0.0.1:1234'));
});

test('isNewer compares semver, rejects junk', () => {
  assert.ok(isNewer('v1.7.2', '1.7.1'));
  assert.ok(isNewer('v1.8.0', '1.7.9'));
  assert.ok(!isNewer('v1.7.1', '1.7.1'));
  assert.ok(!isNewer('v1.7.0', '1.7.1'));
  assert.ok(!isNewer('latest', '1.7.1'));
});

test('pickWindowsAsset matches arch and GitHub download URL only', () => {
  const assets = [
    { name: 'Skyglide-Windows-1.8.0-ia32.exe', browser_download_url: 'https://github.com/a/b/releases/download/v1.8.0/x.exe' },
    { name: 'Skyglide-Windows-1.8.0-x64.exe', browser_download_url: 'https://github.com/a/b/releases/download/v1.8.0/y.exe' },
    { name: 'Skyglide-Mac-1.8.0.dmg', browser_download_url: 'https://github.com/a/b/releases/download/v1.8.0/z.dmg' },
  ];
  assert.strictEqual(pickWindowsAsset(assets, 'x64').name, 'Skyglide-Windows-1.8.0-x64.exe');
  assert.strictEqual(pickWindowsAsset(assets, 'ia32').name, 'Skyglide-Windows-1.8.0-ia32.exe');
  assert.strictEqual(pickWindowsAsset([{ name: 'Skyglide-Windows-1.8.0-x64.exe', browser_download_url: 'https://evil.example/x.exe' }], 'x64'), null);
  assert.strictEqual(pickWindowsAsset([], 'x64'), null);
});

test('updateScript waits, swaps, relaunches, escapes quotes', () => {
  const s = updateScript({ pid: 42, downloaded: "C:\\Temp\\a'b.exe", target: 'C:\\Users\\x\\Skyglide.exe' });
  assert.match(s, /Wait-Process -Id \$pidToWait/);
  assert.ok(s.includes("$pidToWait = 42"));
  assert.ok(s.includes("'C:\\Temp\\a''b.exe'"));
  assert.match(s, /Copy-Item/);
  assert.match(s, /Start-Process -FilePath \$dst/);
});

test('parseLocalReply skips prose braces', () => {
  assert.equal(parseLocalReply('use {curly} then {"say":"hi","done":true} }').say, 'hi');
  assert.equal(parseLocalReply('no json here'), null);
});

test('isOllama digits in path are not the port; batch capped', () => {
  assert.ok(!isOllama('https://example.com/11434'));
  const many = JSON.stringify({ tools: Array.from({ length: 30 },
    () => ({ name: 'click', args: [] })) });
  assert.equal(parseLocalReply(many).tools.length, 20);
});

test('parseLocalReply done:"false" continues, name normalised', () => {
  const r = parseLocalReply(
    '{"say":" hi ","done":"false","tools":[{"name":" Click ","args":{"x":1}}]}');
  assert.equal(r.done, false);
  assert.equal(r.say, 'hi');
  assert.equal(r.tools[0].name, 'click');
});

test('updateScript relaunches old exe and keeps download on swap failure', () => {
  const s = updateScript({ pid: 1, downloaded: 'C:\\a.exe', target: 'C:\\b.exe' });
  assert.match(s, /Start-Process -FilePath \$dst/);
  assert.match(s, /if \(\$ok\) \{ Remove-Item/);
});
