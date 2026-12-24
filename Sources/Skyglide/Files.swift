import Foundation

/// Direct file work, so "sort my Downloads" doesn't mean clicking through Finder.
enum Files {
    private static let fm = FileManager.default

    static func url(_ path: String) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        // "Downloads/report.pdf" means the user's Downloads, not the
        // app's working directory (shared/files.js expand).
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded) }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(expanded)
    }

    static func list(_ path: String) throws -> String {
        let dir = url(path)
        let items = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
        let rows = items.map { item -> (dir: Bool, line: String) in
            let v = try? item.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
            let kind = v?.isDirectory == true ? "folder" : "\(v?.fileSize ?? 0) bytes"
            let date = v?.contentModificationDate.map {
                String(ISO8601DateFormatter().string(from: $0).prefix(10))
            } ?? ""
            return (v?.isDirectory == true,
                    "\(item.lastPathComponent) (\(kind), \(date))")
        }.sorted { ($0.dir ? 0 : 1, $0.line) < ($1.dir ? 0 : 1, $1.line) }
        if rows.isEmpty { return "Empty folder" }
        let more = rows.count > 100 ? "\n(+\(rows.count - 100) more — find_files to narrow)" : ""
        return rows.prefix(100).map(\.line).joined(separator: "\n") + more
    }

    static func find(_ name: String, in path: String) -> String {
        var hits: [String] = []
        let root = url(path)
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: nil,
                                       options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return "Cannot read \(path)" }
        var seen = 0, capped = false
        for case let item as URL in walk {
            // Whole-home scan with no visit cap froze the app (JS parity).
            seen += 1
            if seen > 20000 { capped = true; break }
            if item.path.contains("/Library/") { walk.skipDescendants(); continue }
            if item.lastPathComponent.localizedCaseInsensitiveContains(name) {
                hits.append(item.path)
                if hits.count >= 50 { break }
            }
        }
        let note = capped ? "\n(search stopped after 20000 entries — narrow the folder)" : ""
        return (hits.isEmpty ? "Nothing matching \"\(name)\" under \(path)"
                             : hits.joined(separator: "\n")) + note
    }

    static func move(_ from: String, to: String) throws -> String {
        var dest = url(to)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: dest.path, isDirectory: &isDir), isDir.boolValue {
            dest = dest.appendingPathComponent(url(from).lastPathComponent)
        }
        guard !fm.fileExists(atPath: dest.path) else { throw ActionError("\(dest.path) already exists, not overwriting") }
        try fm.moveItem(at: url(from), to: dest)
        return "Moved to \(dest.path)"
    }

    static func makeFolder(_ path: String) throws -> String {
        // Existing folder reported "Created" and became undoable.
        guard !fm.fileExists(atPath: url(path).path) else {
            throw ActionError("\(url(path).path) already exists")
        }
        try fm.createDirectory(at: url(path), withIntermediateDirectories: true)
        return "Created \(url(path).path)"
    }

    static func trash(_ path: String) throws -> String {
        var trashed: NSURL?
        try fm.trashItem(at: url(path), resultingItemURL: &trashed)
        // The destination rides along so history/undo can move it back.
        let dest = trashed?.path ?? ""
        return "Moved \(url(path).lastPathComponent) to Trash (recoverable)" +
            (dest.isEmpty ? "" : " at \(dest)")
    }

    static func read(_ path: String) throws -> String {
        // Head only: a huge file was loaded whole to take 8000 chars.
        let handle = try FileHandle(forReadingFrom: url(path))
        defer { try? handle.close() }
        let data = handle.readData(ofLength: 32000)
        guard !data.contains(0), let text = String(data: data, encoding: .utf8) else {
            throw ActionError("\(url(path).path) looks binary, not text")
        }
        return String(text.prefix(8000))
    }
}
