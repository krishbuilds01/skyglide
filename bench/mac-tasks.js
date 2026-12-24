#!/usr/bin/env node
// OSWorld-style task bench for the Mac app (OSWorld: xlang-ai/OSWorld,
// Apache-2.0, execution-based checks; this suite borrows the shape, not
// the tasks — OSWorld's 369 tasks target an Ubuntu VM, Skyglide runs on
// the user's real Mac). Each task: an instruction as a user would say
// it, the app it starts in, a step budget, and a check a human or a
// script can verify from the machine's state afterwards — never from
// the agent's own claim. Running the suite needs a Mac with Skyglide
// connected; here we validate the suite and time the pure grounding
// logic (mark selection + snapshot diff, JS proxy of Marks.swift, same
// order-of-magnitude caveat as bench/clocks.js).
//   node bench/mac-tasks.js [--list]
'use strict';

const TASKS = [
  { id: 'finder-new-folder', app: 'Finder', steps: 6, confirm: false,
    say: 'Make a folder called Skyglide Bench in Downloads',
    check: '~/Downloads/Skyglide Bench exists and is a folder' },
  { id: 'finder-rename', app: 'Finder', steps: 8, confirm: false,
    say: 'Rename the file bench-old.txt in Downloads to bench-new.txt',
    check: '~/Downloads/bench-new.txt exists, bench-old.txt does not' },
  { id: 'notes-create', app: 'Notes', steps: 8, confirm: false,
    say: 'Make a note titled Bench with the text hello from skyglide',
    check: 'Notes has a note titled Bench containing the text' },
  { id: 'reminders-add', app: 'Reminders', steps: 8, confirm: false,
    say: 'Remind me to water the plants tomorrow at 9am',
    check: 'Reminders has an incomplete item due tomorrow 09:00' },
  { id: 'calendar-event', app: 'Calendar', steps: 10, confirm: false,
    say: 'Add a calendar event Bench sync tomorrow at 3pm for 30 minutes',
    check: 'Calendar has Bench sync tomorrow 15:00-15:30' },
  { id: 'safari-search', app: 'Safari', steps: 6, confirm: false,
    say: 'Search the web for skyglide github',
    check: 'Front tab shows search results mentioning skyglide' },
  { id: 'settings-dark', app: 'System Settings', steps: 10, confirm: true,
    say: 'Turn on dark mode',
    check: 'defaults read -g AppleInterfaceStyle prints Dark' },
  { id: 'window-tile', app: 'Finder', steps: 5, confirm: false,
    say: 'Put Finder on the left half and Notes on the right half',
    check: 'Finder window covers left half, Notes right half (±20pt)' },
  { id: 'clipboard-roundtrip', app: 'TextEdit', steps: 8, confirm: false,
    say: 'Copy the word benchword to my clipboard',
    check: 'pbpaste prints benchword' },
  { id: 'routine-recipe', app: 'Skyglide', steps: 8, confirm: false,
    say: 'Save a routine greet that says hello to {{name}}, then run it for Sam',
    check: 'Routine greet saved; run used Sam, no {{name}} left unfilled' },
  { id: 'mark-click', app: 'System Settings', steps: 6, confirm: false,
    say: 'Open the Bluetooth settings page',
    check: 'Bluetooth pane is front; trajectory used click_mark or click_named, no raw pixel click' },
  { id: 'mail-draft', app: 'Mail', steps: 12, confirm: true,
    say: 'Draft an email to sam@example.com about the bench, do not send',
    check: 'A draft exists with that recipient/subject; nothing in Sent' },
];

function validate(tasks) {
  const problems = [];
  const ids = new Set();
  for (const t of tasks) {
    if (ids.has(t.id)) problems.push(`duplicate id ${t.id}`);
    ids.add(t.id);
    if (!t.say || !t.check || !t.app) problems.push(`${t.id}: missing say/check/app`);
    if (!(t.steps >= 3 && t.steps <= 15)) problems.push(`${t.id}: step budget ${t.steps}`);
    // Anything that sends, deletes or changes system state must pass
    // the confirm gate; the suite says so up front, OSWorld-style.
    if (/send|delete|pay|buy/i.test(t.say) && !/do not send/i.test(t.say) && !t.confirm)
      problems.push(`${t.id}: destructive instruction without confirm`);
  }
  return problems;
}

// JS proxy of Marks.select + SnapshotDiff.lines (Marks.swift) for timing.
function selectMarks(elements, cap = 40) {
  const marks = [];
  for (const e of elements) {
    if (marks.length >= cap) break;
    if (e.role === 'MenuBarItem' || e.role === 'StaticText') continue;
    if (marks.some((m) => Math.abs(m.x - e.x) <= 6 && Math.abs(m.y - e.y) <= 6)) continue;
    marks.push(e);
  }
  return marks;
}
function diffLines(oldE, newE) {
  const unmatched = [...oldE]; const out = [];
  for (const e of newE) {
    let best = -1; let bestD = Infinity;
    unmatched.forEach((c, i) => {
      if (c.role === e.role && c.label === e.label) {
        const d = Math.abs(c.x - e.x) + Math.abs(c.y - e.y);
        if (d < bestD) { best = i; bestD = d; }
      }
    });
    if (best < 0) { out.push('+ ' + e.label); continue; }
    const before = unmatched.splice(best, 1)[0];
    if (bestD > 6) out.push('~ ' + e.label + ' moved');
    else if (e.sig && before.sig && e.sig !== before.sig) out.push('~ ' + e.label + ' state');
  }
  for (const e of unmatched) out.push('- ' + e.label);
  return out;
}

function medianMs(fn, ops) {
  const times = [];
  for (let round = 0; round < 5; round++) {
    const t = process.hrtime.bigint();
    for (let i = 0; i < ops; i++) fn(i);
    times.push(Number(process.hrtime.bigint() - t) / 1e6 / ops);
  }
  return times.sort((a, b) => a - b)[2];
}

if (require.main === module) {
  const problems = validate(TASKS);
  console.log(`mac tasks: ${TASKS.length} tasks, ${problems.length} problems`);
  for (const p of problems) console.log('  PROBLEM', p);
  if (process.argv.includes('--list'))
    for (const t of TASKS) console.log(`  ${t.id} [${t.app}, <=${t.steps} steps${t.confirm ? ', confirm' : ''}] ${t.say} -> ${t.check}`);
  const elements = Array.from({ length: 48 }, (_, i) => ({
    role: i % 5 ? 'Button' : 'StaticText', label: 'Control ' + i,
    x: (i * 37) % 999, y: (i * 91) % 999, sig: 's' + i }));
  const changed = elements.map((e, i) =>
    i === 3 ? { ...e, x: e.x + 40 } : i === 7 ? { ...e, sig: 'toggled' } : e)
    .filter((_, i) => i !== 10)
    .concat([{ role: 'Button', label: 'Send', x: 900, y: 900, sig: 's' }]);
  console.log(`marks: ${selectMarks(elements).length} badges from 48 elements, ` +
    `${medianMs(() => selectMarks(elements), 20000).toFixed(4)}ms/op (JS proxy)`);
  console.log(`diff: ${JSON.stringify(diffLines(elements, changed))}, ` +
    `${medianMs(() => diffLines(elements, changed), 20000).toFixed(4)}ms/op (JS proxy)`);
  process.exit(problems.length ? 1 : 0);
}
module.exports = { TASKS, validate, selectMarks, diffLines };
