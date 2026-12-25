// Direct file work for Linux/Windows, mirroring Mac Files.swift, so
// "sort my Downloads" doesn't mean clicking through the file manager.
// Never overwrites. Trash is recoverable and returns the destination
// so history/undo can move it back. Paths expand ~ like Mac.
const fs = require('fs');
const os = require('os');
const path = require('path');

function expand(p) {
  const s = String(p || '').trim();
  if (!s) return s;
  if (s === '~') return os.homedir();
  if (s.startsWith('~/') || s.startsWith('~\\'))
    return path.join(os.homedir(), s.slice(2));
  // "~root/x" is root's home, not a folder literally named ~root in
  // ours (Mac expandingTildeInPath parity; sibling-of-home layout).
  const tildeUser = s.match(/^~([A-Za-z0-9._-]+)(?:[/\\](.*))?$/);
  if (tildeUser) {
    let me = ''; try { me = os.userInfo().username; } catch {}
    const base = tildeUser[1] === me ? os.homedir()
      : path.join(path.dirname(os.homedir()), tildeUser[1]);
    return tildeUser[2] ? path.join(base, tildeUser[2]) : base;
  }
  // "$HOME/Downloads" / "%USERPROFILE%\\Downloads" is how shells and the
  // model write home; as a literal folder name it never exists.
  const homeVar = s.match(/^(?:\$HOME|\$\{HOME\}|%USERPROFILE%|%HOME%)(?:[/\\](.*))?$/i);
  if (homeVar) return homeVar[1] ? path.join(os.homedir(), homeVar[1]) : os.homedir();
  // "Downloads/report.pdf" means the user's Downloads, not a folder
  // inside the app install dir (the process cwd).
  return path.isAbsolute(s) ? s : path.join(os.homedir(), s);
}
// existsSync follows links: a broken symlink at the destination looked
// absent and rename overwrote it, breaking never-overwrite.
const exists = (p) => { try { fs.lstatSync(p); return true; } catch { return false; } };

function list(dir) {
  const root = expand(dir || '~');
  try { if (!fs.statSync(root).isDirectory()) return 'error: ' + root + ' is a file, not a folder — read_file it'; }
  catch { return 'error: no such folder ' + root; }
  let entries;
  try { entries = fs.readdirSync(root, { withFileTypes: true }); }
  catch (e) { return 'error: cannot list ' + root + ' (' + e.code + ')'; }
  if (!entries.length) return 'Empty folder';
  // Dirent already knows folder-or-not: stat-ing all 5000 entries to show
  // 100 cost ~90ms. Sort first, stat only the rows actually shown.
  const isDir = (e) => e.isDirectory() ||
    (e.isSymbolicLink() && (() => {
      try { return fs.statSync(path.join(root, e.name)).isDirectory(); }
      catch { return false; }
    })());
  // Precomputed lower-case key: localeCompare per comparison cost ~half
  // the list time on a 10k-entry folder.
  const rows = entries.map((e) => ({ name: e.name, dir: isDir(e),
      key: e.name.toLowerCase() }))
    .sort((a, b) => (b.dir - a.dir) || (a.key < b.key ? -1 : a.key > b.key ? 1 : 0));
  const more = rows.length > 100 ? `\n(+${rows.length - 100} more — find_files to narrow)` : '';
  return rows.slice(0, 100).map((r) => {
    try {
      const st = fs.statSync(path.join(root, r.name));
      const p2 = (n) => String(n).padStart(2, '0');
      const date = `${st.mtime.getFullYear()}-${p2(st.mtime.getMonth() + 1)}-${p2(st.mtime.getDate())}`;
      return `${r.name} (${r.dir ? 'folder' : st.size + ' bytes'}, ${date})`; // local date, not UTC
    } catch { return r.name; }
  }).join('\n') + more;
}

function find(name, dir) {
  const root = expand(dir || '~');
  const needle = String(name || '').trim().toLowerCase();
  if (!needle) return 'error: find needs a name';
  if (!exists(root)) return 'error: no such folder ' + root;
  try {
    if (!fs.statSync(root).isDirectory())
      return 'error: ' + root + ' is a file, not a folder — read_file it';
  } catch { return 'error: no such folder ' + root; }
  const hits = [], literalHits = [];
  // Fragment match is against the path RELATIVE to the search root:
  // matching the absolute path made "Downloads" (or the username, or
  // "tmp") hit every file under it and junk-cap at 50. Separators are
  // normalised so "sub/report" and "sub\\report" both work anywhere.
  // "/sub/report" and "sub/" mean the same fragment as "sub/report":
  // the leading slash never appears in a relative path, so it missed.
  // "**/*.pdf" is how people write find-anywhere; the ** segment never
  // appears in a relative path, so it missed top-level files.
  // Accent-fold the needle ("resume" finds "résumé.pdf", Mac
  // localizedCaseInsensitiveContains parity); names fold only when
  // non-ASCII, so the common walk pays nothing.
  const fold = (x) => x.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  const frag = fold(needle.replace(/[/\\]+/g, '/').replace(/^(?:\.\/)+/, '')
    .replace(/^\/+|\/+$/g, '')
    .replace(/^(?:\*\*\/)+/, '').replace(/\/\*\*\//g, '/')
    .replace(/\/\*\*$/, '/*'));
  if (!frag || frag === '*') return 'error: find needs a name'; // "/" alone matched everything
  // "*.pdf" / "report*" / "report?.pdf" is how people ask; literal
  // matching found nothing. Glob-lite compiled once: * any run, ?
  // one char, anchored unless *-edged (same bands as before).
  // "[ab].txt" / "[a-z]*.pdf" / "[!a]*" bracket classes too: literal
  // matching found nothing. A malformed "[" stays literal.
  // "*.{pdf,docx}" / "{a,b}.pdf" brace alternation too.
  const globSrcOf = (s) => s.replace(/\{([^{}]+)\}|\[(!?)([^\]]+)\]|[*?]|./g,
    (m, brace, neg, cls) =>
      brace != null && brace.includes(',')
        ? '(?:' + brace.split(',').map(globSrcOf).join('|') + ')'
      : cls != null ? '[' + (neg ? '^' : '') +
          cls.replace(/\\/g, '\\\\').replace(/^\]/, '\\]') + ']'
        : m === '*' ? '.*' : m === '?' ? '.'
        : m.replace(/[.+^${}()|[\]\\]/g, '\\$&'));
  const globSrc = globSrcOf(frag);
  let glob = null;
  if (/[*?\[]/.test(frag) || frag.includes('{')) {
    try { glob = new RegExp('^' + globSrc + '$'); } catch { glob = null; }
  }
  const globHit = (text) => glob.test(text);
  const fragSlash = frag.includes('/');
  // ".config/*.json" / ".env" asks for hidden folders explicitly;
  // skipping them said nothing matching. A plain "*.pdf" does NOT:
  // walking ~/.cache for it doubled the scan and junk-capped the hits.
  const wantHidden = frag.split('/').some((seg) => seg.startsWith('.'));
  let seen = 0, capped = false, deep = false;
  const visited = new Set(); // symlinked folders: follow, but never loop
  // Track each folder's real path as we go: a symlink to a sibling
  // folder already walked used to re-walk it and report every hit
  // twice. Normal folders derive theirs from the parent (no realpath
  // syscall per directory — that was most of a many-folder find).
  const walk = (current, depth, rel, realCurrent) => {
    if (realCurrent == null) {
      try { realCurrent = fs.realpathSync(current); } catch { return; }
    }
    if (visited.has(realCurrent)) return;
    visited.add(realCurrent);
    // A whole-home scan with no visit cap froze the app (sync walk).
    if (depth > 8) { deep = true; return; } // silent cap said "nothing matching"
    if (hits.length >= 50) return;
    if (seen > 20000) { capped = true; return; }
    let entries;
    try { entries = fs.readdirSync(current, { withFileTypes: true }); }
    catch { return; }
    for (const entry of entries) {
      // Cap inside the loop too: one flat folder with 100k entries
      // never recursed, so the walk-entry check never fired.
      if (++seen > 20000) { capped = true; return; }
      // One stat per symlink, shared by the hidden check and the
      // descend check below (hidden symlinks stat-ed twice).
      const linkDir = entry.isSymbolicLink() && (() => {
        try {
          return fs.statSync(path.join(current, entry.name)).isDirectory();
        } catch { return false; }
      })();
      // Hidden files still match ("*.env" finds ".env"); hidden folders
      // are not descended unless asked — that walk was the slow part.
      if (entry.name.startsWith('.') && !wantHidden &&
          (entry.isDirectory() || linkDir)) continue;
      // Full path only for hits/dirs: path.join per entry was most of
      // a miss walk over a big folder.
      let full = null;
      const fullPath = () => full ??= path.join(current, entry.name);
      // Path-fragment match only when the needle has a separator:
      // a plain "Downloads" must return the folder, not its contents.
      // relPath built only then (or for recursion), not per file.
      const relPath = fragSlash || entry.isDirectory()
        ? (rel ? rel + '/' + entry.name : entry.name) : '';
      let nameLower = entry.name.toLowerCase(); // once, not per check
      let relLower = fragSlash ? relPath.toLowerCase() : '';
      if (/[^\x00-\x7F]/.test(nameLower)) nameLower = fold(nameLower);
      if (/[^\x00-\x7F]/.test(relLower)) relLower = fold(relLower);
      // A file literally named "data[1].csv": the bracket glob matched
      // "data1" instead and missed the real file. Literal wins below.
      if (glob && (nameLower.includes(frag) ||
          (fragSlash && relLower.includes(frag))))
        literalHits.push(fullPath());
      else if ((glob ? globHit(nameLower) : nameLower.includes(frag)) ||
          (fragSlash && (glob ? globHit(relLower)
            : relLower.includes(frag))))
        hits.push(fullPath());
      if (entry.isDirectory())
        walk(fullPath(), depth + 1, relPath, path.join(realCurrent, entry.name));
      else if (linkDir) walk(fullPath(), depth + 1, relPath, null);
      if (hits.length >= 50) return;
    }
  };
  walk(root, 0, '');
  const note = capped ? '\n(search stopped after 20000 entries — narrow the folder)'
    : hits.length >= 50 ? '\n(first 50 matches — narrow the name or folder)'
    : deep ? '\n(folders deeper than 8 levels were not searched)' : '';
  const found = literalHits.length ? literalHits : hits;
  return (found.length ? found.join('\n')
    : `Nothing matching "${name}" under ${root}`) + note;
}

// The home folder / filesystem root are never a move or trash target:
// "trash ~" from a misheard command would take the user's whole life.
const isProtected = (p) => {
  const abs = path.resolve(p);
  return abs === path.parse(abs).root || abs === path.resolve(os.homedir());
};

function move(from, to) {
  const src = expand(from);
  let dest = expand(to);
  if (!src || !dest) return 'error: move needs from and to';
  if (!exists(src)) return 'error: no such file ' + src;
  if (isProtected(src)) return 'error: refusing to move your home folder or the filesystem root';
  // "move x newdir/" means into newdir: a missing one is a missing
  // folder, not a raw ENOTDIR from rename.
  if (/[/\\]$/.test(String(to).trim()) && !exists(dest))
    return 'error: destination folder does not exist: ' + dest;
  const parent = path.dirname(path.resolve(dest));
  try { if (!fs.statSync(parent).isDirectory())
    return 'error: destination folder is a file: ' + parent; }
  catch { return 'error: destination folder does not exist: ' + parent; }
  try {
    if (exists(dest) && fs.statSync(dest).isDirectory())
      dest = path.join(dest, path.basename(src));
  } catch {}
  if (exists(dest)) return 'error: ' + dest + ' already exists, not overwriting';
  // Moving a folder into itself: rename gave raw EINVAL, cross-device
  // copy would recurse into its own destination.
  const srcAbs = path.resolve(src), destAbs = path.resolve(dest);
  // Through a symlink the lexical check misses it and rename dies EINVAL
  // (cross-device copy would recurse into its own destination).
  let realSrc = srcAbs, realDest = destAbs;
  try { realSrc = fs.realpathSync(src); } catch {}
  try { realDest = path.join(fs.realpathSync(path.dirname(dest)), path.basename(dest)); } catch {}
  if (destAbs === srcAbs || destAbs.startsWith(srcAbs + path.sep) ||
      realDest === realSrc || realDest.startsWith(realSrc + path.sep))
    return 'error: cannot move ' + src + ' into itself';
  try {
    fs.renameSync(src, dest);
  } catch (e) {
    if (e.code !== 'EXDEV') return 'error: ' + e.message;
    // Across filesystems rename fails; copy then remove, still no overwrite.
    try {
      fs.cpSync(src, dest, { recursive: true, errorOnExist: true });
      fs.rmSync(src, { recursive: true });
    } catch (e2) {
      // A half-copied destination blocked every retry with "already
      // exists"; it is ours (errorOnExist), so clean it up.
      try { fs.rmSync(dest, { recursive: true, force: true }); } catch {}
      return 'error: ' + e2.message;
    }
  }
  return 'Moved to ' + dest;
}

function makeFolder(dir) {
  const target = expand(dir);
  if (!target) return 'error: make_folder needs a path';
  // Existing folder reported "Created" and history made it undoable —
  // undo would delete a folder the user already had.
  if (exists(target)) return 'error: ' + target + ' already exists';
  try {
    fs.mkdirSync(target, { recursive: true });
    return 'Created ' + target;
  } catch (e) { return 'error: ' + e.message; }
}

// Freedesktop trash (Linux): files/ + info/*.trashinfo with original
// path, so the desktop Trash UI can restore it too. Returns the
// destination in the result text for history/undo, like Mac.
function trash(file, trashHome) {
  if (!expand(file)) return 'error: trash needs a path';
  const src = path.resolve(expand(file));
  if (!exists(src)) return 'error: no such file ' + src;
  if (isProtected(src)) return 'error: refusing to trash your home folder or the filesystem root';
  const home = trashHome || path.join(os.homedir(), '.local', 'share', 'Trash');
  const filesDir = path.join(home, 'files');
  const infoDir = path.join(home, 'info');
  try {
    fs.mkdirSync(filesDir, { recursive: true });
    fs.mkdirSync(infoDir, { recursive: true });
    let dest = path.join(filesDir, path.basename(src));
    // An orphan .trashinfo (earlier failed trash) must not be overwritten:
    // it is the only record of where that earlier file came from.
    for (let i = 1; exists(dest) ||
        exists(path.join(infoDir, path.basename(dest) + '.trashinfo')); i++) {
      const ext = path.extname(src);
      dest = path.join(filesDir,
        path.basename(src, ext) + ' ' + i + ext);
    }
    // DeletionDate is local time in the freedesktop spec; UTC read back
    // hours off in the desktop Trash UI (IST: 5.5 h wrong).
    const now = new Date(), p2 = (n) => String(n).padStart(2, '0');
    const stamp = `${now.getFullYear()}-${p2(now.getMonth() + 1)}-${p2(now.getDate())}` +
      `T${p2(now.getHours())}:${p2(now.getMinutes())}:${p2(now.getSeconds())}`;
    fs.writeFileSync(path.join(infoDir, path.basename(dest) + '.trashinfo'),
      '[Trash Info]\nPath=' + src.split('/').map(encodeURIComponent).join('/') + '\n' +
      'DeletionDate=' + stamp + '\n');
    const moved = move(src, dest);
    if (moved.startsWith('error:')) {
      try { fs.rmSync(path.join(infoDir, path.basename(dest) + '.trashinfo')); } catch {}
      return moved;
    }
    return 'Moved ' + path.basename(src) + ' to Trash (recoverable) at ' + dest;
  } catch (e) { return 'error: ' + e.message; }
}

function read(file) {
  const target = expand(file);
  if (!target) return 'error: read_file needs a path';
  try {
    const st = fs.statSync(target);
    if (st.isDirectory())
      return 'error: ' + target + ' is a folder — list_files it';
    // A FIFO/device blocks openSync forever (named pipe with no writer
    // froze the whole app); only regular files are readable text.
    if (!st.isFile())
      return 'error: ' + target + ' is not a regular file, cannot read it';
    // Read only the head: a 2GB file used to be loaded whole to slice 8k.
    const fd = fs.openSync(target, 'r');
    const buf = Buffer.alloc(32000);
    let n;
    try { n = fs.readSync(fd, buf, 0, buf.length, 0); }
    finally { fs.closeSync(fd); }
    const head = buf.subarray(0, n);
    // UTF-16 is what Windows Notepad/PowerShell write by default: its NUL
    // bytes read as "binary" and the file was refused. BOM decides.
    // Never split a surrogate pair at the cut (lone half = broken glyph).
    const trunc = (t) => t.length > 8000
      ? t.slice(0, /[\uD800-\uDBFF]/.test(t[7999]) ? 7999 : 8000) +
        '\n[truncated, ' + st.size + ' bytes total]' : t;
    if (head[0] === 0xff && head[1] === 0xfe)
      return trunc(head.subarray(2).toString('utf16le')) || '(empty file)';
    if (head[0] === 0xfe && head[1] === 0xff) {
      // Odd tail byte (truncated write): swap16 throws on odd length.
      const body = head.subarray(2, 2 + ((head.length - 2) & ~1));
      const swapped = Buffer.from(body);
      swapped.swap16();
      return trunc(swapped.toString('utf16le')) || '(empty file)';
    }
    if (head.includes(0)) {
      // UTF-16 without a BOM (PowerShell > file): NULs sit on one side
      // of almost every pair. That pattern is text, not binary.
      let odd = 0, even = 0, pairs = Math.floor(head.length / 2);
      for (let i = 0; i + 1 < head.length; i += 2) {
        if (head[i] === 0) even++;
        if (head[i + 1] === 0) odd++;
      }
      const enc = pairs > 4 && odd > pairs * 0.7 && even < pairs * 0.1 ? 'utf16le'
        : pairs > 4 && even > pairs * 0.7 && odd < pairs * 0.1 ? 'utf16be' : null;
      if (enc === 'utf16le') return trunc(head.toString('utf16le')) || '(empty file)';
      if (enc === 'utf16be') {
        const body = head.subarray(0, head.length & ~1);
        const swapped = Buffer.from(body); swapped.swap16();
        return trunc(swapped.toString('utf16le')) || '(empty file)';
      }
      return 'error: ' + target + ' looks binary, not text';
    }
    // Latin-1 / Windows-1252 text (old Notepad, exported CSVs): UTF-8
    // decoding garbled every accent into U+FFFD. Fatal-decode first;
    // a split codepoint at the 32k cut is the only innocent failure.
    let utf8 = null;
    try { utf8 = new TextDecoder('utf-8', { fatal: true }).decode(head); }
    catch {
      if (st.size > head.length) {
        for (let cut = 1; cut <= 3 && utf8 == null; cut++) {
          try { utf8 = new TextDecoder('utf-8', { fatal: true })
            .decode(head.subarray(0, head.length - cut)); } catch {}
        }
        if (utf8 != null) utf8 = head.toString('utf8');
      }
    }
    if (utf8 != null) return trunc(utf8.replace(/^\uFEFF/, '')) || '(empty file)';
    // Control-byte soup is binary, not cp1252 text.
    let controls = 0;
    for (const b of head)
      if (b < 32 && b !== 9 && b !== 10 && b !== 13 && b !== 12) controls++;
    if (controls > head.length / 50)
      return 'error: ' + target + ' looks binary, not text';
    // Manual cp1252: Node 20 small-icu TextDecoder maps 0x93 to the
    // control U+0093, not the smart quote (CI caught it, local didn't).
    const hi = '\u20AC\u0081\u201A\u0192\u201E\u2026\u2020\u2021' +
      '\u02C6\u2030\u0160\u2039\u0152\u008D\u017D\u008F\u0090' +
      '\u2018\u2019\u201C\u201D\u2022\u2013\u2014\u02DC\u2122' +
      '\u0161\u203A\u0153\u009D\u017E\u0178';
    let text = '';
    for (const b of head)
      text += b >= 0x80 && b < 0xA0 ? hi[b - 0x80] : String.fromCharCode(b);
    return trunc(text) || '(empty file)';
  } catch (e) { return 'error: cannot read ' + target + ' (' + (e.code || e.message) + ')'; }
}

module.exports = { expand, list, find, move, makeFolder, trash, read, isProtected };
