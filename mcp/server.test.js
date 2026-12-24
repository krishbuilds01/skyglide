// Spawns the real server over stdio with the fake driver and speaks MCP
// JSON-RPC to it, the same way Claude Code / Cursor would.
const { test } = require('node:test');
const assert = require('node:assert');
const { spawn } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

function startServer() {
  const log = path.join(os.tmpdir(), 'skyglide-mcp-test-' + process.pid + '-' + Date.now() + '.log');
  const child = spawn(process.execPath, [path.join(__dirname, 'server.js')], {
    env: { ...process.env, SKYGLIDE_MCP_FAKE: '1', SKYGLIDE_MCP_FAKE_LOG: log },
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  let buf = '';
  const waiting = new Map();
  child.stdout.on('data', (d) => {
    buf += d;
    let i;
    while ((i = buf.indexOf('\n')) >= 0) {
      const line = buf.slice(0, i); buf = buf.slice(i + 1);
      if (!line.trim()) continue;
      const msg = JSON.parse(line);
      if (waiting.has(msg.id)) { waiting.get(msg.id)(msg); waiting.delete(msg.id); }
    }
  });
  let nextId = 1;
  const call = (method, params) => new Promise((resolve) => {
    const id = nextId++;
    waiting.set(id, resolve);
    child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n');
  });
  const notify = (method) =>
    child.stdin.write(JSON.stringify({ jsonrpc: '2.0', method }) + '\n');
  const actions = () => fs.existsSync(log)
    ? fs.readFileSync(log, 'utf8').trim().split('\n').filter(Boolean).map(JSON.parse) : [];
  return { child, call, notify, actions };
}

test('mcp handshake, tool list, and every tool over stdio', async () => {
  const s = startServer();
  try {
    const init = await s.call('initialize', { protocolVersion: '2024-11-05' });
    assert.equal(init.result.serverInfo.name, 'skyglide');
    assert.ok(init.result.capabilities.tools);
    s.notify('notifications/initialized');

    const list = await s.call('tools/list');
    assert.deepEqual(list.result.tools.map((t) => t.name),
      ['screenshot', 'observe', 'click', 'type', 'scroll', 'hotkey']);
    for (const t of list.result.tools) assert.equal(t.inputSchema.type, 'object');

    const shot = await s.call('tools/call', { name: 'screenshot', arguments: {} });
    assert.equal(shot.result.content[0].type, 'image');
    assert.equal(shot.result.content[0].mimeType, 'image/png');
    assert.ok(shot.result.content[0].data.length > 20);

    const obs = await s.call('tools/call', { name: 'observe', arguments: {} });
    assert.match(obs.result.content[0].text, /Active window: Fake/);
    assert.equal(obs.result.content[1].type, 'image');

    const click = await s.call('tools/call',
      { name: 'click', arguments: { x: 5000, y: -3, button: 'right', clicks: 2 } });
    assert.equal(click.result.content[0].text, 'clicked 999,0'); // clamped to 0-999

    const type = await s.call('tools/call',
      { name: 'type', arguments: { text: 'hello; rm -rf /', press_enter: true } });
    assert.equal(type.result.content[0].text, 'typed');

    const scroll = await s.call('tools/call',
      { name: 'scroll', arguments: { direction: 'down', amount: 500 } });
    assert.equal(scroll.result.content[0].text, 'scrolled');
    const hotkey = await s.call('tools/call',
      { name: 'hotkey', arguments: { keys: 'ctrl+c' } });
    assert.equal(hotkey.result.content[0].text, 'pressed ctrl+c');

    // The fake driver saw exactly those actions, text passed through as data.
    assert.deepEqual(s.actions().map((a) => a.tool),
      ['screenshot', 'observe', 'click', 'type', 'scroll', 'hotkey']);
    assert.equal(s.actions()[3].text, 'hello; rm -rf /');
    assert.equal(s.actions()[3].pressEnter, true);
    assert.equal(s.actions()[2].button, 'right');
  } finally { s.child.kill(); }
});

test('bad calls come back as tool errors, session survives', async () => {
  const s = startServer();
  try {
    await s.call('initialize', {});
    const noCoords = await s.call('tools/call', { name: 'click', arguments: {} });
    assert.equal(noCoords.result.isError, true);
    assert.match(noCoords.result.content[0].text, /needs x and y/);

    const empty = await s.call('tools/call', { name: 'type', arguments: { text: '' } });
    assert.equal(empty.result.isError, true);

    const unknown = await s.call('tools/call', { name: 'explode', arguments: {} });
    assert.equal(unknown.result.isError, true);
    assert.match(unknown.result.content[0].text, /unknown tool/);

    const badMethod = await s.call('nope/nope');
    assert.equal(badMethod.error.code, -32601);

    const ping = await s.call('ping');
    assert.deepEqual(ping.result, {});
  } finally { s.child.kill(); }
});

test('click/scroll guards: NaN and bad enums never act', async () => {
  process.env.SKYGLIDE_MCP_FAKE = '1';
  const { callTool } = require('./server');
  await assert.rejects(callTool('click', { x: NaN, y: 5 }), /needs x and y/);
  await assert.rejects(callTool('click', { x: 5, y: 5, button: 'side' }), /button/);
  await assert.rejects(callTool('scroll', { direction: 'sideways' }), /direction/);
  await assert.rejects(callTool('scroll', { x: 'left' }), /must be numbers/);
});

test('scroll amount, protocol negotiation, enter-only type', async () => {
  const { callTool, handle } = require('./server');
  await assert.rejects(callTool('scroll', { amount: -5 }), /positive/);
  const init = await handle({ id: 1, method: 'initialize',
    params: { protocolVersion: '2999-01-01' } });
  assert.equal(init.result.protocolVersion, '2024-11-05');
  assert.match((await callTool('type', { text: '', press_enter: true }))
    .content[0].text, /typed/);
});

test('click button / scroll direction are case-insensitive', async () => {
  const { callTool } = require('./server');
  assert.match((await callTool('click', { x: 5, y: 5, button: 'Right' }))
    .content[0].text, /clicked|right/i);
  assert.match((await callTool('scroll', { direction: 'Down' }))
    .content[0].text, /scroll/i);
});
