import Foundation

/// Direct file work, so "sort my Downloads" doesn't mean clicking through Finder.
enum Files {
    private static let fm = FileManager.default

    static func url(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    }

    static func list(_ path: String) throws -> String {
        let dir = url(path)
        let items = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
        let lines = items.prefix(100).map { item -> String in
            let v = try? item.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
            let kind = v?.isDirectory == true ? "folder" : "\(v?.fileSize ?? 0) bytes"
            let date = v?.contentModificationDate.map { ISO8601DateFormatter().string(from: $0) } ?? ""
            return "\(item.lastPathComponent) (\(kind), \(date))"
        }
        return lines.isEmpty ? "Empty folder" : lines.joined(separator: "\n")
    }

    static func find(_ name: String, in path: String) -> String {
        var hits: [String] = []
        let root = url(path)
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: nil,
                                       options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return "Cannot read \(path)" }
        for case let item as URL in walk {
            if item.path.contains("/Library/") { walk.skipDescendants(); continue }
            if item.lastPathComponent.localizedCaseInsensitiveContains(name) {
                hits.append(item.path)
                if hits.count >= 50 { break }
            }
        }
        return hits.isEmpty ? "Nothing matching \"\(name)\" under \(path)" : hits.joined(separator: "\n")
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
