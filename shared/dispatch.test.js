// Dispatch parity: every tool Gemini is told about must have a handler on
// that platform, and Win/Linux/Mac must offer the same tools (modulo the
// known platform-only ones). A decl with no handler is a voice reply with
// nothing opening — exactly the Windows failure this guards.
// Run: node --test shared/dispatch.test.js
const { test } = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');

// TOOLS entries are ['name','description',[...]]; descriptions contain
// brackets, so track depth and take each top-level entry's first string.
function panelTools(p) {
  const s = read(p);
  const body = s.slice(s.indexOf('const TOOLS='), s.indexOf('const OPTIONAL'));
  const names = [];
  let depth = 0;
  for (let i = body.indexOf('['); i < body.length; i++) {
    const c = body[i];
    if (c === "'") {
      let j = i + 1, str = '';
      while (j < body.length && body[j] !== "'") { if (body[j] === '\\') j++; str += body[j++]; }
      if (depth === 2 && /^[a-z_]+$/.test(str) &&
          /^\s*,\s*'/.test(body.slice(j + 1))) names.push(str);
      i = j;
    } else if (c === '[') depth++;
    else if (c === ']' && --depth === 0) break;
  }
  return names;
}

function jsHandlers(p) {
  const s = read(p);
  const set = new Set();
  for (const m of s.matchAll(/case '([a-z_]+)'/g)) set.add(m[1]);
  for (const m of s.matchAll(/name === '([a-z_]+)'/g)) set.add(m[1]);
  return set;
}

const winDecl = panelTools('windows/panel.html');
const linDecl = panelTools('linux/panel.html');
const macSrc = read('Sources/Skyglide/Toolbox.swift');
const macDecl = [...macSrc.matchAll(/tool\("([a-z_]+)"/g)].map((m) => m[1]);
const macHandlers = new Set(
  [...macSrc.matchAll(/case "([a-z_]+)"/g)].map((m) => m[1]));

test('panels declare a sane tool set', () => {
  assert.ok(winDecl.length >= 50, 'windows decls: ' + winDecl.length);
  assert.strictEqual(new Set(winDecl).size, winDecl.length, 'no dup decls');
  assert.deepStrictEqual(linDecl, winDecl, 'linux decls mirror windows');
});

test('every declared tool has a handler (end_call lives in the panel)', () => {
  for (const [decl, handlers, panel] of [
    [winDecl, jsHandlers('windows/main.js'), 'windows/panel.html'],
    [linDecl, jsHandlers('linux/main.js'), 'linux/panel.html'],
  ]) {
    const missing = decl.filter((n) => !handlers.has(n));
    assert.deepStrictEqual(missing, ['end_call']);
    assert.ok(read(panel).includes("call.name==='end_call'"),
      panel + ' handles end_call itself');
    // The panel must dispatch toolCalls to the main-process tool handler.
    assert.ok(read(panel).includes('if(m.toolCall)runBatch(m.toolCall.functionCalls)'));
    assert.ok(read(panel).includes("ipcRenderer.invoke('tool',name,args)"));
  }
  assert.deepStrictEqual(macDecl.filter((n) => !macHandlers.has(n)), []);
});

test('mac and windows offer the same tools modulo platform-only ones', () => {
  assert.deepStrictEqual(macDecl.filter((n) => !winDecl.includes(n)),
    ['click_mark', 'apple_script']);
  assert.deepStrictEqual(winDecl.filter((n) => !macDecl.includes(n)),
    ['end_call']);
});

test('windows open_app falls back to Start-menu apps', () => {
  // Store apps are not Start-Process-able by name; Mac opens by name.
  assert.ok(read('windows/main.js').includes('Get-StartApps'));
});
