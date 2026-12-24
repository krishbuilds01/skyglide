// Direct file work for Linux/Windows, mirroring Mac Files.swift, so
// "sort my Downloads" doesn't mean clicking through the file manager.
// Never overwrites. Trash is recoverable and returns the destination
// so history/undo can move it back. Paths expand ~ like Mac.
const fs = require('fs');
const os = require('os');
const path = require('path');

function expand(p) {
  const s = String(p || '').trim();
  if (s === '~') return os.homedir();
  if (s.startsWith('~/') || s.startsWith('~\\'))
    return path.join(os.homedir(), s.slice(2));
  return s;
}

function list(dir) {
  const root = expand(dir);
  let names;
  try { names = fs.readdirSync(root); }
  catch (e) { return 'error: cannot list ' + root + ' (' + e.code + ')'; }
  const lines = names.slice(0, 100).map((name) => {
    try {
      const st = fs.statSync(path.join(root, name));
      const kind = st.isDirectory() ? 'folder' : st.size + ' bytes';
      return `${name} (${kind}, ${st.mtime.toISOString().slice(0, 10)})`;
    } catch { return name; }
  });
  return lines.length ? lines.join('\n') : 'Empty folder';
}

function find(name, dir) {
  const root = expand(dir || '~');
  const needle = String(name || '').toLowerCase();
  if (!needle) return 'error: find needs a name';
  const hits = [];
  const walk = (current, depth) => {
    if (hits.length >= 50 || depth > 8) return;
    let entries;
    try { entries = fs.readdirSync(current, { withFileTypes: true }); }
    catch { return; }
    for (const entry of entries) {
      if (entry.name.startsWith('.')) continue;
      const full = path.join(current, entry.name);
      if (entry.name.toLowerCase().includes(needle)) hits.push(full);
      if (entry.isDirectory()) walk(full, depth + 1);
      if (hits.length >= 50) return;
    }
  };
  walk(root, 0);
  return hits.length ? hits.join('\n')
    : `Nothing matching "${name}" under ${root}`;
}

function move(from, to) {
  const src = expand(from);
  let dest = expand(to);
  if (!src || !dest) return 'error: move needs from and to';
  try {
    if (fs.existsSync(dest) && fs.statSync(dest).isDirectory())
      dest = path.join(dest, path.basename(src));
  } catch {}
  if (fs.existsSync(dest)) return 'error: ' + dest + ' already exists, not overwriting';
  try {
    fs.renameSync(src, dest);
  } catch (e) {
    if (e.code !== 'EXDEV') return 'error: ' + e.message;
    // Across filesystems rename fails; copy then remove, still no overwrite.
    try {
      fs.cpSync(src, dest, { recursive: true, errorOnExist: true });
      fs.rmSync(src, { recursive: true });
    } catch (e2) { return 'error: ' + e2.message; }
  }
  return 'Moved to ' + dest;
}

function makeFolder(dir) {
  const target = expand(dir);
  if (!target) return 'error: make_folder needs a path';
  try {
    fs.mkdirSync(target, { recursive: true });
    return 'Created ' + target;
  } catch (e) { return 'error: ' + e.message; }
}

// Freedesktop trash (Linux): files/ + info/*.trashinfo with original
// path, so the desktop Trash UI can restore it too. Returns the
// destination in the result text for history/undo, like Mac.
function trash(file, trashHome) {
  const src = expand(file);
  if (!src || !fs.existsSync(src)) return 'error: no such file ' + src;
  const home = trashHome || path.join(os.homedir(), '.local', 'share', 'Trash');
  const filesDir = path.join(home, 'files');
  const infoDir = path.join(home, 'info');
  try {
    fs.mkdirSync(filesDir, { recursive: true });
    fs.mkdirSync(infoDir, { recursive: true });
    let dest = path.join(filesDir, path.basename(src));
    for (let i = 1; fs.existsSync(dest); i++) {
      const ext = path.extname(src);
      dest = path.join(filesDir,
        path.basename(src, ext) + ' ' + i + ext);
    }
    fs.writeFileSync(path.join(infoDir, path.basename(dest) + '.trashinfo'),
      '[Trash Info]\nPath=' + encodeURI(src) + '\n' +
      'DeletionDate=' + new Date().toISOString().slice(0, 19) + '\n');
    const moved = move(src, dest);
    if (moved.startsWith('error:')) return moved;
    return 'Moved ' + path.basename(src) + ' to Trash (recoverable) at ' + dest;
  } catch (e) { return 'error: ' + e.message; }
}

function read(file) {
  const target = expand(file);
  try {
    return fs.readFileSync(target, 'utf8').slice(0, 8000);
  } catch (e) { return 'error: cannot read ' + target + ' (' + e.code + ')'; }
}

module.exports = { expand, list, find, move, makeFolder, trash, read };
