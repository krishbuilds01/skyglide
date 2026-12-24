#!/usr/bin/env node
// Skyglide MCP server: lets any MCP client (Claude Code, Cursor, ...) see
// and drive this computer through Skyglide's hands. Stdio JSON-RPC, zero
// dependencies. Tools: screenshot, observe, click, type, scroll, hotkey.
// Coordinates are 0-999 across the screen, same as the Skyglide app.
//
// Run:  node mcp/server.js
// Add to an MCP client config as command "node", args ["<path>/mcp/server.js"].
// Warning: whoever can call these tools can click and type as you. Only
// connect clients you trust, same as the app itself.
const readline = require('readline');
const { pickDriver, clamp999 } = require('./driver');

const driver = pickDriver();

const TOOLS = [
  {
    name: 'screenshot',
    description: 'Take a screenshot of the main display. Returns an image. Coordinates for click are 0-999 across this image.',
    inputSchema: { type: 'object', properties: {} },
  },
  {
    name: 'observe',
    description: 'Screenshot plus the active window/app name. Use before acting, and again after a click or type to verify it worked.',
    inputSchema: { type: 'object', properties: {} },
  },
  {
    name: 'click',
    description: 'Click at x,y (0-999 across the screen, from the screenshot).',
    inputSchema: {
      type: 'object',
      properties: {
        x: { type: 'number', description: '0 (left) to 999 (right)' },
        y: { type: 'number', description: '0 (top) to 999 (bottom)' },
        button: { type: 'string', enum: ['left', 'right', 'middle'] },
        clicks: { type: 'number', description: '1, 2 (double) or 3 (triple)' },
      },
      required: ['x', 'y'],
    },
  },
  {
    name: 'type',
    description: 'Type text into the focused field. Click the field first. Set press_enter to submit.',
    inputSchema: {
      type: 'object',
      properties: {
        text: { type: 'string' },
        press_enter: { type: 'boolean' },
      },
      required: ['text'],
    },
  },
  {
    name: 'scroll',
    description: 'Scroll at x,y (0-999). amount is points, 500 is about half a screen.',
    inputSchema: {
      type: 'object',
      properties: {
        x: { type: 'number' }, y: { type: 'number' },
        direction: { type: 'string', enum: ['up', 'down', 'left', 'right'] },
        amount: { type: 'number' },
      },
    },
  },
  {
    name: 'hotkey',
    description: 'Press a key combo like ctrl+c, cmd+shift+t, enter, escape.',
    inputSchema: {
      type: 'object',
      properties: { keys: { type: 'string' } },
      required: ['keys'],
    },
  },
];

const text = (t) => ({ content: [{ type: 'text', text: String(t) }] });
const image = (shot) => ({ type: 'image', data: shot.data, mimeType: shot.mimeType });

async function callTool(name, args) {
  const a = args || {};
  switch (name) {
    case 'screenshot': {
      const shot = await driver.screenshot();
      return { content: [image(shot)] };
    }
    case 'observe': {
      const o = await driver.observe();
      const content = [{ type: 'text', text: o.text }];
      if (o.data) content.push(image(o));
      return { content };
    }
    case 'click': {
      // NaN used to clamp to 0,0 and click the corner.
      if (!Number.isFinite(a.x) || !Number.isFinite(a.y))
        throw new Error('click needs x and y (0-999)');
      const clicks = Math.min(3, Math.max(1, Math.round(Number(a.clicks)) || 1));
      const button = String(a.button || 'left').toLowerCase();
      if (!['left', 'right', 'middle'].includes(button))
        throw new Error('button must be left, right or middle');
      return text(await driver.click(clamp999(a.x), clamp999(a.y), button, clicks));
    }
    case 'type': {
      if (a.text != null && typeof a.text !== 'string')
        throw new Error('type text must be a string');
      const t = String(a.text ?? '');
      if (!t && !a.press_enter) throw new Error('type needs text');
      if (t.length > 10000) throw new Error('type text too long (max 10000 chars)');
      return text(await driver.type(t, !!a.press_enter));
    }
    case 'scroll': {
      if ((a.x != null && !Number.isFinite(a.x)) || (a.y != null && !Number.isFinite(a.y)))
        throw new Error('scroll x/y must be numbers (0-999)');
      if (a.direction != null &&
          !['up', 'down', 'left', 'right'].includes(String(a.direction).toLowerCase()))
        throw new Error('direction must be up, down, left or right');
      if (a.amount != null && !(Number.isFinite(a.amount) && a.amount > 0))
        throw new Error('scroll amount must be a positive number');
      const direction = String(a.direction || 'down').toLowerCase();
      return text(await driver.scroll(
        clamp999(a.x ?? 500), clamp999(a.y ?? 500), direction, a.amount));
    }
    case 'hotkey': {
      if (typeof a.keys !== 'string' || !a.keys.trim())
        throw new Error('hotkey needs keys');
      return text(await driver.hotkey(String(a.keys)));
    }
    default:
      throw new Error('unknown tool ' + name);
  }
}

async function handle(msg) {
  const { id, method, params } = msg;
  const reply = (result) => ({ jsonrpc: '2.0', id, result });
  const fail = (code, message) => ({ jsonrpc: '2.0', id, error: { code, message } });
  switch (method) {
    case 'initialize': {
      // Negotiate, don't echo: an unknown future version echoed back
      // claims support we do not have.
      const known = ['2025-06-18', '2025-03-26', '2024-11-05'];
      return reply({
        protocolVersion: known.includes(params?.protocolVersion)
          ? params.protocolVersion : '2024-11-05',
        capabilities: { tools: {} },
        serverInfo: { name: 'skyglide', version: '1.0.0' },
      }); }
    case 'notifications/initialized':
    case 'notifications/cancelled':
      return null; // notifications get no reply
    case 'ping':
      return reply({});
    case 'tools/list':
      return reply({ tools: TOOLS });
    case 'tools/call': {
      try {
        return reply(await callTool(params?.name, params?.arguments));
      } catch (e) {
        // Tool errors go back as isError content so the model can retry
        // a different way instead of the whole session dying.
        return reply({ content: [{ type: 'text', text: 'error: ' + e.message }], isError: true });
      }
    }
    default:
      return id == null ? null : fail(-32601, 'method not found: ' + method);
  }
}

if (require.main === module) {
  const rl = readline.createInterface({ input: process.stdin });
  let queue = Promise.resolve();
  const cancelled = new Set(); // ids cancelled while queued behind a slow call
  rl.on('line', (line) => {
    if (!line.trim()) return;
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    if (!msg || typeof msg !== 'object') return;
    if (msg.method === 'notifications/cancelled') {
      // A queued click the client cancelled must never land.
      if (msg.params?.requestId != null) {
        cancelled.add(msg.params.requestId);
        if (cancelled.size > 200) cancelled.clear();
      }
      return;
    }
    // ping/initialize/tools-list must not queue behind a 15s screenshot:
    // clients time the whole session out waiting for a pong.
    if (msg.method !== 'tools/call') {
      handle(msg).then((out) => {
        if (out) process.stdout.write(JSON.stringify(out) + '\n');
      }).catch(() => {});
      return;
    }
    queue = queue.then(async () => {
      if (cancelled.delete(msg.id)) return;
      const out = await handle(msg);
      if (out) process.stdout.write(JSON.stringify(out) + '\n');
    }).catch(() => {});
  });
}

module.exports = { handle, callTool, TOOLS };
