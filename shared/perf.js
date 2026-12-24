// Shared speed + accuracy logic for Skyglide (Linux/Windows; Mac mirrors it
// in Swift). Pure and zero-dep so bench/ can time it and tests can pin it.
// Rules of thumb encoded here: keyboard/browser tools before pixel clicks,
// wait for the page to actually change instead of fixed sleeps, never guess
// between two equally-good targets, never click a corner for a bad coord.

// Unicode-aware: CJK/accented labels must survive ("設定", "Café" = "cafe"),
// "&" reads as "and" ("Save & close" = "save and close"). NFKC folds
// ligatures/fullwidth ("ﬁle", "Ｓａｖｅ"); ß/æ/œ/ø/đ/ł have no decomposition,
// so fold them by hand ("Straße" = "strasse"). Cached: the same control
// labels are normed on every observe/match, and norm is the hot path.
const normCache = new Map();
// Icon-only controls are labelled with a glyph ("✕", "☰", "▶"): normed
// away to "" they could never match click_named "close"/"menu"/"play".
// Whole-label glyphs only — "2 × 3" must not become "2 close 3".
const GLYPH = {'✕':'close','✖':'close','×':'close','✗':'close','✘':'close','☰':'menu','▶':'play','⏵':'play','⏸':'pause','⏹':'stop','⏭':'next','⏮':'previous','🔍':'search','⚙':'settings','🏠':'home','⌂':'home','⬇':'download','⬆':'upload','🗑':'delete','✏':'edit','✎':'edit','⋯':'more','…':'more','⋮':'more','♥':'like','❤':'like','★':'favorite','☆':'favorite','🔒':'lock','🔓':'unlock','👁':'show','🙈':'hide','🎤':'microphone','🔊':'volume','🔇':'mute','⛶':'fullscreen','⎙':'print','↻':'refresh','⟳':'refresh','🔗':'link','📷':'camera','➕':'add','+':'add','➖':'remove','−':'remove','✓':'check','✔':'check','←':'back','→':'next','↑':'up','↓':'down','💾':'save','📋':'paste','✂':'cut','↩':'undo','↪':'redo','⌫':'backspace','⌦':'delete','⎋':'escape','↵':'enter','⭐':'favorite','🔎':'search','❌':'close','🛒':'cart','🔔':'notifications','✉':'email','📧':'email','📞':'call','📅':'calendar','⏰':'clock','💬':'messages','👤':'profile','📍':'location','🎵':'music','🔙':'back','🖨':'print','📤':'share','⏩':'forward','⏪':'rewind','🔁':'repeat','🔀':'shuffle','📁':'folder','📂':'folder','📄':'file','⚠':'warning','ℹ':'info','ⓘ':'info','👍':'like','👎':'dislike','🛑':'stop','⛔':'stop','✚':'add','＋':'add','－':'remove','🔕':'mute','📸':'camera','🎥':'video','📌':'pin','📎':'attach','🔖':'bookmark','🏡':'home','🔑':'password','🗝':'password','📥':'inbox','⏏':'eject','🔄':'refresh','♻':'recycle','✅':'check','☑':'check','➡':'next','⬅':'back','🔼':'up','🔽':'down','◀':'previous','⏯':'play','❓':'help','❗':'warning','📝':'edit','🖊':'edit','🌐':'web','🛠':'settings','🔧':'settings','👥':'people','📢':'notifications','🎧':'audio','⌨':'keyboard','🖱':'mouse','📩':'email','📨':'email','📦':'orders','🛍':'shop','💳':'payment','🏷':'tag','🎁':'rewards','💡':'tip','⏺':'record','🔴':'record','🌙':'night','🔆':'brightness','🔅':'dim','✈':'flight','🚫':'block','👆':'up','👇':'down','👈':'left','👉':'right','✋':'stop','🎙':'microphone','🖥':'display','💻':'computer','📱':'phone','☎':'call','🧭':'navigate','🛎':'notifications','⏲':'timer','🟢':'online','📊':'dashboard','📈':'chart','📉':'chart','🎬':'video','🔋':'battery','📶':'signal','🧾':'receipt','🗓':'calendar','📆':'calendar','🔌':'power','🔥':'trending','✨':'sparkles','🆕':'new','↖':'top left','↗':'top right','↘':'bottom right','↙':'bottom left','🗺':'map','🌍':'web','☀':'brightness','🔉':'volume','🔈':'volume','📹':'video','📺':'tv','🖼':'photo','🎨':'theme','📰':'news','💼':'work','💰':'money','🧮':'calculator','⏳':'wait','⌛':'wait','❎':'close','⚪':'offline','▲':'up','▼':'down','🔂':'repeat','📴':'off','🚪':'exit','🛟':'help','🏆':'rewards','🪟':'window','🎶':'music','📻':'radio','🔐':'lock','💌':'email','🗞':'news','🏦':'bank','💸':'payment','🔢':'numbers','🆗':'ok','➗':'divide','❔':'help','❕':'warning','🧺':'basket','🕒':'clock','🗂':'folder','🎫':'ticket','🎟':'ticket','🛡':'security','🧩':'extensions','🎯':'target','🆓':'free','🔝':'top','🔜':'soon','🆙':'up','🆒':'cool','🆔':'id','🅿':'parking','🆘':'sos','🆚':'versus','🏢':'office','🏫':'school','🏥':'hospital','🏨':'hotel','🏪':'store','🚗':'car','🚕':'taxi','🚌':'bus','🚆':'train','🚀':'launch','🚲':'bike','🏃':'run','🍔':'food','☕':'coffee','🎂':'birthday','🎉':'celebrate','🎮':'games','🎲':'random','🔦':'flashlight','🪙':'coin','💵':'cash','📬':'mailbox','🗳':'vote','🖌':'paint','📇':'contacts','🖇':'attach','🗃':'archive','🗄':'archive','🔨':'tools','⚖':'balance','⛓':'link','🧰':'tools','🧲':'magnet','🔬':'science','🔭':'telescope','📡':'wifi','💉':'medical','💊':'medicine','🩺':'doctor','🛗':'elevator','🪞':'mirror','🛏':'sleep','🪑':'chair','🚽':'toilet','🚿':'shower','🛁':'bath','🧹':'clean','🧼':'soap','🏧':'atm','♿':'accessibility','🚻':'restroom','🛂':'passport','🛄':'baggage','🚸':'children','🚳':'no bikes','🚭':'no smoking','📵':'no phone','🔞':'adult','↕':'up down','↔':'left right','🔃':'refresh','🔚':'end','🔛':'on','🎦':'cinema','📳':'vibrate','🟰':'equals','♾':'infinity','💱':'currency','💲':'money','⚕':'medical','🔱':'trident','📛':'badge','🔰':'beginner','⭕':'circle','©':'copyright','®':'registered','™':'trademark','🔟':'ten','🔠':'uppercase','🔡':'lowercase','🔣':'symbols','🔤':'letters','🅰':'a','🆎':'ab','🅱':'b','🆑':'clear','🆖':'ng','🅾':'o','🟠':'orange','🟡':'yellow','🔵':'blue','🟣':'purple','🟤':'brown','⚫':'black','⬛':'black','⬜':'white','🔶':'diamond','🔷':'diamond','🔺':'up','🔻':'down','💠':'diamond','🔘':'radio','⚽':'football','🏀':'basketball','🎸':'music','🧯':'extinguisher','📏':'ruler','🧪':'test','🧬':'dna','🛋':'sofa','🧴':'lotion','🪧':'sign','🚮':'trash','🚰':'water','🚹':'men','🚺':'women','🚼':'baby','🚾':'toilet','🛃':'customs','🛅':'luggage','⌚':'watch','⏱':'timer','🕰':'clock','🌡':'temperature','☂':'umbrella','🧳':'luggage','🎒':'backpack','👓':'glasses','🕶':'sunglasses','🧢':'cap','👕':'shirt','👟':'shoes','👜':'bag','🎓':'education','🏋':'gym','🧘':'yoga','🚴':'cycling','🏊':'swimming','🎾':'tennis','🏸':'badminton','🏏':'cricket','🥊':'boxing','♟':'chess','🃏':'cards','🎭':'theatre','🎼':'music','🎹':'piano','🥁':'drums','🎺':'trumpet','🎻':'violin','📽':'projector','🎞':'film','📟':'pager','📠':'fax','🕯':'candle','🪔':'lamp','💴':'money','💶':'money','💷':'money','🧻':'tissue','🪥':'toothbrush','🪒':'razor','🧽':'sponge','🧸':'teddy','🎈':'balloon','🎊':'celebrate','🥇':'gold','🏅':'medal','🎖':'medal','🎗':'ribbon','🎪':'circus','🤹':'juggle','🩰':'ballet','🧦':'socks','🧤':'gloves','🧣':'scarf','👗':'dress','👔':'tie','👠':'heels','🥾':'boots','🩴':'sandals','🎩':'hat','👑':'crown','💍':'ring','💎':'diamond','🧵':'thread','🪡':'needle','🧶':'yarn','🪢':'knot','🪜':'ladder','🧱':'brick','🪨':'rock','🪵':'wood','🛖':'hut','🏕':'camp','🏖':'beach','🏝':'island','🏜':'desert','🏔':'mountain','🌋':'volcano','🏞':'park','🌅':'sunrise','🌇':'sunset','🌃':'night','🌌':'galaxy','🌠':'star','☄':'comet','🌈':'rainbow','⛈':'storm','🌧':'rain','🌨':'snow','❄':'snow','☃':'snowman','⛄':'snowman','🌊':'wave','💧':'water',};
const NUMWORD = { zero: '0', one: '1', two: '2', three: '3', four: '4',
  five: '5', six: '6', seven: '7', eight: '8', nine: '9', ten: '10',
  eleven: '11', twelve: '12', thirteen: '13', fourteen: '14',
  fifteen: '15', sixteen: '16', seventeen: '17', eighteen: '18',
  nineteen: '19', twenty: '20', thirty: '30', forty: '40', fifty: '50',
  sixty: '60', seventy: '70', eighty: '80', ninety: '90', first: '1',
  second: '2', third: '3', fourth: '4', fifth: '5', sixth: '6',
  seventh: '7', eighth: '8', ninth: '9', tenth: '10', eleventh: '11',
  twelfth: '12', thirteenth: '13', fourteenth: '14', fifteenth: '15',
  sixteenth: '16', seventeenth: '17', eighteenth: '18',
  nineteenth: '19', twentieth: '20' };
const DROPWORD = new Set(['percent', 'rupee', 'rupees', 'dollar', 'dollars',
  'rs', 'inr', 'usd', 'euro', 'euros', 'pound', 'pounds', 'yen', 'yuan']);
// Plural fold: "Tabs" is the tab strip, "Downloads" the download
// folder — scored 0 against tab/download before. Both sides fold, so
// a linguistically wrong fold still matches itself; the exceptions
// are collisions with a different real word (news/new, canvas/canva,
// plus/plu) or -us/-is/-ss stems that are not plurals.
const PLURAL_KEEP = new Set(['news', 'plus', 'yes', 'this', 'gas', 'bus',
  'lens', 'atlas', 'canvas', 'alias', 'bias', 'chaos', 'iris', 'shoes',
  'does', 'goes', 'toes', 'series', 'species', 'status', 'virus', 'focus',
  'bonus', 'campus', 'octopus', 'walrus', 'citrus', 'corpus', 'genus',
  'opus', 'lotus', 'sinus', 'radius', 'cactus', 'fungus', 'nucleus',
  'syllabus', 'stimulus', 'apparatus', 'consensus', 'census', 'diagnosis',
  'crisis', 'thesis', 'analysis', 'emphasis', 'hypothesis', 'synopsis',
  'oasis', 'ellipsis', 'metropolis', 'acropolis', 'parenthesis',
  // Verb+status plurals: "Likes" is a count, not the Like action
  // (word-boundary guard); folding it clicked the likers list.
  'likes', 'loves', 'hates', 'follows', 'subscribes', 'unsubscribes',
  'shares', 'saves', 'deletes', 'removes', 'blocks', 'reports', 'mutes',
  'unmutes', 'favorites', 'favourites', 'bookmarks', 'followers',
  'subscribers']);
const foldPlural = (t) => t.length <= 3 || PLURAL_KEEP.has(t) ||
    /(?:ss|us|is)$/.test(t) ? t
  : /(?:sses|xes|zes|ches|shes)$/.test(t) ? t.slice(0, -2)
  : t.endsWith('s') ? t.slice(0, -1) : t;
const foldPhrase = (v) => v.split(' ').map(foldPlural).join(' ');
function normWords(v) {
  // Guard first: most labels have none of these, split/map per label
  // would tax the hot path norm's cache exists to avoid.
  if (!/\b(?:zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth|thirteenth|fourteenth|fifteenth|sixteenth|seventeenth|eighteenth|nineteenth|twentieth|percent|rupees?|dollars?|rs|inr|usd|euros?|pounds?|yen|yuan)\b|\d+(?:st|nd|rd|th)\b|[a-z]{3,}s\b/.test(v))
    return v;
  const toks = v.split(' ').map((t) => NUMWORD[t] ||
    foldPlural(t.replace(/^(\d+)(?:st|nd|rd|th)$/, '$1')));
  const kept = toks.filter((t) => !DROPWORD.has(t));
  return (kept.length ? kept : toks).join(' ');
}
const norm = (s) => {
  const key = String(s ?? '');
  let v = normCache.get(key);
  if (v == null) {
    // Evict the oldest half, not everything: clear() at 512 made a rich
    // page (>512 labels) re-norm every label on every observe.
    if (normCache.size > 4096)
      for (const k of normCache.keys()) { normCache.delete(k);
        if (normCache.size <= 2048) break; }
    const glyph = GLYPH[key.trim().replace(/[\uFE0F\u{1F3FB}-\u{1F3FF}]/gu, '')];
    v = (glyph ? foldPhrase(glyph) : null) ||
      normWords(key.toLowerCase().normalize('NFKC').normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/ß/g, 'ss').replace(/æ/g, 'ae').replace(/œ/g, 'oe')
      .replace(/ø/g, 'o').replace(/đ/g, 'd').replace(/ł/g, 'l')
      .replace(/þ/g, 'th').replace(/ð/g, 'd').replace(/ħ/g, 'h')
      .replace(/(\p{L})['’](\p{L})/gu, '$1$2')
      .replace(/ŧ/g, 't').replace(/ı/g, 'i').replace(/ŋ/g, 'n')
      .replace(/&/g, ' and ').replace(/[^\p{L}\p{N}]+/gu, ' ').trim());
    normCache.set(key, v);
  }
  return v;
};
// A prefix/word match must end at a word boundary (ASCII): "like" must
// never match Likes, "delete" never Deleted, "option 1" never Option 10 —
// those are status/counts, clicking them is the opposite action. CJK has
// no spaces, so a non-ASCII next char still counts as a boundary.
const bound = (c, i) => !c[i] || c[i] === ' ' || !/[a-z0-9]/.test(c[i]);
const wordHit = (c, q) => {
  for (let i = c.indexOf(q); i >= 0; i = c.indexOf(q, i + 1))
    if ((i === 0 || c[i - 1] === ' ') && bound(c, i + q.length)) return true;
  return false;
};

// 0 = no match. Exact beats prefix beats word-start; shorter candidates win
// ties inside a band (via the length penalty). No mid-word contains band:
// "like" must never match Unlike/Dislike, "play" never Display, "save"
// never Autosave — those clicks do the opposite of what was asked.
function scoreLabel(candidate, query) {
  return scoreNormed(norm(candidate), norm(query));
}
const SYN = { star: 'favorite', stars: 'favorite', favourite: 'favorite',
  favourites: 'favorite', favorites: 'favorite', heart: 'favorite',
  mic: 'microphone', notification: 'notifications', message: 'messages',
  setting: 'settings', trash: 'delete', bin: 'delete', gear: 'settings',
  preferences: 'settings', house: 'home', plus: 'add', basket: 'cart',
  bell: 'notifications', mail: 'email', prev: 'previous',
  reload: 'refresh', hamburger: 'menu', chat: 'messages',
  account: 'profile', user: 'profile', find: 'search', pencil: 'edit',
  cross: 'close', photo: 'camera', directory: 'folder',
  document: 'file', printer: 'print', eye: 'show', options: 'more',
  forward: 'next','log in':'sign in',login:'sign in','log out':'sign out',logout:'sign out',register:'sign up','create account':'sign up',okay:'ok',confirm:'ok',done:'check',cancel:'close',remove:'delete',modify:'edit',create:'add',new:'add',purchase:'checkout',buy:'checkout',pay:'checkout',reserve:'book',continue:'next',back:'previous','try again':'retry',expand:'show more',collapse:'show less',accept:'agree',reject:'decline',allow:'yes',submit:'send',copy:'paste',homepage:'home',phone:'call',like:'favorite',erase:'delete',lookup:'search',exit:'close',launch:'open',start:'play',hold:'pause',halt:'stop',alerts:'notifications',alert:'notifications',support:'help',sound:'volume',silence:'mute',magnify:'zoom in',duplicate:'copy',revert:'undo','place order':'checkout','shopping cart':'cart','my account':'profile','main page':'home',insert:'add',change:'edit',return:'back', follow: 'subscribe', unfollow: 'unsubscribe', bag: 'cart',
  recent: 'history', overview: 'dashboard', compose: 'write',
  respond: 'reply', attachment: 'attach', import: 'upload',
  export: 'download', faq: 'help', about: 'info', information: 'info',
  config: 'settings', prefs: 'settings', app: 'application',
  pic: 'picture', image: 'photo', vid: 'video', doc: 'document',
  msg: 'messages', notif: 'notifications', fav: 'favorite',
  'wi fi': 'wifi', 'e mail': 'email', directions: 'map', maps: 'map',
  forecast: 'weather', alarm: 'timer', gps: 'location',
  wireless: 'wifi', speaker: 'audio', voice: 'microphone',
  drafts: 'draft', junk: 'spam', starred: 'favorite', tags: 'labels',
  category: 'categories', playlist: 'playlists', 'up next': 'queue',
  random: 'shuffle', loop: 'repeat', resume: 'play', skip: 'next',
  offer: 'discount', promo: 'coupon', cost: 'price', reviews: 'rating',
  comments: 'comment', flag: 'report', ban: 'block', dismiss: 'close',
  permit: 'allow', deny: 'decline', 'turn on': 'enable',
  'turn off': 'disable', yeah: 'yes', nope: 'no', 'look up': 'search',
  locate: 'search', explore: 'browse', collection: 'library',
  main: 'home', me: 'profile', billing: 'payment', delivery: 'shipping',
  purchases: 'orders', voucher: 'gift card', proceed: 'continue',
  finish: 'check', complete: 'check', apply: 'save', choose: 'select',
  pick: 'select', 'see all': 'show all', 'view all': 'show all',
  'load more': 'show more', 'read more': 'show more', less: 'show less',
  shrink: 'zoom out', get: 'install', upgrade: 'update', store: 'shop',
  stick: 'pin', bookmarks: 'saved', bookmark: 'saved', wishlist: 'saved',
  sent: 'outbox', cant: 'cannot', wont: 'will not', dont: 'do not',
  isnt: 'is not', arent: 'are not', didnt: 'did not', doesnt: 'does not',
  havent: 'have not', hasnt: 'has not', couldnt: 'could not',
  shouldnt: 'should not', wouldnt: 'would not', gonna: 'going to',
  wanna: 'want to', gotta: 'have to', kinda: 'kind of',
  sorta: 'sort of', dunno: 'do not know', gimme: 'give me',
  lemme: 'let me', outta: 'out of', dock: 'taskbar', launcher: 'dock', 'app drawer': 'apps',
  'show applications': 'apps', activities: 'overview',
  workspace: 'desktop', reopen: 'restore', incognito: 'private',
  'private window': 'incognito', 'private browsing': 'incognito',
  'add ons': 'extensions', plugins: 'extensions',
  wallpaper: 'background', 'log off': 'sign out', restart: 'reboot',
  'airplane mode': 'flight mode', 'do not disturb': 'dnd',
  'dark mode': 'dark theme', 'light mode': 'light theme',
  'font size': 'text size', subtitle: 'captions', subtitles: 'captions',
  cc: 'captions', 'night light': 'night mode', 'lock screen': 'lock',
  'shut down': 'shutdown', screensaver: 'screen saver',
  'screen saver': 'screensaver', 'actual size': '100',
  'volume up': 'louder', 'volume down': 'quieter', unmute: 'sound on',
  'fast forward': 'forward', lyrics: 'words', artist: 'singer',
  song: 'track', episode: 'chapter', rotate: 'turn', flip: 'mirror',
  crop: 'trim', resize: 'scale', opacity: 'transparency',
  quality: 'resolution', randomize: 'shuffle', 'address bar': 'url',
  'search box': 'search', 'new tab': 'tab' };
// SYN keys/values fold like labels ("notifications" canonical is
// "notification" after the plural fold, or the glyph never matches).
for (const k of Object.keys(SYN)) {
  const fk = foldPhrase(k), fv = foldPhrase(SYN[k]);
  if (fk !== k) delete SYN[k];
  SYN[fk] = fv;
}
// Reverse aliases: "sign in" is said as log in/login, so a label
// containing "log in" must score for "sign in" (synonym-in-label).
const SYN_REV = {};
for (const k in SYN) (SYN_REV[SYN[k]] ||= []).push(k);
function scoreNormed(c, q, words, qFlat, qSyn, qRev, qMin) {
  if (!c || !q) return 0;
  if (c === q) return 100;
  // Whole-label synonyms: the \u2605 button is "favorite", people say
  // "star"; \ud83d\udd14 is "notifications", people say "notification". 90 sits
  // under exact/prefix so a real "Star" still beats the \u2605 beside it.
  if (qSyn === undefined) qSyn = SYN[q];
  if (SYN[c] === q || qSyn === c ||
      (SYN[c] && SYN[c] === qSyn)) return 90;
  if (qRev === undefined)
    qRev = [...(SYN_REV[q] || []), ...(qSyn ? SYN_REV[qSyn] || [] : [])];
  // Shortest form that can score: a synonym alias ("bell" for
  // "notifications", "cart" for "shopping cart") is shorter than the
  // query, so the length prune must not kill it first.
  if (qMin === undefined) {
    qMin = qFlat === undefined ? q.replace(/ /g, '').length : qFlat.length;
    if (qSyn) qMin = Math.min(qMin, qSyn.replace(/ /g, '').length);
    for (const a of qRev) qMin = Math.min(qMin, a.replace(/ /g, '').length);
  }
  if (qFlat === undefined) qFlat = q.replace(/ /g, '');
  // Shorter than the spaceless query, no band can hit (prefix/word/all-
  // words need every query char, spaceless needs qFlat): most controls
  // on a rich page die here instead of scanning wordHit per word.
  if (c.length < qMin) return 0;
  // Spaceless compare only when a space exists: two replaces per control
  // on every match was the hot path for single-word labels.
  if ((c.includes(' ') || q.includes(' ')) &&
      c.replace(/ /g, '') === qFlat) return 98; // fullscreen = full screen
  const pen = Math.min(9, (c.length - q.length) / 12);
  if (c.startsWith(q) && bound(c, q.length)) return 84 - pen;
  if (wordHit(c, q)) return 72 - pen;
  // Synonym inside the label: "Log in to continue" for "sign in",
  // "Wi-Fi settings" for "wifi", "Settings page" for "gear" scored 0
  // (whole-label synonyms only). Under a real word hit, over the
  // all-words band; word boundaries keep Unlike-style opposites out.
  if ((qSyn && qSyn !== q && wordHit(c, qSyn)) ||
      qRev.some((a) => a !== q && wordHit(c, a))) return 64 - pen;
  // Longest word first: it fails fastest, so most controls die on one
  // wordHit instead of scanning for "button" then "settings" in order.
  words = words || (q.includes(' ')
    ? q.split(' ').sort((a, b) => b.length - a.length) : null);
  if (words && words.length > 1 && words.every((w) => wordHit(c, w))) return 42;
  return 0;
}

// Pick one control by label. Ambiguous (two equally good, far apart) and
// stale entries are honest errors with candidates, not a guessed click.
function matchControl(list, label, { now = Date.now(), maxAge = 120000 } = {}) {
  const q = norm(label); // norm the query once, not once per control
  const qWords = q.includes(' ')
    ? q.split(' ').sort((a, b) => b.length - a.length) : null;
  const qFlat = q.replace(/ /g, ''), qSyn = SYN[q];
  const qRev = [...(SYN_REV[q] || []), ...(qSyn ? SYN_REV[qSyn] || [] : [])];
  let qMin = qFlat.length;
  if (qSyn) qMin = Math.min(qMin, qSyn.replace(/ /g, '').length);
  for (const a of qRev) qMin = Math.min(qMin, a.replace(/ /g, '').length);
  const raw = String(label).trim().toLowerCase();
  // Single pass, no filter/map/sort arrays: this runs on every
  // click_named over the whole controls list. Stable order kept by
  // only replacing on a strictly better score, like the old sort.
  let top = null, second = null, exact = null, exactCount = 0;
  for (const c of list || []) {
    // A control with missing/NaN coords must never win: click_named would
    // click a corner or error downstream instead of saying not found.
    if (!c || !Number.isFinite(c.x) || !Number.isFinite(c.y) ||
        !(c.at == null || (now - c.at <= maxAge && c.at - now <= 5000))) continue;
    const s = scoreNormed(norm(c.label), q, qWords, qFlat, qSyn, qRev, qMin);
    if (s < 42) continue;
    const x = { c, s };
    // "Settings" vs "Settings…" both norm to the query; raw exact wins.
    // Raw-exact implies norm-exact (score 100); trimming/lowering every
    // label to check was pure overhead on the other 399 controls.
    if (s === 100 && String(c.label).trim().toLowerCase() === raw) { exact = x; exactCount++; }
    if (!top || s > top.s) { second = top; top = x; }
    else if (!second || s > second.s) second = x;
  }
  if (!top)
    return { error: 'error: no control named "' + label + '" — look_again first' };
  if (exactCount === 1 && exact.s >= top.s - 2) return { control: exact.c };
  if (second && second.s >= top.s - 2 &&
      (second.c.x - top.c.x) ** 2 + (second.c.y - top.c.y) ** 2 > 225)
    return { error: 'error: "' + label + '" is ambiguous: "' + top.c.label +
      '" (' + top.c.x + ',' + top.c.y + ') and "' + second.c.label + '" (' +
      second.c.x + ',' + second.c.y + ') — click by coordinates' };
  return { control: top.c };
}

// Control list the model reads: drop junk, dedupe near-identical entries,
// reading order (top-to-bottom, left-to-right), capped so it stays cheap.
function cleanControls(list, cap = 80) {
  if (!(cap > 0)) return [];
  const out = [], byLabel = new Map(); // dedupe checks only same-label bucket
  for (const c of list || []) {
    // A label with newlines forged extra lines in the controls list the
    // model reads (fake "- \"Delete\" (1,1)"); flatten whitespace.
    // Fast path: most labels are already clean; replace/trim/slice on
    // all 4000 was ~half the clean time.
    const rawLabel = c?.label;
    const label = typeof rawLabel === 'string' && rawLabel.length <= 80 &&
        rawLabel.trim() === rawLabel && !/[\t\n\r\f\v]|  /.test(rawLabel)
      ? rawLabel
      : String(rawLabel ?? '').replace(/\s+/g, ' ').trim().slice(0, 80);
    const x = Math.round(c?.x), y = Math.round(c?.y);
    if (!label || !(x >= 0 && x <= 999 && y >= 0 && y <= 999)) continue;
    const key = norm(label);
    let bucket = byLabel.get(key);
    if (!bucket) { bucket = []; byLabel.set(key, bucket); }
    let dup = false;
    for (const o of bucket)
      if ((o.x - x) ** 2 + (o.y - y) ** 2 < 196) { dup = true; break; }
    if (dup) continue; // squared: no sqrt per pair
    const entry = { label, x, y, ...(c.role ? { role: String(c.role).replace(/\s+/g, ' ').trim().slice(0, 30) } : {}),
      ...(c.at ? { at: c.at } : {}) };
    bucket.push(entry); out.push(entry);
  }
  // Reading order by row bucket (y 0-999 = 42 rows): sorting 4000
  // decorated pairs cost more than bucketing + sorting each row.
  const rows = Array.from({ length: 43 }, () => []);
  for (const e of out) rows[Math.round(e.y / 24)].push(e);
  let i = 0;
  for (const r of rows) {
    r.sort((a, b) => a.x - b.x);
    for (const e of r) out[i++] = e;
  }
  // Over cap, keep the top and the bottom: a plain slice(0, cap) drops the
  // comment box / footer actions on rich pages, which are often the target.
  if (out.length > cap) {
    const tail = Math.min(20, Math.floor(cap / 3));
    // tail 0 (cap < 3): slice(-0) is slice(0), the whole list again.
    return tail ? [...out.slice(0, cap - tail), ...out.slice(-tail)]
      : out.slice(0, cap);
  }
  return out;
}

// OmniParser icons merged under real controls: an icon on top of a known
// control (or another icon) is a duplicate click target, drop it.
function mergeIcons(controls, icons) {
  const out = [...(controls || [])];
  const list = icons || [];
  if (list.length < 300) {
    for (const icon of list) {
      if (!icon?.label || !(icon.x >= 0 && icon.x <= 999 && icon.y >= 0 && icon.y <= 999)) continue;
      if (out.some((o) => (o.x - icon.x) ** 2 + (o.y - icon.y) ** 2 < 144)) continue;
      out.push(icon);
    }
    return out;
  }
  // OmniParser on a rich screen returns 1000+ icons: the linear scan
  // was O(icons x kept). 12-unit grid cells, check the 3x3 around.
  const grid = new Map();
  const put = (o) => {
    const k = ((o.x / 12) | 0) * 128 + ((o.y / 12) | 0);
    let a = grid.get(k);
    if (!a) { a = []; grid.set(k, a); }
    a.push(o);
  };
  for (const o of out)
    if (o && Number.isFinite(o.x) && Number.isFinite(o.y)) put(o);
  for (const icon of list) {
    if (!icon?.label || !(icon.x >= 0 && icon.x <= 999 && icon.y >= 0 && icon.y <= 999)) continue;
    let dup = false;
    const gx = (icon.x / 12) | 0, gy = (icon.y / 12) | 0;
    outer: for (let dx = -1; dx <= 1 && !dup; dx++)
      for (let dy = -1; dy <= 1; dy++) {
        const a = grid.get((gx + dx) * 128 + gy + dy);
        if (!a) continue;
        for (const o of a)
          if ((o.x - icon.x) ** 2 + (o.y - icon.y) ** 2 < 144) { dup = true; break outer; }
      }
    if (dup) continue;
    out.push(icon); put(icon);
  }
  return out;
}

// Sorted + coords rounded to a 4-unit grid: the same controls in a
// different order, or jittered 1-2 units by the a11y tree, are the same
// screen — resending the picture for that was a wasted model turn.
const fingerprint = (list) =>
  (list || []).map((c) => norm(c.label) + '@' +
    Math.round(c.x / 4) + ',' + Math.round(c.y / 4)).sort().join(';');

// Diff grid sized to the screen's aspect (a fixed 48x30 squashes ultrawide
// and portrait), ~1440 cells either way.
function gridFor(w, h) {
  if (!(w > 0) || !(h > 0)) return { cols: 48, rows: 30 };
  const cols = Math.max(16, Math.min(72, Math.round(Math.sqrt(1440 * w / Math.max(1, h)))));
  return { cols, rows: Math.max(10, Math.round(1440 / cols)) };
}

// Compare two RGBA bitmaps of a cols x rows thumbnail. Returns the changed
// fraction and a padded crop (fractions of the full screen, correct right/
// bottom edges), or unchanged when only a cell or two flickered (clock,
// cursor blink) so the caller can skip sending another picture.
function diffBitmap(prev, cur, cols, rows, { threshold = 24, pad = 3 } = {}) {
  if (!prev || !cur || prev.length !== cur.length || cur.length < cols * rows * 4)
    return { changed: 1, frac: 1, crop: null, unchanged: false };
  let minX = cols, minY = rows, maxX = -1, maxY = -1, changed = 0;
  for (let y = 0; y < rows; y++) for (let x = 0; x < cols; x++) {
    const i = (y * cols + x) * 4;
    if (Math.abs(cur[i] - prev[i]) > threshold ||
        Math.abs(cur[i + 1] - prev[i + 1]) > threshold ||
        Math.abs(cur[i + 2] - prev[i + 2]) > threshold) {
      changed++;
      if (x < minX) minX = x; if (x > maxX) maxX = x;
      if (y < minY) minY = y; if (y > maxY) maxY = y;
    }
  }
  const frac = changed / (cols * rows);
  if (changed <= 2) return { changed, frac, crop: null, unchanged: true };
  const crop = {
    x0: Math.max(0, minX - pad) / cols, y0: Math.max(0, minY - pad) / rows,
    x1: Math.min(cols, maxX + 1 + pad) / cols, y1: Math.min(rows, maxY + 1 + pad) / rows,
  };
  const area = (crop.x1 - crop.x0) * (crop.y1 - crop.y0);
  return { changed, frac, crop: area < 0.6 ? crop : null, unchanged: false };
}

// 0-999 model coord -> pixels. Invalid input is null (caller errors) instead
// of silently clicking the top-left corner.
function toPx(v, offset, size) {
  const n = Number(v);
  if (!Number.isFinite(n) || !(size > 0)) return null;
  return offset + Math.round(Math.min(999, Math.max(0, n)) / 999 * (size - 1));
}
function fromPx(px, offset, size) {
  if (!Number.isFinite(px) || !(size > 1)) return null;
  return Math.round(Math.min(999, Math.max(0, (px - offset) / (size - 1) * 999)));
}
// Exact centre of a real control -> 0-999, or null when it is not on this
// display. fromPx clamps, which would turn a control on the next monitor
// into a click on this one's edge; the old (px-offset)/size also shifted
// every centre and dropped the last pixel column.
function normCentre(px, offset, size) {
  // Half-pixel tolerance: the last physical pixel at 125% converts back
  // to DIP 1919.2 on a 1920-wide display and is still that display.
  if (!Number.isFinite(px) || !(size > 1) || px < offset - 0.5 || px > offset + size - 0.5) return null;
  return Math.round((px - offset) / (size - 1) * 999);
}

// Cursor glide, mirrored exactly in Swift (Computer.swift). Duration grows
// with log distance (Fitts), not linearly: a short hop is near-instant, a
// cross-screen flight still lands in 72ms balanced / 44ms fast, and the
// click fires the moment the last step lands -- no settle sleep after it.
// easeOutCubic starts fast (no perceived lag) and decelerates into the
// exact centre with no overshoot to wait out. Steps every 8ms (125Hz, so
// 60Hz and 120Hz displays both get a fresh position each frame).
function glideMs(distance, fast) {
  if (!(distance > 2)) return 0;
  const ms = 14 + 24 * Math.log2(1 + distance / 160);
  return Math.round(Math.min(fast ? 44 : 72, ms * (fast ? 0.62 : 1)));
}
function glideSteps(from, to, fast, extraMs) {
  const dx = to.x - from.x, dy = to.y - from.y;
  const dist = Math.hypot(dx, dy);
  const ms = glideMs(dist, fast) + (extraMs > 0 && dist > 2 ? extraMs : 0);
  if (!ms) return [{ x: to.x, y: to.y, atMs: 0 }];
  const steps = Math.max(2, Math.round(ms / 8));
  const out = [];
  for (let i = 1; i <= steps; i++) {
    const t = i / steps, e = 1 - Math.pow(1 - t, 3);
    const pt = i === steps ? { x: to.x, y: to.y }
      : { x: Math.round(from.x + dx * e), y: Math.round(from.y + dy * e) };
    if (!out.length || out[out.length - 1].x !== pt.x || out[out.length - 1].y !== pt.y)
      out.push({ ...pt, atMs: Math.round(ms * t) });
  }
  out[out.length - 1] = { x: to.x, y: to.y, atMs: ms };
  return out;
}

// Tile regions covering the work area exactly (odd widths: the right/bottom
// region takes the extra pixel instead of leaving a 1px gap).
function regions(layout, wa) {
  // "top left" / "top-left" / Mac's quarters/maximize aliases: one
  // layout vocabulary on every platform, not a rejected guess.
  layout = String(layout || '').trim().toLowerCase().replace(/[\s-]+/g, '_')
    // "left half of screen" / "top-left corner" / "middle of the
    // screen": the tail names the surface, not a different layout.
    .replace(/_(?:of_)?(?:the_)?(?:screen|window|corner)$/, '');
  layout = { quarters: 'quadrants', grid: 'quadrants', '2x2': 'quadrants',
    split: 'halves', maximize: 'full', maximise: 'full', maximized: 'full',
    fullscreen: 'full', full_screen: 'full',
    // "topleft" / "left half" is how people say it; rejecting it burned
    // a turn teaching top_left (all platforms, same aliases).
    topleft: 'top_left', topright: 'top_right',
    bottomleft: 'bottom_left', bottomright: 'bottom_right',
    left_half: 'left', half_left: 'left', right_half: 'right',
    half_right: 'right', top_half: 'top', half_top: 'top',
    bottom_half: 'bottom', half_bottom: 'bottom',
    // Thirds are the ultrawide split people ask for ("left third").
    third_left: 'left_third', third_center: 'center_third',
    centre_third: 'center_third', third_right: 'right_third',
    two_thirds_left: 'left_two_thirds',
    two_thirds_right: 'right_two_thirds',
    // "put it in the center" / "top third" / "upper left" is how
    // people say it; rejecting it burned a turn teaching the names.
    centre: 'center', middle: 'center', centered: 'center',
    centred: 'center', upper_left: 'top_left', upper_right: 'top_right',
    lower_left: 'bottom_left', lower_right: 'bottom_right',
    top_left_quarter: 'top_left', top_right_quarter: 'top_right',
    bottom_left_quarter: 'bottom_left',
    bottom_right_quarter: 'bottom_right',
    // Compass names people use for corners/halves.
    north: 'top', south: 'bottom', east: 'right', west: 'left',
    upper: 'top', lower: 'bottom',
    nw: 'top_left', ne: 'top_right', sw: 'bottom_left', se: 'bottom_right',
    north_west: 'top_left', north_east: 'top_right',
    south_west: 'bottom_left', south_east: 'bottom_right',
    northwest: 'top_left', northeast: 'top_right',
    southwest: 'bottom_left', southeast: 'bottom_right',
    // "left 2/3" / "right 1/3" is how people write the thirds.
    'left_2/3': 'left_two_thirds', 'right_2/3': 'right_two_thirds',
    'left_1/3': 'left_third', 'center_1/3': 'center_third',
    'centre_1/3': 'center_third', 'right_1/3': 'right_third',
    'top_1/3': 'top_third', 'bottom_1/3': 'bottom_third',
    'top_2/3': 'top_two_thirds', 'bottom_2/3': 'bottom_two_thirds',
    left_quarter: 'left_1/4', right_quarter: 'right_1/4',
    top_quarter: 'top_1/4', bottom_quarter: 'bottom_1/4',
    left_three_quarters: 'left_3/4', right_three_quarters: 'right_3/4',
    top_three_quarters: 'top_3/4', bottom_three_quarters: 'bottom_3/4',
    // "left side" / "center half" / "entire screen" said plainly.
    left_side: 'left', right_side: 'right', top_side: 'top',
    bottom_side: 'bottom', center_half: 'center', middle_half: 'center',
    centre_half: 'center', entire_screen: 'full', whole_screen: 'full',
    // "upper half" / "first third" / "side by side" / "2 columns"
    // said plainly; rows are the horizontal split halves are not.
    upper_half: 'top', lower_half: 'bottom',
    left_column: 'left', right_column: 'right',
    first_third: 'left_third', second_third: 'center_third',
    third_third: 'right_third', last_third: 'right_third',
    left_one_third: 'left_third', right_one_third: 'right_third',
    center_one_third: 'center_third', centre_one_third: 'center_third',
    side_by_side: 'halves', '2_columns': 'halves',
    two_columns: 'halves', '3_columns': 'thirds',
    three_columns: 'thirds', '2_rows': 'rows', two_rows: 'rows',
    stacked: 'rows', vertical_halves: 'halves', whole: 'full',
    entire: 'full',
    horizontal_halves: 'rows', whole_window: 'full',
    entire_window: 'full', full_window: 'full',
    maximize_window: 'full', maximise_window: 'full',
    top_centre: 'top_center', top_middle: 'top_center',
    bottom_centre: 'bottom_center', bottom_middle: 'bottom_center',
    left_centre: 'left_center', left_middle: 'left_center',
    right_centre: 'right_center', right_middle: 'right_center',
    // "leftmost third" / "split screen left" / "left edge" / "pip" /
    // "upper third" / "first column" / "vertical split" / "main left"
    // / "center 50%" said plainly (all platforms, same aliases).
    leftmost_third: 'left_third', rightmost_third: 'right_third',
    split_screen_left: 'left', split_screen_right: 'right',
    half_screen_left: 'left', half_screen_right: 'right',
    quarter_screen_top_left: 'top_left',
    quarter_screen_top_right: 'top_right',
    quarter_screen_bottom_left: 'bottom_left',
    quarter_screen_bottom_right: 'bottom_right',
    left_edge: 'left', right_edge: 'right', top_edge: 'top',
    bottom_edge: 'bottom', upper_third: 'top_third',
    lower_third: 'bottom_third', middle_row: 'middle_third',
    center_row: 'middle_third', centre_row: 'middle_third',
    first_column: 'left_third', second_column: 'center_third',
    third_column: 'right_third', first_row: 'top_third',
    second_row: 'middle_third', third_row: 'bottom_third',
    grid_2x2: 'quadrants', four_corners: 'quadrants', columns: 'thirds',
    vertical_split: 'halves', horizontal_split: 'rows',
    split_vertically: 'halves', split_horizontally: 'rows',
    left_and_right: 'halves', top_and_bottom: 'rows',
    main_left: 'left_two_thirds', main_right: 'right_two_thirds',
    big_left: 'left_two_thirds', big_right: 'right_two_thirds',
    small_left: 'left_third', small_right: 'right_third',
    'center_50%': 'center', 'middle_50%': 'center', 'centre_50%': 'center',
    center_half_width: 'center', half_width_center: 'center',
    full_height_left: 'left', full_height_right: 'right',
    full_width_top: 'top', full_width_bottom: 'bottom',
    picture_in_picture: 'pip', small_corner: 'pip',
    bottom_right_small: 'pip',
    }[layout] || layout;
  // "left 40%" / "right 60 percent" / "left 1/4" is how people split
  // an ultrawide; rejecting it burned a turn teaching thirds.
  // "50% left" is the same split said percent-first.
  const pct = layout.match(/^(left|right|top|bottom)_(\d{1,3})(%|_percent)$/) ||
    (() => { const m =
        layout.match(/^(\d{1,3})(%|_percent)_(left|right|top|bottom)$/);
        return m && [m[0], m[3], m[1], m[2]]; })();
  const frac = layout.match(/^(left|right|top|bottom)_(\d)\/(\d)$/) ||
    // "3/4 left" is the same split said fraction-first (like 50% left).
    (() => { const m = layout.match(/^(\d)\/(\d)_(left|right|top|bottom)$/);
      return m && [m[0], m[3], m[1], m[2]]; })();
  const share = pct ? +pct[2] / 100
    : frac && +frac[3] > 0 ? +frac[2] / +frac[3] : null;
  if (share != null) {
    if (!(share > 0 && share < 1)) return null;
    const side = (pct || frac)[1];
    const w = Math.floor(wa.width * share), h = Math.floor(wa.height * share);
    return side === 'left' ? [[wa.x, wa.y, w, wa.height]]
      : side === 'right' ? [[wa.x + wa.width - w, wa.y, w, wa.height]]
      : side === 'top' ? [[wa.x, wa.y, wa.width, h]]
      : [[wa.x, wa.y + wa.height - h, wa.width, h]];
  }
  const hw = Math.floor(wa.width / 2), hh = Math.floor(wa.height / 2);
  const tw = Math.floor(wa.width / 3), th = Math.floor(wa.height / 3);
  const rw = wa.width - hw, rh = wa.height - hh;
  const tl = [wa.x, wa.y, hw, hh], tr = [wa.x + hw, wa.y, rw, hh];
  const bl = [wa.x, wa.y + hh, hw, rh], br = [wa.x + hw, wa.y + hh, rw, rh];
  return {
    quadrants: [tl, tr, bl, br],
    rows: [[wa.x, wa.y, wa.width, hh], [wa.x, wa.y + hh, wa.width, rh]],
    // Edge-centred half-size windows ("top middle", "left center").
    top_center: [[wa.x + Math.floor(hw / 2), wa.y, hw, hh]],
    bottom_center: [[wa.x + Math.floor(hw / 2), wa.y + hh, hw, hh]],
    left_center: [[wa.x, wa.y + Math.floor(hh / 2), hw, hh]],
    right_center: [[wa.x + hw, wa.y + Math.floor(hh / 2), rw, hh]],
    halves: [[wa.x, wa.y, hw, wa.height], [wa.x + hw, wa.y, rw, wa.height]],
    left: [[wa.x, wa.y, hw, wa.height]], right: [[wa.x + hw, wa.y, rw, wa.height]],
    top: [[wa.x, wa.y, wa.width, hh]], bottom: [[wa.x, wa.y + hh, wa.width, rh]],
    top_left: [tl], top_right: [tr], bottom_left: [bl], bottom_right: [br],
    thirds: [[wa.x, wa.y, tw, wa.height],
      [wa.x + tw, wa.y, tw, wa.height],
      [wa.x + 2 * tw, wa.y, wa.width - 2 * tw, wa.height]],
    left_third: [[wa.x, wa.y, tw, wa.height]],
    center_third: [[wa.x + tw, wa.y, tw, wa.height]],
    right_third: [[wa.x + 2 * tw, wa.y, wa.width - 2 * tw, wa.height]],
    left_two_thirds: [[wa.x, wa.y, 2 * tw, wa.height]],
    right_two_thirds: [[wa.x + tw, wa.y, wa.width - tw, wa.height]],
    top_third: [[wa.x, wa.y, wa.width, th]],
    middle_third: [[wa.x, wa.y + th, wa.width, th]],
    bottom_third: [[wa.x, wa.y + 2 * th, wa.width, wa.height - 2 * th]],
    top_two_thirds: [[wa.x, wa.y, wa.width, 2 * th]],
    bottom_two_thirds: [[wa.x, wa.y + th, wa.width, wa.height - th]],
    // Picture-in-picture: quarter-size, bottom-right corner.
    pip: [[wa.x + wa.width - Math.floor(wa.width / 4),
      wa.y + wa.height - Math.floor(wa.height / 4),
      Math.floor(wa.width / 4), Math.floor(wa.height / 4)]],
    // Centered half-size window (Rectangle-style "center").
    center: [[wa.x + Math.floor(hw / 2), wa.y + Math.floor(hh / 2),
      hw, hh]],
    full: [[wa.x, wa.y, wa.width, wa.height]],
  }[layout] || null;
}

// Settle before observing, per tool. Short because observe verifies (diff /
// control fingerprint) and an unchanged screen earns one longer re-look in
// main, instead of every action paying the worst case up front.
const SETTLE = { click: 50, double_click: 80, triple_click: 80, right_click: 50,
  middle_click: 50, click_named: 50, move: 0, type: 25, hotkey: 35,
  press_key: 35, scroll: 70, drag_and_drop: 80, open_app: 250, navigate: 250,
  tile_windows: 100, look_again: 0, wait: 0, browser_open: 0, browser_click: 0,
  browser_type: 0, browser_read: 0,
  // Self-verifying tools (NO_SHOT below): a failed one earns an observe,
  // but settling first was 80ms of nothing before that picture.
  write: 0, highlight: 0, clear_annotations: 0, confirm: 0, save_routine: 0,
  get_routine: 0, list_routines: 0, get_clipboard: 0, set_clipboard: 0,
  history: 0, undo: 0, save_screenshot: 0, key_down: 0, key_up: 0,
  schedule_routine: 0, list_schedules: 0, cancel_schedule: 0, demo: 0,
  list_files: 0, find_files: 0, move_file: 0, make_folder: 0, trash_file: 0,
  read_file: 0, list_displays: 0, look_region: 0, end_call: 0 };
function settleMs(name, mode) {
  const scale = mode === 'fast' ? 0.45 : 1;
  return Math.round((SETTLE[name] ?? 80) * scale);
}

// Tools whose result already describes the outcome (browser page text,
// file listing, confirm verdict): observing after them only re-sends a
// picture the model does not need. Panels mirror Mac changesNothing.
const NO_SHOT = ['write', 'highlight', 'clear_annotations', 'confirm',
  'save_routine', 'get_routine', 'list_routines', 'get_clipboard',
  'set_clipboard', 'browser_read', 'browser_open', 'browser_click',
  'browser_type', 'history', 'undo', 'save_screenshot', 'key_down',
  'key_up', 'schedule_routine', 'list_schedules', 'cancel_schedule',
  'demo', 'list_files', 'find_files', 'move_file', 'make_folder',
  'trash_file', 'read_file', 'list_displays', 'end_call'];
// Which call (if any) earns the post-batch observe. Only the LAST call
// counts: [click, browser_click] used to observe anyway because an
// earlier call acted, re-sending a screenshot after the browser result
// already verified the page. A failed step always earns the picture.
function observeAfter(names, failedName) {
  if (failedName) return failedName;
  const last = (names || [])[names.length - 1];
  return last && !NO_SHOT.includes(last) ? last : null;
}
// Acting tools whose unchanged screen means the action missed: observe
// forces the picture + retry hint instead of "unchanged". One list for
// Linux/Windows (Mac mirrors): the per-platform copies drifted (Windows
// missed scroll, Linux missed triple/middle/drag, Mac missed type/scroll).
const MISSED_CLICK = ['click', 'double_click', 'triple_click', 'right_click',
  'middle_click', 'click_named', 'press_key', 'hotkey', 'type', 'scroll',
  'drag_and_drop'];
const missedClick = (name) => MISSED_CLICK.includes(name);

// Snap a model pixel guess to the nearest known element centre within
// 30px: AX/UIA centres are exact, picture guesses land a few px off.
// x/y and controls are 0-999; widthPx/heightPx are the display size.
function snapPoint(x, y, controls, widthPx, heightPx) {
  const rx = 30 / Math.max(widthPx, 1) * 999, ry = 30 / Math.max(heightPx, 1) * 999;
  let best = null, bestD = Infinity;
  for (const c of controls || []) {
    const dx = c.x - x, dy = c.y - y;
    if (Math.abs(dx) > rx || Math.abs(dy) > ry) continue;
    const d = dx * dx + dy * dy;
    if (d < bestD) { bestD = d; best = c; }
  }
  return best ? { x: best.x, y: best.y } : { x, y };
}

// Pause BETWEEN batch steps, only where the next step would race a
// context change (app/window/page still arriving). Mac mirrors this;
// panels settled only after the batch, so [open_app, click] clicked the
// old screen. Ordinary click/type chains pay nothing extra.
function stepSettleMs(name, args, mode) {
  const a = args || {};
  const enter = a.press_enter ||
    /(^|\+)(enter|return)(\+|$)/i.test(String(a.key || a.keys || '').trim());
  const base = { open_app: 250, navigate: 250, go_back: 120,
    go_forward: 120, show_desktop: 120, tile_windows: 100 }[name]
    ?? (enter && ['type', 'press_key', 'hotkey'].includes(name) ? 120 : 0);
  return Math.round(base * (mode === 'fast' ? 0.45 : 1));
}

// Different-method second try, appended to unchanged/not-found results so
// the model switches approach instead of repeating the failed action.
function retryHint(name, outcome) {
  const hints = {
    click: 'try click_named with its label, Tab to it and press Enter, or scroll it fully into view and click its centre',
    click_named: 'look_again, then click by coordinates from the picture',
    browser_click: 'browser_read to see the exact labels, then browser_click the exact text or use the keyboard (Tab/Enter)',
    browser_type: 'click the field first, then type; or set_clipboard and paste with ctrl+v',
    type: 'set_clipboard the text and paste with ctrl+v, or click the field and type again',
    open_app: 'try the exe/binary name, or navigate to the web version',
    scroll: 'press PageDown, or drag the scrollbar',
    drag_and_drop: 'use cut/paste (ctrl+x, ctrl+v) or the app menu instead of dragging',
  };
  const what = outcome === 'unchanged'
    ? 'That changed nothing on screen. If that was expected, say done; otherwise do not repeat it the same way — '
    : 'That did not work — do not repeat it the same way; ';
  return what + (hints[name] || 'look_again and try a different target or method') + '.';
}

// CDP target list cache: /json/list was fetched on every browser tool call.
// Cache a few seconds, invalidate on error so a restarted Chrome is found.
function cdpTargetCache(fetchList, ttl = 4000, now = Date.now) {
  let at = -1e9, value = null, inflight = null, inflightGen = -1, gen = 0;
  return {
    async get() {
      if (value && now() - at < ttl) return value;
      // Concurrent callers share one /json/list fetch, not one each.
      if (!inflight || inflightGen !== gen) {
        // Invalidate during a fetch (Chrome restarted): the stale list
        // must neither repopulate the cache nor be served to a caller
        // who arrived after the invalidate — they get a fresh fetch.
        const mine = gen;
        inflightGen = mine;
        inflight = fetchList()
          .then((v) => { if (mine === gen) { value = v; at = now(); } return v; })
          .finally(() => { if (inflightGen === mine) inflight = null; });
      }
      return inflight;
    },
    invalidate() { value = null; at = -1e9; gen++; },
  };
}

// Did this tool result mean the step did not happen? Batches stop on these:
// a confirm the user cancelled, a label/field that was not found, or an
// ambiguous target must never let the next step (send/pay/delete/type)
// run anyway. Mac mirrors this list in Agent.swift.
function toolFailed(result) {
  const r = String(result ?? '').trim(); // 'cancelled\n' still stops the batch
  // Case-insensitive: "Error:" from a platform helper is still a failure
  // (but "cancelled schedule ..." is a success — exact match only).
  return r === 'cancelled' || r === 'canceled' ||
    /^(error:|failed:|failure:|not found|ambiguous|no field|partial:|no routine named|nothing matching|no fresh|cannot read|overlay gone)/i.test(r);
}

// Only http/https, parsed for real: the old regex accepted
// "https://exa mple.com" (host check matched a prefix) and reported
// "opening" for a URL no browser could load.
function webUrl(text) {
  let t = String(text ?? '').trim();
  if (!t) return null;
  // Copied from chat/markdown: "<example.com>" / "(example.com)" /
  // "\"example.com\"" is the URL inside the wrapping, and a trailing
  // comma/semicolon is sentence punctuation, not part of the page.
  // No '[': [::1] brackets are URL syntax, stripping loops forever.
  const wrap = { '<': '>', '(': ')', '{': '}', '"': '"', "'": "'" };
  if (wrap[t[0]] && t.endsWith(wrap[t[0]]) && t.length > 2)
    t = t.slice(1, -1).trim();
  t = t.replace(/[,;]+$/, '');
  // Spoken URL: "example dot com" / "google dot com slash search" /
  // "example . com" is how it is said out loud. Spaced dots only when
  // the tail is a real TLD, or "hello. world" becomes a fake host.
  if (/\s/.test(t)) {
    const spoken = t.replace(/\s+dot\s+/gi, '.')
      .replace(/\s+slash\s+/gi, '/');
    const collapsed = spoken.replace(/\s*\.\s+/g, '.')
      .replace(/\s+\.\s*/g, '.');
    const host = collapsed.split(/[/?#]/)[0];
    const tld = (host.split('.').pop() || '').toLowerCase();
    if (!/\s/.test(host) && host.includes('.') &&
        (/\s+dot\s+/i.test(t) && /^[a-z]{2,}$/.test(tld) ||
        /^(?:[a-z]{2}|com|net|org|edu|gov|mil|int|info|biz|name|pro|museum|travel|asia|mobi|tel|app|dev|page|site|online|tech|xyz|store|shop|cloud|blog|news|art|live|media|network|services|solutions|space|studio|systems|today|tools|video|website|wiki|zone|academy|center|city|clinic|codes|coffee|community|company|digital|email|group|life|photography|agency)$/.test(tld)))
      t = collapsed;
  }
  // A space in the path ("example.com/my file") is a typed URL, not a
  // bad host; a space before the first /?# means two words, refused.
  if (/\s/.test(t)) {
    const cut = t.search(/[/?#]/);
    if (cut < 0 || /\s/.test(t.slice(0, cut))) return null;
    t = t.replace(/\s/g, '%20');
  }
  // "example.com\path" is a Windows-typed URL, not a bad host; a
  // leading \\ is a UNC share, never a web page.
  if (t.startsWith('\\\\')) return null;
  // Only host\path converts: "example.com\@evil.com" is the classic
  // authority-confusion trick and stays refused.
  if (t.includes('\\') &&
      !/^(https?:\/\/)?[^\/?#@\\]+\\(?![@])/.test(t)) return null;
  t = t.replace(/\\/g, '/');
  // "/path" / "https:///path" has no host: URL() invents host "path"
  // and the browser opens a site nobody named.
  if (/^\/(?!\/)/.test(t) || /^https?:\/\/\//i.test(t) || /^\/\/\//.test(t))
    return null;
  // "localhost:3000" / "example.com:8080" is host:port, not a scheme:
  // only a colon not followed by a port number starts a scheme.
  // "tel:123" is a phone link, not host "tel" port 123 (same sms/callto).
  if (/^(tel|sms|callto|fax):/i.test(t)) return null;
  // Bare IPv6 loopback has colons but no scheme: "::1" / "::1:3000" is a
  // local dev server, not a scheme to reject (port included).
  if (/^::1(:\d+)?([/?#].*)?$/.test(t)) return webUrl('[::1]' + t.slice(3));
  // Bare IPv6 ("fe80::1", "2606:4700::6810:85e5") has colons but no
  // scheme: bracket it or the scheme check below refuses a real host.
  const v6 = t.match(/^([0-9a-f:.]+?)([/?#].*)?$/i);
  if (v6 && (v6[1].includes('::') ||
      (v6[1].match(/:/g) || []).length === 7))
    return webUrl('[' + v6[1] + ']' + (v6[2] || ''));
  const hasScheme = /^[a-z][a-z0-9+.-]*:(?!\d)/i.test(t);
  if (hasScheme && !/^https?:\/\//i.test(t)) return null; // https:example.com is not a URL to open
  const bare = t.replace(/^\/\//, ''); // //example.com means https://example.com
  // A local dev server is http, not https: "localhost:3000" opened as
  // https://localhost:3000 just fails TLS against the dev server.
  // LAN addresses and mDNS names are plain http too (router/NAS/dev box):
  // https://192.168.1.1 just fails TLS like localhost did.
  // Short IP forms browsers resolve too ("127.0.1", "192.168.1", bare
  // "0"), IPv4-mapped/ULA/link-local IPv6, and router suffixes (.lan /
  // .home / .internal) are LAN, not https sites.
  const local = /^(localhost|127(\.\d+){1,3}|0x7f[0-9a-f]*|0177(\.\d+){1,3}|10(\.\d+){1,3}|192\.168(\.\d+){1,2}|172\.(1[6-9]|2\d|3[01])(\.\d+){1,2}|0(\.0){0,3}|\[(::1|0:0:0:0:0:0:0:1|::ffff:(127\.\d+\.\d+\.\d+|7f[0-9a-f]{2}:[0-9a-f]+)|f[de][0-9a-f]{2}:[^\]]*|fe[89ab][0-9a-f]:[^\]]*)\]|[a-z0-9-]+(\.[a-z0-9-]+)*\.localhost\.?|localhost\.?|[a-z0-9_-]+(\.[a-z0-9_-]+)*\.(local|lan|home|internal|intranet|corp|localdomain|home\.arpa)\.?)([:\/?#]|$)/i.test(bare);
  const full = hasScheme ? t : (local ? 'http://' : 'https://') + bare;
  try {
    const u = new URL(full);
    // Embedded credentials would land in history summaries and logs.
    if (u.username || u.password) return null;
    if (u.port === '0') return null; // port 0 is not a place a browser can go
    // An explicit non-TLS port is a plain-http server: https://host:8080
    // fails TLS against it exactly like https://localhost:3000 did.
    // :443/:8443 are the TLS ports people actually type.
    if (!hasScheme && u.port && u.port !== '443' && u.port !== '8443')
      u.protocol = 'http:';
    // URL accepts "example..com" / "-bad.com" and the browser then fails:
    // reported "opening" for a host that can never resolve. Labels must
    // be non-empty (one trailing dot is a real FQDN), not start/end with
    // a hyphen, and fit DNS limits. Underscore stays (LAN names use it).
    if (!u.hostname.includes(':') && (u.hostname.length > 253 ||
        u.hostname.replace(/\.$/, '').split('.').some((l) =>
          // "(example.com)" / "exa,mple.com" parse as hosts but can
          // never resolve: labels are letters/digits/_/- only (IDN
          // arrives punycoded, LAN underscores stay).
          !/^[a-z0-9_-]+$/i.test(l) || l.length > 63 ||
          l.startsWith('-') || l.endsWith('-'))))
      return null;
    if (!(u.protocol === 'http:' || u.protocol === 'https:') || !u.hostname) return null;
    // Reserved names can never resolve (.invalid/.example, RFC 2606) and
    // .onion needs Tor this browser does not have: honest null beats
    // "opening" a page that only fails. A 1-letter TLD is not a TLD.
    // .test is local dev (Valet etc.): plain http like .local.
    const labels = u.hostname.replace(/\.$/, '').split('.');
    const tld = labels[labels.length - 1].toLowerCase();
    if (labels.length > 1 && (tld === 'invalid' || tld === 'example' ||
        tld === 'onion' || /^[a-z]$/.test(tld))) return null;
    if (!hasScheme && tld === 'test') u.protocol = 'http:';
    if (!hasScheme && u.protocol === 'https:') {
      // URL normalises integer/hex IPs ("2130706433" -> 127.0.0.1) the
      // regex above cannot see; a private address is plain http, and so
      // is a single-label LAN name ("printer" has no https cert, ever).
      // 100.64/10 is Tailscale, 169.254 link-local, 198.18 benchmarking.
      const ip = u.hostname.match(/^(\d+)\.(\d+)\.(\d+)\.(\d+)$/);
      const priv = ip && (+ip[1] === 10 || +ip[1] === 127 || +ip[1] === 0 ||
        (+ip[1] === 172 && +ip[2] >= 16 && +ip[2] <= 31) ||
        (+ip[1] === 192 && +ip[2] === 168) ||
        (+ip[1] === 100 && +ip[2] >= 64 && +ip[2] <= 127) ||
        (+ip[1] === 169 && +ip[2] === 254) ||
        (+ip[1] === 198 && (+ip[2] === 18 || +ip[2] === 19)));
      // Expanded/mapped IPv6 the regex cannot see: URL normalises
      // [0:0:0:0:0:0:0:1] to ::1 and [::ffff:192.168.1.1] to
      // ::ffff:c0a8:101 — private either way, plain http.
      const h6 = u.hostname.toLowerCase().replace(/^\[|\]$/g, ''); // Node keeps brackets
      const mapped = h6.match(/^::ffff:([0-9a-f]{1,4}):[0-9a-f]{1,4}$/);
      const m1 = mapped ? parseInt(mapped[1], 16) >> 8 : -1;
      const m2 = mapped ? parseInt(mapped[1], 16) & 255 : -1;
      const priv6 = h6 === '::1' || h6 === '::' ||
        /^f[cd][0-9a-f]{2}:/.test(h6) || /^fe[89ab][0-9a-f]:/.test(h6) ||
        (mapped && (m1 === 10 || m1 === 127 || m1 === 0 ||
          (m1 === 172 && m2 >= 16 && m2 <= 31) ||
          (m1 === 192 && m2 === 168) ||
          (m1 === 100 && m2 >= 64 && m2 <= 127) ||
          (m1 === 169 && m2 === 254)));
      if (priv || priv6 || (!u.hostname.includes('.') && !u.hostname.includes(':')))
        u.protocol = 'http:';
    }
    return u.href;
  } catch { return null; }
}

// Is a browser_open / navigating click done loading? URL changed + parsed,
// or (same-URL reload, text-less page) complete after a short grace — the
// old check waited the full 4s poll for both. State is JSON from the page,
// so a '|' in the URL cannot shift the fields.
// First-text probe, not innerText.length: innerText forces layout of the
// whole page on every 50ms poll (~29ms cold on a big page); a TreeWalker
// stops at the first real text node. Script/style text does not count.
const pageStateJs = `JSON.stringify([location.href,document.readyState,(()=>{if(!document.body)return 0;const w=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);let n;while(n=w.nextNode()){const p=n.parentElement;if(p&&/^(SCRIPT|STYLE|NOSCRIPT)$/.test(p.tagName))continue;if(n.textContent.trim())return 1}return 0})()])`;
function pageReady(state, before, poll) {
  let href, ready, len;
  try { [href, ready, len] = JSON.parse(state); } catch { return false; }
  if (ready === 'loading') return false;
  if (href !== before) return len > 0 || ready === 'complete';
  return poll >= 6 && ready === 'complete';
}

// OmniParser ran on a diff crop: its 0-999 coords are crop-relative, remap
// to full-screen or click_named lands in the wrong place.
function remapIcons(icons, crop) {
  if (!crop) return icons || [];
  return (icons || []).map((c) => ({ ...c,
    x: Math.round((crop.x0 + c.x / 999 * (crop.x1 - crop.x0)) * 999),
    y: Math.round((crop.y0 + c.y / 999 * (crop.y1 - crop.y0)) * 999) }));
}

// OmniParser servers return either {label,x,y} or the real OmniParser
// shape {content,bbox:[x1,y1,x2,y2]} (normalized). Accept both; centre of
// the box is the click point. Low-confidence detections are dropped.
function normalizeIcons(raw) {
  const out = [];
  for (const e of (raw || []).slice(0, 80)) {
    const label = String(e?.label || e?.content || '').trim().slice(0, 60);
    if (!label || (e.confidence != null &&
        !(Number.isFinite(e.confidence) && e.confidence >= 0.3))) continue;
    let x = e.x, y = e.y;
    if ((x == null || y == null) && Array.isArray(e.bbox) && e.bbox.length === 4) {
      x = (e.bbox[0] + e.bbox[2]) / 2; y = (e.bbox[1] + e.bbox[3]) / 2;
    }
    if (!Number.isFinite(x) || !Number.isFinite(y)) continue;
    // {x,y} is 0-999 here; only a fractional pair is normalized 0-1.
    // Integer 1,1 is the top-left corner, not bottom-right (999,999).
    if (x >= 0 && x <= 1 && y >= 0 && y <= 1 &&
        (!Number.isInteger(x) || !Number.isInteger(y))) { x *= 999; y *= 999; }
    out.push({ label, x: Math.round(Math.min(999, Math.max(0, x))),
      y: Math.round(Math.min(999, Math.max(0, y))) });
  }
  return cleanControls(out, 60);
}

const ytSearchUrl = (q) =>
  'https://www.youtube.com/results?search_query=' + encodeURIComponent(String(q ?? '')).replace(/%20/g, '+');

// --- In-page JS for browser tools (one CDP eval, awaitPromise) ---
// Click: scored match over visible+enabled controls, then wait in-page for
// the DOM to change and go quiet (50ms) up to 400ms — fast pages return in
// ~60ms with verification text, instead of a fixed 400ms sleep + second eval.
// Open shadow roots hide real buttons/fields from querySelectorAll
// (web components); walk them too. Closed roots stay unreachable, honestly.
const COLLECT_JS = `const collect=sel=>{const out=[],seen=new Set();const walk=root=>{root.querySelectorAll(sel).forEach(e=>{if(!seen.has(e)){seen.add(e);out.push(e)}});root.querySelectorAll('*').forEach(e=>{if(e.shadowRoot)walk(e.shadowRoot)})};walk(document);return out;};`;
const CLICK_SEL = 'a,button,[role=button],[role=link],[role=tab],[role=menuitem],[role=menuitemcheckbox],[role=menuitemradio],[role=option],[role=treeitem],[role=checkbox],[role=radio],[role=switch],input[type=submit],input[type=button],input[type=reset],input[type=image],input[type=checkbox],input[type=radio],select,summary,[tabindex]:not([tabindex="-1"]),[onclick]';
const NORM_JS = `const norm=s=>{const k=String(s??'').trim().replace(/[\\uFE0F\\u{1F3FB}-\\u{1F3FF}]/gu,'');return {'✕':'close','✖':'close','×':'close','✗':'close','✘':'close','☰':'menu','▶':'play','⏵':'play','⏸':'pause','⏹':'stop','⏭':'next','⏮':'previous','🔍':'search','⚙':'settings','🏠':'home','⌂':'home','⬇':'download','⬆':'upload','🗑':'delete','✏':'edit','✎':'edit','⋯':'more','…':'more','⋮':'more','♥':'like','❤':'like','★':'favorite','☆':'favorite','🔒':'lock','🔓':'unlock','👁':'show','🙈':'hide','🎤':'microphone','🔊':'volume','🔇':'mute','⛶':'fullscreen','⎙':'print','↻':'refresh','⟳':'refresh','🔗':'link','📷':'camera','➕':'add','+':'add','➖':'remove','−':'remove','✓':'check','✔':'check','←':'back','→':'next','↑':'up','↓':'down','💾':'save','📋':'paste','✂':'cut','↩':'undo','↪':'redo','⌫':'backspace','⌦':'delete','⎋':'escape','↵':'enter','⭐':'favorite','🔎':'search','❌':'close','🛒':'cart','🔔':'notifications','✉':'email','📧':'email','📞':'call','📅':'calendar','⏰':'clock','💬':'messages','👤':'profile','📍':'location','🎵':'music','🔙':'back','🖨':'print','📤':'share','⏩':'forward','⏪':'rewind','🔁':'repeat','🔀':'shuffle','📁':'folder','📂':'folder','📄':'file','⚠':'warning','ℹ':'info','ⓘ':'info','👍':'like','👎':'dislike','🛑':'stop','⛔':'stop','✚':'add','＋':'add','－':'remove','🔕':'mute','📸':'camera','🎥':'video','📌':'pin','📎':'attach','🔖':'bookmark','🏡':'home','🔑':'password','🗝':'password','📥':'inbox','⏏':'eject','🔄':'refresh','♻':'recycle','✅':'check','☑':'check','➡':'next','⬅':'back','🔼':'up','🔽':'down','◀':'previous','⏯':'play','❓':'help','❗':'warning','📝':'edit','🖊':'edit','🌐':'web','🛠':'settings','🔧':'settings','👥':'people','📢':'notifications','🎧':'audio','⌨':'keyboard','🖱':'mouse','📩':'email','📨':'email','📦':'orders','🛍':'shop','💳':'payment','🏷':'tag','🎁':'rewards','💡':'tip','⏺':'record','🔴':'record','🌙':'night','🔆':'brightness','🔅':'dim','✈':'flight','🚫':'block','👆':'up','👇':'down','👈':'left','👉':'right','✋':'stop','🎙':'microphone','🖥':'display','💻':'computer','📱':'phone','☎':'call','🧭':'navigate','🛎':'notifications','⏲':'timer','🟢':'online','📊':'dashboard','📈':'chart','📉':'chart','🎬':'video','🔋':'battery','📶':'signal','🧾':'receipt','🗓':'calendar','📆':'calendar','🔌':'power','🔥':'trending','✨':'sparkles','🆕':'new','↖':'top left','↗':'top right','↘':'bottom right','↙':'bottom left','🗺':'map','🌍':'web','☀':'brightness','🔉':'volume','🔈':'volume','📹':'video','📺':'tv','🖼':'photo','🎨':'theme','📰':'news','💼':'work','💰':'money','🧮':'calculator','⏳':'wait','⌛':'wait','❎':'close','⚪':'offline','▲':'up','▼':'down','🔂':'repeat','📴':'off','🚪':'exit','🛟':'help','🏆':'rewards','🪟':'window','🎶':'music','📻':'radio','🔐':'lock','💌':'email','🗞':'news','🏦':'bank','💸':'payment','🔢':'numbers','🆗':'ok','➗':'divide','❔':'help','❕':'warning','🧺':'basket','🕒':'clock','🗂':'folder','🎫':'ticket','🎟':'ticket','🛡':'security','🧩':'extensions','🎯':'target','🆓':'free','🔝':'top','🔜':'soon','🆙':'up','🆒':'cool','🆔':'id','🅿':'parking','🆘':'sos','🆚':'versus','🏢':'office','🏫':'school','🏥':'hospital','🏨':'hotel','🏪':'store','🚗':'car','🚕':'taxi','🚌':'bus','🚆':'train','🚀':'launch','🚲':'bike','🏃':'run','🍔':'food','☕':'coffee','🎂':'birthday','🎉':'celebrate','🎮':'games','🎲':'random','🔦':'flashlight','🪙':'coin','💵':'cash','📬':'mailbox','🗳':'vote','🖌':'paint','📇':'contacts','🖇':'attach','🗃':'archive','🗄':'archive','🔨':'tools','⚖':'balance','⛓':'link','🧰':'tools','🧲':'magnet','🔬':'science','🔭':'telescope','📡':'wifi','💉':'medical','💊':'medicine','🩺':'doctor','🛗':'elevator','🪞':'mirror','🛏':'sleep','🪑':'chair','🚽':'toilet','🚿':'shower','🛁':'bath','🧹':'clean','🧼':'soap','🏧':'atm','♿':'accessibility','🚻':'restroom','🛂':'passport','🛄':'baggage','🚸':'children','🚳':'no bikes','🚭':'no smoking','📵':'no phone','🔞':'adult','↕':'up down','↔':'left right','🔃':'refresh','🔚':'end','🔛':'on','🎦':'cinema','📳':'vibrate','🟰':'equals','♾':'infinity','💱':'currency','💲':'money','⚕':'medical','🔱':'trident','📛':'badge','🔰':'beginner','⭕':'circle','©':'copyright','®':'registered','™':'trademark','🔟':'ten','🔠':'uppercase','🔡':'lowercase','🔣':'symbols','🔤':'letters','🅰':'a','🆎':'ab','🅱':'b','🆑':'clear','🆖':'ng','🅾':'o','🟠':'orange','🟡':'yellow','🔵':'blue','🟣':'purple','🟤':'brown','⚫':'black','⬛':'black','⬜':'white','🔶':'diamond','🔷':'diamond','🔺':'up','🔻':'down','💠':'diamond','🔘':'radio','⚽':'football','🏀':'basketball','🎸':'music','🧯':'extinguisher','📏':'ruler','🧪':'test','🧬':'dna','🛋':'sofa','🧴':'lotion','🪧':'sign','🚮':'trash','🚰':'water','🚹':'men','🚺':'women','🚼':'baby','🚾':'toilet','🛃':'customs','🛅':'luggage','⌚':'watch','⏱':'timer','🕰':'clock','🌡':'temperature','☂':'umbrella','🧳':'luggage','🎒':'backpack','👓':'glasses','🕶':'sunglasses','🧢':'cap','👕':'shirt','👟':'shoes','👜':'bag','🎓':'education','🏋':'gym','🧘':'yoga','🚴':'cycling','🏊':'swimming','🎾':'tennis','🏸':'badminton','🏏':'cricket','🥊':'boxing','♟':'chess','🃏':'cards','🎭':'theatre','🎼':'music','🎹':'piano','🥁':'drums','🎺':'trumpet','🎻':'violin','📽':'projector','🎞':'film','📟':'pager','📠':'fax','🕯':'candle','🪔':'lamp','💴':'money','💶':'money','💷':'money','🧻':'tissue','🪥':'toothbrush','🪒':'razor','🧽':'sponge','🧸':'teddy','🎈':'balloon','🎊':'celebrate','🥇':'gold','🏅':'medal','🎖':'medal','🎗':'ribbon','🎪':'circus','🤹':'juggle','🩰':'ballet','🧦':'socks','🧤':'gloves','🧣':'scarf','👗':'dress','👔':'tie','👠':'heels','🥾':'boots','🩴':'sandals','🎩':'hat','👑':'crown','💍':'ring','💎':'diamond','🧵':'thread','🪡':'needle','🧶':'yarn','🪢':'knot','🪜':'ladder','🧱':'brick','🪨':'rock','🪵':'wood','🛖':'hut','🏕':'camp','🏖':'beach','🏝':'island','🏜':'desert','🏔':'mountain','🌋':'volcano','🏞':'park','🌅':'sunrise','🌇':'sunset','🌃':'night','🌌':'galaxy','🌠':'star','☄':'comet','🌈':'rainbow','⛈':'storm','🌧':'rain','🌨':'snow','❄':'snow','☃':'snowman','⛄':'snowman','🌊':'wave','💧':'water',}[k]?.split(' ').map(t=>t.length<=3||/^(news|plus|yes|this|gas|bus|lens|atlas|canvas|alias|bias|chaos|iris|shoes|does|goes|toes|series|species|status|likes|loves|hates|follows|subscribes|unsubscribes|shares|saves|deletes|removes|blocks|reports|mutes|unmutes|favorites|favourites|bookmarks|followers|subscribers)$/.test(t)||/(?:ss|us|is)$/.test(t)?t:/(?:sses|xes|zes|ches|shes)$/.test(t)?t.slice(0,-2):t.endsWith('s')?t.slice(0,-1):t).join(' ')||k.toLowerCase().normalize('NFKC').normalize('NFD').replace(/[\\u0300-\\u036f]/g,'').replace(/ß/g,'ss').replace(/æ/g,'ae').replace(/œ/g,'oe').replace(/ø/g,'o').replace(/đ/g,'d').replace(/ł/g,'l').replace(/þ/g,'th').replace(/ð/g,'d').replace(/ħ/g,'h').replace(/ŧ/g,'t').replace(/ı/g,'i').replace(/ŋ/g,'n').replace(/(\\p{L})['’](\\p{L})/gu,'$1$2').replace(/&/g,' and ').replace(/[^\\p{L}\\p{N}]+/gu,' ').trim().split(' ').map(t=>({zero:'0',one:'1',two:'2',three:'3',four:'4',five:'5',six:'6',seven:'7',eight:'8',nine:'9',ten:'10',eleven:'11',twelve:'12',thirteen:'13',fourteen:'14',fifteen:'15',sixteen:'16',seventeen:'17',eighteen:'18',nineteen:'19',twenty:'20',thirty:'30',forty:'40',fifty:'50',sixty:'60',seventy:'70',eighty:'80',ninety:'90',first:'1',second:'2',third:'3',fourth:'4',fifth:'5',sixth:'6',seventh:'7',eighth:'8',ninth:'9',tenth:'10',eleventh:'11',twelfth:'12',thirteenth:'13',fourteenth:'14',fifteenth:'15',sixteenth:'16',seventeenth:'17',eighteenth:'18',nineteenth:'19',twentieth:'20'})[t]||t.replace(/^(\\d+)(?:st|nd|rd|th)$/,'$1')).filter((t,i,a)=>a.length<2||!/^(percent|rupees?|dollars?|rs|inr|usd|euros?|pounds?|yen|yuan)$/.test(t)).map(t=>t.length<=3||/^(news|plus|yes|this|gas|bus|lens|atlas|canvas|alias|bias|chaos|iris|shoes|does|goes|toes|series|species|status|virus|focus|bonus|campus|octopus|walrus|citrus|corpus|genus|opus|lotus|sinus|radius|cactus|fungus|nucleus|syllabus|stimulus|apparatus|consensus|census|diagnosis|crisis|thesis|analysis|emphasis|hypothesis|synopsis|oasis|ellipsis|metropolis|acropolis|parenthesis|likes|loves|hates|follows|subscribes|unsubscribes|shares|saves|deletes|removes|blocks|reports|mutes|unmutes|favorites|favourites|bookmarks|followers|subscribers)$/.test(t)||/(?:ss|us|is)$/.test(t)?t:/(?:sses|xes|zes|ches|shes)$/.test(t)?t.slice(0,-2):t.endsWith('s')?t.slice(0,-1):t).join(' ')};const bd=(c,i)=>!c[i]||c[i]===' '||!/^[a-z0-9]$/.test(c[i]);const wh=(c,q)=>{for(let i=c.indexOf(q);i>=0;i=c.indexOf(q,i+1))if((i===0||c[i-1]===' ')&&bd(c,i+q.length))return true;return false;};`;

function browserClickJs(label) {
  return `(async()=>{${NORM_JS}${COLLECT_JS}
  const w=norm(${JSON.stringify(String(label ?? ''))});
  if(!w)return 'error: no label given for browser_click';
  const vis=e=>{const r=e.getBoundingClientRect();if(r.width<2||r.height<2)return false;
    if(e.disabled||e.getAttribute('aria-disabled')==='true')return false;
    if(e.closest('[aria-hidden="true"],[inert]'))return false;
    const s=getComputedStyle(e);
    return s.display!=='none'&&s.visibility!=='hidden'&&+s.opacity>0.05;};
  const ws=w.includes(' ')?w.split(' ').sort((a,b)=>b.length-a.length):null;
  const wFlat=w.replace(/ /g,'');
  const SYN={star:'favorite',stars:'favorite',favourite:'favorite',favourites:'favorite',favorites:'favorite',heart:'favorite',mic:'microphone',notification:'notifications',message:'messages',setting:'settings',trash:'delete',bin:'delete',gear:'settings',preferences:'settings',house:'home',plus:'add',basket:'cart',bell:'notifications',mail:'email',prev:'previous',reload:'refresh',hamburger:'menu',chat:'messages',account:'profile',user:'profile',find:'search',pencil:'edit',cross:'close',photo:'camera',directory:'folder',document:'file',printer:'print',eye:'show',options:'more',forward:'next','log in':'sign in',login:'sign in','log out':'sign out',logout:'sign out',register:'sign up','create account':'sign up',okay:'ok',confirm:'ok',done:'check',cancel:'close',remove:'delete',modify:'edit',create:'add',new:'add',purchase:'checkout',buy:'checkout',pay:'checkout',reserve:'book',continue:'next',back:'previous','try again':'retry',expand:'show more',collapse:'show less',accept:'agree',reject:'decline',allow:'yes',submit:'send',copy:'paste',homepage:'home',phone:'call',like:'favorite',erase:'delete',lookup:'search',exit:'close',launch:'open',start:'play',hold:'pause',halt:'stop',alerts:'notifications',alert:'notifications',support:'help',sound:'volume',silence:'mute',magnify:'zoom in',duplicate:'copy',revert:'undo','place order':'checkout','shopping cart':'cart','my account':'profile','main page':'home',insert:'add',change:'edit',return:'back',follow: 'subscribe',unfollow: 'unsubscribe',bag: 'cart',recent: 'history',overview: 'dashboard',compose: 'write',respond: 'reply',attachment: 'attach',import: 'upload',export: 'download',faq: 'help',about: 'info',information: 'info',config: 'settings',prefs: 'settings',app: 'application',pic: 'picture',image: 'photo',vid: 'video',doc: 'document',msg: 'messages',notif: 'notifications',fav: 'favorite','wi fi': 'wifi','e mail': 'email',directions: 'map',maps: 'map',forecast: 'weather',alarm: 'timer',gps: 'location',wireless: 'wifi',speaker: 'audio',voice: 'microphone',drafts: 'draft',junk: 'spam',starred: 'favorite',tags: 'labels',category: 'categories',playlist: 'playlists','up next': 'queue',random: 'shuffle',loop: 'repeat',resume: 'play',skip: 'next',offer: 'discount',promo: 'coupon',cost: 'price',reviews: 'rating',comments: 'comment',flag: 'report',ban: 'block',dismiss: 'close',permit: 'allow',deny: 'decline','turn on': 'enable','turn off': 'disable',yeah: 'yes',nope: 'no','look up': 'search',locate: 'search',explore: 'browse',collection: 'library',main: 'home',me: 'profile',billing: 'payment',delivery: 'shipping',purchases: 'orders',voucher: 'gift card',proceed: 'continue',finish: 'check',complete: 'check',apply: 'save',choose: 'select',pick: 'select','see all': 'show all','view all': 'show all','load more': 'show more','read more': 'show more',less: 'show less',shrink: 'zoom out',get: 'install',upgrade: 'update',store: 'shop',stick: 'pin',bookmarks: 'saved',bookmark: 'saved',wishlist: 'saved',sent: 'outbox',cant: 'cannot',wont: 'will not',dont: 'do not',isnt: 'is not',arent: 'are not',didnt: 'did not',doesnt: 'does not',havent: 'have not',hasnt: 'has not',couldnt: 'could not',shouldnt: 'should not',wouldnt: 'would not',gonna: 'going to',wanna: 'want to',gotta: 'have to',kinda: 'kind of',sorta: 'sort of',dunno: 'do not know',gimme: 'give me',lemme: 'let me',outta: 'out of',dock:'taskbar',launcher:'dock','app drawer':'apps','show applications':'apps',activities:'overview',workspace:'desktop',reopen:'restore',incognito:'private','private window':'incognito','private browsing':'incognito','add ons':'extensions',plugins:'extensions',wallpaper:'background','log off':'sign out',restart:'reboot','airplane mode':'flight mode','do not disturb':'dnd','dark mode':'dark theme','light mode':'light theme','font size':'text size',subtitle:'captions',subtitles:'captions',cc:'captions','night light':'night mode','lock screen':'lock','shut down':'shutdown',screensaver:'screen saver','screen saver':'screensaver','actual size':'100','volume up':'louder','volume down':'quieter',unmute:'sound on','fast forward':'forward',lyrics:'words',artist:'singer',song:'track',episode:'chapter',rotate:'turn',flip:'mirror',crop:'trim',resize:'scale',opacity:'transparency',quality:'resolution',randomize:'shuffle','address bar':'url','search box':'search','new tab':'tab'};
  for(const k of Object.keys(SYN)){const fp=v=>v.split(' ').map(t=>t.length<=3||/^(news|plus|yes|this|gas|bus|lens|atlas|canvas|alias|bias|chaos|iris|shoes|does|goes|toes|series|species|status|likes|loves|hates|follows|subscribes|unsubscribes|shares|saves|deletes|removes|blocks|reports|mutes|unmutes|favorites|favourites|bookmarks|followers|subscribers)$/.test(t)||/(?:ss|us|is)$/.test(t)?t:/(?:sses|xes|zes|ches|shes)$/.test(t)?t.slice(0,-2):t.endsWith('s')?t.slice(0,-1):t).join(' ');const fk=fp(k),fv=fp(SYN[k]);if(fk!==k)delete SYN[k];SYN[fk]=fv;}
  const REV={};for(const k in SYN)(REV[SYN[k]]||=[]).push(k);
  const wSyn=SYN[w],wRev=[...(REV[w]||[]),...(wSyn?REV[wSyn]||[]:[])];
  let wMin=wFlat.length;if(wSyn)wMin=Math.min(wMin,wSyn.replace(/ /g,'').length);for(const a of wRev)wMin=Math.min(wMin,a.replace(/ /g,'').length);
  const score=c=>{if(!c)return 0;if(c===w)return 100;
    if(SYN[c]===w||wSyn===c||(SYN[c]&&SYN[c]===wSyn))return 90;
    if(c.length<wMin)return 0;
    if((c.includes(' ')||w.includes(' '))&&c.replace(/ /g,'')===wFlat)return 98;
    const p=Math.min(9,(c.length-w.length)/12);
    if(c.startsWith(w)&&bd(c,w.length))return 84-p;
    if(wh(c,w))return 72-p;
    if((wSyn&&wSyn!==w&&wh(c,wSyn))||wRev.some(a=>a!==w&&wh(c,a)))return 64-p;
    return ws&&ws.length>1&&ws.every(x=>wh(c,x))?42:0;};
  // Names: aria-label, aria-labelledby, associated <label> (checkbox/radio/
  // select have no text of their own), visible text, value, title. textContent
  // not innerText: innerText forces layout per element (~150ms on rich pages).
  // A select's textContent is every option, so it names itself by label only.
  const labText=e=>{const l=e.labels&&e.labels[0];if(!l)return '';
    const c=l.cloneNode(true);
    c.querySelectorAll('input,select,textarea,button').forEach(x=>x.remove());
    return c.textContent;};
  const names=e=>{const lab=labText(e);
    const by=(e.getAttribute('aria-labelledby')||'').split(/\\s+/)
      .map(id=>{const t=id&&document.getElementById(id);return t&&t.textContent;})
      .filter(Boolean).join(' ');
    // Icon-only button: its name lives on a nested img alt / child
    // aria-label, neither is in textContent — it was invisible.
    const base=[e.getAttribute('aria-label'),by,lab,
      e.tagName==='SELECT'?'':(e.textContent||'').slice(0,200),
      /^(submit|button|reset)$/.test(e.type||'')?e.value:'',
      e.placeholder,e.alt,e.title].filter(Boolean);
    // Icon query only when no real name: querySelector per candidate
    // on a rich page ate the prefilter saving.
    if(base.join(' ').trim().length<3&&e.querySelector){
      const icon=e.querySelector('img[alt],[aria-label]');
      if(icon)base.push(icon.alt||icon.getAttribute('aria-label'));}
    return base.filter(Boolean).map(norm);};
  // Cheap prefilter before names(): norm+label-clone per element cost
  // ~60ms on a 4000-button page, a lowercase includes probe is ~7ms.
  // Probe = first 3 chars of the first query word; non-ASCII on either
  // side (accents/CJK norm away) and aria-labelledby always score fully.
  // Longest word probes rarest: "the settings" probed "the" and scored
  // half the page. A scoring name contains every query word, so any
  // word is a safe probe; the longest fails fastest.
  const probe=(ws?ws[0]:w).slice(0,3);
  // Synonym labels contain none of the query words ("log in" vs the
  // Sign in button): probe the canonical and reverse forms too, or
  // the prefilter drops the very control scoring would pick.
  const probes=[probe];
  for(const k in SYN)if(k===w||SYN[k]===w)
    probes.push(k.slice(0,3),SYN[k].slice(0,3),k.replace(/ /g,'-').slice(0,3),SYN[k].replace(/ /g,'-').slice(0,3)); // "wi fi" label is "Wi-Fi" raw
  const maybe=e=>{if(e.getAttribute('aria-labelledby'))return true;
    let hay=((e.getAttribute('aria-label')||'')+' '+
      (e.labels&&e.labels[0]?e.labels[0].textContent:'')+' '+
      (e.tagName==='SELECT'?'':(e.textContent||'').slice(0,200))+' '+
      (e.value||'')+' '+(e.placeholder||'')+' '+(e.alt||'')+' '+(e.title||''))
      .toLowerCase();
    // Icon name (nested img alt / child aria-label) only where the
    // element has no real text of its own — querySelector per button
    // on a rich page would eat the probe saving.
    if(hay.trim().length<3&&e.querySelector){
      const icon=e.querySelector('img[alt],[aria-label]');
      if(icon)hay+=' '+((icon.alt||icon.getAttribute('aria-label')||'').toLowerCase());}
    return /[^\\x00-\\x7F]/.test(hay)||/[^\\x00-\\x7F]/.test(w)||
      probes.some(x=>hay.includes(x))||
      (w.includes('and')&&hay.includes('&'));}; // norm turns & into and
  const els=collect(${JSON.stringify(CLICK_SEL)})
    // A tabindex/onclick container wrapping half the page is not a button:
    // only short-text custom controls count, semantic ones always do.
    .filter(e=>!/^(BODY|HTML)$/.test(e.tagName)&&
      (e.matches('a,button,input,select,summary,[role]')||
       (e.textContent||'').trim().length<=160))
    .filter(maybe)
    .map(e=>{let bn='',bs=0;for(const n of names(e)){const s=score(n);
        if(s>bs){bs=s;bn=n;if(s===100)break;}}
      return{e,n:bn,s:bs};})
    .filter(o=>o.s>=42)
    // Custom checkboxes hide the input and show the label: click the label,
    // it toggles the same control. Disabled still refuses (vis checks it).
    .map(o=>{const lab=o.e.labels&&o.e.labels[0];
      o.t=vis(o.e)?o.e:(lab&&!o.e.disabled&&vis(lab)?lab:null);return o;})
    .filter(o=>o.t)
    .map(o=>{const r=o.t.getBoundingClientRect();
      return{...o,v:r.bottom>0&&r.top<innerHeight&&r.right>0&&r.left<innerWidth?0:1,
        cx:r.left+r.width/2,cy:r.top+r.height/2,a:r.width*r.height};})
    .sort((a,b)=>b.s-a.s||a.v-b.v||a.a-b.a);
  if(!els.length)return 'not found: '+${JSON.stringify(String(label ?? ''))};
  // Two equally good, both on screen, far apart: guessing clicks the wrong
  // one half the time (header Save vs footer Save). Say so, like click_named.
  if(els[1]&&els[1].s>=els[0].s-2&&!els[0].v&&!els[1].v&&
      Math.hypot(els[1].cx-els[0].cx,els[1].cy-els[0].cy)>80)
    return 'ambiguous: two "'+els[0].n+'" controls on screen — browser_read, then click by coordinates or a more specific label';
  const h=els[0].e,href=h.href||'';
  els[0].t.scrollIntoView({block:'center'});
  const before=location.href;
  let mutated=false,lastMut=0;
  const obs=new MutationObserver(()=>{mutated=true;lastMut=Date.now();});
  if(document.body)obs.observe(document.body,{subtree:true,childList:true,attributes:true,characterData:true});
  const root=els[0].t.getRootNode&&els[0].t.getRootNode();
  if(root&&root!==document)obs.observe(root,{subtree:true,childList:true,attributes:true,characterData:true});
  const state0=/^(checkbox|radio)$/.test(h.type||'')?h.checked
    :h.getAttribute('aria-checked')??h.getAttribute('aria-pressed')??h.getAttribute('aria-selected');
  h.focus&&h.focus();els[0].t.click();
  // A toggle that flipped is verified already: waiting 400ms for a DOM
  // mutation that may never come was the whole click latency.
  const state1=/^(checkbox|radio)$/.test(h.type||'')?h.checked
    :h.getAttribute('aria-checked')??h.getAttribute('aria-pressed')??h.getAttribute('aria-selected');
  if(state0!==state1&&state1!=null){obs.disconnect();
    return 'clicked '+els[0].n+(/^(checkbox|radio)$/.test(h.type||'')
      ?' (checked='+h.checked+')':' (pressed='+state1+')')+
      '\\n'+document.title+' | '+location.href+
      '\\n'+(document.body?document.body.innerText.slice(0,600):'');}
  if(h.tagName==='SELECT'){obs.disconnect();
    return 'clicked '+els[0].n+' (dropdown — browser_type this field with the option name to choose)';}
  if(h.hasAttribute('download')||h.target==='_blank'||
      /\\.(pdf|zip|txt|csv|docx?|xlsx?|png|jpe?g|mp[34]|exe|dmg|deb)(\\?|$)/i.test(href)){
    obs.disconnect(); // early return used to leak an observer per click
    return 'clicked '+els[0].n+(h.target==='_blank'?' (new tab)':' (download)');}
  if(href&&href.split('#')[0]!==before.split('#')[0]&&!href.startsWith('javascript:')){
    obs.disconnect();
    return 'clicked '+els[0].n+' (navigating)';}
  // Wait for change + 35ms quiet; while the button is disabled / its form
  // is aria-busy (async post in flight) keep waiting so the verify text below
  // shows the result, not the spinner. Caps keep a hung page from hanging us.
  const changed=await new Promise(res=>{const t0=Date.now();
    const tick=()=>{const busy=h.disabled||h.closest('[aria-busy="true"]');
      const quietFor=Date.now()-Math.max(lastMut,t0);
      if(location.href!==before)return res(true);
      if(mutated&&!busy&&quietFor>=35)return res(true);
      if(Date.now()-t0>(busy?1500:400))return res(mutated);
      setTimeout(tick,15);};
    setTimeout(tick,15);});
  obs.disconnect();
  const did=changed;
  const pressed=h.getAttribute('aria-pressed')??h.getAttribute('aria-checked');
  const checked=/^(checkbox|radio)$/.test(h.type||'')?' (checked='+h.checked+')'
    :pressed!=null?' (pressed='+pressed+')':'';
  return 'clicked '+els[0].n+checked+
    (did||checked?'':' (no page change seen)')+'\\n'+document.title+' | '+location.href+
    '\\n'+(document.body?document.body.innerText.slice(0,600):'');})()`;
}

// Type: scored field match (aria-label, label text, placeholder, name, id),
// React-safe value set + input/change events, verified before returning.
// A <select> field is set by option name (browser_type Country Japan).
function browserTypeJs(field, text) {
  return `(()=>{${NORM_JS}${COLLECT_JS}
  const w=norm(${JSON.stringify(String(field ?? ''))});
  const text=${JSON.stringify(String(text ?? ''))};
  const editable=e=>e&&(/^(INPUT|TEXTAREA)$/.test(e.tagName)&&!/^(checkbox|radio|file|submit|button|hidden|image|reset)$/.test(e.type||'')
    ||e.isContentEditable)&&!e.disabled&&!e.readOnly;
  const vis=e=>{const r=e.getBoundingClientRect();const s=getComputedStyle(e);
    return r.width>1&&r.height>1&&s.display!=='none'&&s.visibility!=='hidden'
      &&+s.opacity>0.05&&!e.closest('[aria-hidden="true"],[inert]');};
  let f=null;
  if(w){const lab=e=>{const l=(()=>{const el=e.labels&&e.labels[0];
        if(!el)return '';const c=el.cloneNode(true);
        c.querySelectorAll('input,select,textarea,button').forEach(x=>x.remove());
        return c.textContent;})();
      const by=(e.getAttribute('aria-labelledby')||'').split(/\\s+/)
        .map(id=>{const t=id&&document.getElementById(id);return t&&t.textContent;})
        .filter(Boolean).join(' ');
      // A field named only by autocomplete="email" / type=email (no
      // label, placeholder, name or id worth reading) was unmatchable.
      // Weak names: autocomplete/type must not tie an exact label
      // (type=email made "Email" vs "Email address" ambiguous again).
      const kind=/^(email|tel|url|search|number|date|time)$/.test(e.type||'')?e.type:'';
      return {names:[e.getAttribute('aria-label'),by,l,e.placeholder,e.name,e.id]
        .filter(Boolean).map(norm),
        weak:[e.getAttribute('autocomplete'),kind].filter(Boolean).map(norm)};};
    // Word bands only: mid-word contains typed into "username" for "name".
    // Each name scored alone, like browser_click: joining them made an
    // exact "Email" field tie with "Email address" and refuse both.
    const scored=collect('input,textarea,select,[contenteditable],[role=textbox],[role=searchbox],[role=combobox]')
      .filter(e=>editable(e)||e.type==='password'||(e.tagName==='SELECT'&&!e.disabled))
      .map(e=>{const L=lab(e);
        const score=n=>n===w?100:n.startsWith(w)&&bd(n,w.length)
          ?84-Math.min(9,(n.length-w.length)/12):wh(n,w)?72:0;
        const s=Math.max(0,...L.names.map(score),
          ...L.weak.map(n=>Math.min(72,score(n))));
        return{e,s};}).filter(o=>o.s>=72&&vis(o.e)).sort((a,b)=>b.s-a.s);
    // Two equally-good fields (billing vs shipping Email): typing into a
    // guessed one is worse than saying so, like ambiguous browser_click.
    if(scored[1]&&scored[1].s>=scored[0].s-2){
      const r1=scored[0].e.getBoundingClientRect(),r2=scored[1].e.getBoundingClientRect();
      if(Math.hypot(r1.left-r2.left,r1.top-r2.top)>80)
        return 'ambiguous: two fields match "'+w+'" — click the right one first, then browser_type with no field';}
    f=scored.length?scored[0].e:null;
    if(f&&f.type==='password')
      return 'error: that is a password field — ask the user to type it themselves';
    if(!f)return 'not found: field '+${JSON.stringify(String(field ?? ''))};}
  else f=document.activeElement&&document.activeElement.type==='password'
    ?document.activeElement
    :editable(document.activeElement)||document.activeElement?.tagName==='SELECT'
    ?document.activeElement:null;
  if(f&&f.type==='password')
    return 'error: that is a password field — ask the user to type it themselves';
  if(!f)return 'no field found — click the field first';
  // A role=textbox/combobox div that is not contentEditable matched the
  // selector but has no value setter — setting one threw a page error.
  if(!/^(INPUT|TEXTAREA|SELECT)$/.test(f.tagName)&&!f.isContentEditable)
    return 'error: that field is not editable — click it and type instead';
  f.focus();f.scrollIntoView({block:'center'});
  if(f.tagName==='SELECT'){
    const opts=[...f.options].filter(o=>!o.disabled);
    const t=norm(text);
    const scored=opts.map(o=>{const n=norm(o.text),v=norm(o.value);
      const s=n===t||v===t?100:t&&n.startsWith(t)&&bd(n,t.length)?84:t&&wh(n,t)?72:0;
      return{o,s};}).filter(x=>x.s>=72).sort((a,b)=>b.s-a.s);
    if(!scored.length)
      return 'error: no option "'+text+'" — options: '+
        opts.slice(0,20).map(o=>o.text.trim()).join(' | ');
    if(scored[1]&&scored[1].s>=scored[0].s-2)
      return 'ambiguous: options "'+scored[0].o.text.trim()+'" and "'+
        scored[1].o.text.trim()+'" both match — use the exact option name';
    f.value=scored[0].o.value;
    f.dispatchEvent(new Event('input',{bubbles:true}));
    f.dispatchEvent(new Event('change',{bubbles:true}));
    const got=f.options[f.selectedIndex];
    return got&&got.value===scored[0].o.value
      ?'selected: '+got.text.trim()
      :'error: dropdown did not take "'+text+'"';}
  // Programmatic set bypasses maxlength (real typing stops there): mimic
  // typing and say partial, or the form later rejects text we claimed typed.
  let capped=f.maxLength>0&&text.length>f.maxLength
    ?text.slice(0,f.maxLength):text;
  // Never split a surrogate pair at the cap (lone half = broken glyph).
  if(capped.length<text.length&&/[\uD800-\uDBFF]$/.test(capped))
    capped=capped.slice(0,-1);
  const set=v=>{const proto=f.tagName==='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto,'value').set.call(f,v);
    f.dispatchEvent(new Event('input',{bubbles:true}));
    f.dispatchEvent(new Event('change',{bubbles:true}));};
  if(f.isContentEditable){f.focus();document.execCommand('selectAll');
    document.execCommand('insertText',false,text);
    // Shadow-DOM editors: execCommand acts on the host document selection.
    if(String(f.innerText??'').trim()!==text.trim()){
      f.textContent=text;
      f.dispatchEvent(new Event('input',{bubbles:true}));}}
  else set(capped);
  let got=String(f.value??f.innerText??'');
  // Email/url accept any text as a value but fail form validation:
  // " a@b.com " / "example.com" claimed typed, then submit refused.
  if((got!==capped||f.type==='email'||f.type==='url')&&f.tagName==='INPUT'){
    // "24 Dec 2026" / "2:30 pm" / "1,000": convert what is unambiguous,
    // refuse the rest with the format instead of a vague mismatch.
    // 24/12/2026 is dd/mm in most of the world; only convert when the
    // first number cannot be a month, else it is ambiguous, not a guess.
    // "tomorrow" / "today" is how people say a date out loud.
    const rel=text.trim().toLowerCase();
    // "next monday" / "in 3 days" / "3 days ago" / "day after
    // tomorrow" is how people say a date out loud, like "tomorrow".
    const relDate=rel.replace(/\\s+\\d{1,2}[:.]\\d{2}\\s*(am|pm)?$/,'');
    const relM=relDate.match(/^(?:in (\\d{1,3}) days?|(\\d{1,3}) days? ago)$/);
    // "next week" / "in 2 weeks" / "2 weeks ago" / "next month" too.
    const relW=relDate.match(/^(?:in (\\d{1,2}) weeks?|(\\d{1,2}) weeks? ago)$/);
    const relExtra=relDate==='next week'?7:relDate==='last week'?-7
      :relDate==='next month'?30:relDate==='last month'?-30
      :relW?(relW[1]!=null?+relW[1]*7:-+relW[2]*7):null;
    const relDay=relDate.match(/^(?:next |this |on )?(sun|sunday|mon|monday|tue|tues|tuesday|wed|wednesday|thu|thur|thurs|thursday|fri|friday|sat|saturday)$/);
    const relD={today:0,tomorrow:1,yesterday:-1,'day after tomorrow':2}[relDate]
      ??(relM?(relM[1]!=null?+relM[1]:-+relM[2]):relExtra);
    const relIso=relD!=null||relDay?(()=>{const t2=new Date();
      if(relDay){const want={sun:0,sunday:0,mon:1,monday:1,tue:2,tues:2,
          tuesday:2,wed:3,wednesday:3,thu:4,thur:4,thurs:4,thursday:4,
          fri:5,friday:5,sat:6,saturday:6}[relDay[1]];
        t2.setDate(t2.getDate()+((want-t2.getDay()+7)%7||7));}
      else t2.setDate(t2.getDate()+relD);
      return t2.getFullYear()+'-'+String(t2.getMonth()+1).padStart(2,'0')+
        '-'+String(t2.getDate()).padStart(2,'0');})():null;
    const dm=text.match(/^(\\d{1,2})[/-](\\d{1,2})[/-](\\d{4}|\\d{2})$/);
    const dmy=dm&&+dm[1]>12&&+dm[2]>=1&&+dm[2]<=12
      ?(dm[3].length===2?'20'+dm[3]:dm[3])+'-'+dm[2].padStart(2,'0')+'-'+dm[1].padStart(2,'0'):null;
    const d=/[a-z]/i.test(text)?new Date(text.replace(/(\\d)(st|nd|rd|th)\\b/gi,'$1')):null;
    const iso=d&&!isNaN(d)?d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')+
      '-'+String(d.getDate()).padStart(2,'0'):null;
    const tm=text.match(/^(1[0-2]|0?[1-9])(?:[:.]([0-5]\\d))?\\s*(am|pm)$/i);
    // "half past 2" / "quarter to 3" / "2 o'clock" said out loud.
    const spokenT=(()=>{const s=rel.replace(/\\s+/g,' ');
      const HW={one:1,two:2,three:3,four:4,five:5,six:6,seven:7,eight:8,nine:9,ten:10,eleven:11,twelve:12};
      let m=s.match(/^(half|quarter) (past|to) (1[0-2]|0?[1-9]|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)(\\s*(am|pm))?$/);
      if(m){let h=(HW[m[3]]||+m[3])%12+(m[5]==='pm'?12:0);
        const mins=m[1]==='half'?30:15;
        const total=m[2]==='past'?h*60+mins:h*60-mins;
        const t=((total%1440)+1440)%1440;
        return String(Math.floor(t/60)).padStart(2,'0')+':'+
          String(t%60).padStart(2,'0');}
      m=s.match(/^(1[0-2]|0?[1-9]|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve) o'?clock(\\s*(am|pm))?$/);
      if(m)return String(((HW[m[1]]||+m[1])%12)+(m[3]==='pm'?12:0)).padStart(2,'0')+':00';
      return null;})();
    const t24=text.match(/^([01]?\\d|2[0-3])[:.]([0-5]\\d)(?::[0-5]\\d)?$/);
    const ym=text.match(/^(\\d{4})[/-](\\d{1,2})[/-](\\d{1,2})$/);
    const ymd=ym&&+ym[2]>=1&&+ym[2]<=12&&+ym[3]>=1&&+ym[3]<=31
      ?ym[1]+'-'+ym[2].padStart(2,'0')+'-'+ym[3].padStart(2,'0'):null;
    // "20261224" basic ISO is how dates arrive from other systems.
    const basic=text.match(/^(\\d{4})(\\d{2})(\\d{2})$/);
    const basicIso=basic&&+basic[2]>=1&&+basic[2]<=12&&+basic[3]>=1&&+basic[3]<=31
      ?basic[1]+'-'+basic[2]+'-'+basic[3]:null;
    const my=text.match(/^(0?[1-9]|1[0-2])[/-](\\d{4})$/);
    // datetime-local: "24/12/2026 2:30 pm" / "24 Dec 2026 14:30" —
    // only when day/month order is unambiguous, like date above.
    const dt=text.match(/^(\\d{1,2})[/-](\\d{1,2})[/-](\\d{4})[ T]+(\\d{1,2}):([0-5]\\d)\\s*(am|pm)?$/i);
    const dtDate=dt?(+dt[1]>12&&+dt[2]<=12?dt[3]+'-'+dt[2].padStart(2,'0')+'-'+dt[1].padStart(2,'0')
      :+dt[2]>12&&+dt[1]<=12?dt[3]+'-'+dt[1].padStart(2,'0')+'-'+dt[2].padStart(2,'0'):null):null;
    const dtTime=dt?(dt[6]?String((+dt[4]%12)+(dt[6].toLowerCase()==='pm'?12:0)).padStart(2,'0')
      :dt[4].padStart(2,'0'))+':'+dt[5]:null;
    const dtRel=relIso&&text.match(/(\\d{1,2})[:.]([0-5]\\d)\\s*(am|pm)?\\s*$/i);
    const dtIso=dtRel?relIso+'T'+String(dtRel[3]?(+dtRel[1]%12)+
        (dtRel[3].toLowerCase()==='pm'?12:0):+dtRel[1]).padStart(2,'0')+
        ':'+dtRel[2]
      :dtDate&&dtTime?dtDate+'T'+dtTime
      :iso&&d&&/\\d{1,2}:\\d{2}/.test(text)?iso+'T'+String(d.getHours()).padStart(2,'0')+
        ':'+String(d.getMinutes()).padStart(2,'0'):null;
    const COLORS={red:'#ff0000',green:'#008000',blue:'#0000ff',black:'#000000',
      white:'#ffffff',yellow:'#ffff00',orange:'#ffa500',purple:'#800080',
      pink:'#ffc0cb',brown:'#a52a2a',gray:'#808080',grey:'#808080',
      cyan:'#00ffff',magenta:'#ff00ff',lime:'#00ff00',navy:'#000080',
      teal:'#008080',maroon:'#800000',olive:'#808000',silver:'#c0c0c0',gold:'#ffd700',
      darkblue:'#00008b',lightblue:'#add8e6',darkgreen:'#006400',
      lightgreen:'#90ee90',darkred:'#8b0000',hotpink:'#ff69b4',
      skyblue:'#87ceeb',crimson:'#dc143c',coral:'#ff7f50',
      salmon:'#fa8072',khaki:'#f0e68c',beige:'#f5f5dc',ivory:'#fffff0',
      lavender:'#e6e6fa',violet:'#ee82ee',indigo:'#4b0082',
      turquoise:'#40e0d0',aqua:'#00ffff',fuchsia:'#ff00ff',
      limegreen:'#32cd32',slategray:'#708090',royalblue:'#4169e1',
      forestgreen:'#228b22',chocolate:'#d2691e',tomato:'#ff6347',
      orchid:'#da70d6',plum:'#dda0dd',sienna:'#a0522d',tan:'#d2b48c'};
    const rgb=text.match(/^rgb\\(\\s*(\\d{1,3})\\s*,\\s*(\\d{1,3})\\s*,\\s*(\\d{1,3})\\s*\\)$/i);
    const hex=text.match(/^#?([0-9a-f]{3}|[0-9a-f]{6})$/i);
    const color=COLORS[text.trim().toLowerCase().replace(/\\s+/g,'')]
      ||(rgb?'#'+rgb.slice(1).map(v=>Math.min(255,+v).toString(16).padStart(2,'0')).join('')
      :hex?'#'+(hex[1].length===3?hex[1].split('').map(c=>c+c).join(''):hex[1]).toLowerCase():null);
    // Week field: "week 52 of 2026" / a date -> ISO week YYYY-Www.
    const wk=text.match(/^week\\s*(\\d{1,2})(?:\\s*of)?\\s*(\\d{4})$/i)
      ||text.match(/^(\\d{4})\\s*week\\s*(\\d{1,2})$/i);
    const wkY=wk?(wk[1].length===4?wk[1]:wk[2]):null;
    const wkN=wk?(wk[1].length===4?wk[2]:wk[1]):null;
    const isoWeek=(ds)=>{const t2=new Date(ds+'T12:00:00');
      const day=(t2.getDay()+6)%7;t2.setDate(t2.getDate()-day+3);
      const y=t2.getFullYear();const first=new Date(y,0,4);
      const fd=(first.getDay()+6)%7;first.setDate(first.getDate()-fd+3);
      const w=1+Math.round((t2-first)/(7*864e5));
      return y+'-W'+String(w).padStart(2,'0');};
    const week=wk&&+wkN>=1&&+wkN<=53?wkY+'-W'+String(+wkN).padStart(2,'0')
      :(relIso||dmy||ymd||basicIso||iso)?isoWeek(relIso||dmy||ymd||basicIso||iso):null;
    // "50 percent" / "(1,000)" accounting / "₹500/-" / "500 rupees".
    const num=(()=>{let s=text.trim();
      // "1.5 lakh" / "50k" / "2 million": the amount people say out loud.
      const mag=s.match(/^[\\u20b9$\\u20ac\\u00a3]?\\s*([+-]?[\\d,]*\\.?\\d+)\\s*(lakhs?|crores?|k|thousand|million|billion)(\\s*(rupees?|rs\\.?|inr))?$/i);
      const fr=s.match(/^([+-]?\\d+)\\/(\\d+)$/);
      if(fr&&+fr[2])return String(Math.round(+fr[1]/+fr[2]*1e6)/1e6);
      // "fifty" / "two thousand" / "five hundred": said, not typed.
      const wn=(()=>{const W={zero:0,one:1,two:2,three:3,four:4,five:5,six:6,seven:7,eight:8,nine:9,ten:10,eleven:11,twelve:12,thirteen:13,fourteen:14,fifteen:15,sixteen:16,seventeen:17,eighteen:18,nineteen:19,twenty:20,thirty:30,forty:40,fifty:50,sixty:60,seventy:70,eighty:80,ninety:90};
        let toks=s.toLowerCase().replace(/-/g,' ').split(/\\s+/).filter(x=>x&&x!=='and');
        // "a hundred" / "minus five" / "fifty percent" / "500 rupees"
        // / "two point five" said out loud.
        let sign=1;
        if(toks[0]==='minus'||toks[0]==='negative'){sign=-1;toks=toks.slice(1);}
        toks=toks.filter(x=>!/^(percent|rupees?|dollars?|rs|inr|usd|euros?|pounds?)$/.test(x));
        const dot=toks.indexOf('point');
        const fracToks=dot>=0?toks.slice(dot+1):[];
        if(dot>=0)toks=toks.slice(0,dot);
        if((toks[0]==='a'||toks[0]==='an')&&toks.length>1)toks[0]='one';
        if(!toks.length||!toks.every(x=>W[x]!=null||/^(hundred|thousand|lakh|crore|million|billion)$/.test(x)))return null;
        let total=0,cur=0;
        for(const x of toks){if(W[x]!=null)cur+=W[x];
          else if(x==='hundred')cur=(cur||1)*100;
          else{total+=(cur||1)*{thousand:1e3,lakh:1e5,million:1e6,crore:1e7,billion:1e9}[x];cur=0;}}
        let out=total+cur;
        if(fracToks.length){if(!fracToks.every(x=>W[x]!=null&&W[x]<10))return null;
          out+=+('0.'+fracToks.map(x=>W[x]).join(''));}
        return String(sign*out);})();
      if(wn!=null)return wn;
      if(mag){const mult={lakh:1e5,lakhs:1e5,crore:1e7,crores:1e7,k:1e3,
          thousand:1e3,million:1e6,billion:1e9}[mag[2].toLowerCase()];
        return String(Math.round(parseFloat(mag[1].replace(/,/g,''))*mult*100)/100);}
      s=s
        .replace(/\\s*(percent|%)$/i,'')
        .replace(/\\s*(rupees?|rs\\.?|inr)$/i,'').replace(/\\/-$/,'');
      const neg=/^\\(.*\\)$/.test(s);
      s=s.replace(/[₹$€£¥,\\s()]/g,'');
      return neg&&s&&!s.startsWith('-')?'-'+s:s;})();
    const urlConv=(()=>{const s=text.trim()
      .replace(/\\s+dot\\s+/gi,'.').replace(/\\s+slash\\s+/gi,'/')
      .replace(/\\s+/g,'');
      if(/^https?:\\/\\//i.test(s))return s;
      if(/^localhost([:\\/?#]|$)/i.test(s))return 'http://'+s;
      return /^[^\\s]+\\.[^\\s]+$/.test(s)?'https://'+s:null;})();
    const conv=f.type==='date'?(relIso||dmy||ymd||basicIso||iso)
      :f.type==='month'?((ymd||basicIso)?(ymd||basicIso).slice(0,7):my?my[2]+'-'+my[1].padStart(2,'0')
        :(relIso||iso)?(relIso||iso).slice(0,7):null)
      :f.type==='week'?week
      // "john at gmail dot com" is how an address is said out loud.
      :f.type==='email'?text.trim().replace(/[\\[(]\\s*at\\s*[\\])]/gi,'@')
          .replace(/[\\[(]\\s*dot\\s*[\\])]/gi,'.').replace(/\\s+at\\s+/gi,'@')
          .replace(/\\s+dot\\s+/gi,'.').replace(/\\s+underscore\\s+/gi,'_')
          .replace(/\\s+hyphen\\s+/gi,'-').replace(/\\s+/g,'')
      :f.type==='url'?urlConv
      :f.type==='datetime-local'?dtIso
      :f.type==='time'?(rel==='noon'?'12:00':rel==='midnight'?'00:00'
        :spokenT?spokenT
        :tm?String((+tm[1]%12)+(tm[3].toLowerCase()==='pm'?12:0))
          .padStart(2,'0')+':'+(tm[2]||'00')
        :t24?t24[1].padStart(2,'0')+':'+t24[2]:null)
      :f.type==='color'?color
      // "₹1,00,000" / "$500" / "50%": the amount, not the decoration.
      :f.type==='number'||f.type==='range'?num:null;
    if(conv){set(conv);got=String(f.value??'');
      if(got===conv)return 'typed: '+got.slice(0,120);}}
  if(got===capped&&capped!==text)
    return 'partial: field holds first '+capped.length+
      ' chars (maxlength '+f.maxLength+'), the rest was not typed';
  const hint={date:'YYYY-MM-DD',time:'HH:MM (24h)',month:'YYYY-MM',
    week:'YYYY-Www','datetime-local':'YYYY-MM-DDTHH:MM',number:'a number',
    color:'#rrggbb'}[f.type];
  return (got===text||(f.isContentEditable&&got.trim()===text.trim()))?'typed: '+got.trim().slice(0,120)
    :'error: field now holds "'+got.slice(0,80)+'", not the text sent'+
      (hint?' — this '+f.type+' field needs '+hint:'');})()`;
}

// Page text plus the exact clickable labels (Mac read() parity: Win/Linux
// browser_read used to return text only, so the model guessed labels).
// Short reads (after a navigating click) skip the list to stay cheap.
const browserReadJs = (limit = 3000) => (limit = Math.min(20000, Math.max(0, limit | 0))) <= 800
  ? `document.title+' | '+location.href+'\\n'+(document.body?document.body.innerText.slice(0,${Math.max(0, limit | 0)}):'')`
  : `(()=>{${COLLECT_JS}const head=document.title+' | '+location.href+'\\n'+
    (document.body?document.body.innerText.slice(0,${limit | 0}):'');
  // Same targets browser_click/type can act on (custom tabindex, options,
  // shadow buttons, fields), same visibility rules: listing an opacity:0
  // ghost or hiding a duplicate "Save" sent the model into a refusal.
  const els=collect(${JSON.stringify(CLICK_SEL + ',input,textarea,[contenteditable],[role=textbox]')})
    .filter(e=>{if(e.type==='password'||e.type==='hidden'||e.disabled)return false;
      if(e.closest('[aria-hidden="true"]'))return false;
      const r=e.getBoundingClientRect();if(r.width<=1||r.height<=1)return false;
      const st=getComputedStyle(e);
      return st.display!=='none'&&st.visibility!=='hidden'&&+st.opacity>0.05;})
    .map(e=>{const lab=(()=>{const l=e.labels&&e.labels[0];if(!l)return '';
        const c=l.cloneNode(true);
        c.querySelectorAll('input,select,textarea,button').forEach(x=>x.remove());
        return c.textContent;})();
      let name=e.getAttribute('aria-label')||lab||
        (e.tagName==='SELECT'?'':(e.textContent||'').trim().slice(0,80))||
        e.placeholder||(/^(submit|button|reset)$/.test(e.type||'')?e.value:'')||
        e.alt||e.title||e.name||'';
      if(!name.trim()&&e.querySelector){
        const icon=e.querySelector('img[alt],[aria-label]');
        if(icon)name=icon.alt||icon.getAttribute('aria-label')||'';}
      return name.trim().replace(/\\s+/g,' ').slice(0,60);})
    .filter(Boolean);
  const counts=new Map();
  els.forEach(x=>counts.set(x,(counts.get(x)||0)+1));
  return head+'\\nClickable: '+[...counts].slice(0,60)
    .map(([x,n])=>n>1?x+' \u00d7'+n:x).join(' | ');})()`;

module.exports = { norm, scoreLabel, matchControl, cleanControls, mergeIcons,
  fingerprint, gridFor, diffBitmap, toPx, fromPx, normCentre, glideMs, glideSteps, regions, SETTLE, settleMs,
  retryHint, NO_SHOT, observeAfter, missedClick, snapPoint, stepSettleMs, cdpTargetCache, toolFailed, webUrl, pageStateJs, pageReady, remapIcons, normalizeIcons, ytSearchUrl, browserClickJs, browserTypeJs, browserReadJs };
