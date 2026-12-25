// Cont87 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Conditional/chance/meantime framing (agar ho sake
// youtube kholo, when you get a chance open youtube,
// filhaal scroll karo) missed. Filhaal/meanwhile wake,
// smartlook/contentsquare/userpilot/gumroad sites.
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
    const phrases = [
      ['when', 'you', 'get', 'a', 'chance'],
      ['when', 'you', 'get', 'time'],
      ['when', 'you', 'have', 'time'],
      ['when', 'you', 'have', 'a', 'moment'],
      ['when', 'you', 'have', 'a', 'minute'],
      ['when', 'you', 'have', 'a', 'second'],
      ['if', 'you', 'get', 'a', 'chance'],
      ['if', 'you', 'get', 'time'],
      ['at', 'some', 'point'],
      ['in', 'the', 'meantime'],
      ['agar', 'ho', 'sake', 'to'],
      ['agar', 'ho', 'sake'],
      ['agar', 'mumkin', 'ho', 'to'],
      ['agar', 'mumkin', 'ho'],
      ['agar', 'ho', 'paye', 'to'],
      ['agar', 'ho', 'paye'],
      ['jab', 'ho', 'sake'],
      ['jab', 'mumkin', 'ho'],
      ['jab', 'mauka', 'mile'],
      ['jab', 'time', 'mile'],
      ['jab', 'free', 'ho'],
      ['ho', 'sake', 'to'],
      ['mumkin', 'ho', 'to'],
      ['ho', 'paye', 'to'],
      ['abhi', 'ke', 'liye'],
      ['is', 'beech'],
      ['tab', 'tak', 'ke', 'liye'],
      ['tab', 'tak'],
      ['on', 'my', 'laptop'],
      ['on', 'my', 'computer'], ['on', 'my', 'macbook'],
      ['on', 'my', 'screen'], ['on', 'my', 'device'],
      ['on', 'my', 'mac'], ['on', 'my', 'pc'],
      ['on', 'this', 'laptop'], ['on', 'this', 'computer'],
      ['on', 'this', 'macbook'], ['on', 'this', 'screen'],
      ['on', 'this', 'device'], ['on', 'this', 'mac'],
      ['on', 'this', 'pc'], ['in', 'this', 'browser'],
      ['in', 'this', 'window'], ['in', 'this', 'tab'],
      ['in', 'the', 'browser'], ['on', 'the', 'screen'],
      ['mere', 'laptop', 'pe'], ['mere', 'laptop', 'par'],
      ['mere', 'computer', 'pe'], ['mere', 'computer', 'par'],
      ['mere', 'mac', 'pe'], ['mere', 'mac', 'par'],
      ['is', 'laptop', 'pe'], ['is', 'laptop', 'par'],
      ['is', 'screen', 'pe'], ['is', 'screen', 'par'],
      ['is', 'computer', 'pe'], ['is', 'computer', 'par'],
      ['isi', 'screen', 'pe'], ['isi', 'laptop', 'pe'],
      ['yahi', 'pe'], ['yahi', 'par'], ['yahin', 'pe'],
      ['yahin', 'par'], ['wahi', 'pe'], ['wahi', 'par'],
      ['wahin', 'pe'], ['wahin', 'par'], ['screen', 'pe'],
      ['screen', 'par'], ['laptop', 'pe'], ['laptop', 'par'],
      ['computer', 'pe'], ['computer', 'par'], ['mac', 'pe'],
      ['mac', 'par'], ['on', 'screen'], ['right', 'here'],
      ['over', 'here'],
      ['when', 'you', 'are', 'ready'],
      ['take', 'your', 'time'], ['when', "you're", 'ready'],
      ['at', 'your', 'leisure'], ['do', 'not', 'rush'],
      ["don't", 'rush'], ['no', 'rush'], ['no', 'hurry'],
      ['when', 'ready'], ['aaram', 'se'], ['aram', 'se'],
      ['dheere', 'se'], ['dhire', 'se'], ['dhyaan', 'se'],
      ['dhyan', 'se'], ['sambhal', 'ke'], ['sambhal', 'kar'],
      ['shanti', 'se'], ['chup', 'chaap'], ['aahista', 'se'],
      ['halke', 'se'], ['pyaar', 'se'], ['dekh', 'ke'],
      ['samajh', 'ke'], ['soch', 'ke'], ['bina', 'jaldi'],
      ['zor', 'se'], ['as', 'soon', 'as', 'possible'],
      ['give', 'me', 'a', 'moment'], ['give', 'me', 'a', 'second'],
      ['give', 'me', 'a', 'minute'], ['just', 'a', 'moment'],
      ['just', 'a', 'second'], ['just', 'a', 'minute'],
      ['wait', 'a', 'moment'], ['wait', 'a', 'second'],
      ['wait', 'a', 'minute'], ['abhi', 'ke', 'abhi'],
      ['without', 'delay'], ['straight', 'away'],
      ['hurry', 'up'], ['at', 'once'], ['jaldi', 'se'],
      ['jhat', 'se'], ['isi', 'waqt'], ['isi', 'time'],
      ['ek', 'pal'], ['do', 'pal'], ['thodi', 'der'],
      ['kuch', 'der'], ['for', 'a', 'while'], ['for', 'a', 'bit'],
      ['for', 'a', 'second'], ['for', 'a', 'minute'],
      ['for', 'a', 'moment'],
['it', 'would', 'be', 'great', 'if', 'you', 'could'],
      ['it', 'would', 'be', 'nice', 'if', 'you', 'could'],
      ['it', 'would', 'be', 'good', 'if', 'you', 'could'],
      ['it', 'would', 'be', 'helpful', 'if', 'you', 'could'],
      ['i', 'would', 'love', 'it', 'if', 'you', 'could'],
      ["i'd", 'love', 'it', 'if', 'you', 'could'],
      ['it', 'would', 'help', 'if', 'you', 'could'],
      ['my', 'humble', 'request', 'is', 'to'],
      ['i', 'am', 'asking', 'you', 'to'],
      ['i', 'am', 'telling', 'you', 'to'],
      ['i', 'am', 'requesting', 'you', 'to'],
      ["i'm", 'asking', 'you', 'to'],
      ["i'm", 'telling', 'you', 'to'],
      ['may', 'i', 'ask', 'you', 'to'],
      ['i', 'request', 'you', 'to'], ['i', 'beg', 'you', 'to'],
      ['i', 'urge', 'you', 'to'], ['i', 'order', 'you', 'to'],
      ['i', 'command', 'you', 'to'], ['i', 'ask', 'you', 'to'],
      ['my', 'request', 'is', 'to'],
      ['meri', 'guzaarish', 'hai'], ['meri', 'request', 'hai'],
      ['ek', 'request', 'hai'], ['make', 'sure', 'to'],
      ['be', 'sure', 'to'], ['make', 'sure', 'you'],
      ['be', 'sure', 'you'], ['you', 'ought', 'to'],
      ['you', 'need', 'to'], ['you', 'have', 'to'],
      ['you', 'got', 'to'], ["you've", 'got', 'to'],
      ['my', 'request', 'is'], ['humble', 'request'],
      ['guzaarish', 'hai'], ['request', 'hai'],
      ['you', 'should'], ['you', 'must'], ['you', 'better'],
      ["you'd", 'better'], ['you', 'shall'], ['you', 'will'],
      ['would', 'you', 'be', 'so', 'kind', 'as', 'to'],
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
        'merely', 'sirf', 'keval', 'only', 'tumhe', 'tumko',
        'aapko', 'apko', 'guzaarish', 'arz', 'immediately',
        'instantly', 'swiftly', 'promptly', 'fatafat',
        'jhatpat', 'jaldi', 'carefully', 'properly',
        'correctly', 'safely', 'gently', 'slowly', 'quietly',
        'silently', 'leisurely', 'patiently', 'calmly',
        'steadily', 'aahista', 'chupchap', 'here',
        'yahi', 'yahin', 'wahi', 'wahin', 'idhar',
        'meantime', 'meanwhile', 'sometime', 'filhaal',
        'filhal']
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
assert.ok(deduped('you should open youtube')
  .includes('open youtube'));
assert.ok(deduped('i am asking you to open youtube')
  .includes('open youtube'));
assert.ok(deduped('meri request hai youtube kholo')
  .includes('youtube kholo'));
assert.ok(deduped('make sure to scroll down')
  .includes('scroll down'));
assert.ok(deduped('tumhe youtube kholna hai')
  .includes('youtube kholna hai'));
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
  'stability ai': 'https://stability.ai',
  flutterflow: 'https://flutterflow.io',
  'flutter flow': 'https://flutterflow.io',
  figjam: 'https://www.figma.com/figjam',
  mantine: 'https://mantine.dev',
  'chakra ui': 'https://chakra-ui.com',
  'ant design': 'https://ant.design',
  mui: 'https://mui.com',
  bootstrap: 'https://getbootstrap.com',
  'product board': 'https://www.productboard.com',
  lightstep: 'https://lightstep.com',
  dynatrace: 'https://www.dynatrace.com',
  jaeger: 'https://www.jaegertracing.io',
  zipkin: 'https://zipkin.io',
  opentelemetry: 'https://opentelemetry.io',
  'open telemetry': 'https://opentelemetry.io',
  chronosphere: 'https://chronosphere.io',
  coralogix: 'https://coralogix.com',
  signoz: 'https://signoz.io', 'sig noz': 'https://signoz.io',
  axiom: 'https://axiom.co',
  pingdom: 'https://www.pingdom.com',
  groundcover: 'https://www.groundcover.com',
  uptrace: 'https://uptrace.dev',
  incidentio: 'https://incident.io',
  'incident io': 'https://incident.io',
  firehydrant: 'https://firehydrant.com',
  'fire hydrant': 'https://firehydrant.com',
  rootly: 'https://rootly.com',
  squadcast: 'https://www.squadcast.com',
  'squad cast': 'https://www.squadcast.com',
  blameless: 'https://www.blameless.com',
  netdata: 'https://www.netdata.cloud',
  zabbix: 'https://www.zabbix.com',
  nagios: 'https://www.nagios.org',
  victoriametrics: 'https://victoriametrics.com',
  'victoria metrics': 'https://victoriametrics.com',
  checkmk: 'https://checkmk.com',
  'check mk': 'https://checkmk.com',
  sensu: 'https://sensu.io', icinga: 'https://icinga.com',
  solarwinds: 'https://www.solarwinds.com',
  'solar winds': 'https://www.solarwinds.com',
  prtg: 'https://www.paessler.com/prtg',
  instantly: 'https://instantly.ai',
  unleash: 'https://www.getunleash.io',
  flipt: 'https://www.flipt.io',
  clarity: 'https://clarity.microsoft.com',
  'microsoft clarity': 'https://clarity.microsoft.com',
  pendo: 'https://www.pendo.io',
  appcues: 'https://www.appcues.com',
  helpscout: 'https://www.helpscout.com',
  'help scout': 'https://www.helpscout.com',
  closeio: 'https://close.com',
  'close io': 'https://close.com',
  userflow: 'https://userflow.com',
  chameleon: 'https://www.chameleon.io',
  sprig: 'https://sprig.com',
  dovetail: 'https://dovetail.com',
  smartlook: 'https://www.smartlook.com',
  contentsquare: 'https://contentsquare.com',
  quantummetric: 'https://www.quantummetric.com',
  userpilot: 'https://userpilot.com',
  churnkey: 'https://churnkey.co',
  baremetrics: 'https://baremetrics.com',
  chartmogul: 'https://chartmogul.com',
  profitwell: 'https://www.profitwell.com',
  gumroad: 'https://gumroad.com',
  dodopayments: 'https://dodopayments.com',
  'smart look': 'https://www.smartlook.com',
  'content square': 'https://contentsquare.com',
  'quantum metric': 'https://www.quantummetric.com',
  'user pilot': 'https://userpilot.com',
  'churn key': 'https://churnkey.co',
  'bare metrics': 'https://baremetrics.com',
  'chart mogul': 'https://chartmogul.com',
  'profit well': 'https://www.profitwell.com',
  'dodo payments': 'https://dodopayments.com' };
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
assert.strictEqual(intent('you should open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('you must scroll down'), 'down');
assert.strictEqual(intent('you need to open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('you ought to open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('i am asking you to open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('i request you to scroll down'),
  'down');
assert.strictEqual(intent('my humble request is to open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('meri request hai youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('meri guzaarish hai youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('make sure to scroll down'), 'down');
assert.strictEqual(intent(
  'it would be great if you could open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('may i ask you to open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('tumhe youtube kholna hai'),
  'https://www.youtube.com');
assert.strictEqual(intent('aapko youtube kholna hai'),
  'https://www.youtube.com');
assert.strictEqual(intent('open flutterflow'),
  'https://flutterflow.io');
assert.strictEqual(intent('open flutter flow'),
  'https://flutterflow.io');
assert.strictEqual(intent('open figjam'),
  'https://www.figma.com/figjam');
assert.strictEqual(intent('open mantine'),
  'https://mantine.dev');
assert.strictEqual(intent('open chakra ui'),
  'https://chakra-ui.com');
assert.strictEqual(intent('open ant design'),
  'https://ant.design');
assert.strictEqual(intent('open mui'), 'https://mui.com');
assert.strictEqual(intent('open bootstrap'),
  'https://getbootstrap.com');
assert.strictEqual(intent('open product board'),
  'https://www.productboard.com');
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
assert.strictEqual(intent('immediately open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('open youtube immediately'),
  'https://www.youtube.com');
assert.strictEqual(intent('straight away scroll down'), 'down');
assert.strictEqual(intent('hurry up open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('as soon as possible open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('without delay scroll down'), 'down');
assert.strictEqual(intent('at once open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('fatafat youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('jaldi se youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('abhi ke abhi youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('isi waqt scroll down'), 'down');
assert.strictEqual(intent('just a moment open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('wait a second open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('give me a minute open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('ek pal youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('scroll down for a bit'), 'down');
assert.strictEqual(intent('scroll down thodi der'), 'down');
assert.strictEqual(intent('open lightstep'),
  'https://lightstep.com');
assert.strictEqual(intent('open dynatrace'),
  'https://www.dynatrace.com');
assert.strictEqual(intent('open jaeger'),
  'https://www.jaegertracing.io');
assert.strictEqual(intent('open zipkin'), 'https://zipkin.io');
assert.strictEqual(intent('open open telemetry'),
  'https://opentelemetry.io');
assert.strictEqual(intent('open chronosphere'),
  'https://chronosphere.io');
assert.strictEqual(intent('open coralogix'),
  'https://coralogix.com');
assert.strictEqual(intent('open sig noz'), 'https://signoz.io');
assert.strictEqual(intent('open axiom'), 'https://axiom.co');
assert.strictEqual(intent('open pingdom'),
  'https://www.pingdom.com');
assert.strictEqual(intent('open instantly'),
  'https://instantly.ai');
assert.strictEqual(intent('carefully open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('open youtube carefully'),
  'https://www.youtube.com');
assert.strictEqual(intent('slowly scroll down'), 'down');
assert.strictEqual(intent('properly open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('quietly scroll down'), 'down');
assert.strictEqual(intent('take your time open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('no rush scroll down'), 'down');
assert.strictEqual(intent('no hurry open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent("don't rush open youtube"),
  'https://www.youtube.com');
assert.strictEqual(intent('when you are ready open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('at your leisure scroll down'), 'down');
assert.strictEqual(intent('aaram se youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('dheere se scroll down'), 'down');
assert.strictEqual(intent('dhyaan se youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('sambhal ke scroll down'), 'down');
assert.strictEqual(intent('chup chaap youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('bina jaldi scroll down'), 'down');
assert.strictEqual(intent('open incident io'),
  'https://incident.io');
assert.strictEqual(intent('open firehydrant'),
  'https://firehydrant.com');
assert.strictEqual(intent('open rootly'), 'https://rootly.com');
assert.strictEqual(intent('open squad cast'),
  'https://www.squadcast.com');
assert.strictEqual(intent('open netdata'),
  'https://www.netdata.cloud');
assert.strictEqual(intent('open zabbix'),
  'https://www.zabbix.com');
assert.strictEqual(intent('open nagios'),
  'https://www.nagios.org');
assert.strictEqual(intent('open victoria metrics'),
  'https://victoriametrics.com');
assert.strictEqual(intent('open check mk'),
  'https://checkmk.com');
assert.strictEqual(intent('open solar winds'),
  'https://www.solarwinds.com');
assert.strictEqual(intent('search carefully tomorrow'),
  'search:carefully tomorrow');
assert.strictEqual(intent('search immediately tomorrow'),
  'search:immediately tomorrow');
assert.strictEqual(intent('search you should tomorrow'),
  'search:you should tomorrow');
assert.strictEqual(intent('search simply tomorrow'),
  'search:simply tomorrow');
assert.strictEqual(intent('search cool tomorrow'),
  'search:cool tomorrow');
assert.strictEqual(intent('open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('on my laptop open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('open youtube on this screen'),
  'https://www.youtube.com');
assert.strictEqual(intent('on this mac scroll down'), 'down');
assert.strictEqual(intent('in this browser open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('here open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('right here scroll down'), 'down');
assert.strictEqual(intent('mere laptop pe youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('is screen pe scroll down'), 'down');
assert.strictEqual(intent('yahi pe youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('wahi scroll down'), 'down');
assert.strictEqual(intent('youtube kholo laptop pe'),
  'https://www.youtube.com');
assert.strictEqual(intent('open youtube in new tab'), null);
assert.strictEqual(intent('search here tomorrow'),
  'search:here tomorrow');
assert.strictEqual(intent('open unleash'),
  'https://www.getunleash.io');
assert.strictEqual(intent('open flipt'), 'https://www.flipt.io');
assert.strictEqual(intent('open microsoft clarity'),
  'https://clarity.microsoft.com');
assert.strictEqual(intent('open pendo'), 'https://www.pendo.io');
assert.strictEqual(intent('open appcues'),
  'https://www.appcues.com');
assert.strictEqual(intent('open help scout'),
  'https://www.helpscout.com');
assert.strictEqual(intent('open close io'), 'https://close.com');
assert.strictEqual(intent('open userflow'),
  'https://userflow.com');
assert.strictEqual(intent('open chameleon'),
  'https://www.chameleon.io');
assert.strictEqual(intent('open sprig'), 'https://sprig.com');
assert.strictEqual(intent('open dovetail'),
  'https://dovetail.com');
assert.strictEqual(intent('agar ho sake youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('agar mumkin ho to scroll down'),
  'down');
assert.strictEqual(intent('jab mauka mile youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('jab free ho scroll down'), 'down');
assert.strictEqual(
  intent('when you get a chance open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('at some point open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('in the meantime scroll down'),
  'down');
assert.strictEqual(intent('filhaal youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('meanwhile scroll down'), 'down');
assert.strictEqual(intent('tab tak youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('abhi ke liye scroll down'), 'down');
assert.strictEqual(intent('search filhaal tomorrow'),
  'search:filhaal tomorrow');
assert.strictEqual(intent('open smartlook'),
  'https://www.smartlook.com');
assert.strictEqual(intent('open content square'),
  'https://contentsquare.com');
assert.strictEqual(intent('open quantum metric'),
  'https://www.quantummetric.com');
assert.strictEqual(intent('open userpilot'),
  'https://userpilot.com');
assert.strictEqual(intent('open churnkey'),
  'https://churnkey.co');
assert.strictEqual(intent('open baremetrics'),
  'https://baremetrics.com');
assert.strictEqual(intent('open chart mogul'),
  'https://chartmogul.com');
assert.strictEqual(intent('open profitwell'),
  'https://www.profitwell.com');
assert.strictEqual(intent('open gumroad'),
  'https://gumroad.com');
assert.strictEqual(intent('open dodo payments'),
  'https://dodopayments.com');
const GREET = new Set(['hey', 'yes', 'yeah', 'yep', 'sure',
  'bilkul', 'haan', 'theek', 'pakka', 'gladly', 'honestly',
  'exactly', 'mast', 'shandaar', 'sahi', 'shukriya',
  'dhanyavaad', 'dhanyawad', 'meherbani', 'sorry', 'pardon',
  'maaf', 'cool', 'nice', 'amazing', 'brilliant',
  'fantastic', 'excellent', 'wonderful', 'lovely', 'superb',
  'simply', 'merely', 'sirf', 'keval', 'guzaarish', 'arz',
  'immediately', 'fatafat', 'jhatpat', 'jaldi', 'carefully',
  'slowly', 'gently', 'quietly', 'calmly', 'patiently',
  'here', 'yahi', 'yahin', 'idhar', 'filhaal', 'filhal',
  'meanwhile', 'meantime']);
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
assert.deepStrictEqual(wake('filhaal skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(
  wake('meanwhile skyglide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skyglide filhaal is on'), null);
assert.deepStrictEqual(wake('here skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('yahi skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('idhar skyglide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skyglide here is on'), null);
assert.deepStrictEqual(wake('carefully skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('slowly skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('gently skyglide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skyglide carefully is on'), null);
assert.deepStrictEqual(wake('immediately skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('fatafat skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('jaldi skyglide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skyglide immediately is on'), null);
assert.deepStrictEqual(wake('guzaarish skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('arz skyglide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skyglide guzaarish is on'), null);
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
row('agar-ho-sake-youtube-kholo conditional miss',
  () => intent('open youtube'),
  () => intent('agar ho sake youtube kholo'), 20000);
row('when-you-get-a-chance-open-youtube miss',
  () => intent('open youtube'),
  () => intent('when you get a chance open youtube'), 20000);
row('filhaal-youtube-kholo meantime miss',
  () => intent('open youtube'),
  () => intent('filhaal youtube kholo'), 20000);
row('wake filhaal skyglide',
  () => wake('hey skyglide open chrome'),
  () => wake('filhaal skyglide open chrome'), 20000);
console.log('cont87 ok');
