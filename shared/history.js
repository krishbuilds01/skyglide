// Task history + undo, shared by Linux/Windows (Mac mirrors this in Swift).
// Every tool call is logged with a plain summary. Where an action can be
// honestly reversed, the entry carries an undo descriptor the platform
// executor performs: restore clipboard, restore/delete a routine, delete
// typed text, put back text a clear_first type replaced, move a file back,
// un-trash. Clicks/scrolls/opens have no undo — we say so, never fake it.
// Summaries never contain typed/clipboard text (lengths only); the file is
// written 0600 because restore descriptors hold the text they must put back.
const fs = require('fs');
const path = require('path');

const CAP = 100;

// What to do to reverse this call, or null. `before` is captured by the
// caller before running the tool: {clipboard, routineSteps, fieldText}.
function inverseFor(name, a, before) {
  a = a || {}; before = before || {};
  switch (name) {
    case 'set_clipboard':
      return before.clipboard == null ? null : { kind: 'clipboard', text: before.clipboard };
    case 'save_routine':
      return a.name ? { kind: 'routine', name: String(a.name).replace(/\s+/g, ' ').trim().slice(0, 80).toLowerCase(),
        steps: before.routineSteps ?? null } : null;
    case 'type': {
      if (a.clear_first)
        return before.fieldText == null ? null : { kind: 'restore_text', text: before.fieldText };
      // Backspace deletes graphemes, not UTF-16 units: "👨‍👩‍👧" is 8 units
      // but 1 backspace. Counting units deleted text before the typing.
      const text = String(a.text ?? '');
      // No +1 for press_enter: in a textarea Enter inserts a newline
      // (undo leaves it, harmless), in a single-line field it submits
      // and the extra backspace deleted a pre-existing character.
      const count = (typeof Intl !== 'undefined' && Intl.Segmenter
        ? [...new Intl.Segmenter().segment(text)].length
        : [...text].length);
      return { kind: 'backspace', window: before.window || null, count };
    }
    case 'move_file':
      return before.movedTo ? { kind: 'move_back', from: before.movedTo, to: String(a.from || '') } : null;
    case 'trash_file':
      return before.trashedTo ? { kind: 'move_back', from: before.trashedTo, to: String(a.path || '') } : null;
    case 'make_folder':
      return a.path ? { kind: 'remove_empty_folder', path: String(a.path) } : null;
    default:
      return null;
  }
}

// Human line for the history list. No text contents, ever.
function summarize(name, a) {
  a = a || {};
  // One line, capped: a label/path with newlines forged extra history
  // rows ("Save\nerror: fake") in the list the model reads back.
  const clean = (v) => String(v ?? '').replace(/\s+/g, ' ').slice(0, 80);
  const at = Number.isFinite(a.x) && Number.isFinite(a.y)
    ? ` at ${Math.round(a.x)},${Math.round(a.y)}` : '';
  switch (name) {
    case 'type': return `typed ${String(a.text ?? '').length} chars${a.clear_first ? ' (replaced field)' : ''}`;
    case 'set_clipboard': return `copied ${String(a.text ?? '').length} chars to clipboard`;
    case 'save_routine': return `saved routine "${clean(a.name)}"`;
    case 'open_app': return `opened ${clean(a.name)}`;
    case 'navigate': case 'browser_open':
      // No query/credentials in the log: ?token=... is a secret.
      return `opened ${clean(String(a.url || '').replace(/^(https?:\/\/)?[^/@]+@/i, '$1').split(/[?#]/)[0])}`; // fragment token, and user:pass@ with no scheme
    case 'click_named': return `clicked "${clean(a.label)}"`;
    case 'move_file': return `moved ${clean(a.from)} -> ${clean(a.to)}`;
    case 'trash_file': return `trashed ${clean(a.path)}`;
    case 'hotkey': case 'press_key': return `pressed ${clean(a.keys || a.key)}`;
    default: return name.replace(/_/g, ' ') + at;
  }
}

// Read-only / cosmetic tools are not history; logging them buries real work.
const SKIP = new Set(['look_again', 'wait', 'get_clipboard', 'get_routine',
  'list_routines', 'browser_read', 'write', 'highlight', 'clear_annotations',
  'confirm', 'history', 'undo', 'move', 'list_schedules', 'demo',
  'look_region', 'list_displays', 'look_display', 'list_files',
  'find_files', 'read_file', 'save_screenshot']);

function createHistory(file) {
  let entries = [];
  try {
    // Drop corrupt rows: a missing at/summary crashed list() (e.at.slice).
    entries = (JSON.parse(fs.readFileSync(file, 'utf8')).entries || [])
      .filter((e) => e && typeof e.at === 'string' && typeof e.summary === 'string');
  } catch {}
  const save = () => {
    try {
      fs.mkdirSync(path.dirname(file), { recursive: true });
      fs.writeFileSync(file, JSON.stringify({ entries }), { mode: 0o600 });
      try { fs.chmodSync(file, 0o600); } catch {} // mode is create-only
    } catch {}
  };
  return {
    // Log one finished call. Failed calls (error: ...) are not history.
    record(name, a, result, before) {
      // Failed/cancelled steps are not history (and carry no undo).
      const r = String(result ?? '').trim(); // 'cancelled\n' is not history
      if (SKIP.has(name) || r === 'cancelled' ||
          /^(error:|not found|ambiguous|no field|partial:|no fresh|nothing matching|no routine named|cannot read)/i.test(r)) return null;
      const entry = {
        at: new Date().toISOString(),
        tool: name,
        summary: summarize(name, a),
        undo: inverseFor(name, a, before),
      };
      entries.push(entry);
      if (entries.length > CAP) entries = entries.slice(-CAP);
      save();
      return entry;
    },
    list(n) {
      const count = Math.min(100, Math.max(1, Math.round(Number(n)) || 20));
      const rows = entries.slice(-count).reverse();
      if (!rows.length) return 'No actions yet this session';
      // Local time: at is ISO/UTC, slicing it showed IST users a clock
      // 5.5 hours behind the one on their wall.
      const p2 = (n) => String(n).padStart(2, '0');
      return rows.map((e) => {
        const d = new Date(e.at);
        const when = Number.isFinite(d.getTime())
          ? `${p2(d.getHours())}:${p2(d.getMinutes())}:${p2(d.getSeconds())}`
          : e.at.slice(11, 19);
        return `${when} ${e.summary}${e.undo ? ' (undoable)' : ''}`;
      }).join('\n');
    },
    // Undo the most recent undoable action. `exec(descriptor)` performs it
    // and returns a result string; on error the entry stays for a retry.
    async undoLast(exec) {
      for (let i = entries.length - 1; i >= 0; i--) {
        if (!entries[i].undo) continue;
        const entry = entries[i];
        let result;
        try { result = await exec(entry.undo); }
        catch (e) { return 'error: undo failed (' + (e.message || e) + ')'; }
        // An empty/undefined result is not a performed undo: removing
        // the entry claimed success for an action that never ran.
        if (!result || String(result).startsWith('error:'))
          return result || 'error: undo did not run';
        entries.splice(i, 1);
        save();
        return `undid: ${entry.summary}`;
      }
      return entries.length
        ? 'Nothing undoable — the last actions (clicks, opens) cannot be reversed'
        : 'Nothing to undo yet';
    },
    get entries() { return entries; },
  };
}

module.exports = { createHistory, inverseFor, summarize };
