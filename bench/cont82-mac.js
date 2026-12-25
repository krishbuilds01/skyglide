// Cont82 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Benefactive/possibility/task wrapping (open youtube for me,
// mere liye youtube kholo, is it possible to open, simply
// scroll down) missed. Simply/sirf wake, streamlit/gradio/
// capcut/loom/stability ai sites.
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
function squeeze(text, mode) {
  let out = '';
  for (let i = 0; i < text.length;) {
    let end = i;
    while (end < text.length && text[end] === text[i]) end++;
    const run = end - i;
    const keep = mode === 'smart'
      ? ('aeioulsfz'.includes(text[i]) ? 2 : 1) : mode;
    out += text[i].repeat(run < 3 ? run : keep);
    i = end;
  }
  return out;
}
function squeezed(text) {
  const tries = [];
  for (const v of [squeeze(text, 'smart'), squeeze(text, 2),
                   squeeze(text, 1)])
    if (v !== text && !tries.includes(v)) tries.push(v);
  return tries;
}
const FILLERS = new Set(['um', 'uh', 'erm', 'hmm', 'please',
  'matlab', 'actually', 'basically', 'yaar', 'zara', 'toh', 'na',
  'ji']);
function deduped(text, depth = 0) {
  const words = text.split(' ');
  if (words.length < 2) return [];
  const collapsed = words.filter((w, i) => words[i - 1] !== w);
  const unstuttered = collapsed.filter((w, i) =>
    !(collapsed[i + 1] && collapsed[i + 1] !== w &&
      collapsed[i + 1].startsWith(w)));
  const restarted = [];
  for (let index = 0; index < words.length; index++) {
    let next = index + 1;
    while (next < words.length && FILLERS.has(words[next]) &&
           next - index <= 2) next++;
    if (next > index + 1 && next < words.length &&
        words[next] === words[index])
      restarted.push([...words.slice(0, index),
        ...words.slice(next)].join(' '));
  }
  if (words.length >= 4 && words.length % 2 === 0) {
    const half = words.length / 2;
    if (words.slice(0, half).join(' ') ===
        words.slice(half).join(' '))
      restarted.push(words.slice(0, half).join(' '));
  }
  // Cut-off restart: first try is a prefix of the restart.
  if (words.length >= 4) {
    for (let split = 2; split < words.length; split++) {
      if (split > words.length - split + 2) continue;
      const first = words.slice(0, split);
      const again = words.slice(split);
      const pairs = first.slice(0, again.length)
        .map((w, i) => [w, again[i]]);
      if (first[0] === again[0] &&
          pairs.every(([a, b]) => b.startsWith(a)) &&
          pairs.some(([a, b]) => a !== b))
        restarted.push(again.join(' '));
    }
  }
  // Trailing echo: phrase, then its own start again, cut off.
  for (let split = 1; split < words.length; split++) {
    const suffix = words.slice(split);
    if (suffix.length > split) continue;
    if (split === 1 && suffix[0] === words[0]) continue;
    if (suffix.every((w, i) => words[i].startsWith(w)) &&
        (suffix[0] === words[0] || suffix[0].length >= 2))
      restarted.push(words.slice(0, split).join(' '));
  }
  const defillered = words.filter(w =>
    !['um', 'uh', 'erm', 'hmm'].includes(w));
  if (defillered.length < words.length && defillered.length)
    restarted.push(defillered.join(' '));
  const dehedged = [];
  for (let i = 0; i < words.length;) {
    if (['you know', 'sort of', 'kind of', 'i guess']
        .includes(words.slice(i, i + 2).join(' '))) i += 2;
    else if (['like', 'well', 'basically', 'actually', 'matlab']
        .includes(words[i])) i++;
    else dehedged.push(words[i++]);
  }
  if (dehedged.length < words.length && dehedged.length)
    restarted.push(dehedged.join(' '));
  for (const phraseDrop of [false, true]) {
    const deurgent = [];
    for (let i = 0; i < words.length;) {
      const phrases = phraseDrop
        ? ['right now', 'right away', 'phir se', 'ek baar']
        : ['phir se', 'ek baar'];
      if (phrases.includes(words.slice(i, i + 2).join(' ')))
        i += 2;
      else if (['now', 'quickly', 'fast', 'asap', 'turant',
          'fauran', 'abhi', 'jaldi', 'again', 'ekdum', 'phir']
          .includes(words[i])) i++;
      else deurgent.push(words[i++]);
    }
    if (deurgent.length < words.length && deurgent.length)
      restarted.push(deurgent.join(' '));
  }
  const derequested = [];
  for (let i = 0; i < words.length;) {
    const phrases = [['would', 'you', 'be', 'so', 'kind', 'as', 'to'],
      ['would', 'it', 'be', 'possible', 'to'],
      ['be', 'so', 'kind', 'as', 'to'],
      ['i', 'was', 'hoping', 'you', 'could'],
      ['i', 'was', 'hoping', 'you', 'would'],
      ['i', 'was', 'hoping', 'you', 'can'],
      ['is', 'it', 'possible', 'to'],
      ['i', 'need', 'your', 'help', 'to'],
      ['need', 'your', 'help', 'to'],
      ['would', 'you', 'be', 'so', 'kind'],
      ['would', 'it', 'be', 'possible'],
      ['i', 'hope', 'you', 'can'], ['i', 'hope', 'you', 'could'],
      ['i', 'hope', 'you', 'will'], ['your', 'job', 'is', 'to'],
      ['your', 'task', 'is', 'to'], ['the', 'task', 'is', 'to'],
      ['is', 'it', 'possible'],
      ['do', 'you', 'mind', 'if', 'you'],
      ['as', 'a', 'favour'], ['as', 'a', 'favor'],
      ['do', 'you', 'mind'], ['mere', 'liye'],
      ['hamare', 'liye'], ['humare', 'liye'],
      ['aapke', 'liye'], ['for', 'me'], ['for', 'us'],
      ['listen', 'to', 'me'], ['excuse', 'me'],
      ['look', 'here'], ['hey', 'listen'], ['arey', 'suno'],
      ['arre', 'suno'], ['oh', 'wow'], ['oh', 'nice'],
      ['nice', 'one'], ['good', 'one'], ['well', 'done'],
      ['one', 'thing'], ['small', 'thing'], ['ek', 'baat'],
      ['attention', 'please'],
      ['thank', 'you', 'so', 'much'],
      ['thank', 'you', 'very', 'much'], ['thanks', 'a', 'lot'],
      ['thanks', 'a', 'ton'], ['thanks', 'so', 'much'],
      ['many', 'thanks'], ['thank', 'you'],
      ['aapka', 'shukriya'], ['bahut', 'shukriya'],
      ['bohot', 'shukriya'], ['dil', 'se', 'shukriya'],
      ['aapki', 'meherbani'], ['badi', 'meherbani'],
      ['kripa', 'karke'], ['maaf', 'karo'], ['maaf', 'karna'],
      ['maaf', 'kijiye'], ['sorry', 'about', 'that'],
      ['my', 'apologies'], ['i', 'apologize'],
      ['i', 'apologise'], ['pardon', 'me'],
      ['not', 'a', 'problem'],
      ['no', 'problem'], ['no', 'worries'], ['no', 'issue'],
      ['no', 'trouble'], ['my', 'pleasure'],
      ['with', 'pleasure'], ['do', 'not', 'worry'],
      ["don't", 'worry'], ['rest', 'assured'],
      ['trust', 'me'], ['believe', 'me'], ['right', 'then'],
      ['very', 'well'], ['all', 'good'], ['fine', 'then'],
      ['good', 'then'], ['great', 'then'],
      ['perfect', 'then'], ['koi', 'baat', 'nahi'],
      ['koi', 'dikkat', 'nahi'], ['koi', 'problem', 'nahi'],
      ['fikar', 'mat', 'karo'], ['chinta', 'mat', 'karo'],
      ['tension', 'mat', 'lo'], ['bharosa', 'rakho'],
      ['sahi', 'baat'], ['bilkul', 'sahi'],
      ['ekdum', 'sahi'], ['sahi', 'kaha'],
      ['badhiya', 'hai'], ['mast', 'hai'], ['kamaal', 'hai'],
      ['oh', 'by', 'the', 'way'],
      ['as', 'i', 'was', 'saying'], ['speaking', 'of', 'which'],
      ['that', 'being', 'said'], ['having', 'said', 'that'],
      ['on', 'that', 'note'], ['in', 'that', 'case'],
      ['by', 'the', 'way'], ['of', 'course'], ['why', 'not'],
      ['sounds', 'good'], ['moving', 'on'], ['toh', 'phir'],
      ['phir', 'toh'], ['acha', 'toh'], ['accha', 'toh'],
      ['theek', 'hai'], ['thik', 'hai'], ['sahi', 'hai'],
      ['kyun', 'nahi'], ['kyu', 'nahi'], ['ji', 'haan'],
      ['haan', 'ji'], ['go', 'ahead', 'and'], ['sabse', 'pehle'],
      ['uske', 'baad'], ['uske', 'pehle'], ['aakhir', 'mein'],
      ['aakhir', 'me'], ['shuru', 'karo'], ['after', 'that'],
      ['before', 'that'], ['all', 'right'], ['go', 'ahead'],
      ['come', 'on'], ['let', 'us'], ['time', 'to'],
      ['i', 'was', 'wondering', 'if', 'you', 'could'],
      ['i', 'was', 'wondering', 'if', 'you', 'can'],
      ['i', 'would', 'like', 'you', 'to'],
      ['do', 'me', 'a', 'favour', 'and'],
      ['do', 'me', 'a', 'favor', 'and'],
      ['sorry', 'to', 'bother', 'you', 'but'],
      ['if', 'you', 'do', 'not', 'mind'],
      ['i', 'want', 'you', 'to'], ['i', 'need', 'you', 'to'],
      ['i', 'would', 'like', 'to'], ['do', 'me', 'a', 'favour'],
      ['do', 'me', 'a', 'favor'], ['sorry', 'to', 'bother', 'you'],
      ['if', 'you', "don't", 'mind'], ['at', 'your', 'convenience'],
      ['whenever', 'you', 'can'], ['at', 'the', 'moment'],
      ['for', 'the', 'moment'], ['meri', 'madad', 'karo'],
      ['ek', 'favour', 'karo'], ['if', 'you', 'can'],
      ['if', 'you', 'could'], ['when', 'you', 'can'],
      ['meherbani', 'karke'], ['whenever', 'possible'],
      ['if', 'possible'], ['for', 'now'], ['help', 'me'],
      ['madad', 'karo'], ['will', 'you'], ['would', 'you'],
      ['can', 'you'], ['could', 'you'], ['i', 'want', 'to'],
      ['i', 'need', 'to']];
    const phrase = phrases.find((ph) =>
      words.slice(i, i + ph.length).join(' ') === ph.join(' '));
    if (phrase) i += phrase.length;
    else if (['kindly', 'kripya', 'mujhe', 'mujhko', 'humein',
        'hume', 'maybe', 'perhaps', 'hopefully', 'shayad',
        'okay', 'ok', 'alright', 'first', 'firstly', 'next',
        'then', 'afterwards', 'finally', 'lastly', "let's",
        'ready', 'so', 'chalo', 'aao', 'pehle', 'yes', 'yeah', 'yep', 'yup',
        'sure', 'absolutely', 'definitely', 'certainly',
        'anyway', 'anyways', 'btw', 'incidentally', 'acha',
        'accha', 'theek', 'thik', 'bilkul', 'zaroor', 'haan',
        'han', 'pakka', 'chalega', 'gladly', 'happily',
        'anytime', 'honestly', 'frankly', 'seriously',
        'literally', 'obviously', 'clearly', 'naturally',
        'surely', 'exactly', 'precisely', 'correct',
        'ofcourse', 'mast', 'shandaar', 'kamaal', 'sahi', 'thanks',
        'shukriya', 'dhanyavaad', 'dhanyawad', 'meherbani', 'listen',
        'suno', 'sunna', 'dekho', 'dekh', 'look', 'cool', 'nice',
        'wow', 'amazing', 'brilliant', 'fantastic', 'excellent',
        'wonderful', 'lovely', 'superb', 'awesome', 'great',
        'perfect', 'shabash', 'wah', 'badhiya', 'simply',
        'merely', 'sirf', 'keval', 'only']
        .includes(words[i])) i++;
    else derequested.push(words[i++]);
  }
  if (derequested.length < words.length && derequested.length)
    restarted.push(derequested.join(' '));
  for (const marker of [['you', 'know', 'what'],
      ['tell', 'you', 'what'], ['on', 'second', 'thought'],
      ['second', 'thought'], ['ek', 'kaam', 'karo'],
      ['better', 'yet'], ['or', 'better'],
      ['instead'], ['or', 'rather'],
      ['rather'], ['balki'], ['nahi', 'toh'], ['make', 'it'],
      ['not', 'that'], ['change', 'that'],
      ['wrong', 'one'], ['wrong'], ['galat', 'bola'],
      ['nahi', 'yaar'], ['strike', 'that'], ['cancel', 'that'],
      ['never', 'mind'], ['nevermind'], ['meri', 'galti'],
      ['galat'], ['nope'], ['nah'], ['arre', 'yaar'],
      ['scratch', 'that'], ['forget', 'that'],
      ['forget', 'it'], ['bhool', 'jao'], ['bhool', 'ja'],
      ['chhod', 'do'], ['chhodo'], ['rehne', 'do'],
      ['galti', 'se'], ['no', 'no'], ['nahi'], ['i', 'said'],
      ['no', 'wait'], ['wait', 'no'],
      ['arre', 'nahi'], ['nahi', 'nahi'], ['sorry'], ['oops'],
      ['i', 'mean'], ['i', 'meant'], ['mera', 'matlab'],
      ['matlab'], ['actually'], ['wait'], ['hold', 'on'],
      ['ek', 'minute'], ['one', 'sec'], ['one', 'second'],
      ['ek', 'second']])
    for (let index = 0; index < words.length; index++)
      if (index + marker.length < words.length &&
          words.slice(index, index + marker.length).join(' ') ===
            marker.join(' '))
        restarted.push(words.slice(index + marker.length)
          .join(' '));
  const tries = [];
  for (const v of [collapsed.join(' '), unstuttered.join(' '),
                   ...restarted]) {
    if (v !== text && v && !tries.includes(v)) {
      tries.push(v);
      for (const sv of squeezed(v))
        if (!tries.includes(sv)) tries.push(sv);
    }
  }
  // Chained restarts: one more level per variant, capped.
  if (depth < 2)
    for (const v of [...tries]) {
      if (tries.length >= 96) break;
      for (const again of deduped(v, depth + 1))
        if (!tries.includes(again)) tries.push(again);
    }
  return tries;
}
assert.ok(deduped('open youtube for me')
  .includes('open youtube'));
assert.ok(deduped('mere liye youtube kholo')
  .includes('youtube kholo'));
assert.ok(deduped('is it possible to open youtube')
  .includes('open youtube'));
assert.ok(deduped('simply scroll down')
  .includes('scroll down'));
assert.ok(deduped('listen open youtube')
  .includes('open youtube'));
assert.ok(deduped('suno youtube kholo')
  .includes('youtube kholo'));
assert.ok(deduped('cool open youtube')
  .includes('open youtube'));
assert.ok(deduped('thank you open youtube')
  .includes('open youtube'));
assert.ok(deduped('koi baat nahi youtube kholo')
  .includes('youtube kholo'));
assert.ok(deduped('yes open youtube')
  .includes('open youtube'));
assert.ok(deduped('of course open youtube')
  .includes('open youtube'));
assert.ok(deduped('theek hai youtube kholo')
  .includes('youtube kholo'));
assert.ok(deduped('do me a favour and open youtube')
  .includes('open youtube'));
assert.ok(deduped('help me open youtube')
  .includes('open youtube'));
assert.ok(deduped('if possible open youtube')
  .includes('open youtube'));
assert.ok(deduped('kindly open youtube')
  .includes('open youtube'));
assert.ok(deduped('scroll quickly down')
  .includes('scroll down'));
assert.strictEqual(deduped('scroll right now')[0],
  'scroll right');
assert.deepStrictEqual(deduped('open youtube'), []);
const COMMANDS = { 'scroll down': 'down', 'stop': 'stop' };
const SITES = { youtube: 'https://www.youtube.com',
  dify: 'https://dify.ai', lmstudio: 'https://lmstudio.ai',
  runpod: 'https://www.runpod.io',
  deepnote: 'https://deepnote.com',
  'vast ai': 'https://vast.ai',
  'lambda labs': 'https://lambdalabs.com',
  krea: 'https://www.krea.ai',
  freepik: 'https://www.freepik.com',
  magnific: 'https://magnific.ai',
  'topaz labs': 'https://www.topazlabs.com',
  hedra: 'https://www.hedra.com',
  pixverse: 'https://pixverse.ai',
  streamlit: 'https://streamlit.io',
  gradio: 'https://www.gradio.app',
  'cap cut': 'https://www.capcut.com',
  loom: 'https://www.loom.com',
  'stability ai': 'https://stability.ai' };
function intentOnce(s) {
  if (COMMANDS[s]) return COMMANDS[s];
  if (s.startsWith('search ')) return 'search:' + s.slice(7);
  if (s.startsWith('open ')) return SITES[s.slice(5)] || null;
  if (s.endsWith(' kholo')) return SITES[s.slice(0, -6)] || null;
  if (s.endsWith(' kholna hai'))
    return SITES[s.slice(0, -11)] || null;
  return null;
}
function intent(s) {
  return intentOnce(s) ||
    [...deduped(s), ...squeezed(s)].map(intentOnce).find(Boolean) ||
    null;
}
assert.strictEqual(intent('open youtube for me'),
  'https://www.youtube.com');
assert.strictEqual(intent('mere liye youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('youtube kholo mere liye'),
  'https://www.youtube.com');
assert.strictEqual(intent('is it possible to open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('i was hoping you could scroll down'),
  'down');
assert.strictEqual(intent('simply scroll down'), 'down');
assert.strictEqual(intent('sirf youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('open streamlit'),
  'https://streamlit.io');
assert.strictEqual(intent('open gradio'),
  'https://www.gradio.app');
assert.strictEqual(intent('open cap cut'),
  'https://www.capcut.com');
assert.strictEqual(intent('open loom'), 'https://www.loom.com');
assert.strictEqual(intent('open stability ai'),
  'https://stability.ai');
assert.strictEqual(intent('listen open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('excuse me open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('suno youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('dekho youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('cool open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('nice one scroll down'), 'down');
assert.strictEqual(intent('well done scroll down'), 'down');
assert.strictEqual(intent('wow open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('amazing open freepik'),
  'https://www.freepik.com');
assert.strictEqual(intent('open magnific'),
  'https://magnific.ai');
assert.strictEqual(intent('open topaz labs'),
  'https://www.topazlabs.com');
assert.strictEqual(intent('open hedra'),
  'https://www.hedra.com');
assert.strictEqual(intent('open pixverse'),
  'https://pixverse.ai');
assert.strictEqual(intent('search simply tomorrow'),
  'search:simply tomorrow');
assert.strictEqual(intent('search cool tomorrow'),
  'search:cool tomorrow');
assert.strictEqual(intent('open youtube'),
  'https://www.youtube.com');
const GREET = new Set(['hey', 'yes', 'yeah', 'yep', 'sure',
  'bilkul', 'haan', 'theek', 'pakka', 'gladly', 'honestly',
  'exactly', 'mast', 'shandaar', 'sahi', 'shukriya',
  'dhanyavaad', 'dhanyawad', 'meherbani', 'sorry', 'pardon',
  'maaf', 'cool', 'nice', 'amazing', 'brilliant',
  'fantastic', 'excellent', 'wonderful', 'lovely', 'superb',
  'simply', 'merely', 'sirf', 'keval']);
const LIKE = new Set(['skyglide', 'skyglid']);
const CUT = new Set(['sky', 'skye', 'skai', 'skyg', 'skygl',
  'skygli', 'skyglid']);
function wake(text) {
  const raw = text.split(' '), words = [], match = [];
  for (let i = 0; i < raw.length; i++) {
    if (CUT.has(raw[i]) && LIKE.has(raw[i + 1])) {
      words.push('skyglide'); match.push('skyglide'); i++;
    } else if (raw[i] === 'sky' &&
        ['gli', 'glid', 'gly', 'gla'].includes(raw[i + 1]) &&
        ['glide', 'glade'].includes(raw[i + 2])) {
      words.push('skyglide'); match.push('skyglide'); i += 2;
    } else if (raw[i] === 'sky' &&
        ['glide', 'glade'].includes(raw[i + 1])) {
      words.push('skyglide'); match.push('skyglide'); i++;
    } else { words.push(raw[i]); match.push(raw[i]); }
  }
  const i = match.findIndex((x) => LIKE.has(x));
  if (i < 0 || !(i === 0 || GREET.has(match[i - 1]))) return null;
  let start = i + 1;
  while (start < words.length &&
         (LIKE.has(match[start]) || GREET.has(match[start]) ||
          CUT.has(match[start]) ||
          ['glide', 'glade', 'gli', 'glid'].includes(match[start])))
    start++;
  return words.slice(start);
}
assert.deepStrictEqual(wake('simply skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('sirf skyglide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skyglide simply is on'), null);
assert.deepStrictEqual(wake('cool skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('nice skyglide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skyglide cool is on'), null);
row('exact-open hit (no dedupe paid)',
  () => intent('open youtube'), () => intent('open youtube'), 20000);
row('open-youtube-for-me benefactive miss',
  () => intent('open youtube'),
  () => intent('open youtube for me'), 20000);
row('mere-liye-youtube-kholo benefactive miss',
  () => intent('open youtube'),
  () => intent('mere liye youtube kholo'), 20000);
row('is-it-possible-open possibility miss',
  () => intent('open youtube'),
  () => intent('is it possible to open youtube'), 20000);
row('wake simply skyglide',
  () => wake('hey skyglide open chrome'),
  () => wake('simply skyglide open chrome'), 20000);
console.log('cont82 ok');
