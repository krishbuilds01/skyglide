const { test } = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { parseSpec, nextRun, createSchedules } = require('./schedule');

// 2026-12-24 is a Thursday.
const thu = (h, m) => new Date(2026, 11, 24, h, m);

test('parseSpec accepts the documented forms, rejects the rest', () => {
  assert.deepEqual(parseSpec('daily 09:00'), { kind: 'daily', h: 9, min: 0 });
  assert.deepEqual(parseSpec('Weekdays 9:30'), { kind: 'weekdays', h: 9, min: 30 });
  assert.deepEqual(parseSpec('weekly mon 18:00'), { kind: 'weekly', day: 1, h: 18, min: 0 });
  assert.deepEqual(parseSpec('every 2h'), { kind: 'every', ms: 7200000 });
  assert.deepEqual(parseSpec('in 30m'), { kind: 'once', ms: 1800000 });
  for (const bad of ['', 'daily 25:00', 'daily 9', 'monthly 25:00', 'every 0m',
    'every 999h', 'tomorrow', 'weekly funday 09:00'])
    assert.equal(parseSpec(bad), null, bad);
});

test('nextRun lands on the right day', () => {
  assert.equal(nextRun('daily 09:00', thu(8, 0)).getDate(), 24); // today
  assert.equal(nextRun('daily 09:00', thu(9, 0)).getDate(), 25); // strictly after
  // Friday 2026-12-25 10:00 -> weekdays 09:00 is Monday 28th.
  const fri = new Date(2026, 11, 25, 10, 0);
  const wd = nextRun('weekdays 09:00', fri);
  assert.equal(wd.getDay(), 1); assert.equal(wd.getDate(), 28);
  const wk = nextRun('weekly mon 18:00', thu(8, 0));
  assert.equal(wk.getDay(), 1); assert.equal(wk.getHours(), 18);
  assert.equal(nextRun('in 30m', thu(8, 0)).getTime() - thu(8, 0).getTime(), 1800000);
  assert.equal(nextRun('nonsense', thu(8, 0)), null);
});

test('store: add, list, due fires once, one-shot drops, cancel', () => {
  const file = path.join(os.tmpdir(), 'skyglide-sched-' + process.pid + '-' + Math.random() + '.json');
  const s = createSchedules(file);
  assert.match(s.add('Morning', 'daily 09:00', thu(8, 0)), /scheduled "morning".*2026-12-24 09:00/);
  assert.match(s.add('morning', 'weekdays 10:00', thu(8, 0)), /weekdays/); // replaces
  assert.equal(s.entries.length, 1);
  assert.match(s.add('x', 'whenever', thu(8, 0)), /^error: schedule format/);
  assert.match(s.add('', 'daily 09:00', thu(8, 0)), /^error:/);
  s.add('stretch', 'in 30m', thu(8, 0));
  assert.match(s.list(), /stretch — in 30m/);

  // Nothing due at 08:15; stretch due at 08:30 and then gone.
  assert.deepEqual(s.due(thu(8, 15)), []);
  assert.deepEqual(s.due(thu(8, 30)).map((e) => e.name), ['stretch']);
  assert.deepEqual(s.due(thu(8, 31)), []);
  // Morning missed by hours (app was closed): fires once, rescheduled.
  assert.deepEqual(s.due(thu(15, 0)).map((e) => e.name), ['morning']);
  assert.deepEqual(s.due(thu(15, 1)), []);
  assert.match(s.list(), /morning — weekdays 10:00, next 2026-12-25 10:00/);

  // Persistence + cancel.
  const s2 = createSchedules(file);
  assert.equal(s2.entries.length, 1);
  assert.match(s2.cancel('morning'), /cancelled/);
  assert.match(s2.cancel('morning'), /^error: no schedule/);
  assert.equal(s2.list(), 'No routines scheduled');
  fs.rmSync(file, { force: true });
});

test('corrupt stored rows are dropped, never crash or fire', () => {
  const file = path.join(os.tmpdir(), 'skyglide-sched-' + process.pid + '.json');
  fs.writeFileSync(file, JSON.stringify({ entries: [
    { name: 'bad-date', spec: 'daily 09:00', nextAt: 'garbage' },
    { name: 'bad-spec', spec: 'whenever', nextAt: new Date().toISOString() },
    { name: 'ok', spec: 'daily 09:00', nextAt: thu(9, 0).toISOString() },
  ] }));
  const s = createSchedules(file);
  assert.deepEqual(s.entries.map((e) => e.name), ['ok']);
  assert.deepEqual(s.due(thu(10, 0)).map((e) => e.name), ['ok']);
  fs.rmSync(file, { force: true });
});

test('next run shown in local time, not UTC', () => {
  const { localStamp } = require('./schedule');
  const d = new Date(2026, 11, 25, 9, 0); // local 09:00 in any zone
  assert.equal(localStamp(d.toISOString()), '2026-12-25 09:00');
});

test('full day names and every-day specs parse', () => {
  const { parseSpec } = require('./schedule');
  assert.deepEqual(parseSpec('weekly monday 18:00'),
    { kind: 'weekly', day: 1, h: 18, min: 0 });
  assert.deepEqual(parseSpec('every day 9:05'), { kind: 'daily', h: 9, min: 5 });
  assert.deepEqual(parseSpec('weekday 09:30'),
    { kind: 'weekdays', h: 9, min: 30 });
  assert.equal(parseSpec('weekly funday 9:00'), null);
});

test('day-unit specs parse, capped at a month', () => {
  const { parseSpec } = require('./schedule');
  assert.deepEqual(parseSpec('in 2d'), { kind: 'once', ms: 2 * 86400000 });
  assert.deepEqual(parseSpec('every 1d'), { kind: 'every', ms: 86400000 });
  assert.deepEqual(parseSpec('in 8d'), { kind: 'once', ms: 691200000 });
  assert.equal(parseSpec('in 32d'), null); // over the 31d cap
  assert.equal(parseSpec('every 0d'), null);
});

test('weekends spec lands on Saturday', () => {
  assert.deepEqual(parseSpec('weekends 10:00'), { kind: 'weekends', h: 10, min: 0 });
  const next = nextRun('weekends 10:00', thu(9, 0)); // Thu 2026-12-24
  assert.equal(next.getDay(), 6);
  assert.equal(next.getHours(), 10);
});

test('routine name key shape matches save_routine (flatten, cap, lower)', () => {
  const file = path.join(os.tmpdir(), 'skyglide-sched-' + process.pid + '-' + Math.random() + '.json');
  const s = createSchedules(file);
  // Stored unflattened, the due-time routine lookup missed and the
  // scheduled routine silently never ran.
  s.add(' Morning\n Setup ', 'daily 09:00', thu(8, 0));
  assert.equal(s.entries[0].name, 'morning setup');
  assert.match(s.cancel('morning  setup'), /cancelled/);
  fs.rmSync(file, { force: true });
});

test('am/pm, at, and long units parse like people say them', () => {
  assert.deepEqual(parseSpec('daily 9am'), { kind: 'daily', h: 9, min: 0 });
  assert.deepEqual(parseSpec('daily at 9:30 pm'), { kind: 'daily', h: 21, min: 30 });
  assert.deepEqual(parseSpec('weekly mon 6pm'), { kind: 'weekly', day: 1, h: 18, min: 0 });
  assert.deepEqual(parseSpec('daily 12am'), { kind: 'daily', h: 0, min: 0 });
  assert.equal(parseSpec('daily 13pm'), null);
  assert.deepEqual(parseSpec('in 30 minutes'), { kind: 'once', ms: 1800000 });
  assert.deepEqual(parseSpec('every 2 hours'), { kind: 'every', ms: 7200000 });
});

test('parseSpec natural phrasing: every monday/weekday, 9.30am, noon, seconds', () => {
  assert.deepEqual(parseSpec('every monday 9am'), { kind: 'weekly', day: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('every weekday at 9:30'), { kind: 'weekdays', h: 9, min: 30 });
  assert.deepEqual(parseSpec('daily 9.30am'), { kind: 'daily', h: 9, min: 30 });
  assert.deepEqual(parseSpec('daily noon'), { kind: 'daily', h: 12, min: 0 });
  assert.deepEqual(parseSpec('weekends midnight'), { kind: 'weekends', h: 0, min: 0 });
  assert.deepEqual(parseSpec('in 90 seconds'), { kind: 'once', ms: 90000 });
  assert.equal(parseSpec('every 30s'), null); // under the 60s floor
  assert.equal(parseSpec('daily 9.30'), null); // dot form needs am/pm
});

test('bare 24h hour and every hour parse; bare 1-12 still ambiguous', () => {
  assert.deepEqual(parseSpec('daily 21'), { kind: 'daily', h: 21, min: 0 });
  assert.deepEqual(parseSpec('weekdays 18'), { kind: 'weekdays', h: 18, min: 0 });
  assert.deepEqual(parseSpec('daily 0'), { kind: 'daily', h: 0, min: 0 });
  assert.equal(parseSpec('daily 9'), null);
  assert.equal(parseSpec('daily 12'), null);
  assert.deepEqual(parseSpec('every hour'), { kind: 'every', ms: 3600000 });
  assert.deepEqual(parseSpec('hourly'), { kind: 'every', ms: 3600000 });
});

test('compound durations and tomorrow', () => {
  assert.deepEqual(parseSpec('in 1h30m'), { kind: 'once', ms: 5400000 });
  assert.deepEqual(parseSpec('every 2 hours 30 minutes'),
    { kind: 'every', ms: 9000000 });
  assert.deepEqual(parseSpec('every 1d12h'), { kind: 'every', ms: 129600000 });
  assert.equal(parseSpec('in 1x'), null);
  assert.deepEqual(parseSpec('every 7d1h'), { kind: 'every', ms: 608400000 });
  assert.deepEqual(parseSpec('tomorrow 9am'), { kind: 'tomorrow', h: 9, min: 0 });
  assert.equal(parseSpec('tomorrow 9'), null); // bare hour still ambiguous
  const next = nextRun('tomorrow 9am', thu(23, 0));
  assert.equal(next.getDate(), 25); assert.equal(next.getHours(), 9);
  // Tomorrow is one-shot: due() drops it after firing, like 'once'.
  const file = path.join(os.tmpdir(), 'skyglide-sched-t-' + process.pid + '.json');
  const s = createSchedules(file);
  s.add('once-off', 'tomorrow 09:00', thu(8, 0));
  assert.deepEqual(s.due(new Date(2026, 11, 25, 9, 0)).map((e) => e.name),
    ['once-off']);
  assert.deepEqual(s.due(new Date(2026, 11, 26, 9, 0)), []);
  fs.rmSync(file, { force: true });
});

test('an hour / half hour / week specs parse', () => {
  assert.deepEqual(parseSpec('in an hour'), { kind: 'once', ms: 3600000 });
  assert.deepEqual(parseSpec('every half hour'), { kind: 'every', ms: 1800000 });
  assert.deepEqual(parseSpec('in half an hour'), { kind: 'once', ms: 1800000 });
  assert.deepEqual(parseSpec('in 1 week'), { kind: 'once', ms: 604800000 });
  assert.deepEqual(parseSpec('every 1w'), { kind: 'every', ms: 604800000 });
  assert.deepEqual(parseSpec('in 2 weeks'), { kind: 'once', ms: 1209600000 });
});

test('decimal and a-minute/day durations parse', () => {
  assert.deepEqual(parseSpec('in 1.5h'), { kind: 'once', ms: 5400000 });
  assert.deepEqual(parseSpec('every 0.5 hours'), { kind: 'every', ms: 1800000 });
  assert.deepEqual(parseSpec('in a minute'), { kind: 'once', ms: 60000 });
  assert.deepEqual(parseSpec('in a day'), { kind: 'once', ms: 86400000 });
  assert.deepEqual(parseSpec('every minute'), { kind: 'every', ms: 60000 });
  assert.equal(parseSpec('in 1.5'), null); // no unit is not a duration
});

test('a.m./p.m. and two-week specs parse', () => {
  assert.deepEqual(parseSpec('daily 9 a.m.'), { kind: 'daily', h: 9, min: 0 });
  assert.deepEqual(parseSpec('daily 9.30 p.m.'), { kind: 'daily', h: 21, min: 30 });
  assert.deepEqual(parseSpec('every 2 weeks'), { kind: 'every', ms: 1209600000 });
  assert.equal(parseSpec('in 100 years'), null);
});

test('tonight, word order, other day, month and fortnight parse', () => {
  assert.deepEqual(parseSpec('tonight 9pm'), { kind: 'tonight', h: 21, min: 0 });
  assert.deepEqual(parseSpec('9pm tonight'), { kind: 'tonight', h: 21, min: 0 });
  assert.deepEqual(parseSpec('at 9pm tomorrow'), { kind: 'tomorrow', h: 21, min: 0 });
  assert.deepEqual(parseSpec('every other day'), { kind: 'every', ms: 172800000 });
  assert.deepEqual(parseSpec('in a month'), { kind: 'once', ms: 2592000000 });
  assert.deepEqual(parseSpec('in 1 month'), { kind: 'once', ms: 2592000000 });
  assert.deepEqual(parseSpec('every fortnight'), { kind: 'every', ms: 1209600000 });
  assert.equal(parseSpec('in 2 months'), null); // past the 31d cap
  const morning = new Date(2026, 11, 24, 10, 0);
  assert.equal(nextRun('tonight 21:00', morning).getDate(), 24);
  assert.equal(nextRun('tonight 21:00', new Date(2026, 11, 24, 22, 0)).getDate(), 25);
});

test('multi-day, ordinal day, bare trailing minutes parse', () => {
  assert.deepEqual(parseSpec('every monday and friday 9am'),
    { kind: 'days', days: [1, 5], h: 9, min: 0 });
  assert.deepEqual(parseSpec('mon, wed, fri 9am'),
    { kind: 'days', days: [1, 3, 5], h: 9, min: 0 });
  assert.deepEqual(parseSpec('every 2nd day'), { kind: 'every', ms: 172800000 });
  assert.deepEqual(parseSpec('in 1h15'), { kind: 'once', ms: 4500000 });
  assert.equal(parseSpec('monday funday 9am'), null);
  const thu = new Date(2026, 11, 24, 10, 0); // Thursday
  assert.equal(nextRun('every monday and friday 9am', thu).getDate(), 25);
});

test('day ranges, slash days and bare single day parse', () => {
  assert.deepEqual(parseSpec('mon-fri 9am'),
    { kind: 'days', days: [1, 2, 3, 4, 5], h: 9, min: 0 });
  assert.deepEqual(parseSpec('monday to friday 9am'),
    { kind: 'days', days: [1, 2, 3, 4, 5], h: 9, min: 0 });
  assert.deepEqual(parseSpec('every mon-fri 9am'),
    { kind: 'days', days: [1, 2, 3, 4, 5], h: 9, min: 0 });
  assert.deepEqual(parseSpec('tue/thu 9am'),
    { kind: 'days', days: [2, 4], h: 9, min: 0 });
  assert.deepEqual(parseSpec('fri-mon 9am'),
    { kind: 'days', days: [5, 6, 0, 1], h: 9, min: 0 });
  assert.deepEqual(parseSpec('monday 9am'),
    { kind: 'weekly', day: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('fri 5pm'),
    { kind: 'weekly', day: 5, h: 17, min: 0 });
  assert.equal(parseSpec('mon-funday 9am'), null);
  assert.equal(parseSpec('funday 9am'), null);
});

test('next-day one-shot, dayparts, word order, after', () => {
  assert.deepEqual(parseSpec('next friday 9am'),
    { kind: 'onceDay', day: 5, h: 9, min: 0 });
  assert.deepEqual(parseSpec('this friday 9am'),
    { kind: 'onceDay', day: 5, h: 9, min: 0 });
  assert.deepEqual(parseSpec('on monday 6pm'),
    { kind: 'onceDay', day: 1, h: 18, min: 0 });
  assert.equal(parseSpec('next funday 9am'), null);
  const thu = new Date(2026, 11, 24, 10, 0); // Thursday
  assert.equal(nextRun('next friday 9am', thu).getDate(), 25);
  assert.equal(nextRun('next thursday 9am', thu).getDate(), 31);
  assert.deepEqual(parseSpec('tomorrow morning'),
    { kind: 'tomorrow', h: 9, min: 0 });
  assert.deepEqual(parseSpec('every evening'),
    { kind: 'daily', h: 18, min: 0 });
  assert.deepEqual(parseSpec('weekday mornings'),
    { kind: 'weekdays', h: 9, min: 0 });
  assert.deepEqual(parseSpec('every weekday morning'),
    { kind: 'weekdays', h: 9, min: 0 });
  assert.deepEqual(parseSpec('9am daily'), { kind: 'daily', h: 9, min: 0 });
  assert.deepEqual(parseSpec('9am weekdays'),
    { kind: 'weekdays', h: 9, min: 0 });
  assert.deepEqual(parseSpec('after 30 minutes'),
    { kind: 'once', ms: 1800000 });
});

test('monthly, every N days, daypart bare hour', () => {
  assert.deepEqual(parseSpec('monthly on the 1st 9am'),
    { kind: 'monthly', dom: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('on the 15th 6pm'),
    { kind: 'monthly', dom: 15, h: 18, min: 0 });
  assert.deepEqual(parseSpec('every month 9am'),
    { kind: 'monthly', dom: 1, h: 9, min: 0 });
  assert.equal(parseSpec('monthly on the 32nd 9am'), null);
  const jan31 = new Date(2027, 0, 31, 10, 0);
  const feb = nextRun('monthly on the 31st 9am', jan31);
  assert.equal(feb.getMonth(), 1); assert.equal(feb.getDate(), 28);
  assert.deepEqual(parseSpec('every 2 days 9am'),
    { kind: 'everyDays', n: 2, h: 9, min: 0 });
  assert.deepEqual(parseSpec('every other day 9am'),
    { kind: 'everyDays', n: 2, h: 9, min: 0 });
  const thu = new Date(2026, 11, 24, 22, 50);
  assert.equal(nextRun('every 2 days 9am', thu).getDate(), 26);
  assert.deepEqual(parseSpec('every morning at 9'),
    { kind: 'daily', h: 9, min: 0 });
  assert.deepEqual(parseSpec('tomorrow night 9'),
    { kind: 'tomorrow', h: 21, min: 0 });
  assert.deepEqual(parseSpec('tonight 9'),
    { kind: 'tonight', h: 21, min: 0 });
  assert.equal(parseSpec('tonight 12'), null);
  assert.deepEqual(parseSpec('every weekday morning 9'),
    { kind: 'weekdays', h: 9, min: 0 });
});

test('weekday evenings, word numbers, last day of month', () => {
  assert.deepEqual(parseSpec('every friday evening'),
    { kind: 'weekly', day: 5, h: 18, min: 0 });
  assert.deepEqual(parseSpec('monday evening'),
    { kind: 'weekly', day: 1, h: 18, min: 0 });
  assert.deepEqual(parseSpec('daily 9 in the morning'),
    { kind: 'daily', h: 9, min: 0 });
  assert.deepEqual(parseSpec('friday 6 in the evening'),
    { kind: 'weekly', day: 5, h: 18, min: 0 });
  assert.deepEqual(parseSpec('9am every monday'),
    { kind: 'weekly', day: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('weekly on monday 9am'),
    { kind: 'weekly', day: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('every week on monday 9am'),
    { kind: 'weekly', day: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('on weekdays 9am'),
    { kind: 'weekdays', h: 9, min: 0 });
  assert.deepEqual(parseSpec('weekday mornings 8am'),
    { kind: 'weekdays', h: 8, min: 0 });
  assert.deepEqual(parseSpec('mondays 9am'),
    { kind: 'weekly', day: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('monthly on 1st 9am'),
    { kind: 'monthly', dom: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('on 1st of every month 9am'),
    { kind: 'monthly', dom: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('every month on the first 9am'),
    { kind: 'monthly', dom: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('last day of month 9am'),
    { kind: 'monthly', dom: 31, h: 9, min: 0 });
  const feb = nextRun('last day of month 9am', new Date(2026, 1, 1));
  assert.equal(feb.getMonth(), 1); assert.equal(feb.getDate(), 28);
  assert.deepEqual(parseSpec('in two hours'),
    { kind: 'once', ms: 7200000 });
  assert.deepEqual(parseSpec('every two hours'),
    { kind: 'every', ms: 7200000 });
  assert.deepEqual(parseSpec('daily nine am'),
    { kind: 'daily', h: 9, min: 0 });
  assert.deepEqual(parseSpec('after an hour'),
    { kind: 'once', ms: 3600000 });
  assert.deepEqual(parseSpec('in an hour and a half'),
    { kind: 'once', ms: 5400000 });
  assert.deepEqual(parseSpec('daily 09:00 hrs'),
    { kind: 'daily', h: 9, min: 0 });
  assert.equal(parseSpec('tomorrow'), null); // no time is still a guess
});

test('first monday, yearly, dated and next-week schedules', () => {
  const from = new Date(2026, 11, 24, 8, 0); // Thu 24 Dec 2026
  assert.deepEqual(parseSpec('first monday of month 9am'),
    { kind: 'monthlyDay', nth: 1, day: 1, h: 9, min: 0 });
  assert.equal(nextRun('first monday of month 9am', from).getDate(), 4);
  assert.equal(nextRun('last friday of month 9am', from).getDate(), 25);
  assert.equal(nextRun('every 2nd tuesday 9am', from).getDate(), 12);
  assert.deepEqual(parseSpec('jan 1 9am'),
    { kind: 'yearly', month: 1, dom: 1, h: 9, min: 0 });
  assert.equal(nextRun('25 dec 9am', from).getDate(), 25);
  assert.equal(nextRun('yearly feb 29 9am', from).getDate(), 28);
  assert.equal(parseSpec('apr 31 9am'), null);
  assert.deepEqual(parseSpec('2026-12-25 9am'),
    { kind: 'onceDate', y: 2026, month: 12, dom: 25, h: 9, min: 0 });
  assert.equal(nextRun('2020-01-01 9am', from), null);
  assert.equal(nextRun('2026-02-31 9am', from), null);
  assert.equal(nextRun('next week 9am', from).getDate(), 31);
  assert.equal(nextRun('next month 9am', from).getMonth(), 0);
  assert.deepEqual(parseSpec('each day 9am'), parseSpec('daily 9am'));
  assert.deepEqual(parseSpec('mornings 9am'), parseSpec('daily 9am'));
  assert.deepEqual(parseSpec('every alternate day 9am'),
    parseSpec('every 2 days 9am'));
  assert.deepEqual(parseSpec('monthly 15th 9am'),
    { kind: 'monthly', dom: 15, h: 9, min: 0 });
  assert.deepEqual(parseSpec('15th 9am'), parseSpec('monthly 15th 9am'));
  assert.deepEqual(parseSpec('end of month 9am'),
    parseSpec('last day of month 9am'));
  assert.deepEqual(parseSpec('start of month 9am'),
    parseSpec('monthly on 1st 9am'));
});
test('spoken clock, fortnightly, quarterly, military, slash dates', () => {
  const from = new Date(2026, 11, 24, 8, 0); // Thu 24 Dec 2026
  assert.deepEqual(parseSpec('daily half past nine am'),
    { kind: 'daily', h: 9, min: 30 });
  assert.deepEqual(parseSpec('daily quarter to 10pm'),
    { kind: 'daily', h: 21, min: 45 });
  assert.deepEqual(parseSpec('daily quarter to 12am'),
    { kind: 'daily', h: 23, min: 45 });
  assert.deepEqual(parseSpec('monday morning 8am'),
    { kind: 'weekly', day: 1, h: 8, min: 0 });
  assert.deepEqual(parseSpec('next monday morning'),
    { kind: 'onceDay', day: 1, h: 9, min: 0 });
  assert.deepEqual(parseSpec('on mondays 6pm'),
    { kind: 'weekly', day: 1, h: 18, min: 0 }); // plural = weekly
  assert.deepEqual(parseSpec('fortnightly 9am'),
    { kind: 'everyDays', n: 14, h: 9, min: 0 });
  assert.deepEqual(parseSpec('every 2 weeks 9am'),
    parseSpec('fortnightly 9am'));
  assert.deepEqual(parseSpec('quarterly 9am'),
    { kind: 'everyMonths', n: 3, h: 9, min: 0 });
  assert.equal(nextRun('quarterly 9am', new Date(2026, 11, 24, 10, 0)).getMonth(), 2); // March
  assert.deepEqual(parseSpec('annually dec 25 9am'),
    { kind: 'yearly', month: 12, dom: 25, h: 9, min: 0 });
  assert.deepEqual(parseSpec('daily 2100'), { kind: 'daily', h: 21, min: 0 });
  assert.deepEqual(parseSpec('weekdays 0930'),
    { kind: 'weekdays', h: 9, min: 30 });
  assert.equal(parseSpec('daily 2460'), null);
  assert.deepEqual(parseSpec('25/12/2026 9am'),
    { kind: 'onceDate', y: 2026, month: 12, dom: 25, h: 9, min: 0 });
  assert.deepEqual(parseSpec('12/25/2026 9am'),
    parseSpec('25/12/2026 9am'));
  assert.equal(parseSpec('05/06/2026 9am'), null); // ambiguous d/m vs m/d
  assert.deepEqual(parseSpec('in 45 seconds'), { kind: 'once', ms: 45000 });
  assert.equal(parseSpec('every 30 seconds'), null); // under the 1m floor
  assert.equal(parseSpec('daily 9'), null); // bare hour stays ambiguous
});
