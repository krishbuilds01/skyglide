// Instant start: act on the first clear intent while the user is still
// talking, like Skydive. Partial input transcription ("open youtube go
// mr beast") fires open/search locally at once; the model's later
// toolCall for the same thing is deduped. Only reversible navigation
// fires here — never click, type, send, pay or delete. Anything unclear
// waits for the model. Mirrored in Sources/Skyglide/Instant.swift.

const SITES = {
  youtube: 'https://www.youtube.com', google: 'https://www.google.com',
  gmail: 'https://mail.google.com', github: 'https://github.com',
  twitter: 'https://x.com', x: 'https://x.com',
  instagram: 'https://www.instagram.com', facebook: 'https://www.facebook.com',
  amazon: 'https://www.amazon.in', flipkart: 'https://www.flipkart.com',
  netflix: 'https://www.netflix.com',
  chatgpt: 'https://chatgpt.com', linkedin: 'https://www.linkedin.com',
  reddit: 'https://www.reddit.com', twitch: 'https://www.twitch.tv',
  maps: 'https://maps.google.com', drive: 'https://drive.google.com',
  leetcode: 'https://leetcode.com', codechef: 'https://www.codechef.com',
  stackoverflow: 'https://stackoverflow.com', wikipedia: 'https://www.wikipedia.org',
};
// Multi-word sites first so "prime video" wins over a bare word.
const SITE_PHRASES = { 'prime video': 'https://www.primevideo.com',
  'google maps': SITES.maps, 'google drive': SITES.drive,
  'google calendar': 'https://calendar.google.com', 'google docs': 'https://docs.google.com',
  'whatsapp web': 'https://web.whatsapp.com',
  'stack overflow': SITES.stackoverflow };
const APPS = new Set(['chrome', 'safari', 'firefox', 'edge', 'finder',
  'explorer', 'files', 'terminal', 'settings', 'mail', 'calendar',
  'notes', 'calculator', 'photos', 'music', 'spotify', 'whatsapp',
  'telegram', 'discord', 'slack', 'zoom', 'code', 'vscode', 'cursor',
  'word', 'excel', 'powerpoint', 'notepad', 'paint', 'camera', 'clock',
  'weather', 'store', 'xcode', 'android studio', 'file explorer',
  'task manager', 'control panel', 'system settings', 'app store',
  'play store', 'vlc', 'obs', 'figma', 'notion', 'obsidian']);

const clean = (s) => String(s || '').toLowerCase()
  .replace(/[.!?,;:]+$/g, '').replace(/\s+/g, ' ').trim();

// One segment ("open youtube", "search mr beast on youtube") -> intent
// or null. `complete` = a following segment exists, so this segment's
// words are final and a bare search query may fire.
function segmentIntent(seg, complete, opened = '') {
  seg = clean(seg).replace(/^(hey skyglide|skyglide|please|can you|could you|just)\s+/, '');
  if (!seg || /^(don'?t|do not|never|should|what|why|how|when|where|who|is|are|did|stop|wait|no)\b/.test(seg))
    return null;
  let m = seg.match(/^(?:open|launch|start|go to|goto|visit|show me|bring up)\s+(?:the\s+)?(.+)$/);
  if (m) {
    const target = m[1].replace(/\s+(app|website|site|page)$/, '');
    for (const [phrase, url] of Object.entries(SITE_PHRASES))
      if (target === phrase) return nav(url, phrase);
    if (SITES[target]) return nav(SITES[target], target);
    if (/^[a-z0-9-]+(\.[a-z]{2,})+(\/\S*)?$/.test(target))
      return nav('https://' + target, target);
    if (APPS.has(target)) return { tool: 'open_app', args: { name: target },
      key: 'open_app:' + target, label: target };
    return null; // unknown target: could still grow ("open you…"), wait
  }
  m = seg.match(/^(?:search(?: for)?|google|look up)\s+(.+?)(?:\s+on\s+(youtube|google))?$/);
  if (m) {
    const query = m[1].trim(), where = m[2];
    if (!query || /^(for|on|the|a)$/.test(query)) return null;
    // A bare partial query may still grow; fire when the site is named,
    // the segment ended, or two words make the intent unmistakable.
    if (!where && !complete && query.split(' ').length < 2) return null;
    return search(query, where || (opened === 'youtube' ? 'youtube' : 'google'));
  }
  m = seg.match(/^play\s+(.+?)(?:\s+on\s+youtube)?$/);
  if (m && (seg.includes(' on youtube') || opened === 'youtube'))
    return search(m[1].trim(), 'youtube');
  // "go mr beast" after an open: only as a later segment, handled by
  // parseIntents passing context; alone it is too vague to fire.
  return null;
}
function nav(url, label) {
  return { tool: 'browser_open', args: { url }, key: 'nav:' + url, label };
}
function search(query, where) {
  const url = where === 'youtube'
    ? 'https://www.youtube.com/results?search_query=' + encodeURIComponent(query).replace(/%20/g, '+')
    : 'https://www.google.com/search?q=' + encodeURIComponent(query).replace(/%20/g, '+');
  return { tool: 'browser_open', args: { url },
    key: 'search:' + where + ':' + query, label: query };
}

// Whole partial transcript -> every clear intent in order. Segments
// split on "and then / then / and"; a trailing "go <words>" segment
// after an open/search segment is a YouTube search when the open was
// YouTube, else a Google search ("open youtube, go mr beast").
function parseIntents(text) {
  // "open youtube go mr beast": no conjunction, the next verb is the
  // boundary. If that split finds nothing ("search go pro"), fall back
  // to the whole utterance as one segment.
  const parts = clean(text)
    .split(/\s+(?:and then|then|and)\s+|,\s+|\s+(?=(?:go|search|play)\s+\w)/)
    .filter(Boolean);
  const out = [];
  let opened = '';
  parts.forEach((part, i) => {
    const complete = i < parts.length - 1;
    let intent = segmentIntent(part, complete, opened);
    if (!intent && opened) {
      const m = clean(part).match(/^go\s+(.+)$/);
      if (m && (complete || m[1].split(' ').length >= 2))
        intent = search(m[1], opened === 'youtube' ? 'youtube' : 'google');
    }
    if (intent) { out.push(intent); if (intent.key.startsWith('nav:')) opened = intent.label; }
  });
  if (!out.length && parts.length > 1) {
    const whole = segmentIntent(clean(text), false);
    if (whole) return [whole];
  }
  return out;
}

// Bare stop while working = barge-in, not a task for the model.
const isStop = (text) => /^(stop|cancel|never ?mind|wait stop|stop it|ruk jao)$/.test(clean(text));

// Model toolCall that repeats a fast-path fire within the window:
// answer it without doing it again. fired = Map key -> ms epoch.
function isDupe(call, fired, now = Date.now()) {
  if (!call || !fired) return false;
  const args = call.args || {};
  for (const [key, at] of fired) {
    if (now - at > 20000) continue;
    if (call.name === 'open_app' && key === 'open_app:' + clean(args.name)) return true;
    if (['browser_open', 'navigate'].includes(call.name)) {
      const url = String(args.url || '').replace(/\/$/, '');
      if (key === 'nav:' + url || key === 'nav:' + url + '/') return true;
      // Same search, however the model spelled the query encoding.
      if (key.startsWith('search:')) {
        const q = key.split(':').slice(2).join(':');
        try {
          const u = new URL(url);
          const got = (u.searchParams.get('search_query') || u.searchParams.get('q') || '')
            .toLowerCase().replace(/\s+/g, ' ').trim();
          if (got && got === q) return true;
        } catch {}
      }
      // Model reopening the site we just opened (any path on it).
      if (key.startsWith('nav:')) {
        try {
          if (new URL(url).hostname === new URL(key.slice(4)).hostname) return true;
        } catch {}
      }
    }
  }
  return false;
}

// Async tool contract (Gemini Live): acting tools NON_BLOCKING so the
// model keeps listening while they run; confirm/end_call BLOCKING —
// nothing proceeds past a hard gate or a goodbye. Scheduling rides on
// the response: SILENT for intermediate results, WHEN_IDLE for the
// batch-final one the model must continue from.
const BLOCKING = new Set(['confirm', 'end_call']);
const behaviorFor = (name) => BLOCKING.has(name) ? 'BLOCKING' : 'NON_BLOCKING';
const schedulingFor = (name, isLast) =>
  BLOCKING.has(name) ? null : isLast ? 'WHEN_IDLE' : 'SILENT';

module.exports = { parseIntents, isStop, isDupe, behaviorFor, schedulingFor, SITES, APPS };
