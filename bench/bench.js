// Timed suite: run before/after a change, compare numbers, not vibes.
//   node bench/bench.js            (pure logic + MCP fake roundtrip)
//   xvfb-run node bench/bench.js --real   (+ real MCP screenshot/click/type)
// Prints one line per measurement: name, median ms, ops. No dependencies.
const { spawn } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

const root = path.join(__dirname, '..');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function bench(name, ops, fn) {
  const times = [];
  for (let round = 0; round < 5; round++) {
    const t = process.hrtime.bigint();
    for (let i = 0; i < ops; i++) fn(i);
    times.push(Number(process.hrtime.bigint() - t) / 1e6 / ops);
  }
  times.sort((a, b) => a - b);
  console.log(`${name.padEnd(34)} ${times[2].toFixed(4)} ms/op  (${ops} ops x5, median)`);
  return times[2];
}

async function benchAsync(name, ops, fn) {
  const times = [];
  for (let i = 0; i < ops; i++) {
    const t = process.hrtime.bigint();
    await fn(i);
    times.push(Number(process.hrtime.bigint() - t) / 1e6);
  }
  times.sort((a, b) => a - b);
  console.log(`${name.padEnd(34)} ${times[Math.floor(times.length / 2)].toFixed(2)} ms/op  (${ops} ops, median)`);
  return times[Math.floor(times.length / 2)];
}

function mcpClient(env) {
  const child = spawn(process.execPath, [path.join(root, 'mcp/server.js')],
    { env: { ...process.env, ...env }, stdio: ['pipe', 'pipe', 'ignore'] });
  let buf = '', id = 0;
  const wait = new Map();
  child.stdout.on('data', (d) => {
    buf += d; let i;
    while ((i = buf.indexOf('\n')) >= 0) {
      const line = buf.slice(0, i); buf = buf.slice(i + 1);
      if (!line.trim()) continue;
      const m = JSON.parse(line);
      if (wait.has(m.id)) { wait.get(m.id)(m); wait.delete(m.id); }
    }
  });
  const call = (method, params) => new Promise((r) => {
    const i = ++id; wait.set(i, r);
    child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: i, method, params }) + '\n');
  });
  return { child, call };
}

async function main() {
  console.log('skyglide bench — ' + new Date().toISOString() +
    ' node ' + process.version + ' ' + process.platform);
  const tools = require(path.join(root, 'linux/tools'));
  bench('keyCombo ctrl+shift+t', 20000, () => tools.keyCombo('ctrl+shift+t'));
  bench('toPx', 50000, (i) => tools.toPx(i % 1000, 0, 1920));
  bench('parseLocalReply', 5000, () =>
    tools.parseLocalReply('ok {"say":"hi","tools":[{"name":"click","args":{"x":1}}],"done":false}'));

  const { createHistory } = require(path.join(root, 'shared/history'));
  const hfile = path.join(os.tmpdir(), 'skyglide-bench-hist.json');
  const h = createHistory(hfile);
  bench('history record (file write)', 200, (i) =>
    h.record('click', { x: i % 999, y: 500 }, 'clicked', {}));
  bench('history list 20', 5000, () => h.list(20));
  fs.rmSync(hfile, { force: true });

  const perf = require(path.join(root, 'shared/perf'));
  bench('scoreLabel save', 50000, () => perf.scoreLabel('Save & close settings', 'save'));
  const controls = Array.from({ length: 80 }, (_, i) =>
    ({ label: 'Button ' + i + ' settings', x: i * 10, y: 100, at: Date.now() }));
  bench('matchControl 80 labels', 5000, () => perf.matchControl(controls, 'settings'));
  const controls400 = Array.from({ length: 400 }, (_, i) =>
    ({ label: 'Button ' + i + ' settings', x: i % 999, y: (i * 7) % 999, at: Date.now() }));
  bench('matchControl 400 labels', 2000, () => perf.matchControl(controls400, 'settings'));
  const icons = ['✕', '☰', '▶', '🔍', '⋯', '⚙'].map((label, i) =>
    ({ label, x: i * 100, y: 10, at: Date.now() }));
  bench('matchControl 400 multiword miss', 2000, () =>
    perf.matchControl(controls400, 'account settings page'));
  bench('matchControl icon glyphs', 20000, () => perf.matchControl(icons, 'close'));
  const icons1000 = Array.from({ length: 1000 }, (_, i) =>
    ({ label: 'i' + i, x: (i * 29) % 999, y: (i * 41) % 999 }));
  bench('mergeIcons 80+1000', 200, () =>
    perf.mergeIcons(controls400.slice(0, 80), icons1000));
  bench('matchControl 400 synonym miss', 2000, () =>
    perf.matchControl(controls400, 'sign in'));
  bench('cleanControls 4000', 200, () => perf.cleanControls(
    Array.from({ length: 4000 }, (_, i) =>
      ({ label: 'L' + (i % 500), x: i % 999, y: (i * 3) % 999 })), 80));
  const manyLabels = Array.from({ length: 2000 }, (_, i) => 'Control ' + i + ' Café');
  bench('norm 2000-label sweep', 20, () => { for (const l of manyLabels) perf.norm(l); });
  const instant = require(path.join(root, 'shared/instant'));
  bench('instant parse partial', 20000, () =>
    instant.parseIntents('open youtube go mr beast'));
  bench('snapPoint 48 controls', 20000, () =>
    perf.snapPoint(500, 500, controls400.slice(0, 48), 1920, 1080));
  const schedule = require(path.join(root, 'shared/schedule'));
  bench('schedule nextRun weekdays', 20000, () =>
    schedule.nextRun('weekdays 09:00', new Date(2026, 11, 25, 10, 0)));
  const files = require(path.join(root, 'shared/files'));
  const fdir = fs.mkdtempSync(path.join(os.tmpdir(), 'skyglide-bench-files-'));
  for (let i = 0; i < 2000; i++)
    fs.writeFileSync(path.join(fdir, 'file' + i + '.txt'), 'x');
  bench('files list 2000 entries', 20, () => files.list(fdir));
  bench('files find miss 2000 entries', 20, () => files.find('report-zzz', fdir));
  // A plain "*.pdf" must not walk hidden trees (~/.cache): with 2000
  // hidden junk files it used to cost double the plain miss above.
  fs.mkdirSync(path.join(fdir, '.cache'));
  for (let i = 0; i < 2000; i++)
    fs.writeFileSync(path.join(fdir, '.cache', 'junk' + i + '.txt'), 'x');
  bench('files find *.pdf hidden junk', 20, () => files.find('*.pdf', fdir));
  fs.rmSync(fdir, { recursive: true, force: true });
  const region = require(path.join(root, 'shared/region'));
  bench('region clamp+toPixels', 50000, () =>
    region.toPixels(region.clampRegion({ x: 500, y: 500, w: 300, h: 200 }), 1920, 1080));
  bench('glideSteps cross-screen', 50000, (i) =>
    perf.glideSteps({ x: i % 100, y: 0 }, { x: 1919, y: 1079 }));
  bench('normCentre scaled centre', 50000, (i) => perf.normCentre(i % 1920, -1920, 1920));

  // MCP protocol overhead with the fake driver (no OS work).
  const fake = mcpClient({ SKYGLIDE_MCP_FAKE: '1' });
  await fake.call('initialize', {});
  await benchAsync('mcp fake screenshot roundtrip', 30, () =>
    fake.call('tools/call', { name: 'screenshot', arguments: {} }));
  await benchAsync('mcp fake click roundtrip', 30, () =>
    fake.call('tools/call', { name: 'click', arguments: { x: 500, y: 500 } }));
  fake.child.kill();

  if (process.argv.includes('--real')) {
    const real = mcpClient({});
    await real.call('initialize', {});
    await benchAsync('mcp REAL screenshot', 5, () =>
      real.call('tools/call', { name: 'screenshot', arguments: {} }));
    await benchAsync('mcp REAL observe', 5, () =>
      real.call('tools/call', { name: 'observe', arguments: {} }));
    await benchAsync('mcp REAL click 500,500', 5, () =>
      real.call('tools/call', { name: 'click', arguments: { x: 500, y: 500 } }));
    await benchAsync('mcp REAL type 2 chars', 5, () =>
      real.call('tools/call', { name: 'type', arguments: { text: 'hi' } }));
    real.child.kill();
  }
  await sleep(50);
}

main();
