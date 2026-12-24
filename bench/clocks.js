// Six-clock latency budget for the Mac hybrid lanes. No Mac/key in CI, so
// network/model/screen numbers are labelled estimates from the code's own
// constants (silenceDurationMs, settle quiet/limit, glimpse ~60ms in
// Toolbox comments); parse + prompt/setup size are measured here.
//   node bench/clocks.js
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');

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

// Measured: instant grammar parse (JS mirror as proxy for the Swift table;
// same segment logic, order of magnitude only).
let parseMs = null;
try {
  const instant = require(path.join(root, 'shared/instant.js'));
  const partials = ['open youtube go mr beast', 'scroll down', 'close tab',
    'switch to chrome and scroll down', 'search lofi beats on youtube'];
  parseMs = median((i) => instant.parseIntents(partials[i % partials.length]), 20000);
} catch { /* mirror moved; estimate below stands */ }

// Measured: bytes billed every turn (prompt + tool declarations section).
const prompt = read('Sources/Skyglide/Prompt.swift');
const promptChars = (prompt.match(/"""([\s\S]*?)"""/) || ['', ''])[1].length;
const toolbox = read('Sources/Skyglide/Toolbox.swift');
const declChars = toolbox.indexOf('static let declarations')
  - toolbox.indexOf('static let functions');
const live = read('Sources/Skyglide/LiveClient.swift');
const silence = Number((live.match(/silenceDurationMs": speed == \.fast \? (\d+) : (\d+)/) || [0, 250, 300])[2]);
const minimal = live.includes('"thinkingLevel": "MINIMAL"');
// Measured from code constants: paste/type/history/connect local costs.
const computer = read('Sources/Skyglide/Computer.swift');
const pasteBlockMs = Math.round(Number((computer.match(/try\? await pause\((0\.\d+)\)\n        let task = Task/) || [0, 0.3])[1]) * 1000);
const pasteThreshold = Number((computer.match(/text\.count > (\d+)/) || [0, 80])[1]);
const typePauseMs = Number((computer.match(/if !first \{ try await pause\((0\.\d+)\)/) || [0, 0.002])[1]) * 1000;
const historyCached = read('Sources/Skyglide/History.swift').includes('private static var cached');
const appCached = computer.includes('cachedApps()');
const prewarm = read('Sources/Skyglide/Agent.swift').includes('prewarmFrame');
const medium = live.includes('MEDIA_RESOLUTION_MEDIUM');

// Estimated constants (labelled): partial transcription lag, model first
// tool call at MINIMAL, glimpse capture, AX read, jpeg encode.
const EST = { partial: 350, modelTool: 700, glimpse: 60, ax: 120, jpeg: 40, settleQuiet: 50 };

const rows = [
  ['speech->partial', `~${EST.partial}ms est (server inputTranscription; on-device Speech partials race it, first wins)`, 'estimated'],
  ['partial->action', `${parseMs == null ? '~0.01' : parseMs.toFixed(4)}ms measured parse (JS mirror proxy) + queue dispatch; target <25ms`, 'measured-proxy'],
  ['action->settle', `quiet ${EST.settleQuiet}ms + glimpse polls ~${EST.glimpse}ms est; context changers quiet 150ms/limit 700ms (code)`, 'estimated+code'],
  ['settle->observe', `AX ~${EST.ax}ms est; picture only sparse/missed (jpeg ~${EST.jpeg}ms est skipped when AX rich+changed)`, 'estimated'],
  ['observe->model', `tool response + silence ${silence}ms balanced (code) before next turn ends; MINIMAL=${minimal} MEDIUM=${medium}`, 'code'],
  ['model->next action', `~${EST.modelTool}ms est first tool call at MINIMAL; prompt ${promptChars} chars + decls ~${declChars} chars billed/turn`, 'estimated+measured'],
];
rows.push(
  ['type long (paste)', `${pasteBlockMs}ms blocked (was 300ms; clipboard restore deferred to 300ms, flushed before clipboard tools); paste over ${pasteThreshold} chars`, 'code'],
  ['type short', `${typePauseMs}ms/char pause, max ${pasteThreshold} chars = ${Math.round(typePauseMs * pasteThreshold)}ms before paste path`, 'code'],
  ['per tool step', `history ${historyCached ? 'memory-cached, write off main actor (was load+decode+encode+atomic write+chmod per call)' : 'uncached'}; open_app list ${appCached ? 'cached 120s' : 'rescanned'}`, 'code'],
  ['connect first frame', prewarm ? 'captured during setup handshake, sent on ready if <3s old (was serial capture after ready)' : 'serial capture after ready', 'code'],
);
console.log('skyglide six clocks — ' + new Date().toISOString());
for (const [name, value, kind] of rows) console.log(`${name.padEnd(22)} [${kind}] ${value}`);
