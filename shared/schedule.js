// Scheduled routines, shared by Linux/Windows (Mac mirrors in Swift).
// "every weekday at 9, run my morning routine" — stored on-device, checked
// by a 30 s timer in the app, fired through the same command path as the
// type box. Specs (local time):
//   daily 09:00 | weekdays 09:30 | weekends 10:00 | weekly mon 18:00 | every 2h
//   in 30m | in 2h | in 2d   (one-shot)
// Only routines the user already saved can be scheduled, and the usual
// confirm gate still applies to send/pay/delete steps when they run.
const fs = require('fs');
const path = require('path');

const DAYS = { sun: 0, sunday: 0, mon: 1, monday: 1, tue: 2, tues: 2,
  tuesday: 2, wed: 3, wednesday: 3, thu: 4, thur: 4, thurs: 4, thursday: 4,
  fri: 5, friday: 5, sat: 6, saturday: 6 };

// Parse a spec into {kind, ...} or null. Honest null beats a wrong guess.
function parseSpec(spec) {
  const s = String(spec || '').trim().toLowerCase().replace(/\s+/g, ' ');
  let m;
  if ((m = s.match(/^(?:daily|every day) (\d{1,2}):(\d{1,2})$/)))
    m = [m[0], 'daily', m[1], m[2]];
  else if ((m = s.match(/^weekdays? (\d{1,2}):(\d{1,2})$/)))
    m = [m[0], 'weekdays', m[1], m[2]];
  else if ((m = s.match(/^weekends? (\d{1,2}):(\d{1,2})$/)))
    m = [m[0], 'weekends', m[1], m[2]];
  if (m) {
    const [h, min] = [+m[2], +m[3]];
    if (h > 23 || min > 59) return null;
    return { kind: m[1], h, min };
  }
  if ((m = s.match(/^weekly ([a-z]+) (\d{1,2}):(\d{1,2})$/)) && DAYS[m[1]] != null) {
    const [h, min] = [+m[2], +m[3]];
    if (h > 23 || min > 59) return null;
    return { kind: 'weekly', day: DAYS[m[1]], h, min };
  }
  if ((m = s.match(/^(every|in) (\d{1,4})(m|h|d)$/))) {
    const ms = +m[2] * (m[3] === 'd' ? 86400000 : m[3] === 'h' ? 3600000 : 60000);
    if (ms < 60000 || ms > 7 * 24 * 3600000) return null;
    return { kind: m[1] === 'in' ? 'once' : 'every', ms };
  }
  return null;
}

// Next fire time strictly after `from` (a Date), or null.
function nextRun(spec, from) {
  const p = typeof spec === 'string' ? parseSpec(spec) : spec;
  if (!p) return null;
  if (p.kind === 'once' || p.kind === 'every') return new Date(from.getTime() + p.ms);
  const d = new Date(from);
  d.setHours(p.h, p.min, 0, 0);
  for (let i = 0; i < 8; i++) {
    const okDay = p.kind === 'daily' ? true
      : p.kind === 'weekdays' ? (d.getDay() >= 1 && d.getDay() <= 5)
      : p.kind === 'weekends' ? (d.getDay() === 0 || d.getDay() === 6)
      : d.getDay() === p.day;
    if (okDay && d > from) return d;
    d.setDate(d.getDate() + 1);
  }
  return null;
}

// nextAt is stored ISO/UTC; show local time or "daily 09:00" reads
// back as 03:30 to a user in IST.
function localStamp(iso) {
  const d = new Date(iso), p2 = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())} ${p2(d.getHours())}:${p2(d.getMinutes())}`;
}

function createSchedules(file) {
  let entries = [];
  try {
    // Drop corrupt rows on load: a bad nextAt/spec crashed the 30s timer
    // (nextRun null .toISOString) and fired every check until then.
    // Normalise + dedupe on load: a hand-edited "Morning" row never
    // matched cancel("morning") and duplicates fired twice.
    const seen = new Set();
    entries = (JSON.parse(fs.readFileSync(file, 'utf8')).entries || [])
      .filter((e) => e && typeof e.name === 'string' && parseSpec(e.spec) &&
        Number.isFinite(new Date(e.nextAt).getTime()))
      .map((e) => ({ ...e, name: e.name.replace(/\s+/g, ' ').trim().slice(0, 80).toLowerCase(),
        spec: String(e.spec).trim().toLowerCase() }))
      .filter((e) => e.name && !seen.has(e.name) && seen.add(e.name));
  } catch {}
  const save = () => {
    try {
      fs.mkdirSync(path.dirname(file), { recursive: true });
      fs.writeFileSync(file, JSON.stringify({ entries }), { mode: 0o600 });
      try { fs.chmodSync(file, 0o600); } catch {}
    } catch {}
  };
  return {
    add(name, spec, now) {
      const parsed = parseSpec(spec);
      if (!String(name || '').trim()) return 'error: schedule needs a routine name';
      if (!parsed) return 'error: schedule format is "daily 09:00", "weekdays 09:30", ' +
        '"weekends 10:00", "weekly mon 18:00", "every 2h", "in 30m" or "in 2d"';
      const entry = {
        name: String(name).replace(/\s+/g, ' ').trim().slice(0, 80).toLowerCase(), spec: String(spec).trim().toLowerCase(),
        nextAt: nextRun(parsed, now || new Date()).toISOString(),
      };
      entries = entries.filter((e) => e.name !== entry.name);
      entries.push(entry);
      save();
      return `scheduled "${entry.name}" (${entry.spec}), next run ${localStamp(entry.nextAt)}`;
    },
    cancel(name) {
      const before = entries.length;
      const key = String(name || '').replace(/\s+/g, ' ').trim().slice(0, 80).toLowerCase();
      entries = entries.filter((e) => e.name !== key);
      if (entries.length === before) return 'error: no schedule named ' + name;
      save();
      return 'cancelled schedule "' + key + '"';
    },
    list() {
      if (!entries.length) return 'No routines scheduled';
      return entries.map((e) =>
        `${e.name} — ${e.spec}, next ${localStamp(e.nextAt)}`).join('\n');
    },
    // Entries due at `now`; reschedules recurring ones, drops one-shots.
    // A missed run (app closed) fires once on next check, not in a burst.
    due(now) {
      const fired = [];
      entries = entries.filter((e) => {
        if (new Date(e.nextAt) > now) return true;
        fired.push(e);
        if (parseSpec(e.spec)?.kind === 'once') return false;
        const next = nextRun(e.spec, now);
        if (!next) return false;
        e.nextAt = next.toISOString();
        return true;
      });
      if (fired.length) save();
      return fired;
    },
    get entries() { return entries; },
  };
}

module.exports = { parseSpec, nextRun, createSchedules, localStamp };
