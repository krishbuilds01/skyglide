import Foundation

/// Direct file work, so "sort my Downloads" doesn't mean clicking through Finder.
enum Files {
    private static let fm = FileManager.default
    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    // (as written, lowercased) pairs: prefix.lowercased() ran per
    // prefix per path expansion.
    private static let homePrefixes = [("$HOME", "$home"),
        ("${HOME}", "${home}"), ("%USERPROFILE%", "%userprofile%"),
        ("%HOME%", "%home%")]

    /// One line for model-facing lists: a filename with a newline
    /// forged extra rows the model then acted on.
    static func flat(_ text: String) -> String {
        // One pass, every row forger: tab, other controls, line/
        // paragraph separators and bidi overrides also broke the
        // one-line list (two replacingOccurrences scans before).
        // A leading flood filled the 500 cap with spaces and the
        // name itself never showed; normal leading spaces stay.
        var head = String(text.prefix(500))
        if head.allSatisfy({ $0.isWhitespace }),
           text.prefix(501).count > 500 {
            head = Settings.trimmed(text, cap: 500)
        }
        func forger(_ value: UInt32) -> Bool {
            value < 0x20 || value == 0x7F
                || (0x2028...0x202E).contains(value)
                || (0x2066...0x2069).contains(value)
        }
        // Clean names (nearly all) return as-is: no rebuild.
        if head.unicodeScalars.allSatisfy({ !forger($0.value) }) {
            return head
        }
        var out = ""
        out.reserveCapacity(head.count)
        for scalar in head.unicodeScalars {
            if forger(scalar.value) {
                out.append("␤")
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    static func url(_ pathIn: String) -> URL {
        // "$HOME/Downloads" / "%USERPROFILE%\Downloads" is how shells and
        // the model write home (shared/files.js expand parity).
        // Trim, then cap: leading paste spaces pushed the path
        // itself past 4096 and url() silently meant home.
        var path = Settings.trimmed(pathIn, cap: 4096)
        // Quoted paths and file:// URLs are how the model copies them
        // out of Finder/Terminal; neither is a literal folder name.
        if path.count >= 2, let first = path.first, first == path.last,
           first == "\"" || first == "'" {
            path = String(path.dropFirst().dropLast())
        }
        if path.lowercased().hasPrefix("file://"),
           let parsed = URL(string: path),
           parsed.host == nil || parsed.host == "localhost" {
            return URL(fileURLWithPath: parsed.path)
        }
        let lowered = path.lowercased()
        for (prefix, loweredPrefix) in homePrefixes {
            if lowered.hasPrefix(loweredPrefix) {
                let rest = String(path.dropFirst(prefix.count))
                if rest.isEmpty || rest.hasPrefix("/") || rest.hasPrefix("\\") {
                    path = "~" + rest.replacingOccurrences(of: "\\", with: "/")
                }
                break
            }
        }
        let expanded = (path as NSString).expandingTildeInPath
        // "Downloads/report.pdf" means the user's Downloads, not the
        // app's working directory (shared/files.js expand).
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded) }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(expanded)
    }

    static func list(_ path: String) throws -> String {
        let dir = url(path)
        var dirIsDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &dirIsDir) else {
            throw ActionError("no such folder \(dir.path)")
        }
        guard dirIsDir.boolValue else {
            throw ActionError("\(dir.path) is a file, not a folder — read_file it")
        }
        let items = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
        // Date formatting only for the 100 shown: a 50k-file folder
        // paid a DateFormatter call per file to display 100 rows
        // (bench/cont15-mac.js).
        let rows = items.map { item -> (dir: Bool, key: String,
                                        name: String, kind: String,
                                        date: Date?) in
            let v = try? item.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
            let kind = v?.isDirectory == true ? "folder" : "\(v?.fileSize ?? 0) bytes"
            return (v?.isDirectory == true, item.lastPathComponent.lowercased(),
                    item.lastPathComponent, kind,
                    v?.contentModificationDate)
        }.sorted { ($0.dir ? 0 : 1, $0.key) < ($1.dir ? 0 : 1, $1.key) }
        if rows.isEmpty { return "Empty folder" }
        let more = rows.count > 100 ? "\n(+\(rows.count - 100) more — find_files to narrow)" : ""
        return rows.prefix(100).map { row in
            let date = row.date.map { Self.dayFormatter.string(from: $0) } ?? ""
            return "\(flat(row.name)) (\(row.kind), \(date))"
        }.joined(separator: "\n") + more
    }

    static func find(_ nameIn: String, in pathIn: String) -> String {
        let name = Settings.trimmed(nameIn, cap: 500)
        let path = Settings.trimmed(pathIn, cap: 4096)
        // Empty name contains-matches every file (JS find guards this).
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "error: find needs a name"
        }
        var hits: [String] = []
        var literalHits: [String] = []
        let root = url(path)
        var rootIsDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &rootIsDir) else {
            return "error: no such folder \(root.path)"
        }
        guard rootIsDir.boolValue else {
            return "error: \(root.path) is a file, not a folder — read_file it"
        }
        // Searching ".env" must see hidden files (JS find parity).
        // A plain "*.pdf" must not descend ~/.cache: that walk doubled
        // the scan and junk-capped the hits. Hidden files still match
        // ("*.env" finds ".env"); hidden folders need asking (".config/").
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only a hidden DIRECTORY component asks to descend hidden
        // folders: ".env" (a file) and "./*.pdf" used to walk
        // ~/.cache and junk-cap the hits.
        let components = trimmedName.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/")
        let wantHidden = components.dropLast().contains {
            $0.hasPrefix(".") && $0.count > 1 && $0 != ".."
        }
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: nil,
                                       options: [.skipsPackageDescendants]) else { return "Cannot read \(path)" }
        var seen = 0, capped = false
        // "sub\\report" / "/sub/report" / "sub/" are the same fragment
        // as "sub/report" (JS find parity); a leading slash never
        // appears in a relative path, so it matched nothing.
        var needle = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        // "**/*.pdf" is find-anywhere; ** never appears in a relative
        // path, so it missed top-level files (JS parity).
        while needle.hasPrefix("./") { needle = String(needle.dropFirst(2)) }
        while needle.hasPrefix("**/") { needle = String(needle.dropFirst(3)) }
        needle = needle.replacingOccurrences(of: "/**/", with: "/")
        if needle.hasSuffix("/**") { needle = String(needle.dropLast(2)) + "*" }
        if needle.isEmpty || needle == "*" { return "error: find needs a name" }
        // Accent-fold ("resume" finds "résumé.pdf", JS find parity).
        let fold = { (x: String) in
            // ASCII names (nearly all) skip the diacritic machinery;
            // folding ran per walked file (bench/cont12-mac.js).
            x.utf8.allSatisfy { $0 < 128 } ? x.lowercased()
                : x.folding(options: [.diacriticInsensitive,
                                      .caseInsensitive], locale: nil) }
        needle = fold(needle)
        // "*.pdf" / "report*" / "report?.pdf" is how people ask; literal
        // matching found nothing. Glob-lite compiled once: * any run,
        // ? one char, anchored unless *-edged (JS parity).
        // "[ab].txt" / "[!a]*" bracket classes too (JS parity); a
        // malformed "[" stays literal via the try? fallback.
        let glob: NSRegularExpression? =
            needle.contains("*") || needle.contains("?") || needle.contains("[")
                || needle.contains("{")
            ? try? NSRegularExpression(pattern: "^" + Self.globSource(
                needle) + "$")
            : nil
        func globHit(_ folded: String) -> Bool {
            guard let glob else { return false }
            return glob.firstMatch(in: folded,
                range: NSRange(folded.startIndex..., in: folded)) != nil
        }
        let needleHasSlash = needle.contains("/")
        // Only ~/Library itself is the huge one: a project's own
        // Library folder under Documents was skipped too, and the
        // contains() scanned every walked path whole.
        let libraryPath = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library").path
        let rootInLibrary = root.path == libraryPath
            || root.path.hasPrefix(libraryPath + "/")
        // Hoisted: root.path + "/" was interpolated per walked file,
        // and item.path / lastPathComponent recomputed up to 5 times.
        let rootPrefix = root.path + "/"
        for case let item as URL in walk {
            // Whole-home scan with no visit cap froze the app (JS parity).
            seen += 1
            if seen > 20000 { capped = true; break }
            // Hidden folders are not descended unless asked (JS parity);
            // hidden files still match.
            let itemPath = item.path
            let itemName = item.lastPathComponent
            if !wantHidden, itemName.hasPrefix(".") {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: itemPath, isDirectory: &isDir),
                   isDir.boolValue {
                    walk.skipDescendants()
                    // The folder itself can still be the exact hit
                    // (find ".config"); only its contents are skipped.
                    if fold(itemName) != needle { continue }
                }
            }
            // "sub/report" is a path fragment: match the path RELATIVE
            // to the root — absolute matching made "Downloads" or the
            // username hit every file and junk-cap at 50 (JS parity).
            let rel = itemPath.hasPrefix(rootPrefix)
                ? String(itemPath.dropFirst(rootPrefix.count))
                : itemName
            // Skip ~/Library on a home scan (huge), but not when the
            // user asked to search inside Library itself. The old
            // "/Library/" test never matched the Library folder
            // itself, so the walk still enumerated every entry in it
            // against the 20000 cap, just skipping each child.
            if !rootInLibrary, itemPath == libraryPath
                || itemPath.hasPrefix(libraryPath + "/") {
                walk.skipDescendants(); continue
            }
            // Folded once per item: folding is the expensive part of
            // the walk and ran up to four times per file.
            let foldedName = fold(itemName)
            let foldedRel = needleHasSlash ? fold(rel) : ""
            // A file literally named "data[1].csv": the bracket glob
            // matched "data1" instead. Literal wins below (JS parity).
            if glob != nil, foldedName.contains(needle)
                || (needleHasSlash && foldedRel.contains(needle)) {
                literalHits.append(itemPath)
            } else if (glob != nil ? globHit(foldedName)
                : foldedName.contains(needle)) ||
                (needleHasSlash &&
                 (glob != nil ? globHit(foldedRel)
                  : foldedRel.contains(needle))) {
                hits.append(itemPath)
            }
            if hits.count >= 50 || literalHits.count >= 50 { break }
        }
        let found = literalHits.isEmpty ? hits : literalHits
        let note = capped ? "\n(search stopped after 20000 entries — narrow the folder)"
            : found.count >= 50 ? "\n(first 50 matches — narrow the name or folder)" : ""
        return (found.isEmpty
            ? "Nothing matching \"\(flat(name))\" under \(flat(path))"
            : found.map { flat($0) }.joined(separator: "\n")) + note
    }

    /// Glob-lite to regex source: * ? [ab]/[!a]/[a-z] and {a,b}.
    private static func globSource(_ frag: String, depth: Int = 0) -> String {
        var out = "", i = frag.startIndex
        while i < frag.endIndex {
            let c = frag[i]
            if c == "{", let close = frag[i...].firstIndex(of: "}"),
               close > frag.index(after: i) {
                let inner = String(frag[frag.index(after: i)..<close])
                if inner.contains(","), depth < 4 {
                    out += "(?:" + inner.split(separator: ",").prefix(16)
                        .map { globSource(String($0), depth: depth + 1) }
                        .joined(separator: "|") + ")"
                    i = frag.index(after: close)
                    continue
                }
                out += NSRegularExpression.escapedPattern(for: String(c))
                i = frag.index(after: i)
            } else if c == "[", let close = frag[i...].firstIndex(of: "]"),
               close > frag.index(after: i) {
                var cls = String(frag[frag.index(after: i)..<close])
                var neg = ""
                if cls.hasPrefix("!"), cls.count > 1 {
                    neg = "^"; cls = String(cls.dropFirst())
                }
                out += "[" + neg + cls.replacingOccurrences(of: "\\", with: "\\\\") + "]"
                i = frag.index(after: close)
            } else {
                out += c == "*" ? ".*" : c == "?" ? "."
                    : NSRegularExpression.escapedPattern(for: String(c))
                i = frag.index(after: i)
            }
        }
        return out
    }

    // Home/root are never a move or trash target (shared/files.js parity).
    // Neither are home's ancestors ("~/.." is /Users) or the system
    // folders themselves; their contents stay fair game.
    private static func isProtected(_ u: URL) -> Bool {
        let p = u.standardizedFileURL.path
        let home = fm.homeDirectoryForCurrentUser.path
        if p == "/" || p == home || home.hasPrefix(p + "/") {
            return true
        }
        return ["/Applications", "/System", "/Library", "/usr",
                "/etc", "/bin", "/sbin", "/private", "/Volumes",
                "/Users"].contains(p)
    }

    static func move(_ from: String, to: String) throws -> String {
        // url() lowercases/expands the whole path; it ran ~8 times.
        let source = url(from)
        guard (try? fm.attributesOfItem(atPath: source.path)) != nil else {
            throw ActionError("no such file \(flat(source.path))")
        }
        guard !isProtected(source) else {
            throw ActionError("refusing to move your home folder or the filesystem root")
        }
        var dest = url(to)
        // "move x newdir/" means into newdir (JS parity): missing is a
        // missing folder, not a rename onto a slash path.
        if to.hasSuffix("/") || to.hasSuffix("\\") {
            var destIsDir: ObjCBool = false
            guard fm.fileExists(atPath: dest.path, isDirectory: &destIsDir),
                  destIsDir.boolValue else {
                throw ActionError("destination folder does not exist: \(dest.path)")
            }
        }
        let parent = dest.deletingLastPathComponent()
        var parentIsDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &parentIsDir) else {
            throw ActionError("destination folder does not exist: \(parent.path)")
        }
        guard parentIsDir.boolValue else {
            throw ActionError("destination folder is a file: \(parent.path)")
        }
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: dest.path, isDirectory: &isDir), isDir.boolValue {
            dest = dest.appendingPathComponent(source.lastPathComponent)
        }
        // fileExists follows links: a broken symlink at dest looked absent.
        let destTaken = (try? fm.attributesOfItem(atPath: dest.path)) != nil
        guard !destTaken else { throw ActionError("\(dest.path) already exists, not overwriting") }
        let srcPath = source.standardizedFileURL.path
        let destPath = dest.standardizedFileURL.path
        guard destPath != srcPath, !destPath.hasPrefix(srcPath + "/") else {
            throw ActionError("cannot move \(flat(from)) into itself")
        }
        try fm.moveItem(at: source, to: dest)
        return "Moved to \(dest.path)" // raw: undo parses this
    }

    static func makeFolder(_ path: String) throws -> String {
        let target = url(path)
        // Existing folder reported "Created" and became undoable.
        // attributesOfItem also sees a broken symlink fileExists misses.
        guard (try? fm.attributesOfItem(atPath: target.path)) == nil else {
            throw ActionError("\(flat(target.path)) already exists")
        }
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        return "Created \(flat(target.path))"
    }

    static func trash(_ path: String) throws -> String {
        let target = url(path)
        // Raw NSError text ("couldn't be moved to the trash") told
        // the model nothing it could act on.
        guard (try? fm.attributesOfItem(atPath: target.path)) != nil else {
            throw ActionError("no such file \(flat(target.path))")
        }
        guard !isProtected(target) else {
            throw ActionError("refusing to trash your home folder or the filesystem root")
        }
        var trashed: NSURL?
        try fm.trashItem(at: target, resultingItemURL: &trashed)
        // The destination rides along so history/undo can move it back.
        let dest = trashed?.path ?? ""
        return "Moved \(flat(target.lastPathComponent)) to Trash (recoverable)" +
            (dest.isEmpty ? "" : " at \(dest)") // raw: undo parses this
    }

    static func read(_ path: String) throws -> String {
        let target = url(path)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: target.path, isDirectory: &isDir), isDir.boolValue {
            throw ActionError("\(flat(target.path)) is a folder — list_files it")
        }
        // A FIFO/device blocks the open forever; regular files only.
        let regular = (try? target.resourceValues(forKeys: [.isRegularFileKey]))?
            .isRegularFile ?? false
        guard regular else {
            throw ActionError("\(flat(target.path)) is not a regular file, cannot read it")
        }
        // Head only: a huge file was loaded whole to take 8000 chars.
        let handle = try FileHandle(forReadingFrom: target)
        defer { try? handle.close() }
        var data = handle.readData(ofLength: 32000)
        if data.isEmpty { return "(empty file)" }
        // Grapheme-heavy text (ZWJ emoji, combining marks) fits 32k
        // bytes in under 8000 characters: the cut was silent.
        let fileSize = (try? target.resourceValues(
            forKeys: [.fileSizeKey]))?.fileSize ?? data.count
        let note = fileSize > data.count
            ? "\n[truncated, first 8000 characters]" : ""
        func capped(_ text: String) -> String {
            text.count > 8000
                ? String(text.prefix(8000)) + "\n[truncated, first 8000 characters]"
                : text + note
        }
        // UTF-32 first: its LE BOM starts with the UTF-16 LE BOM,
        // so it was decoded as UTF-16 with a NUL after every letter.
        if data.count >= 4,
           (data[0] == 0xFF && data[1] == 0xFE && data[2] == 0 && data[3] == 0)
               || (data[0] == 0 && data[1] == 0 && data[2] == 0xFE && data[3] == 0xFF) {
            let enc: String.Encoding = data[0] == 0xFF
                ? .utf32LittleEndian : .utf32BigEndian
            if let text = String(data: data.dropFirst(4), encoding: enc) {
                return capped(String(text.drop(while: { $0 == "\u{FEFF}" })))
            }
        }
        // UTF-16 (Windows Notepad/PowerShell default): BOM decides, its
        // NUL bytes are not "binary" (shared/files.js parity).
        if data.count >= 2, (data[0] == 0xFF && data[1] == 0xFE) || (data[0] == 0xFE && data[1] == 0xFF) {
            let enc: String.Encoding = data[0] == 0xFF ? .utf16LittleEndian : .utf16BigEndian
            if let text = String(data: data.dropFirst(2), encoding: enc) {
                let clean = String(text.drop(while: { $0 == "\u{FEFF}" }))
                return capped(clean)
            }
        }
        if data.contains(0) {
            // UTF-16 without a BOM (PowerShell > file): NULs on one side
            // of almost every pair is text, not binary (JS parity).
            var odd = 0, even = 0
            let pairs = data.count / 2
            for i in stride(from: 0, to: pairs * 2, by: 2) {
                if data[i] == 0 { even += 1 }
                if data[i + 1] == 0 { odd += 1 }
            }
            let enc: String.Encoding? =
                pairs > 4 && Double(odd) > Double(pairs) * 0.7 && Double(even) < Double(pairs) * 0.1
                ? .utf16LittleEndian
                : pairs > 4 && Double(even) > Double(pairs) * 0.7 && Double(odd) < Double(pairs) * 0.1
                ? .utf16BigEndian : nil
            if let enc, let text = String(data: data, encoding: enc), !text.isEmpty {
                return capped(text)
            }
            throw ActionError("\(flat(target.path)) looks binary, not text")
        }
        // The 32k cut can split a UTF-8 codepoint: trim the partial tail
        // instead of calling a large unicode text file binary.
        var text = String(data: data, encoding: .utf8)
        while text == nil, data.count > 31990 {
            data.removeLast()
            text = String(data: data, encoding: .utf8)
        }
        // Latin-1 / Windows-1252 text (old Notepad, exported CSVs) is
        // not binary; control-byte soup is (shared/files.js parity).
        let decoded = text ?? {
            let controls = data.filter {
                $0 < 32 && ![9, 10, 13, 12].contains($0)
            }.count
            return controls <= data.count / 50
                ? String(data: data, encoding: .windowsCP1252) : nil
        }()
        guard let text = decoded else {
            throw ActionError("\(flat(target.path)) looks binary, not text")
        }
        let clean = String(text.drop(while: { $0 == "\u{FEFF}" }))
        return capped(clean)
    }
}
