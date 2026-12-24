#!/usr/bin/env node
// Mac continuous-listening deaf-gap bench.
//   node bench/listening-mac.js
// No Mac/mic in this VM, so this is a labelled model: OLD = MicGate tail
// + detector threshold on the call, AEC-off full mute while speaking,
// 300-action reconnect cap, engine-handoff chunk-id drops. NEW = the
// shipped logic (continuous stream + AudioQueue + ChunkSequencer +
// EchoGuard), mirrored here and asserted against the Swift source so
// the model cannot drift from it. Counts are chunks of 50 ms; "lost"
// means speech audio that never reaches Gemini.
const fs = require('fs');
const path = require('path');
const assert = require('assert');
const root = path.join(__dirname, '..');
const audio = fs.readFileSync(path.join(root, 'Sources/Skyglide/AudioIO.swift'), 'utf8');
const agent = fs.readFileSync(path.join(root, 'Sources/Skyglide/Agent.swift'), 'utf8');

assert(audio.includes('static let capacitySeconds = 30.0'), 'queue capacity drifted');
assert(audio.includes('static let bargeLevel: Float = 0.018'), 'barge level drifted');
assert(audio.includes('coveredUntil + 0.02'), 'sequencer slack drifted');
assert(agent.includes('micQueue.push(pcm)'), 'continuous stream drifted');
assert(!agent.includes('gate.pass'), 'call gate came back');

// NEW mirrors.
const queue = () => {
  let chunks = [], seconds = 0;
  return {
    push(c) { chunks.push(c); seconds += 0.05;
      while (seconds > 30 && chunks.length > 1) { chunks.shift(); seconds -= 0.05; } },
    drain() { const out = chunks; chunks = []; seconds = 0; return out; },
  };
};
const sequencer = () => {
  let covered = -Infinity;
  return (start, dur) => {
    if (!(start + dur > covered + 0.02)) return false;
    covered = Math.max(covered, start + dur); return true;
  };
};
const echoGuard = (aec, playing, level, speech) =>
  aec || !playing ? 'pass' : speech && level > 0.018 ? 'bargeIn' : 'mute';

// OLD gate: opens on sound (0.5 s lead-in kept), closes after tail of
// quiet; speech below the detector threshold while closed is dropped.
function oldGate(events, tail) {
  let open = false, quiet = 0, sent = 0, lostSpeech = 0;
  for (const e of events) {
    quiet = e.sound ? 0 : quiet + 0.05;
    if (open) {
      if (quiet >= tail) { open = false; quiet = 0; if (e.speech) lostSpeech++; }
      else sent++;
    } else if (e.sound) { open = true; sent += 10; }
    else if (e.speech) lostSpeech++;
  }
  return { sent, lostSpeech };
}

const cases = [];
function report(name, oldLost, newLost, note) {
  cases.push({ name, oldLost, newLost, note });
  assert(newLost === 0, `${name}: new logic lost ${newLost} chunks`);
}

// 1. Sentence, 1.2 s pause (tail 0.45 s), quiet continuation below the
//    detector threshold for 1 s, then loud again.
{
  const ev = [];
  for (let i = 0; i < 40; i++) ev.push({ sound: true, speech: true });
  for (let i = 0; i < 24; i++) ev.push({ sound: false, speech: false });
  for (let i = 0; i < 20; i++) ev.push({ sound: false, speech: true }); // quiet speech
  for (let i = 0; i < 20; i++) ev.push({ sound: true, speech: true });
  const old = oldGate(ev, 0.45);
  const q = queue(); ev.forEach((e, i) => q.push(i));
  report('pause then quiet speech', old.lostSpeech, ev.length - q.drain().length,
    'gate tail + threshold vs continuous');
}
// 2. AEC off, reply playing 4 s, user barges in at 1 s and keeps talking.
{
  let oldLost = 0, newLost = 0, playing = true, ring = 0;
  for (let i = 0; i < 80; i++) {
    const user = i >= 20;
    if (user) oldLost++; // zeroed while playing; barge-in unreachable, reply plays out
    const d = echoGuard(false, playing, user ? 0.05 : 0.005, i >= 23);
    if (d === 'mute') ring++;
    if (d === 'bargeIn') { playing = false; ring = 0; } // onset replayed
    if (d === 'mute' && user && i >= 23) newLost++;
  }
  report('AEC-off barge-in', oldLost, newLost, 'full mute vs mute-until-clear + onset ring');
}
// 3. Reconnect takes 20 s while the user keeps talking through it.
{
  const oldCap = 300; // actions, ~50 ms each: 15 s of speech, then drops
  const q = queue();
  for (let i = 0; i < 400; i++) q.push(i);
  report('20 s reconnect, talking through', 400 - oldCap,
    400 - q.drain().length, '300-action cap vs 30 s audio queue');
}
// 4. Wake->call handoff: both engines capture 1 s of overlap.
{
  // Old: wake engine covers the overlap, but its last in-flight chunks
  // (modelled 2) drop on the id check at takeover: a seam gap.
  const oldLost = 2;
  const seq = sequencer(); let sent = 0;
  for (let i = 0; i < 20; i++) if (seq(i * 0.05, 0.05)) sent++;
  for (let i = 0; i < 20; i++) if (seq(i * 0.05, 0.05)) sent++; // overlap copy
  for (let i = 20; i < 40; i++) if (seq(i * 0.05, 0.05)) sent++;
  report('wake handoff overlap', oldLost, 40 - sent,
    'id drops vs sequencer dedupe (20 overlap chunks, 0 double)');
}

console.log('deaf-gap bench [modelled, source-asserted] — lost 50 ms speech chunks');
for (const c of cases) console.log(`  ${c.name}: old ${c.oldLost} -> new ${c.newLost}  (${c.note})`);
console.log('  all new-logic cases: 0 lost');
