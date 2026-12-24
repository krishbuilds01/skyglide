// Esc, Skydive-style, mirroring Mac EscapeKey (Takeover.swift): first press
// stops whatever is running, a second one right after disconnects. Idle and
// connected, the first press only arms the second; disconnected, Esc is not
// ours to act on. Pure so tests can pin the exact Mac semantics.
function createEscape() {
  const windowS = 1.5;
  let armedAt = -Infinity;
  return {
    press(now, busy, connected) {
      if (!connected) { armedAt = -Infinity; return 'ignore'; }
      if (now - armedAt <= windowS) { armedAt = -Infinity; return 'disconnect'; }
      armedAt = now;
      return busy ? 'stop' : 'ignore';
    },
  };
}
module.exports = { createEscape };
