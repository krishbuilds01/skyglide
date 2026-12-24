const { test } = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const files = require('./files');

function tmp() {
  return fs.mkdtempSync(path.join(os.tmpdir(), 'skyglide-files-'));
}

test('list, find, read in a real folder', () => {
  const dir = tmp();
  fs.writeFileSync(path.join(dir, 'notes.txt'), 'hello skyglide');
  fs.mkdirSync(path.join(dir, 'sub'));
  fs.writeFileSync(path.join(dir, 'sub', 'notes-copy.txt'), 'x');
  assert.match(files.list(dir), /notes\.txt \(\d+ bytes/);
  assert.match(files.list(dir), /sub \(folder/);
  assert.equal(files.list(path.join(dir, 'sub')).includes('notes-copy'), true);
  assert.match(files.find('notes', dir), /notes\.txt/);
  assert.match(files.find('notes', dir), /notes-copy\.txt/);
  assert.match(files.find('zzz', dir), /Nothing matching/);
  assert.equal(files.read(path.join(dir, 'notes.txt')), 'hello skyglide');
  assert.match(files.read(path.join(dir, 'nope.txt')), /^error:/);
  assert.match(files.list(path.join(dir, 'nope')), /^error:/);
  fs.rmSync(dir, { recursive: true });
});

test('move never overwrites, moves into folders, make_folder', () => {
  const dir = tmp();
  const a = path.join(dir, 'a.txt');
  fs.writeFileSync(a, 'a');
  fs.writeFileSync(path.join(dir, 'b.txt'), 'b');
  assert.match(files.move(a, path.join(dir, 'b.txt')), /already exists/);
  assert.equal(fs.readFileSync(a, 'utf8'), 'a'); // untouched
  const sub = path.join(dir, 'sorted');
  assert.equal(files.makeFolder(sub), 'Created ' + sub);
  assert.equal(files.move(a, sub), 'Moved to ' + path.join(sub, 'a.txt'));
  assert.equal(fs.existsSync(a), false);
  assert.equal(fs.readFileSync(path.join(sub, 'a.txt'), 'utf8'), 'a');
  fs.rmSync(dir, { recursive: true });
});

test('trash is recoverable, writes trashinfo, dedupes names', () => {
  const dir = tmp();
  const trashHome = path.join(dir, 'Trash');
  const a = path.join(dir, 'report.txt');
  fs.writeFileSync(a, 'v1');
  const out = files.trash(a, trashHome);
  assert.match(out, /to Trash \(recoverable\) at /);
  const dest = out.split(' at ')[1];
  assert.equal(fs.readFileSync(dest, 'utf8'), 'v1');
  assert.equal(fs.existsSync(a), false);
  const info = fs.readFileSync(
    path.join(trashHome, 'info', 'report.txt.trashinfo'), 'utf8');
  assert.match(info, /\[Trash Info\]/);
  assert.ok(info.includes(encodeURI(a)));
  // Same name again: gets a distinct trash slot, first one kept.
  fs.writeFileSync(a, 'v2');
  const dest2 = files.trash(a, trashHome).split(' at ')[1];
  assert.notEqual(dest2, dest);
  assert.equal(fs.readFileSync(dest, 'utf8'), 'v1');
  assert.equal(fs.readFileSync(dest2, 'utf8'), 'v2');
  assert.match(files.trash(path.join(dir, 'ghost.txt'), trashHome), /^error:/);
  fs.rmSync(dir, { recursive: true });
});

test('expand handles tilde', () => {
  assert.equal(files.expand('~'), os.homedir());
  assert.equal(files.expand('~/Downloads'), path.join(os.homedir(), 'Downloads'));
  assert.equal(files.expand('/tmp/x'), '/tmp/x');
  assert.equal(files.expand('$HOME/Downloads'),
    path.join(os.homedir(), 'Downloads'));
  assert.equal(files.expand('%USERPROFILE%\\Downloads'),
    path.join(os.homedir(), 'Downloads'));
  assert.equal(files.expand('${HOME}'), os.homedir());
});

test('existing folder, binary read, missing find root are honest errors', () => {
  const dir = tmp();
  assert.match(files.makeFolder(dir), /already exists/);
  fs.writeFileSync(path.join(dir, 'bin.dat'), Buffer.from([0x89, 0x00, 0x01]));
  assert.match(files.read(path.join(dir, 'bin.dat')), /binary/);
  assert.match(files.read(dir), /is a folder/);
  assert.match(files.find('x', path.join(dir, 'nope')), /^error: no such folder/);
  assert.match(files.move(path.join(dir, 'ghost'), dir), /^error: no such file/);
  assert.match(files.trash('', path.join(dir, 'Trash')), /^error:/);
  // Big file: only the head is read, first 8000 chars + honest note.
  fs.writeFileSync(path.join(dir, 'big.txt'), 'a'.repeat(100000));
  assert.match(files.read(path.join(dir, 'big.txt')),
    /^a{8000}\n\[truncated, 100000 bytes total\]$/);
  fs.rmSync(dir, { recursive: true });
});

test('relative paths mean home; broken symlink dest never overwritten', () => {
  assert.equal(files.expand('Downloads/x.txt'),
    path.join(os.homedir(), 'Downloads', 'x.txt'));
  const dir = tmp();
  fs.writeFileSync(path.join(dir, 'a.txt'), 'a');
  fs.symlinkSync(path.join(dir, 'gone'), path.join(dir, 'link'));
  assert.match(files.move(path.join(dir, 'a.txt'), path.join(dir, 'link')),
    /already exists/);
  assert.equal(fs.readFileSync(path.join(dir, 'a.txt'), 'utf8'), 'a');
  for (let i = 0; i < 105; i++)
    fs.writeFileSync(path.join(dir, 'f' + String(i).padStart(3, '0')), 'x');
  assert.match(files.list(dir), /\(\+\d+ more/);
  fs.rmSync(dir, { recursive: true });
});

test('move into itself refused; empty read honest; find follows symlink dirs', () => {
  const dir = tmp();
  fs.mkdirSync(path.join(dir, 'a/b'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'a/deep.txt'), 'x');
  assert.match(files.move(path.join(dir, 'a'), path.join(dir, 'a/b/a')),
    /into itself/);
  fs.writeFileSync(path.join(dir, 'empty.txt'), '');
  assert.equal(files.read(path.join(dir, 'empty.txt')), '(empty file)');
  const other = tmp();
  fs.symlinkSync(path.join(dir, 'a'), path.join(other, 'link'));
  fs.symlinkSync(other, path.join(other, 'loop')); // cycle must not hang
  assert.match(files.find('deep.txt', other), /deep\.txt/);
  fs.rmSync(dir, { recursive: true });
  fs.rmSync(other, { recursive: true });
});

test('utf16 read, symlink-into-itself, trash orphan info kept', () => {
  const dir = tmp();
  fs.writeFileSync(path.join(dir, 'u.txt'),
    Buffer.concat([Buffer.from([0xff, 0xfe]), Buffer.from('héllo', 'utf16le')]));
  assert.equal(files.read(path.join(dir, 'u.txt')), 'héllo');
  fs.writeFileSync(path.join(dir, 'bom.txt'), '\ufeffhello');
  assert.equal(files.read(path.join(dir, 'bom.txt')), 'hello');
  fs.mkdirSync(path.join(dir, 'a'));
  fs.symlinkSync(path.join(dir, 'a'), path.join(dir, 'link'));
  assert.match(files.move(path.join(dir, 'a'), path.join(dir, 'link/sub')),
    /into itself/);
  const trashHome = path.join(dir, 'Trash');
  fs.mkdirSync(path.join(trashHome, 'info'), { recursive: true });
  fs.writeFileSync(path.join(trashHome, 'info/t.txt.trashinfo'), 'OLD');
  fs.writeFileSync(path.join(dir, 't.txt'), 'x');
  assert.match(files.trash(path.join(dir, 't.txt'), trashHome), /t 1\.txt/);
  assert.equal(fs.readFileSync(
    path.join(trashHome, 'info/t.txt.trashinfo'), 'utf8'), 'OLD');
  fs.rmSync(dir, { recursive: true });
});

test('home/root protected, find trims + root-file honest, utf16be odd tail', () => {
  assert.match(files.trash('~'), /refusing to trash/);
  assert.match(files.move('~', '/tmp/nowhere-x'), /refusing to move/);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'skyglide-files2-'));
  fs.writeFileSync(path.join(dir, 'u.txt'),
    Buffer.from([0xfe, 0xff, 0, 72, 0])); // BE "H" + truncated byte
  assert.equal(files.read(path.join(dir, 'u.txt')), 'H');
  assert.match(files.find(' u ', dir), /u\.txt/);
  assert.match(files.find('u', path.join(dir, 'u.txt')), /is a file/);
  fs.rmSync(dir, { recursive: true });
});

test('read/find truncation honest, list/move parent-file honest, isProtected exported', () => {
  const dir = tmp();
  fs.writeFileSync(path.join(dir, 'big.txt'), 'x'.repeat(20000));
  assert.match(files.read(path.join(dir, 'big.txt')), /\[truncated, 20000 bytes total\]/);
  for (let i = 0; i < 60; i++) fs.writeFileSync(path.join(dir, 'match' + i + '.txt'), '');
  assert.match(files.find('match', dir), /first 50 matches/);
  assert.match(files.list(path.join(dir, 'big.txt')), /is a file, not a folder/);
  assert.match(files.move(path.join(dir, 'match0.txt'),
    path.join(dir, 'big.txt', 'x.txt')), /destination folder is a file/);
  assert.equal(files.isProtected(os.homedir()), true);
  assert.equal(files.isProtected(dir), false);
  fs.rmSync(dir, { recursive: true });
});

test('utf16 without BOM reads as text, find matches path fragment', () => {
  const dir = tmp();
  fs.writeFileSync(path.join(dir, 'ps.txt'),
    Buffer.from('hello skyglide, no bom here', 'utf16le'));
  assert.equal(files.read(path.join(dir, 'ps.txt')),
    'hello skyglide, no bom here');
  fs.mkdirSync(path.join(dir, 'sub'));
  fs.writeFileSync(path.join(dir, 'sub', 'report.pdf'), 'x');
  assert.match(files.find('sub/report', dir), /report\.pdf/);
  fs.writeFileSync(path.join(dir, 'bin.dat'),
    Buffer.from([0, 1, 2, 0, 0, 3, 4, 0, 0, 5, 6, 0, 9, 9, 9, 9]));
  assert.match(files.read(path.join(dir, 'bin.dat')), /looks binary/);
  fs.rmSync(dir, { recursive: true });
});

test('find fragment is relative to root, separators normalised; read cut is surrogate-safe', () => {
  const dir = tmp();
  fs.mkdirSync(path.join(dir, 'Downloads', 'sub'), { recursive: true });
  for (let i = 0; i < 60; i++)
    fs.writeFileSync(path.join(dir, 'Downloads', 'f' + i + '.txt'), 'x');
  fs.writeFileSync(path.join(dir, 'Downloads', 'sub', 'report.pdf'), 'x');
  // "Downloads" is a folder name here, not a match for all 61 files.
  assert.equal(files.find('Downloads', dir).split('\n').length, 1);
  assert.match(files.find('sub\\report', dir), /report\.pdf/);
  assert.match(files.find('sub/report', dir), /report\.pdf/);
  fs.writeFileSync(path.join(dir, 'emoji.txt'),
    'a'.repeat(7999) + '\u{1F600}'.repeat(10));
  const out = files.read(path.join(dir, 'emoji.txt'));
  assert.equal(/[\uD800-\uDBFF](?![\uDC00-\uDFFF])/.test(out), false);
  fs.rmSync(dir, { recursive: true });
});

test('find fragment tolerates leading/trailing slashes', () => {
  const dir = tmp();
  fs.mkdirSync(path.join(dir, 'sub'));
  fs.writeFileSync(path.join(dir, 'sub', 'report.pdf'), 'x');
  assert.match(files.find('/sub/report', dir), /report\.pdf/);
  assert.match(files.find('sub/', dir), /sub$/m);
  fs.rmSync(dir, { recursive: true });
});

test('move into a missing folder/ is an honest error, not raw ENOTDIR', () => {
  const dir = tmp();
  fs.writeFileSync(path.join(dir, 'a.txt'), 'x');
  assert.match(files.move(path.join(dir, 'a.txt'), path.join(dir, 'newdir') + '/'),
    /destination folder does not exist/);
  assert.ok(fs.existsSync(path.join(dir, 'a.txt'))); // untouched
  fs.mkdirSync(path.join(dir, 'real'));
  assert.match(files.move(path.join(dir, 'a.txt'), path.join(dir, 'real') + '/'),
    /Moved to/);
  fs.rmSync(dir, { recursive: true });
});

test('find still follows a symlinked folder once, never loops', () => {
  const dir = tmp();
  fs.mkdirSync(path.join(dir, 'real'));
  fs.writeFileSync(path.join(dir, 'real', 'report.pdf'), 'x');
  fs.symlinkSync(dir, path.join(dir, 'loop')); // points at its own parent
  const out = files.find('report', dir);
  assert.match(out, /report\.pdf/);
  assert.equal(out.split('\n').filter((l) => l.includes('report.pdf')).length, 1);
  fs.rmSync(dir, { recursive: true });
});

test('find does not re-walk a symlink to an already-walked folder', () => {
  const dir = tmp();
  fs.mkdirSync(path.join(dir, 'real'));
  fs.writeFileSync(path.join(dir, 'real', 'report.pdf'), 'x');
  fs.symlinkSync(path.join(dir, 'real'), path.join(dir, 'link'));
  fs.symlinkSync(path.join(dir, 'real'), path.join(dir, 'link2'));
  const out = files.find('report', dir);
  assert.equal(out.split('\n').filter((l) => l.includes('report.pdf')).length, 1, out);
  fs.rmSync(dir, { recursive: true });
});

test('find wildcards, cp1252 read, ~user expand', () => {
  const dir = tmp();
  fs.writeFileSync(path.join(dir, 'report.pdf'), 'x');
  fs.writeFileSync(path.join(dir, 'report-final.pdf'), 'x');
  fs.writeFileSync(path.join(dir, 'notes.txt'), 'x');
  assert.match(files.find('*.pdf', dir), /report\.pdf/);
  assert.doesNotMatch(files.find('*.pdf', dir), /notes/);
  assert.match(files.find('report*final*', dir), /report-final/);
  assert.doesNotMatch(files.find('final*report', dir), /report-final/);
  assert.match(files.find('*', dir), /error: find needs a name/);
  // Windows-1252 accents/smart quotes decode, not U+FFFD garble.
  fs.writeFileSync(path.join(dir, 'latin.txt'),
    Buffer.from('caf\xe9 \x93hi\x94 \xa3100', 'latin1'));
  assert.equal(files.read(path.join(dir, 'latin.txt')), 'café “hi” £100');
  // Control-byte soup is still binary.
  fs.writeFileSync(path.join(dir, 'bin.dat'),
    Buffer.from([1, 2, 3, 4, 5, 6, 7, 8, 14, 15, 16, 17, 0xe9, 0xe9]));
  assert.match(files.read(path.join(dir, 'bin.dat')), /looks binary/);
  assert.equal(files.expand('~nosuchuser42/x'),
    path.join(path.dirname(os.homedir()), 'nosuchuser42', 'x'));
  fs.rmSync(dir, { recursive: true });
});

test('find ? glob, **/ prefix, hidden fragment', () => {
  const dir = tmp();
  fs.writeFileSync(path.join(dir, 'report1.pdf'), 'x');
  fs.writeFileSync(path.join(dir, 'report12.pdf'), 'x');
  fs.mkdirSync(path.join(dir, 'sub'));
  fs.writeFileSync(path.join(dir, 'sub', 'report2.pdf'), 'x');
  fs.mkdirSync(path.join(dir, '.config'));
  fs.writeFileSync(path.join(dir, '.config', 'app.json'), 'x');
  const q = files.find('report?.pdf', dir);
  assert.ok(q.includes('report1.pdf') && !q.includes('report12.pdf'));
  const star = files.find('**/*.pdf', dir);
  assert.ok(star.includes('report1.pdf') && star.includes('report2.pdf'));
  assert.ok(files.find('.config/*.json', dir).includes('app.json'));
  assert.ok(files.find('app.json', dir).startsWith('Nothing matching')); // hidden skipped plain
});

test('find ./ prefix and bracket glob classes', () => {
  const dir = tmp();
  for (const n of ['a.txt', 'b.txt', 'c.txt']) fs.writeFileSync(path.join(dir, n), 'x');
  assert.ok(files.find('./a.txt', dir).includes('a.txt'));
  const ab = files.find('[ab].txt', dir);
  assert.ok(ab.includes('a.txt') && ab.includes('b.txt') && !ab.includes('c.txt'));
  assert.ok(!files.find('[!a].txt', dir).includes('a.txt'));
  assert.ok(files.find('[a-c].txt', dir).includes('c.txt'));
  assert.ok(files.find('[.txt', dir).startsWith('Nothing matching'));
});

test('find brace glob alternation', () => {
  const dir = tmp();
  for (const n of ['a.pdf', 'b.docx', 'c.txt']) fs.writeFileSync(path.join(dir, n), 'x');
  const both = files.find('*.{pdf,docx}', dir);
  assert.ok(both.includes('a.pdf') && both.includes('b.docx') && !both.includes('c.txt'));
  assert.ok(files.find('{a,c}.txt', dir).includes('c.txt'));
});

test('find accent fold, literal brackets, hidden files not folders', () => {
  const dir = tmp();
  fs.writeFileSync(path.join(dir, 'résumé.pdf'), 'x');
  fs.writeFileSync(path.join(dir, 'data[1].csv'), 'x');
  fs.writeFileSync(path.join(dir, 'data1'), 'x');
  fs.writeFileSync(path.join(dir, '.env'), 'x');
  fs.mkdirSync(path.join(dir, '.cache'));
  fs.writeFileSync(path.join(dir, '.cache', 'junk.txt'), 'x');
  fs.writeFileSync(path.join(dir, 'real.txt'), 'x');
  assert.ok(files.find('resume', dir).includes('résumé.pdf'));
  assert.ok(files.find('résumé', dir).includes('résumé.pdf'));
  const lit = files.find('data[1]', dir);
  assert.ok(lit.includes('data[1].csv') && !lit.includes('data1\n'));
  assert.ok(files.find('*.env', dir).includes('.env'));
  const txt = files.find('*.txt', dir);
  assert.ok(txt.includes('real.txt') && !txt.includes('junk.txt'));
  assert.ok(files.find('.cache/*.txt', dir).includes('junk.txt'));
  fs.rmSync(dir, { recursive: true });
});
