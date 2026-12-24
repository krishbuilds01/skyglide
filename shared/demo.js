// Demo mode: a safe, scripted tour that shows what Skyglide does without
// touching the user's apps — canvas writing, highlight, cursor moves,
// clear. No clicks, no typing into fields, nothing to undo. Runs through
// the same tool path as real work, so what the demo shows is real.
// Steps are data; the platform injects its tool executor + sleep, which
// keeps this testable with a fake executor and zero delays.

const STEPS = [
  { tool: 'write', args: { text: 'Hi, I am Skyglide', x: 400, y: 300 }, wait: 1400,
    say: 'I can write on your screen, like a teacher on a board.' },
  { tool: 'write', args: { text: 'Talk. It clicks. For $0.', x: 380, y: 420 }, wait: 1400,
    say: 'You talk, I click, type, scroll and open apps — hands-free.' },
  { tool: 'highlight', args: { x: 500, y: 560, width: 420, height: 90, label: 'I can point things out' },
    wait: 1400, say: 'In guide mode I point and teach, without touching your mouse.' },
  { tool: 'move', args: { x: 200, y: 200 }, wait: 700, say: 'I move the real cursor.' },
  { tool: 'move', args: { x: 800, y: 700 }, wait: 700, say: '' },
  { tool: 'write', args: { text: 'Try: "Hey Skyglide, open YouTube"', x: 330, y: 500 },
    wait: 1800, say: 'Say "Hey Skyglide" and tell me what to do.' },
  { tool: 'clear_annotations', args: {}, wait: 0, say: 'Demo done — your turn.' },
];

// Run the tour. `exec(name, args)` runs one tool, `sleep(ms)` waits,
// `onSay(text)` shows/speaks the caption. Stops early if shouldStop().
async function runDemo(exec, sleep, onSay, shouldStop) {
  let ran = 0;
  for (const step of STEPS) {
    if (shouldStop && shouldStop()) return `demo stopped after ${ran} steps`;
    if (step.say && onSay) onSay(step.say);
    let result;
    try { result = await exec(step.tool, step.args); }
    catch (e) { result = 'error: ' + (e && e.message || e); }
    if (String(result).startsWith('error:')) {
      try { await exec('clear_annotations', {}); } catch {}
      return 'error: demo step failed: ' + result;
    }
    ran++;
    if (step.wait) await sleep(step.wait);
    if (shouldStop && shouldStop()) {
      try { await exec('clear_annotations', {}); } catch {}
      return `demo stopped after ${ran} steps`;
    }
  }
  return 'demo complete';
}

module.exports = { STEPS, runDemo };
