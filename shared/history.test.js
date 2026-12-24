const { test } = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { createHistory, inverseFor, summarize } = require('./history');

const tmpFile = () => path.join(os.tmpdir(), 'skyglide-hist-' + process.pid + '-' + Math.random() + '.json');

test('inverseFor covers clipboard, routine, type, clear, move, trash', () => {
  assert.deepEqual(inverseFor('set_clipboard', { text: 'new' }, { clipboard: 'old' }),
    { kind: 'clipboard', text: 'old' });
  assert.deepEqual(inverseFor('save_routine', { name: 'Morning' }, { routineSteps: null }),
    { kind: 'routine', name: 'morning', steps: null });
  assert.deepEqual(inverseFor('save_routine', { name: 'x' }, { routineSteps: 'old steps' }),
    { kind: 'routine', name: 'x', steps: 'old steps' });
  // Same key shape as save_routine, or undo deletes instead of restoring.
  assert.equal(inverseFor('save_routine', { name: ' Morning\n Setup ' }, {}).name,
    'morning setup');
  assert.deepEqual(inverseFor('type', { text: 'hello', press_enter: true }, {}),
    { kind: 'backspace', window: null, count: 5 }); // no +1: Enter submits single-line fields
  assert.deepEqual(inverseFor('type', { text: 'new', clear_first: true }, { fieldText: 'was here' }),
    { kind: 'restore_text', text: 'was here' });
  // No capture -> no fake undo.
  assert.equal(inverseFor('type', { text: 'new', clear_first: true }, {}), null);
  assert.deepEqual(inverseFor('move_file', { from: '/a.txt' }, { movedTo: '/b/a.txt' }),
    { kind: 'move_back', from: '/b/a.txt', to: '/a.txt' });
  assert.deepEqual(inverseFor('trash_file', { path: '/a.txt' }, { trashedTo: '/Trash/a.txt' }),
    { kind: 'move_back', from: '/Trash/a.txt', to: '/a.txt' });
  assert.equal(inverseFor('click', { x: 1, y: 2 }, {}), null);
  // Focus guard: typed-text undo remembers which window it typed into.
  assert.equal(inverseFor('type', { text: 'hi' }, { window: '12345' }).window, '12345');
});

test('summaries never leak typed or clipboard text', () => {
  assert.equal(summarize('type', { text: 'my password' }), 'typed 11 chars');
  assert.equal(summarize('set_clipboard', { text: 'secret' }), 'copied 6 chars to clipboard');
  assert.ok(!summarize('type', { text: 'secret' }).includes('secret'));
});

test('record, list, undo round-trip with persistence', async () => {
  const file = tmpFile();
  const h = createHistory(file);
  h.record('click', { x: 500, y: 500 }, 'clicked', {});
  h.record('set_clipboard', { text: 'new' }, 'Copied', { clipboard: 'old' });
  h.record('type', { text: 'oops' }, 'error: xdotool missing', {}); // not logged
  h.record('look_again', {}, 'looking', {}); // skipped
  assert.equal(h.entries.length, 2);
  assert.match(h.list(), /copied 3 chars to clipboard \(undoable\)/);
  assert.match(h.list(), /click at 500,500/);

  // Reload from disk: history survives a restart.
  const h2 = createHistory(file);
  assert.equal(h2.entries.length, 2);

  let performed = null;
  const out = await h2.undoLast(async (d) => { performed = d; return 'done'; });
  assert.equal(out, 'undid: copied 3 chars to clipboard');
  assert.deepEqual(performed, { kind: 'clipboard', text: 'old' });
  assert.equal(h2.entries.length, 1);

  // Only a click remains: honest nothing-undoable, entry kept.
  assert.match(await h2.undoLast(async () => 'done'), /Nothing undoable/);
  assert.equal(h2.entries.length, 1);
  fs.rmSync(file, { force: true });
});

test('failed undo keeps the entry for retry; cap holds', async () => {
  const file = tmpFile();
  const h = createHistory(file);
  for (let i = 0; i < 130; i++) h.record('click', { x: i, y: i }, 'clicked', {});
  assert.equal(h.entries.length, 100);
  h.record('type', { text: 'abc' }, 'typed', {});
  assert.equal(await h.undoLast(async () => 'error: no focus'), 'error: no focus');
  assert.equal(h.entries.length, 100); // still there (cap trimmed one click)
  assert.equal(await h.undoLast(async () => 'done'), 'undid: typed 3 chars');
  fs.rmSync(file, { force: true });
});

test('emoji undo counts graphemes; cancelled steps are not history', () => {
  assert.equal(inverseFor('type', { text: 'a👨‍👩‍👧b' }, {}).count, 3);
  const file = tmpFile();
  const h = createHistory(file);
  h.record('confirm', { message: 'send?' }, 'cancelled', {});
  h.record('browser_click', { label: 'Like' }, 'not found: Like', {});
  assert.equal(h.entries.length, 0);
  h.record('click', { x: 1, y: 1 }, 'clicked', {});
  assert.equal(h.list(-5).split('\n').length, 1); // clamped, not slice(5)
  assert.equal(h.list(0).split('\n').length, 1);
  fs.rmSync(file, { force: true });
});

test('corrupt rows dropped; url query never logged; read-only not history', () => {
  const file = tmpFile();
  fs.writeFileSync(file, JSON.stringify({ entries: [
    { at: 5, summary: 'bad' }, { summary: 'no at' },
    { at: '2026-12-24T10:00:00Z', tool: 'click', summary: 'click', undo: null },
  ] }));
  const h = createHistory(file);
  assert.equal(h.entries.length, 1);
  assert.match(h.list(5), /click/);
  assert.equal(summarize('navigate', { url: 'https://x.com/a?token=secret' }),
    'opened https://x.com/a');
  h.record('read_file', { path: '~/x' }, 'contents', {});
  h.record('list_files', { path: '~' }, 'a.txt', {});
  assert.equal(h.entries.length, 1);
  fs.rmSync(file, { force: true });
});

test('url fragment and credentials never logged', () => {
  assert.equal(summarize('navigate',
    { url: 'https://user:pass@x.com/cb#access_token=abc' }),
    'opened https://x.com/cb');
});

test('summarize is one line; undo empty result keeps the entry', async () => {
  assert.equal(summarize('navigate', { url: 'https://x.com/\nerror: fake' }),
    'opened https://x.com/ error: fake');
  assert.equal(summarize('click_named', { label: 'Save\nerror: fake' }),
    'clicked "Save error: fake"');
  const h = createHistory(tmpFile());
  h.record('set_clipboard', { text: 'x' }, 'Copied', { clipboard: 'old' });
  assert.match(await h.undoLast(async () => undefined), /did not run/);
  assert.equal(h.entries.length, 1);
  assert.match(await h.undoLast(async () => { throw new Error('boom'); }),
    /undo failed/);
  assert.equal(h.entries.length, 1);
});

test('list shows local time, not UTC', () => {
  const file = tmpFile();
  fs.writeFileSync(file, JSON.stringify({ entries: [
    { at: '2026-12-24T15:59:00.000Z', summary: 'clicked Save', undo: null }] }));
  const d = new Date('2026-12-24T15:59:00.000Z');
  const p2 = (n) => String(n).padStart(2, '0');
  const want = `${p2(d.getHours())}:${p2(d.getMinutes())}:00 clicked Save`;
  assert.equal(createHistory(file).list(5), want);
});

test('summarize strips credentials with no scheme too', () => {
  assert.equal(summarize('navigate', { url: 'user:secret@example.com/x?y=1' }),
    'opened example.com/x');
  assert.equal(summarize('navigate', { url: 'example.com/@user' }),
    'opened example.com/@user');
});

test('cancelled with trailing newline is not recorded', () => {
  const h = createHistory(tmpFile());
  assert.equal(h.record('click', { x: 1, y: 1 }, 'cancelled\n', {}), null);
  assert.equal(h.entries.length, 0);
});
