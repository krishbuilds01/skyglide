// Cont12 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Schedules.parse table literals per parse vs hoisted statics.
// 2) SnapshotDiff builds every line then caps at 12 vs count past cap.
// (Role+label grouping measured 0.5x at n=48 in JS — not shipped.)
// 3) Endpoint.score clean(whole transcript) vs clean(tail).
// 4) SmartTurn NSNumber-per-sample vs raw float pointer fill (proxy).
// 5) Files.find folding() per name vs ASCII lowercase fast path (proxy).
const assert = require('assert');
function bench(fn, rounds) {
  const t0 = process.hrtime.bigint();
  for (let r = 0; r < rounds; r++) fn();
  return Number(process.hrtime.bigint() - t0) / 1e6 / rounds;
}
function row(name, oldFn, newFn, rounds) {
  const o = bench(oldFn, rounds), n = bench(newFn, rounds);
  console.log(`${name} [JS mirror]: ${o.toFixed(4)}ms vs ${n.toFixed(4)}ms (${(o / n).toFixed(1)}x)`);
}

// 1) parse tables: dayNames/dayMap/months/nthMap/units built per parse
const oldTables = () => {
  const dayNames = ['sun','sunday','mon','monday','tue','tues','tuesday','wed','wednesday','thu','thur','thurs','thursday','fri','friday','sat','saturday'];
  const dayMap = {sun:1,sunday:1,mon:2,monday:2,tue:3,tues:3,tuesday:3,wed:4,wednesday:4,thu:5,thur:5,thurs:5,thursday:5,fri:6,friday:6,sat:7,saturday:7};
  const months = {jan:1,january:1,feb:2,february:2,mar:3,march:3,apr:4,april:4,may:5,jun:6,june:6,jul:7,july:7,aug:8,august:8,sep:9,sept:9,september:9,oct:10,october:10,nov:11,november:11,dec:12,december:12};
  const nth = {first:1,'1st':1,second:2,'2nd':2,third:3,'3rd':3,fourth:4,'4th':4,fifth:5,'5th':5,last:-1};
  const units = [['months',2592000],['month',2592000],['fortnights',1209600],['fortnight',1209600],['seconds',1],['second',1],['secs',1],['sec',1],['minutes',60],['minute',60],['mins',60],['min',60],['hours',3600],['hour',3600],['hrs',3600],['hr',3600],['days',86400],['day',86400],['weeks',604800],['week',604800],['s',1],['m',60],['h',3600],['d',86400],['w',604800]];
  return dayNames.includes('monday') && dayMap.monday + months.dec + nth.last + units.length;
};
const DAYNAMES = new Set(['sun','sunday','mon','monday','tue','tues','tuesday','wed','wednesday','thu','thur','thurs','thursday','fri','friday','sat','saturday']);
const DAYMAP = {sun:1,sunday:1,mon:2,monday:2,tue:3,tues:3,tuesday:3,wed:4,wednesday:4,thu:5,thur:5,thurs:5,thursday:5,fri:6,friday:6,sat:7,saturday:7};
const MONTHS = {jan:1,january:1,feb:2,february:2,mar:3,march:3,apr:4,april:4,may:5,jun:6,june:6,jul:7,july:7,aug:8,august:8,sep:9,sept:9,september:9,oct:10,october:10,nov:11,november:11,dec:12,december:12};
const NTH = {first:1,'1st':1,second:2,'2nd':2,third:3,'3rd':3,fourth:4,'4th':4,fifth:5,'5th':5,last:-1};
const UNITS = [['months',2592000],['month',2592000],['fortnights',1209600],['fortnight',1209600],['seconds',1],['second',1],['secs',1],['sec',1],['minutes',60],['minute',60],['mins',60],['min',60],['hours',3600],['hour',3600],['hrs',3600],['hr',3600],['days',86400],['day',86400],['weeks',604800],['week',604800],['s',1],['m',60],['h',3600],['d',86400],['w',604800]];
const newTables = () => DAYNAMES.has('monday') && DAYMAP.monday + MONTHS.dec + NTH.last + UNITS.length;
assert.strictEqual(oldTables(), newTables());
row('schedule parse tables', oldTables, newTables, 20000);

// 2) SnapshotDiff: 48 elements, labels mostly unique
const els = Array.from({length: 48}, (_, i) => ({role: 'Button', label: 'Item ' + i, x: i * 20, y: 100, sig: 'a'}));
const els2 = els.map((e, i) => ({...e, label: 'New ' + i})); // full churn: 96 lines, cap 12
function oldDiff(oldE, newE) {
  const unmatched = [...oldE]; const out = [];
  for (const entry of newE) {
    let best = -1, bestD = Infinity;
    unmatched.forEach((c, idx) => {
      if (c.role === entry.role && c.label === entry.label) {
        const d = Math.abs(c.x - entry.x) + Math.abs(c.y - entry.y);
        if (d < bestD) { best = idx; bestD = d; }
      }
    });
    if (best < 0) { out.push('+ ' + entry.label); continue; }
    const before = unmatched.splice(best, 1)[0];
    if (bestD > 6) out.push('~ ' + entry.label + ' moved');
    else if (entry.sig !== before.sig) out.push('~ ' + entry.label + ' state');
  }
  for (const e of unmatched) out.push('- ' + e.label);
  return out;
}
function newDiff(oldE, newE) {
  const unmatched = [...oldE]; const out = []; let total = 0;
  const emit = line => { total++; if (out.length < 12) out.push(line); };
  for (const entry of newE) {
    let best = -1, bestD = Infinity;
    unmatched.forEach((c, idx) => {
      if (c.role === entry.role && c.label === entry.label) {
        const d = Math.abs(c.x - entry.x) + Math.abs(c.y - entry.y);
        if (d < bestD) { best = idx; bestD = d; }
      }
    });
    if (best < 0) { emit('+ ' + entry.label); continue; }
    const before = unmatched.splice(best, 1)[0];
    if (bestD > 6) emit('~ ' + entry.label + ' moved');
    else if (entry.sig !== before.sig) emit('~ ' + entry.label + ' state');
  }
  for (const e of unmatched) emit('- ' + e.label);
  if (total > 12) out.push('…and ' + (total - 12) + ' more changes');
  return out;
}
const capped = oldDiff(els, els2); assert.deepStrictEqual([...capped.slice(0,12), '…and ' + (capped.length-12) + ' more changes'], newDiff(els, els2));
row('snapshot diff 48', () => oldDiff(els, els2), () => newDiff(els, els2), 5000);

// 3) Endpoint: clean whole 600-char partial vs last-64 tail
const partial = 'open chrome and search for the best lofi beats playlist '.repeat(10) + 'scroll down now';
const clean = s => s.toLowerCase().replace(/[.!?,;:]+$/, '').split(/\s+/).join(' ');
const oldScore = () => { const c = clean(partial); return c.slice(c.lastIndexOf(' ') + 1); };
const newScore = () => { const c = clean(partial.slice(-64)); return c.slice(c.lastIndexOf(' ') + 1); };
assert.strictEqual(oldScore(), newScore());
row('endpoint tail clean', oldScore, newScore, 20000);

// 4) SmartTurn fill: boxed object per sample vs Float32Array writes
const pcm = new Int16Array(128000).map((_, i) => Math.sin(i * 0.01) * 16000);
const oldFill = () => { const a = new Array(128000); for (let i = 0; i < pcm.length; i++) a[i] = {value: pcm[i] / 32768}; return a[5].value; };
const buf = new Float32Array(128000);
const newFill = () => { for (let i = 0; i < pcm.length; i++) buf[i] = pcm[i] / 32768; return buf[5]; };
assert.ok(Math.abs(oldFill() - newFill()) < 1e-6);
row('smartturn fill 128k', oldFill, newFill, 50);

// 5) find fold: normalize+strip marks per name vs ASCII check + lowercase
const names = Array.from({length: 2000}, (_, i) => 'Report-' + i + '.pdf');
const oldFold = () => names.map(n => n.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()).join().length;
const newFold = () => names.map(n => /^[\x00-\x7f]*$/.test(n) ? n.toLowerCase()
  : n.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()).join().length;
assert.strictEqual(oldFold(), newFold());
row('find fold 2000 names', oldFold, newFold, 200);
console.log('cont12 bench ok');
