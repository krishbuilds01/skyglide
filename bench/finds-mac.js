// Best-finds Mac batch bench. Pure-logic JS mirrors of Finds.swift
// (endpoint heuristic, tiers, observation chunking, CDP diff,
// transition cache) measured here; AX/CDP/model numbers stay labelled
// estimates in bench/clocks.js — no Mac in this VM.
//   node bench/finds-mac.js
function median(fn, ops) {
  const times = [];
  for (let round = 0; round < 5; round++) {
    const t = process.hrtime.bigint();
    for (let i = 0; i < ops; i++) fn(i);
    times.push(Number(process.hrtime.bigint() - t) / 1e6 / ops);
  }
  times.sort((a, b) => a - b);
  return times[2];
}

const DANGLING = new Set('and then or but to the a an for with on in at of my me um uh like so because if when after before'.split(' '));
const ENDINGS = new Set('now please thanks ok okay done it that this there up down back again'.split(' '));
function endpointScore(text) {
  const trimmed = text.trim();
  if (!trimmed) return 0;
  if ('.!?'.includes(trimmed.at(-1))) return 0.95;
  const words = trimmed.toLowerCase().replace(/[^a-z0-9 ]/g, '').split(/\s+/);
  const last = words.at(-1);
  if (DANGLING.has(last)) return 0.1;
  if (words.length <= 2) return 0.55;
  if (ENDINGS.has(last)) return 0.85;
  return 0.7;
}
const tail = (s) => (s >= 0.8 ? 0.45 : s < 0.3 ? 1.4 : 0.8);
const phrases = ['open chrome and', 'scroll down now', 'search for lofi beats',
  'open youtube.', 'click the save button please', 'send it to'];
const endpointMs = median((i) => tail(endpointScore(phrases[i % phrases.length])), 50000);
const tails = phrases.map((p) => `${p} -> ${tail(endpointScore(p))}s`).join('; ');

const DANGEROUS = new Set(['send', 'pay', 'buy', 'checkout', 'place order', 'submit', 'post', 'delete', 'transfer']);
const tier = (name, label) =>
  (name === 'click_named' || name === 'browser_click') && DANGEROUS.has(label) ? 'confirm' : 'reversible';
const tierMs = median((i) => tier('click_named', ['send', 'settings', 'save'][i % 3]), 50000);

// Observation chunking: 48 element lines, clickable first, 2600-char budget.
const lines = [];
for (let i = 0; i < 30; i++) lines.push(`StaticText "some long filler caption number ${i} with extra words to fill the budget here" @${100 + i},200`);
for (let i = 0; i < 18; i++) lines.push(`Button "Action ${i}" @${300 + i},400`);
function chunk(ls, budget = 2600) {
  const rank = (l) => (l.startsWith('StaticText') ? 2 : l.startsWith('MenuBarItem') ? 1 : 0);
  const ordered = ls.map((l, i) => [rank(l), i, l]).sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const kept = []; let used = 0;
  for (const [, , l] of ordered) {
    if (used + l.length > budget && kept.length) continue;
    kept.push(l); used += l.length + 1;
  }
  return { kept, omitted: ls.length - kept.length };
}
const chunked = chunk(lines);
const chunkMs = median(() => chunk(lines), 20000);
const fullChars = lines.join('\n').length;
const keptChars = chunked.kept.join('\n').length;

// CDP diff: 60 labels, 3 changed.
const oldLabels = Array.from({ length: 60 }, (_, i) => `Label ${i}`);
const newLabels = [...oldLabels.slice(0, 58), 'Send', 'Mute'];
function cdpDiff(oldL, newL) {
  const o = new Set(oldL), n = new Set(newL);
  return [...newL.filter((x) => !o.has(x)).map((x) => `+ ${x}`),
          ...oldL.filter((x) => !n.has(x)).map((x) => `- ${x}`)];
}
const diff = cdpDiff(oldLabels, newLabels);
const diffMs = median(() => cdpDiff(oldLabels, newLabels), 20000);

// Transition cache predict.
const counts = new Map();
for (let i = 0; i < 200; i++) {
  const from = `App${i % 20}|Win${i % 7}`, to = `App${i % 20}|Next`;
  if (!counts.has(from)) counts.set(from, new Map());
  counts.get(from).set(to, (counts.get(from).get(to) || 0) + 1);
}
const predictMs = median((i) => {
  const seen = counts.get(`App${i % 20}|Win${i % 7}`);
  return seen && [...seen].sort((a, b) => b[1] - a[1])[0];
}, 50000);

const rows = [
  ['endpoint heuristic', `${endpointMs.toFixed(4)}ms/op measured JS mirror; tails ${tails} (was flat 1.0s)`, 'measured-proxy'],
  ['smart turn v3.2', 'BSD-2-Clause, 8M params, int8 ~8.7-11MB / CoreML ~16.8MB vs ~2.7MB DMG: NOT bundled, optional user-dropped .mlmodelc, heuristic authority', 'licence+size'],
  ['tier classify', `${tierMs.toFixed(4)}ms/op measured JS mirror; confirm enforced in Toolbox.run, never = shell/erase/shutdown/keychain`, 'measured-proxy'],
  ['observation chunk', `${chunkMs.toFixed(4)}ms/op; ${fullChars} -> ${keptChars} chars (${Math.round(100 * (1 - keptChars / fullChars))}% less), ${chunked.omitted} omitted stated, cache keeps all`, 'measured-proxy'],
  ['cdp label diff', `${diffMs.toFixed(4)}ms/op; 60 labels -> ${diff.length} diff lines (${diff.join(' | ')}), ${oldLabels.join(' | ').length} -> ${diff.join(' | ').length} chars`, 'measured-proxy'],
  ['transition predict', `${predictMs.toFixed(4)}ms/op measured JS mirror; needs 2 sightings, cap 64 states`, 'measured-proxy'],
  ['ax batched+manual', 'already shipped earlier phase; this batch adds AXEnhancedUserInterface + per-app 80ms timeout (Chromium/Electron tree)', 'code'],
  ['six clocks', 'os_signpost speech/partial/action/settle/observe/model, subsystem com.krishbuilds01.skyglide category clocks; zero cost unrecorded', 'code'],
];
console.log('skyglide finds-mac — ' + new Date().toISOString());
for (const [name, value, kind] of rows) console.log(`${name.padEnd(22)} [${kind}] ${value}`);
