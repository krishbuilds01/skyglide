import Foundation
import NaturalLanguage

/// Saved routines and preferences, on-device only. Skydive forgets; Skyglide remembers.
enum Routines {
    private static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".skyglide-memory.json")
    }
    /// Cached by mtime+size: every get/list/peek re-read and re-parsed
    /// the file on the main actor. External edits still land.
    private static var cached: (stamp: String, all: [String: String])?
    private static func load() -> [String: String] {
        let attrs = try? FileManager.default.attributesOfItem(atPath: file.path)
        // A runaway/hand-edited file was read and parsed whole on
        // the main actor at every lookup.
        if let size = attrs?[.size] as? Int, size > 1_000_000 {
            cached = ("huge-\(size)", [:]); return [:]
        }
        let stamp = "\(attrs?[.modificationDate] as? Date ?? .distantPast)-\(attrs?[.size] as? Int ?? -1)"
        if let cached, cached.stamp == stamp { return cached.all }
        guard let data = try? Data(contentsOf: file) else {
            cached = (stamp, [:]); return [:]
        }
        // One corrupt value used to fail the whole cast: every routine
        // vanished, and the next save overwrote the file with just one.
        let raw = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        var all: [String: String] = [:]
        for (name, value) in raw.prefix(200) {
            if let steps = value as? String, steps.count <= 4000 {
                all[key(name)] = steps
            }
        }
        cached = (stamp, all)
        return all
    }
    /// One key shape everywhere (Linux/Windows parity): flattened, capped,
    /// lowercased — a newline in the name forged list rows, and undo/
    /// schedule lookups with a different shape silently missed the routine.
    static func key(_ name: String) -> String {
        // One pass to 80 chars: prefix(500) first lost the name
        // behind 500 spaces, and "morning" + a whitespace flood +
        // "setup" keyed as plain "morning", colliding with it.
        var out = "", space = true, scanned = 0, length = 0
        for character in name {
            scanned += 1
            if scanned > 100_000, out.isEmpty { break }
            if character.isWhitespace {
                if !space { out += " "; space = true; length += 1 }
            } else {
                out.append(character)
                space = false
                length += 1
                if length >= 80 { break }
            }
        }
        if out.hasSuffix(" ") { out.removeLast() }
        // Lowercase whole, not per character: final sigma.
        return String(out.lowercased().prefix(80))
    }
    private static func write(_ all: [String: String]) {
        cached = nil
        if let data = try? JSONSerialization.data(withJSONObject: all) {
            try? data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }

    static func save(_ name: String, _ steps: String) -> String {
        // Same guards as Linux/Windows: a nameless or empty routine saved
        // silently is a routine the user can never find or run.
        // .whitespaces misses newlines: a "\n" name saved under
        // key "" and "\n" steps saved as an empty routine.
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "error: routine needs a name"
        }
        guard !steps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "error: routine needs steps"
        }
        guard steps.count <= 4000 else {
            return "error: routine steps too long (max 4000 chars)"
        }
        var all = load()
        if all[key(name)] == nil, all.count >= 200 {
            return "error: too many routines (max 200)"
        }
        all[key(name)] = steps
        write(all)
        return "saved: \(key(name))"
    }
    /// Parameterized recipes (Ghost OS style, MIT idea, own code): steps
    /// saved with {{recipient}}-style placeholders are filled from
    /// "recipient=Sam, subject=Hi" at load time, so one routine serves
    /// every recipient. Unfilled placeholders stay visible and are
    /// named, never silently dropped or guessed.
    static func expand(_ steps: String, params: String?) -> String {
        // Pairs split on ", name=" only: a value holding a comma
        // ("subject=Hi, there") used to truncate at the comma.
        var values: [String: String] = [:]
        let raw = Settings.trimmed(params ?? "", cap: 4000)
        var pairStart = raw.startIndex
        var scan = raw.startIndex
        func takePair(_ slice: Substring) {
            let parts = slice.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { return }
            let name = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !name.isEmpty {
                values[String(name.prefix(80))] = String(
                    parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                        .prefix(1000))
            }
        }
        while scan < raw.endIndex {
            if raw[scan] == "," {
                let rest = raw[raw.index(after: scan)...]
                    .drop(while: { $0 == " " })
                // Names with spaces too ("recipient name=Sam"); a
                // space before "=" is prose ("there = stuff" in a
                // value), not a pair boundary.
                let head = rest.prefix(while: { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == " " })
                if !head.isEmpty, head.last != " ",
                   rest.dropFirst(head.count).first == "=" {
                    takePair(raw[pairStart..<scan])
                    pairStart = raw.index(after: scan)
                }
            }
            scan = raw.index(after: scan)
        }
        takePair(raw[pairStart...])
        // Single pass, values never re-scanned: a value containing
        // {{itself}} looped forever, and "{ {" in real steps was
        // rewritten to "{{" by the old marker trick.
        var out = ""
        var unfilled: [String] = []
        var unfilledSeen: Set<String> = []
        var rest = Substring(steps)
        while let open = rest.range(of: "{{"),
              let close = rest.range(of: "}}", range: open.upperBound..<rest.endIndex) {
            out += rest[..<open.lowerBound]
            // Capped like the values side (80): a longer
            // placeholder name could never match its value.
            let name = String(rest[open.upperBound..<close.lowerBound]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased().prefix(80))
            if let value = values[name] {
                out += value
            } else {
                out += rest[open.lowerBound..<close.upperBound]
                // Set, not contains: many distinct placeholders
                // made this quadratic (bench/cont15-mac.js).
                if !name.isEmpty, unfilledSeen.insert(name).inserted {
                    unfilled.append(name)
                }
            }
            rest = rest[close.upperBound...]
        }
        out += rest
        return unfilled.isEmpty ? out
            : out + "\n(unfilled: \(unfilled.map { "{{\($0)}}" }.joined(separator: ", ")) — ask the user, do not guess)"
    }

    static func get(_ name: String, params: String? = nil) -> String {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "error: routine needs a name"
        }
        let all = load()
        if let exact = all[key(name)] { return expand(exact, params: params) }
        // Smart memory: find the routine by meaning, not exact name, using
        // Apple's on-device sentence embeddings. "that morning thing I
        // taught you" finds "morning setup" without the exact words.
        if let best = nearest(name, in: all) {
            return "Closest saved routine '\(best.key)': \(expand(best.value, params: params))"
        }
        return "No routine named \(key(name)). Saved: \(list())"
    }

    private static var tokenCache: [String: Set<String>] = [:]
    private static func nearest(_ query: String, in all: [String: String]) -> (key: String, value: String)? {
        guard !all.isEmpty else { return nil }
        // Word overlap first (works everywhere, no model needed).
        // Token sets cached per routine: rebuilt from full steps per query.
        // Numbers count: "routine 2" and "routine 3" scored the
        // same when digits were split away, and the tie broke by
        // dictionary hash order.
        // Stopwords carry no meaning: "the" alone scored 1.0
        // against every routine containing it, and a punctuation-
        // only query could still embedding-match a routine.
        let stopwords: Set<String> = ["the", "a", "an", "my", "that",
            "this", "it", "i", "you", "me", "please", "routine",
            "routines", "do", "run", "start"]
        // Capped: a model-supplied book was lowercased and split
        // whole, and each routine embedded whole (4k) per query.
        let query = Settings.trimmed(query, cap: 500)
        let queryWords = Set(query.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)).subtracting(stopwords)
        guard !queryWords.isEmpty else { return nil }
        var scored: [(String, String, Double)] = all.map { key, value in
            // Hash, not the full steps: the cache key copied and
            // hashed up to 4000 chars per routine per query.
            let cacheKey = key + "\u{1}" + String(value.hashValue)
            let words = tokenCache[cacheKey] ?? {
                let made = Set((key + " " + value).lowercased()
                    .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                    .map(String.init))
                if tokenCache.count > 64 { tokenCache = [:] }
                tokenCache[cacheKey] = made
                return made
            }()
            let overlap = Double(queryWords.intersection(words).count)
            return (key, value, overlap / Double(max(1, queryWords.count)))
        }
        // Sentence embeddings when available: meaning, not just shared words.
        // Query norm once, not per routine.
        if all.count <= 50,
           let embedding = NLEmbedding.sentenceEmbedding(for: .english),
           let queryVector = embedding.vector(
               for: String(query.prefix(500))) {
            let queryNorm = sqrt(queryVector.map { $0 * $0 }.reduce(0, +))
            scored = scored.map { key, value, wordScore in
                guard let vector = embedding.vector(for: String((key + ". " + value).prefix(500))) else { return (key, value, wordScore) }
                var dot = 0.0, norm = 0.0
                for (a, b) in zip(queryVector, vector) { dot += a * b; norm += b * b }
                let denom = queryNorm * sqrt(norm)
                let cosine = denom > 0 ? dot / denom : 0
                return (key, value, max(wordScore, cosine))
            }
        }
        // Ties break by name, not dictionary hash order.
        guard let best = scored.max(by: {
            ($0.2, $1.0) < ($1.2, $0.0)
        }), best.2 > 0.35 else { return nil }
        return (best.0, best.1)
    }
    /// Current steps for a routine, for history/undo capture.
    static func peek(_ name: String) -> String? {
        load()[key(name)]
    }

    /// Put a routine back to earlier steps (nil deletes it), for undo.
    static func restore(_ name: String, steps: String?) {
        // An overlong/empty restore wrote a routine load() then
        // dropped: undo reported success and the routine vanished.
        guard !key(name).isEmpty,
              steps == nil || (steps!.count <= 4000
                  && !steps!.trimmingCharacters(
                      in: .whitespacesAndNewlines).isEmpty)
        else { return }
        var all = load()
        if let steps { all[key(name)] = steps } else { all[key(name)] = nil }
        write(all)
    }

    static func list() -> String {
        let all = load()
        // Flattened: a hand-edited key with a newline forged rows.
        return all.isEmpty ? "No routines saved yet"
            : all.keys.sorted().map { key($0) }.joined(separator: ", ")
    }
}
