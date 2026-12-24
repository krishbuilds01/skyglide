// Scheduled routines, shared by Linux/Windows (Mac mirrors in Swift).
// "every weekday at 9, run my morning routine" — stored on-device, checked
// by a 30 s timer in the app, fired through the same command path as the
// type box. Specs (local time):
//   daily 09:00 | weekdays 09:30 | weekends 10:00 | weekly mon 18:00 | every 2h
//   in 30m | in 1h30m | in 2d | tomorrow 09:00   (one-shot)
// Only routines the user already saved can be scheduled, and the usual
// confirm gate still applies to send/pay/delete steps when they run.
const fs = require('fs');
const path = require('path');

const DAYS = { sun: 0, sunday: 0, sundays: 0, mon: 1, monday: 1, mondays: 1,
  tue: 2, tues: 2, tuesday: 2, tuesdays: 2, wed: 3, wednesday: 3,
  wednesdays: 3, thu: 4, thur: 4, thurs: 4, thursday: 4, thursdays: 4,
  fri: 5, friday: 5, fridays: 5, sat: 6, saturday: 6, saturdays: 6 };

// "9am" / "9:30 pm" / "12:00am" -> [hour24, minute], or null. People say
// am/pm, and the model copies them into the spec: rejecting "daily 9am"
// burned a turn teaching it 24h instead of just running the routine.
function parseTime(h, min, ampm) {
  const bare = min == null && !ampm;
  h = +h; min = +(min || 0);
  // Bare "daily 9" is am or pm? But 0 and 13-23 can only be 24h, and
  // rejecting "daily 21" burned a turn teaching ":00" for nothing.
  if (bare && h >= 1 && h <= 12) return null;
  if (min > 59) return null;
  if (ampm) {
    if (h < 1 || h > 12) return null;
    if (ampm === 'pm' && h !== 12) h += 12;
    if (ampm === 'am' && h === 12) h = 0;
  } else if (h > 23) return null;
  return [h, min];
}

// Parse a spec into {kind, ...} or null. Honest null beats a wrong guess.
function parseSpec(spec) {
  // "every monday 9am" / "every weekday" is how people say weekly/
  // weekdays; "9.30am" and noon/midnight too. Normalise, then parse.
  const s = String(spec || '').trim().toLowerCase()
    .replace(/\b(a\.m\.|p\.m\.)/g, (m) => m[0] + 'm') // "9 a.m." is 9am
    .replace(/\s+/g, ' ')
    // "each day 9am" / "each monday" / "each morning" is every-.
    .replace(/^each /, 'every ')
    // "mornings 9am" / "daily morning 9": daypart says am/pm.
    .replace(/^(?:daily )?(morning|afternoon|evening|night)s? (\d{1,2}(?::\d{1,2})?\s*(?:am|pm)?)$/,
      (m, w, t) => 'daily ' + t.replace(/\s/g, '') +
        (/(?:am|pm)$/.test(t) ? '' : w === 'morning' ? 'am' : 'pm'))
    // "every alternate day 9am" / "every second day" is every 2 days.
    .replace(/^(?:every (?:alternate|second) day|alternate days?) (?=\d)/,
      'every 2 days ')
    .replace(/^every (?:alternate|second) day$/, 'every 2d')
    // "end of month" / "start of month" / bare "last day 9am".
    .replace(/^end of (?:the )?month /, 'last day of month ')
    .replace(/^start of (?:the )?month /, 'monthly on 1st ')
    .replace(/^last day (?=\d|noon|midnight)/, 'last day of month ')
    // "in two hours" / "daily nine am": word numbers are how it is said.
    .replace(/\b(one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\b/g,
      (m) => ({ one: 1, two: 2, three: 3, four: 4, five: 5, six: 6,
        seven: 7, eight: 8, nine: 9, ten: 10, eleven: 11, twelve: 12 }[m]))
    // "daily 9 in the morning" / "friday 6 in the evening": the
    // daypart already says am or pm, like "every morning at 9".
    .replace(/(\d{1,2}(?::\d{1,2})?) in the (morning|afternoon|evening|night)\b/g,
      (m, t, w) => t + (w === 'morning' ? 'am' : 'pm'))
    // "9am every monday" / "9am on monday" word order.
    .replace(/^(\d{1,2}(?::\d{1,2})?\s*(?:am|pm)) (?:every|on) ([a-z]+)$/,
      (m, t, d) => DAYS[d] != null ? 'weekly ' + d + ' ' + t : m)
    // "weekly on monday" / "every week on monday" / "on weekdays".
    .replace(/^weekly on ([a-z]+) /, 'weekly $1 ')
    .replace(/^every week on ([a-z]+) /, 'weekly $1 ')
    .replace(/^on (weekdays?|weekends?) /, '$1 ')
    // "every friday evening" / "monday evening" / "fridays evening":
    // a weekly daypart, not a rejected guess.
    .replace(/^(?:every )?([a-z]+) (morning|afternoon|evening|night)s?$/,
      (m, d, w) => DAYS[d] != null ? 'weekly ' + d + ' ' +
        { morning: '9:00am', afternoon: '2:00pm',
          evening: '6:00pm', night: '9:00pm' }[w] : m)
    // "weekday mornings 8am": daypart named, time given anyway.
    .replace(/^(weekdays?|weekends?) (?:morning|afternoon|evening|night)s? (\d{1,2}(?::\d{1,2})?\s*(?:am|pm))$/,
      (m, k, t) => (k.endsWith('s') ? k : k + 's') + ' ' + t)
    // "daily half past nine am" / "quarter to ten pm": spoken clock.
    .replace(/\bhalf past (\d{1,2})\s*(am|pm)\b/g, '$1:30$2')
    .replace(/\bquarter past (\d{1,2})\s*(am|pm)\b/g, '$1:15$2')
    .replace(/\bquarter to (\d{1,2})\s*(am|pm)\b/g,
      (m, h, ap) => ((+h + 11) % 12 || 12) + ':45' +
        (+h === 12 ? (ap === 'am' ? 'pm' : 'am') : ap))
    // "monday morning 8am" / "every monday morning 8": daypart + time.
    .replace(/^(?:every )?([a-z]+) (?:morning|afternoon|evening|night)s? (\d{1,2}(?::\d{1,2})?\s*(?:am|pm))$/,
      (m, d, t) => DAYS[d] != null ? 'weekly ' + d + ' ' + t : m)
    .replace(/^(?:every )?([a-z]+) (morning|afternoon|evening|night)s? (\d{1,2}(?::\d{1,2})?)$/,
      (m, d, w, t) => DAYS[d] != null ? 'weekly ' + d + ' ' + t +
        (w === 'morning' ? 'am' : 'pm') : m)
    // "next monday morning": one-shot that weekday, daypart time.
    .replace(/^(?:next|this|on) ([a-z]+) (morning|afternoon|evening|night)s?$/,
      (m, d, w) => DAYS[d] != null && !d.endsWith('s') ? 'once-day ' + d + ' ' +
        { morning: '9:00am', afternoon: '2:00pm',
          evening: '6:00pm', night: '9:00pm' }[w] : m)
    // "on mondays 6pm": plural day is weekly, not a one-shot.
    .replace(/^on ([a-z]+s) (?=\d|noon|midnight)/,
      (m, d) => DAYS[d] != null ? 'weekly ' + d + ' ' : m)
    // "this evening" is tonight at the evening hour.
    .replace(/^this (morning|afternoon|evening|night)$/,
      (m, w) => 'tonight ' + { morning: '9:00am', afternoon: '2:00pm',
        evening: '6:00pm', night: '9:00pm' }[w])
    // "fortnightly 9am" / "every 2 weeks 9am": 14-day cadence at a time.
    .replace(/^fortnightly (?=\d|noon|midnight)/, 'every 14 days ')
    .replace(/^fortnightly$/, 'every 14d')
    .replace(/^every (\d{1,2}) weeks? (?=\d|noon|midnight)/,
      (m, n) => 'every ' + (+n * 7) + ' days ')
    // "quarterly 9am" / "every 3 months 9am": month cadence at a time.
    .replace(/^quarterly (?=\d|noon|midnight)/, 'every 3 months ')
    .replace(/^quarterly$/, 'every 3 months 9:00am')
    // "annually dec 25 9am" / "yearly on dec 25 9am" is yearly.
    .replace(/^(?:annually|annual|yearly) on /, 'yearly ')
    .replace(/^(?:annually|annual) /, 'yearly ')
    .replace(/\bat\b/g, ' ').replace(/\s+/g, ' ').trim()
    .replace(/^(?:every hour|hourly)$/, 'every 1h')
    // "at 9pm tomorrow" / "9pm tonight" word order, "every other day".
    .replace(/^(.+?) (tomorrow|tonight)$/, '$2 $1')
    .replace(/^every other day$/, 'every 2d')
    .replace(/^every other day (?=\d)/, 'every 2 days ')
    // "every morning at 9" / "tomorrow night 9": the daypart already
    // says am or pm, the bare hour is not ambiguous any more.
    .replace(/^(daily|every day|every|weekdays?|weekends?|tomorrow) (morning|afternoon|evening|night)s? (\d{1,2}(?::\d{1,2})?)$/,
      (m, k, w, t) => (k === 'every' ? 'daily' : k) + ' ' + t + (w === 'morning' ? 'am' : 'pm'))
    .replace(/^every (weekday|weekend) (morning|afternoon|evening|night)s? (\d{1,2}(?::\d{1,2})?)$/,
      (m, k, w, t) => k + 's ' + t + (w === 'morning' ? 'am' : 'pm'))
    // "tonight 9" is 9pm; tonight 12 stays ambiguous (midnight?).
    .replace(/^tonight (\d{1,2})$/,
      (m, h) => +h >= 1 && +h <= 11 ? 'tonight ' + h + 'pm' : m)
    // "every 2nd day" / "every 3rd day" is every 2d / 3d.
    .replace(/^every (\d+)(?:st|nd|rd|th) day$/, 'every $1d')
    .replace(/^(every|in) (?:a |an )?(fortnight|month)$/,
      (m, k, u) => k + (u === 'month' ? ' 30d' : ' 14d'))
    // "in an hour" / "every half hour" is how people say 1h / 30m.
    .replace(/^(every|in) an? hour$/, '$1 1h')
    // "in a minute" / "in a day" / "every minute" likewise.
    .replace(/^(every|in) an? (minute|day|week)$/,
      (m, k, u) => k + ' 1' + u[0])
    .replace(/^every minute$/, 'every 1m')
    .replace(/^(every|in) half (?:an? )?hour$/, '$1 30m')
    .replace(/^after /, 'in ') // "after 30 minutes" is "in 30m"
    .replace(/^(every|in) an? hour$/, '$1 1h') // "after an hour" too
    .replace(/^(every|in) an? (minute|day|week)$/,
      (m, k, u) => k + ' 1' + u[0])
    // "in an hour and a half" / "every 2 hours and a half".
    .replace(/^(every|in) (?:an? )?(\d+)? ?hours? and a half$/,
      (m, k, n) => k + ' ' + (n || 1) + 'h30m')
    // "9am daily" / "9am weekdays" word order.
    .replace(/^(\d{1,2}(?::\d{1,2})?\s*(?:am|pm)) (daily|every day|weekdays?|weekends?)$/,
      '$2 $1')
    // "tomorrow morning" / "every evening" / "weekday mornings":
    // morning 9, afternoon 2, evening 6, night 9 — the routine times
    // people mean, instead of rejecting the spec outright.
    .replace(/^(tomorrow|daily|every day|every|weekdays?|weekends?) (morning|afternoon|evening|night)s?$/,
      (m, k, w) => (k === 'every' ? 'daily' : k) + ' ' +
        { morning: '9:00am', afternoon: '2:00pm',
          evening: '6:00pm', night: '9:00pm' }[w])
    .replace(/^every (weekday|weekend) (morning|afternoon|evening|night)s?$/,
      (m, k, w) => k + 's ' +
        { morning: '9:00am', afternoon: '2:00pm',
          evening: '6:00pm', night: '9:00pm' }[w])
    // "next friday 9am" / "this friday" / "on friday": one-shot on
    // that weekday's next occurrence, not weekly forever.
    .replace(/^(?:next|this|on) ([a-z]+) (?=\d|noon|midnight)/,
      (m, d) => DAYS[d] != null ? 'once-day ' + d + ' ' : m)
    .replace(/^every (weekdays?|weekends?) /, '$1 ')
    .replace(/^every ([a-z]+) (?=\d|noon|midnight)/, (m, d) => DAYS[d] != null ? 'weekly ' + d + ' ' : m)
    .replace(/(\d{1,2})\.(\d{2})\s*(am|pm)$/, '$1:$2$3')
    // "daily 09:00 hrs" is a time with a unit tail, not a duration.
    .replace(/^((?:daily|weekdays?|weekends?|tomorrow|tonight) \d{1,2}(?::\d{1,2})?\s*(?:am|pm)?) (?:hrs?|hours)$/, '$1')
    .replace(/\bnoon$/, '12:00pm').replace(/\bmidnight$/, '12:00am');
  let m;
  if ((m = s.match(/^(?:daily|every day) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)))
    m = [m[0], 'daily', m[1], m[2], m[3]];
  else if ((m = s.match(/^weekdays? (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)))
    m = [m[0], 'weekdays', m[1], m[2], m[3]];
  else if ((m = s.match(/^weekends? (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)))
    m = [m[0], 'weekends', m[1], m[2], m[3]];
  if (m) {
    const t = parseTime(m[2], m[3], m[4]);
    if (!t) return null;
    return { kind: m[1], h: t[0], min: t[1] };
  }
  if ((m = s.match(/^weekly ([a-z]+) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)) && DAYS[m[1]] != null) {
    const t = parseTime(m[2], m[3], m[4]);
    if (!t) return null;
    return { kind: 'weekly', day: DAYS[m[1]], h: t[0], min: t[1] };
  }
  // "every monday and friday 9am" / "mon, wed, fri 9am": a set of
  // weekdays, not one weekly day. All tokens must be day names.
  // "mon-fri" / "monday to friday" / "tue/thu" are the same set said
  // shorter; a bare "monday 9am" is weekly (rejecting it burned a turn
  // teaching "weekly monday" for nothing).
  if ((m = s.match(/^(?:every )?([a-z, \/-]+?) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/))) {
    const toks = m[1].split(/[ ,\/]+/).filter((x) => x && x !== 'and');
    const days = [];
    let ok = toks.length > 0;
    for (let i = 0; i < toks.length && ok; i++) {
      const range = toks[i].match(/^([a-z]+)-([a-z]+)$/);
      const to = toks[i + 1] === 'to' && toks[i + 2];
      const a = range ? range[1] : toks[i];
      const b = range ? range[2] : to ? toks[i + 2] : null;
      if (DAYS[a] == null || (b && DAYS[b] == null)) { ok = false; break; }
      if (b) {
        for (let d = DAYS[a]; ; d = (d + 1) % 7) {
          days.push(d); if (d === DAYS[b]) break;
        }
        if (to) i += 2;
      } else days.push(DAYS[a]);
    }
    if (ok && days.length) {
      const t = parseTime(m[2], m[3], m[4]);
      if (!t) return null;
      const uniq = [...new Set(days)];
      return uniq.length === 1
        ? { kind: 'weekly', day: uniq[0], h: t[0], min: t[1] }
        : { kind: 'days', days: uniq, h: t[0], min: t[1] };
    }
  }
  // "monthly on the 1st 9am" / "on the 1st 9am" / "every month 9am":
  // rent/payday routines are monthly, not daily-with-a-note.
  // "monthly on 1st" / "on 1st of every month" / "1st of the month" /
  // "every month on the first" / "last day of month" (dom 31 clamps
  // to the real last day) are the same monthly routine said plainly.
  if ((m = s.match(/^(?:monthly|every month)(?: (?:on )?(?:the )?(\d{1,2}|first)(?:st|nd|rd|th)?)? (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)) ||
      (m = s.match(/^(?:every )?(\d{1,2})(?:st|nd|rd|th) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)) ||
      (m = s.match(/^(?:on (?:the )?)?(\d{1,2}|first)(?:st|nd|rd|th)? (?:of )?(?:every month|the month|month) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)) ||
      (m = s.match(/^on the (\d{1,2})(?:st|nd|rd|th)? (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/))) {
    // fall through to the monthly return below
  } else if ((m = s.match(/^(?:(?:monthly|every month)(?: on)? (?:the )?last day|(?:on the )?last day of (?:the )?month) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/))) {
    m = [m[0], '31', m[1], m[2], m[3]];
  }
  if (m) {
    const dom = m[1] === 'first' ? 1 : +(m[1] || 1), t = parseTime(m[2], m[3], m[4]);
    if (!t || dom < 1 || dom > 31) return null;
    return { kind: 'monthly', dom, h: t[0], min: t[1] };
  }
  // "every 2 days 9am": a cadence with a time of day, not every 48h
  // drifting from whenever it was created.
  if ((m = s.match(/^every (\d{1,2}) days? (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/))) {
    const n = +m[1], t = parseTime(m[2], m[3], m[4]);
    if (!t || n < 1 || n > 62) return null;
    return n === 1 ? { kind: 'daily', h: t[0], min: t[1] }
      : { kind: 'everyDays', n, h: t[0], min: t[1] };
  }
  if ((m = s.match(/^(tomorrow|tonight) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/))) {
    const t = parseTime(m[2], m[3], m[4]);
    if (!t) return null;
    return { kind: m[1], h: t[0], min: t[1] };
  }
  if ((m = s.match(/^once-day ([a-z]+) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)) &&
      DAYS[m[1]] != null) {
    const t = parseTime(m[2], m[3], m[4]);
    if (!t) return null;
    return { kind: 'onceDay', day: DAYS[m[1]], h: t[0], min: t[1] };
  }
  // "first monday of month 9am" / "last friday 9am" / "every 2nd
  // tuesday": monthly by weekday, not by date (payroll/team routines).
  if ((m = s.match(/^(?:(?:monthly|every month) )?(?:every )?(first|second|third|fourth|fifth|last|1st|2nd|3rd|4th|5th) ([a-z]+)(?: of (?:the )?month)? (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)) &&
      DAYS[m[2]] != null) {
    const t = parseTime(m[3], m[4], m[5]);
    if (!t) return null;
    const nth = { first: 1, '1st': 1, second: 2, '2nd': 2, third: 3,
      '3rd': 3, fourth: 4, '4th': 4, fifth: 5, '5th': 5, last: -1 }[m[1]];
    return { kind: 'monthlyDay', nth, day: DAYS[m[2]], h: t[0], min: t[1] };
  }
  // "jan 1 9am" / "25 dec 9am" / "yearly dec 25": birthday/anniversary
  // routines are yearly, not a one-shot that vanishes.
  const MONTHS = { jan: 1, january: 1, feb: 2, february: 2, mar: 3,
    march: 3, apr: 4, april: 4, may: 5, jun: 6, june: 6, jul: 7,
    july: 7, aug: 8, august: 8, sep: 9, sept: 9, september: 9, oct: 10,
    october: 10, nov: 11, november: 11, dec: 12, december: 12 };
  if ((m = s.match(/^(?:yearly |every year |on )?([a-z]+) (\d{1,2})(?:st|nd|rd|th)? (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)) &&
      MONTHS[m[1]] != null) {
    m = [m[0], MONTHS[m[1]], m[2], m[3], m[4], m[5]];
  } else if ((m = s.match(/^(?:yearly |every year |on )?(\d{1,2})(?:st|nd|rd|th)? ([a-z]+) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)) &&
      MONTHS[m[2]] != null) {
    m = [m[0], MONTHS[m[2]], m[1], m[3], m[4], m[5]];
  } else m = null;
  if (m) {
    const maxDom = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m[1] - 1];
    const t = parseTime(m[3], m[4], m[5]);
    if (!t || +m[2] < 1 || +m[2] > maxDom) return null;
    return { kind: 'yearly', month: m[1], dom: +m[2], h: t[0], min: t[1] };
  }
  // "2026-12-25 9am": a dated one-shot. Past dates parse but nextRun
  // is null and add() refuses, instead of firing immediately.
  if ((m = s.match(/^(\d{4})-(\d{2})-(\d{2}) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/))) {
    const t = parseTime(m[4], m[5], m[6]);
    if (!t || +m[2] < 1 || +m[2] > 12 || +m[3] < 1 || +m[3] > 31)
      return null;
    return { kind: 'onceDate', y: +m[1], month: +m[2], dom: +m[3],
      h: t[0], min: t[1] };
  }
  // "next week 9am" / "next month 9am": one-shot at that time.
  if ((m = s.match(/^next (week|month) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/))) {
    const t = parseTime(m[2], m[3], m[4]);
    if (!t) return null;
    return m[1] === 'week'
      ? { kind: 'onceIn', days: 7, months: 0, h: t[0], min: t[1] }
      : { kind: 'onceIn', days: 0, months: 1, h: t[0], min: t[1] };
  }
  // "daily 2100" / "weekdays 0930": military HHMM, unambiguous 24h.
  if ((m = s.match(/^(daily|every day|weekdays?|weekends?|tomorrow|tonight) ([01]\d|2[0-3])([0-5]\d)(?: (?:hrs?|hours))?$/))) {
    const kind = m[1].startsWith('weekday') ? 'weekdays'
      : m[1].startsWith('weekend') ? 'weekends'
      : m[1] === 'every day' ? 'daily' : m[1];
    return { kind, h: +m[2], min: +m[3] };
  }
  if ((m = s.match(/^(?:weekly )?([a-z]+) ([01]\d|2[0-3])([0-5]\d)$/)) &&
      DAYS[m[1]] != null)
    return { kind: 'weekly', day: DAYS[m[1]], h: +m[2], min: +m[3] };
  // "every 3 months 9am" / "every month 9am" cadence (monthly kind
  // above is day-of-month; this drifts by calendar months from now).
  if ((m = s.match(/^every (\d{1,2}) months? (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/))) {
    const n = +m[1], t = parseTime(m[2], m[3], m[4]);
    if (!t || n < 1 || n > 12) return null;
    return { kind: 'everyMonths', n, h: t[0], min: t[1] };
  }
  // "25/12/2026 9am" / "12/25/2026 9am" / "2026/12/25 9am": dated
  // one-shot; ambiguous 05/06/2026 refuses (d/m or m/d is a guess).
  if ((m = s.match(/^(\d{4})\/(\d{1,2})\/(\d{1,2}) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/)) ||
      (m = s.match(/^(\d{1,2})[\/-](\d{1,2})[\/-](\d{4}) (\d{1,2})(?::(\d{1,2}))?\s*(am|pm)?$/))) {
    let y, month, dom;
    if (m[1].length === 4) { y = +m[1]; month = +m[2]; dom = +m[3]; }
    else if (+m[1] > 12) { dom = +m[1]; month = +m[2]; y = +m[3]; }
    else if (+m[2] > 12) { month = +m[1]; dom = +m[2]; y = +m[3]; }
    else return null;
    const t = parseTime(m[4], m[5], m[6]);
    if (!t || month < 1 || month > 12 || dom < 1 || dom > 31) return null;
    return { kind: 'onceDate', y, month, dom, h: t[0], min: t[1] };
  }
  // Compound durations: "in 1h30m" / "every 2 hours 30 minutes" is how
  // people say it; rejecting it burned a turn teaching single units.
  if ((m = s.match(/^(every|in) (.+)$/))) {
    const unit = { s: 1000, m: 60000, h: 3600000, d: 86400000, w: 604800000,
      month: 2592000000, fortnight: 1209600000 };
    let rest = m[2].replace(/\s+/g, ''), ms = 0, parts = 0, lastUnit = '';
    // "in 1.5h" / "every 0.5 hours" is how people say 90m / 30m.
    const re = /^(\d{1,5}(?:\.\d+)?|\.\d+)(months?|fortnights?|seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h|days?|d|weeks?|w)/;
    while (rest) {
      const u = rest.match(re);
      if (!u || ++parts > 3) { ms = 0; break; }
      ms += Math.round(+u[1] * (unit[u[2].replace(/s$/, '')] || unit[u[2][0]]));
      lastUnit = u[2][0];
      rest = rest.slice(u[0].length);
      // "in 1h15" / "every 2h30": bare trailing number after hours
      // is minutes, how people write it.
      if (lastUnit === 'h' && /^\d{1,2}$/.test(rest)) {
        ms += +rest * 60000; rest = '';
      }
    }
    // 31d cap: "in 2 weeks" / "every 2 weeks" is a real ask, the old
    // 7d cap rejected it; a year still reads as a typo, not a routine.
    // "in 45 seconds" is a real one-shot; "every 30 seconds" would
    // fire inside the 30s check timer, so recurring keeps the 1m floor.
    if (ms >= (m[1] === 'in' ? 1000 : 60000) && ms <= 31 * 24 * 3600000)
      return { kind: m[1] === 'in' ? 'once' : 'every', ms };
  }
  return null;
}

// Next fire time strictly after `from` (a Date), or null.
function nextRun(spec, from) {
  const p = typeof spec === 'string' ? parseSpec(spec) : spec;
  if (!p) return null;
  if (p.kind === 'once' || p.kind === 'every') return new Date(from.getTime() + p.ms);
  if (p.kind === 'everyDays') {
    const d = new Date(from);
    d.setHours(p.h, p.min, 0, 0);
    if (d <= from) d.setDate(d.getDate() + p.n);
    return d;
  }
  if (p.kind === 'everyMonths') {
    const d = new Date(from);
    d.setHours(p.h, p.min, 0, 0);
    if (d <= from) d.setMonth(d.getMonth() + p.n);
    return d;
  }
  if (p.kind === 'monthly') {
    // dom 31 in February clamps to the 28th, not skipped to March:
    // a rent routine that vanishes in short months is worse.
    for (let i = 0; i < 3; i++) {
      const base = new Date(from.getFullYear(), from.getMonth() + i, 1);
      const last = new Date(base.getFullYear(), base.getMonth() + 1, 0).getDate();
      const d = new Date(base.getFullYear(), base.getMonth(),
        Math.min(p.dom, last), p.h, p.min, 0, 0);
      if (d > from) return d;
    }
    return null;
  }
  if (p.kind === 'monthlyDay') {
    for (let i = 0; i < 4; i++) {
      const base = new Date(from.getFullYear(), from.getMonth() + i, 1);
      const last = new Date(base.getFullYear(), base.getMonth() + 1, 0).getDate();
      let dom;
      if (p.nth === -1) {
        const lastDay = new Date(base.getFullYear(), base.getMonth(), last);
        dom = last - ((lastDay.getDay() - p.day + 7) % 7);
      } else {
        dom = 1 + ((p.day - base.getDay() + 7) % 7) + (p.nth - 1) * 7;
        if (dom > last) continue; // no 5th monday this month
      }
      const d = new Date(base.getFullYear(), base.getMonth(), dom,
        p.h, p.min, 0, 0);
      if (d > from) return d;
    }
    return null;
  }
  if (p.kind === 'yearly') {
    for (let i = 0; i < 3; i++) {
      const y = from.getFullYear() + i;
      const last = new Date(y, p.month, 0).getDate(); // feb 29 -> 28
      const d = new Date(y, p.month - 1, Math.min(p.dom, last),
        p.h, p.min, 0, 0);
      if (d > from) return d;
    }
    return null;
  }
  if (p.kind === 'onceDate') {
    const d = new Date(p.y, p.month - 1, p.dom, p.h, p.min, 0, 0);
    // Feb 31 rolls to Mar 3 in Date: that is a typo, not a schedule.
    if (d.getMonth() !== p.month - 1 || d.getDate() !== p.dom) return null;
    return d > from ? d : null;
  }
  if (p.kind === 'onceIn') {
    const d = new Date(from);
    if (p.months) d.setMonth(d.getMonth() + p.months);
    else d.setDate(d.getDate() + p.days);
    d.setHours(p.h, p.min, 0, 0);
    return d;
  }
  if (p.kind === 'tomorrow') {
    const d = new Date(from);
    d.setDate(d.getDate() + 1);
    d.setHours(p.h, p.min, 0, 0);
    return d;
  }
  const d = new Date(from);
  d.setHours(p.h, p.min, 0, 0);
  for (let i = 0; i < 8; i++) {
    const okDay = p.kind === 'daily' || p.kind === 'tonight' ? true
      : p.kind === 'weekdays' ? (d.getDay() >= 1 && d.getDay() <= 5)
      : p.kind === 'weekends' ? (d.getDay() === 0 || d.getDay() === 6)
      : p.kind === 'days' ? p.days.includes(d.getDay())
      : d.getDay() === p.day; // weekly + onceDay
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
        '"weekends 10:00", "weekly mon 18:00", "every 2h", "in 30m", "in 1h30m" or "tomorrow 09:00"';
      const next = nextRun(parsed, now || new Date());
      if (!next) return 'error: that schedule is in the past';
      const entry = {
        name: String(name).replace(/\s+/g, ' ').trim().slice(0, 80).toLowerCase(), spec: String(spec).trim().toLowerCase(),
        nextAt: next.toISOString(),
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
        const kind = parseSpec(e.spec)?.kind;
        if (kind === 'once' || kind === 'tomorrow' || kind === 'tonight' ||
            kind === 'onceDay' || kind === 'onceDate' ||
            kind === 'onceIn') return false;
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
