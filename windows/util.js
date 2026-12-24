// Pure helpers for Skyglide Windows, kept separate so they can be
// unit-tested without Electron. Mirrors linux/tools.js where they overlap.

// Parse one local-model reply into {say, tools, done}. Models wrap JSON in
// prose or code fences; take the outermost {...} and validate tool shapes.
function parseLocalReply(text) {
  // Prose may contain braces before/after the JSON. Balanced-brace scan
  // (string-aware) from each '{': the old try-every-{start,end} pair was
  // quadratic — 2000 braces froze the panel >30 s on a looping model.
  const str = String(text || '').slice(0, 65536);
  let j = null;
  for (let start = str.indexOf('{'), tries = 0;
       start >= 0 && !j && tries < 24;
       start = str.indexOf('{', start + 1), tries++) {
    let depth = 0, inStr = false, esc = false, end = -1;
    for (let i = start; i < str.length; i++) {
      const c = str[i];
      if (inStr) {
        if (esc) esc = false;
        else if (c === '\\') esc = true;
        else if (c === '"') inStr = false;
      } else if (c === '"') inStr = true;
      else if (c === '{') depth++;
      else if (c === '}' && --depth === 0) { end = i; break; }
    }
    if (end < 0) continue;
    try {
      const cand = JSON.parse(str.slice(start, end + 1));
      if (cand && typeof cand === 'object' && !Array.isArray(cand) &&
          ('tools' in cand || 'say' in cand || 'done' in cand)) j = cand;
    } catch {}
  }
  if (!j) return null;
  // Cap the batch: a looping model returning 500 tools would run them all.
  const tools = Array.isArray(j.tools) ? j.tools
    .filter((t) => t && typeof t.name === 'string' && t.name.trim()).slice(0, 20)
    .map((t) => ({ name: t.name.trim().toLowerCase(),
      args: (t.args && typeof t.args === 'object' && !Array.isArray(t.args)) ? t.args : {} })) : [];
  // done:"false" is truthy in JS and ended tasks the model meant to
  // continue; only a real true (or the string "true") is done.
  return { say: typeof j.say === 'string' ? j.say.trim().slice(0, 1000) : '', tools,
    done: j.done === true || j.done === 'true' };
}

// Ollama speaks /api/chat; everything else is OpenAI-compatible. A custom
// Ollama port works by ending the URL in /api.
const isOllama = (base) => {
  try { const u = new URL(String(base || ''));
    return u.port === '11434' || u.pathname.replace(/\/$/, '').endsWith('/api');
  } catch { return String(base || '').endsWith('/api'); }
};

// "v1.7.1" -> [1,7,1], anything unparseable -> null.
function parseVersion(v) {
  const m = String(v || '').trim().replace(/^v/i, '').match(/^(\d+)\.(\d+)\.(\d+)/);
  return m ? [+m[1], +m[2], +m[3]] : null;
}
function isNewer(tag, current) {
  const a = parseVersion(tag), b = parseVersion(current);
  if (!a || !b) return false;
  for (let i = 0; i < 3; i++) if (a[i] !== b[i]) return a[i] > b[i];
  return false;
}

// The portable EXE for this machine's arch from a GitHub release's assets.
// Release files are Skyglide-Windows-<version>-<arch>.exe (x64 / ia32).
function pickWindowsAsset(assets, arch) {
  const want = arch === 'ia32' ? 'ia32' : 'x64';
  return (assets || []).find((a) =>
    new RegExp(`^Skyglide-Windows-.*-${want}\\.exe$`, 'i').test(a.name || '') &&
    /^https:\/\/github\.com\/[^/]+\/[^/]+\/releases\/download\//.test(a.browser_download_url || '')) || null;
}

const psQuote = (s) => "'" + String(s).replace(/'/g, "''") + "'";

// Helper that runs after Skyglide exits: wait for the old process (and the
// portable wrapper holding the EXE file) to let go, swap in the downloaded
// EXE over the portable file the user launched, relaunch it, clean up.
function updateScript({ pid, downloaded, target }) {
  return [
    `$pidToWait = ${Number(pid) || 0}`,
    `try { Wait-Process -Id $pidToWait -Timeout 30 -ErrorAction Stop } catch {}`,
    `$src = ${psQuote(downloaded)}; $dst = ${psQuote(target)}`,
    `$ok = $false`,
    `for ($i = 0; $i -lt 40 -and -not $ok; $i++) {`,
    `  try { Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop; $ok = $true }`,
    `  catch { Start-Sleep -Milliseconds 500 }`,
    `}`,
    // Swap failed (file still locked): relaunch the old EXE and keep the
    // download — deleting it and staying closed stranded the user.
    `Start-Process -FilePath $dst`,
    `if ($ok) { Remove-Item -LiteralPath $src -Force -ErrorAction SilentlyContinue }`,
    `Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue`,
    ``,
  ].join('\r\n');
}

module.exports = { parseLocalReply, isOllama, parseVersion, isNewer, pickWindowsAsset, updateScript };
