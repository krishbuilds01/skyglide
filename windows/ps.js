// One long-lived PowerShell instead of a fresh one per tool call.
// Spawning powershell + Add-Type compile cost several hundred ms on every
// click; this pays it once, then each call is just stdin -> marker on stdout.
const { spawn } = require('child_process');

function createPs(init = '', { spawnFn = spawn, timeoutMs = 10000 } = {}) {
  let proc = null, pending = null, buf = '', seq = 0, queue = Promise.resolve(), resolvedAt = 0;

  function start() {
    const mine = spawnFn('powershell', ['-NoProfile', '-NoLogo', '-Command', '-'], { windowsHide: true });
    proc = mine;
    buf = '';
    mine.stdout.on('data', (d) => { if (proc === mine) {
      buf += d;
      if (buf.length > 1048576) buf = buf.slice(-262144); // flood guard
      drain();
    } });
    // Late stderr from the previous script must not fail the next one.
    mine.stderr.on('data', (d) => { if (proc === mine && pending &&
      Date.now() - resolvedAt > 100) pending.err += d; });
    // Writing to a dead PowerShell EPIPEs async; unhandled it crashed main.
    mine.stdin.on('error', () => {});
    const dead = (why) => {
      if (proc !== mine) return; // a replaced process dying late must not clobber its successor
      const p = pending; pending = null; proc = null;
      if (p) { clearTimeout(p.timer); p.resolve('error: PowerShell ' + why + (p.err.trim() ? ' — ' + p.err.trim().slice(0, 200) : '')); }
    };
    mine.on('exit', () => dead('exited'));
    mine.on('error', (e) => dead('failed to start: ' + e.message));
    if (init) mine.stdin.write(init + '\n');
  }

  function drain() {
    if (!pending) return;
    const i = buf.indexOf(pending.marker);
    if (i < 0) return;
    const out = buf.slice(0, i);
    buf = buf.slice(i + pending.marker.length);
    const p = pending; pending = null; resolvedAt = Date.now();
    clearTimeout(p.timer);
    p.resolve(clean(out, p.err));
  }

  // Strip the interactive prompt and turn our error line into a plain result
  // the model can read and retry from, instead of a fake "done".
  function clean(out, err) {
    const lines = out.split(/\r?\n/).map((l) => l.replace(/^PS [^>]*>\s?/, '').trim()).filter(Boolean);
    const bad = lines.find((l) => l.startsWith('__SKY_ERR__'));
    if (bad) return 'error: ' + bad.slice('__SKY_ERR__'.length).trim().slice(0, 300);
    const text = lines.join('\n').trim();
    if (!text && err.trim()) return 'error: ' + err.trim().slice(0, 300);
    return text;
  }

  function exec(script) {
    return new Promise((resolve) => {
      if (!proc) start();
      const marker = `__SKY_DONE_${++seq}_${Math.random().toString(36).slice(2, 10)}__`;
      pending = {
        marker, resolve, err: '',
        timer: setTimeout(() => {
          pending = null;
          try { proc && proc.kill(); } catch {}
          proc = null;
          resolve('error: timed out');
        }, timeoutMs),
      };
      const wrapped = `try {\n${script}\n} catch { Write-Output ('__SKY_ERR__' + $_.Exception.Message) }\nWrite-Output '${marker}'\n`;
      try { proc.stdin.write(wrapped); } catch (e) {
        const p = pending; pending = null; clearTimeout(p.timer);
        resolve('error: PowerShell write failed: ' + e.message);
      }
    });
  }

  // Serial: one script at a time, in the order the model sent them.
  const run = (script) => {
    const result = queue.then(() => exec(script));
    queue = result.catch(() => {});
    return result;
  };
  run.close = () => { try { proc && proc.kill(); } catch {} proc = null; };
  return run;
}

module.exports = { createPs };
