import Foundation

/// Task history + undo, mirroring shared/history.js on Linux/Windows.
/// Every action is logged with a plain summary (never typed/clipboard
/// text, lengths only). Where an action can be honestly reversed the
/// entry carries what the undo needs; clicks and opens cannot, and
/// undo says so instead of faking it.
extension Date {
    /// Age in [0, limit]. A bare `timeIntervalSince < limit` read a
    /// future stamp (clock set back) as fresh forever — the confirm
    /// approval, marks and caches never expired (bench/cont18-mac.js).
    func isFresh(within limit: TimeInterval, now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(self)
        return age >= 0 && age <= limit
    }
}

enum History {
    struct Entry: Codable {
        var at: String
        var tool: String
        var summary: String
        var undoKind: String?
        var undoText: String?
        var undoName: String?
        var undoCount: Int?
        var undoFrom: String?
        var undoTo: String?
    }

    private struct Store: Codable { var entries: [Entry] }

    // Distinct from the JS file: same idea, different entry shape.
    private static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".skyglide-history-mac.json")
    }

    /// In-memory copy, loaded once. Every tool call used to load, decode,
    /// encode, atomically rewrite and chmod this file on the main actor
    /// before the next step could run; now record/list/undo touch memory
    /// and the write happens on a serial queue off the critical path.
    /// Callers are main-actor (Toolbox) or tests, so no lock is needed
    /// beyond the queue ordering the writes themselves.
    private static var cached: [Entry]?
    // Formatters are expensive to build and were rebuilt per record
    // and per list row.
    private static let isoFormatter = ISO8601DateFormatter()
    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
    private static let writeQueue = DispatchQueue(label: "skyglide.history")

    private static func load() -> [Entry] {
        if let cached { return cached }
        let entries: [Entry]
        let size = (try? FileManager.default.attributesOfItem(
            atPath: file.path))?[.size] as? Int ?? 0
        if size <= 2_000_000, let data = try? Data(contentsOf: file),
           let store = try? JSONDecoder().decode(Store.self, from: data) {
            // Suffix + sanitised: a hand-edited log with a million
            // rows or newline summaries forged the list output.
            entries = store.entries.suffix(100).map { entry in
                var e = entry
                e.summary = String(e.summary.prefix(200))
                    .split(whereSeparator: { $0.isWhitespace })
                    .joined(separator: " ")
                e.tool = String(e.tool.prefix(64))
                    .split(whereSeparator: { $0.isWhitespace })
                    .joined(separator: " ")
                // Raw at printed in list() fallback: newline/bidi
                // in a hand-edited log forged extra history rows.
                e.at = String(e.at.prefix(40))
                    .split(whereSeparator: { $0.isWhitespace })
                    .joined(separator: " ")
                // Undo fields were trusted whole: a hand-edited log
                // carried megabyte paths into move/trash undo.
                e.undoName = e.undoName.map { String($0.prefix(200)) }
                e.undoFrom = e.undoFrom.map { String($0.prefix(1000)) }
                e.undoTo = e.undoTo.map { String($0.prefix(1000)) }
                if let count = e.undoCount {
                    e.undoCount = min(max(count, 0), 10000)
                }
                if let kind = e.undoKind, !["clipboard", "routine",
                    "restore_text", "backspace", "move_back",
                    "remove_empty_folder"].contains(kind) {
                    e.undoKind = nil
                }
                if let text = e.undoText, text.count > 200_000 {
                    e.undoText = String(text.prefix(200_000))
                }
                return e
            }
        } else { entries = [] }
        cached = entries
        return entries
    }

    private static var pendingWrite: DispatchWorkItem?

    private static func write(_ entries: [Entry]) {
        if let data = try? JSONEncoder().encode(Store(entries: entries)) {
            try? data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }

    /// Record writes coalesce: a batch of tool calls used to encode
    /// and atomically rewrite the whole log per call. Undo pop/restore
    /// write through synchronously — a crash mid-undo must not leave
    /// the entry on disk to be undone twice next launch.
    private static func save(_ entries: [Entry], immediate: Bool = false) {
        cached = entries
        pendingWrite?.cancel()
        pendingWrite = nil
        // Through the queue: a coalesced write already running
        // could land after this one and resurrect a popped undo.
        if immediate { return writeQueue.sync { write(entries) } }
        let work = DispatchWorkItem { write(entries) }
        pendingWrite = work
        writeQueue.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// Read-only / cosmetic tools are not history.
    static let skip: Set<String> = ["look_again", "wait", "get_clipboard",
        "get_routine", "list_routines", "browser_read", "write", "highlight",
        "clear_annotations", "confirm", "history", "undo", "move",
        "list_schedules", "demo", "look_region", "list_displays", "look_display",
        "list_files", "find_files", "read_file", "save_screenshot"]

    static func summarize(_ name: String, _ args: [String: Any]) -> String {
        // One line, capped (history.js parity): a label/path with newlines
        // forged extra history rows in the list the model reads back.
        func clean(_ value: String) -> String {
            // Cap before splitting (bench/cont15-mac.js). Bidi and
            // control forgers are not whitespace: they survived the
            // split and reordered the row the model reads back.
            String(String(value.prefix(500).map {
                ($0.unicodeScalars.first.map {
                    $0.value < 0x20 || $0.value == 0x7F
                        || (0x2028...0x202E).contains($0.value)
                        || (0x2066...0x2069).contains($0.value)
                } ?? false) ? Character(" ") : $0
            }).split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ").prefix(80))
        }
        switch name {
        case "type":
            let count = (args["text"] as? String)?.count ?? 0
            return "typed \(count) chars" +
                (Toolbox.flagValue(args["clear_first"]) ? " (replaced field)" : "")
        case "set_clipboard":
            return "copied \((args["text"] as? String)?.count ?? 0) chars to clipboard"
        case "save_routine": return "saved routine \"\(clean(args["name"] as? String ?? ""))\""
        case "open_app": return "opened \(clean(args["name"] as? String ?? ""))"
        case "navigate", "browser_open":
            // No query/fragment/credentials in the log (history.js
            // parity). Byte scan, head only: splitting a 50k signed
            // URL whole, and stripping to the FIRST @, leaked the
            // tail of a password containing @ (bench/cont18-mac.js).
            let raw = args["url"] as? String ?? ""
            let bytes = Array(raw.utf8.prefix(8192))
            var authStart = 0
            if bytes.count >= 3 {
                for i in 0...(bytes.count - 3) {
                    // :// only counts as a scheme before any /?#.
                    if bytes[i] == 47 || bytes[i] == 63 || bytes[i] == 35 {
                        break
                    }
                    if bytes[i] == 58 && bytes[i + 1] == 47
                        && bytes[i + 2] == 47 {
                        authStart = i + 3
                        break
                    }
                }
            }
            var lastAt = -1
            var authorityEnded = false
            for i in authStart..<bytes.count {
                if bytes[i] == 47 || bytes[i] == 63 || bytes[i] == 35 {
                    authorityEnded = true
                    break
                }
                if bytes[i] == 64 { lastAt = i }
            }
            let head: String
            if !authorityEnded && raw.utf8.count > bytes.count {
                // Authority runs past the scan cap: the @ splitting
                // credentials from host may sit beyond it, so log
                // the scheme alone rather than a password head.
                head = String(decoding: bytes[..<authStart], as: UTF8.self)
            } else if lastAt >= 0 {
                head = String(decoding: bytes[..<authStart], as: UTF8.self)
                    + String(decoding: bytes[(lastAt + 1)...].prefix(500),
                             as: UTF8.self)
            } else {
                head = String(decoding: bytes.prefix(500), as: UTF8.self)
            }
            let stripped = head.split(whereSeparator: { $0 == "?" || $0 == "#" })
                .first.map(String.init) ?? head
            return "opened \(clean(stripped))"
        case "click_named": return "clicked \"\(clean(args["label"] as? String ?? ""))\""
        case "move_file":
            return "moved \(clean(args["from"] as? String ?? "")) -> \(clean(args["to"] as? String ?? ""))"
        case "trash_file": return "trashed \(clean(args["path"] as? String ?? ""))"
        case "hotkey": return "pressed \(clean(args["keys"] as? String ?? ""))"
        case "press_key": return "pressed \(clean(args["key"] as? String ?? ""))"
        default: return clean(name).replacingOccurrences(of: "_", with: " ")
        }
    }

    /// Log one finished call. `before` carries what undo must put back:
    /// clipboard text, previous routine steps, move/trash destination.
    static func record(_ name: String, _ args: [String: Any], result: String,
                       clipboard: String?, routineSteps: String?,
                       movedTo: String?, fieldText: String? = nil) {
        // Failed/cancelled steps are not history (shared/history.js
        // parity). Skip first, then the one shared classifier: this
        // copy lowercased the whole result (8000 chars for read_file,
        // a skipped tool) before even checking the skip set.
        guard !skip.contains(name), !ToolResult.failed(result) else { return }
        var entry = Entry(at: isoFormatter.string(from: Date()),
                          tool: name, summary: summarize(name, args))
        switch name {
        case "set_clipboard":
            if let clipboard {
                entry.undoKind = "clipboard"
                entry.undoText = String(clipboard.prefix(200_000))
            }
        case "save_routine":
            if let routine = args["name"] as? String {
                entry.undoKind = "routine"
                entry.undoName = Routines.key(routine)
                entry.undoText = routineSteps.map {
                    String($0.prefix(200_000))
                }
            }
        case "type":
            if Toolbox.flagValue(args["clear_first"]) {
                // Only undoable when the replaced text was captured.
                if let fieldText {
                    entry.undoKind = "restore_text"
                    entry.undoText = String(fieldText.prefix(200_000))
                }
            } else if Toolbox.flagValue(args["press_enter"])
                || (args["text"] as? String)?.utf8.contains(
                    where: { $0 == 10 || $0 == 13 || $0 == 9 }) == true {
                // Submitted/sent (a newline in the text sends in
                // a chat box too; a tab moves to the next field):
                // backspacing now eats whatever the field held
                // before, not the text that left it.
            } else {
                entry.undoKind = "backspace"
                // No +1 for press_enter (history.js parity): single-line
                // fields submit on Enter, extra backspace ate old text.
                entry.undoCount = (args["text"] as? String)?.count ?? 0
            }
        case "move_file":
            if let movedTo {
                entry.undoKind = "move_back"
                entry.undoFrom = movedTo
                entry.undoTo = args["from"] as? String
            }
        case "trash_file":
            if let movedTo {
                entry.undoKind = "move_back"
                entry.undoFrom = movedTo
                entry.undoTo = args["path"] as? String
            }
        case "make_folder":
            entry.undoKind = "remove_empty_folder"
            entry.undoTo = args["path"] as? String
        default: break
        }
        var entries = load()
        entries.append(entry)
        if entries.count > 100 { entries = Array(entries.suffix(100)) }
        save(entries)
    }

    static func list(count: Int = 20) -> String {
        let rows = load().suffix(min(100, max(1, count))).reversed()
        if rows.isEmpty { return "No actions yet this session" }
        // Local time: at is ISO/UTC, slicing it showed IST users a clock
        // 5.5 hours behind the one on their wall (history.js parity).
        return rows.map { entry in
            let time = isoFormatter.date(from: entry.at)
                .map { clockFormatter.string(from: $0) }
                ?? (entry.at.count >= 19 ? String(entry.at.dropFirst(11).prefix(8)) : entry.at)
            return "\(time) \(entry.summary)" + (entry.undoKind != nil ? " (undoable)" : "")
        }.joined(separator: "\n")
    }

    /// Most recent undoable entry, removed from the log. The caller
    /// performs it; on failure it should call `restore` to put it back.
    private static var lastPoppedIndex: Int?

    static func popUndoable() -> Entry? {
        var entries = load()
        guard let index = entries.lastIndex(where: { $0.undoKind != nil }) else { return nil }
        let entry = entries.remove(at: index)
        lastPoppedIndex = index
        save(entries, immediate: true)
        return entry
    }

    static func restore(_ entry: Entry) {
        var entries = load()
        // Back where it was: appending made a failed undo the newest
        // entry, so the next undo retried it ahead of newer actions.
        if let index = lastPoppedIndex {
            entries.insert(entry, at: min(index, entries.count))
            lastPoppedIndex = nil
        } else {
            entries.append(entry)
        }
        if entries.count > 100 { entries = Array(entries.suffix(100)) }
        save(entries, immediate: true)
    }

    static var hasEntries: Bool { !load().isEmpty }
}
