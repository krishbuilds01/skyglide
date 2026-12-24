import Foundation
import NaturalLanguage

/// Saved routines and preferences, on-device only. Skydive forgets; Skyglide remembers.
enum Routines {
    private static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".skyglide-memory.json")
    }
    private static func load() -> [String: String] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        // One corrupt value used to fail the whole cast: every routine
        // vanished, and the next save overwrote the file with just one.
        let raw = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return raw.compactMapValues { $0 as? String }
    }
    /// One key shape everywhere (Linux/Windows parity): flattened, capped,
    /// lowercased — a newline in the name forged list rows, and undo/
    /// schedule lookups with a different shape silently missed the routine.
    static func key(_ name: String) -> String {
        String(name.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ").prefix(80)).lowercased()
    }
    private static func write(_ all: [String: String]) {
        if let data = try? JSONSerialization.data(withJSONObject: all) {
            try? data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }

    static func save(_ name: String, _ steps: String) -> String {
        // Same guards as Linux/Windows: a nameless or empty routine saved
        // silently is a routine the user can never find or run.
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            return "error: routine needs a name"
        }
        guard !steps.trimmingCharacters(in: .whitespaces).isEmpty else {
            return "error: routine needs steps"
        }
        guard steps.count <= 4000 else {
            return "error: routine steps too long (max 4000 chars)"
        }
        var all = load(); all[key(name)] = steps
        write(all)
        return "saved: \(key(name))"
    }
    /// Parameterized recipes (Ghost OS style, MIT idea, own code): steps
    /// saved with {{recipient}}-style placeholders are filled from
    /// "recipient=Sam, subject=Hi" at load time, so one routine serves
    /// every recipient. Unfilled placeholders stay visible and are
    /// named, never silently dropped or guessed.
    static func expand(_ steps: String, params: String?) -> String {
        var values: [String: String] = [:]
        for pair in (params ?? "").split(separator: ",") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            if !name.isEmpty {
                values[name] = parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        var out = steps
        var unfilled: [String] = []
        while let open = out.range(of: "{{"),
              let close = out.range(of: "}}", range: open.upperBound..<out.endIndex) {
            let name = out[open.upperBound..<close.lowerBound]
                .trimmingCharacters(in: .whitespaces).lowercased()
            if let value = values[name] {
                out.replaceSubrange(open.lowerBound..<close.upperBound, with: value)
            } else {
                if !name.isEmpty && !unfilled.contains(name) { unfilled.append(name) }
                // Keep the placeholder, step past it so the loop ends.
                out.replaceSubrange(open.lowerBound..<open.upperBound, with: "{ {")
            }
        }
        out = out.replacingOccurrences(of: "{ {", with: "{{")
        return unfilled.isEmpty ? out
            : out + "\n(unfilled: \(unfilled.map { "{{\($0)}}" }.joined(separator: ", ")) — ask the user, do not guess)"
    }

    static func get(_ name: String, params: String? = nil) -> String {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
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
        return "No routine named \(name). Saved: \(all.keys.sorted().joined(separator: ", "))"
    }

    private static func nearest(_ query: String, in all: [String: String]) -> (key: String, value: String)? {
        guard !all.isEmpty else { return nil }
        // Word overlap first (works everywhere, no model needed).
        let queryWords = Set(query.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
        var scored: [(String, String, Double)] = all.map { key, value in
            let words = Set((key + " " + value).lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
            let overlap = Double(queryWords.intersection(words).count)
            return (key, value, overlap / Double(max(1, queryWords.count)))
        }
        // Sentence embeddings when available: meaning, not just shared words.
        if let embedding = NLEmbedding.sentenceEmbedding(for: .english),
           let queryVector = embedding.vector(for: query) {
            scored = scored.map { key, value, wordScore in
                guard let vector = embedding.vector(for: key + ". " + value) else { return (key, value, wordScore) }
                let dot = zip(queryVector, vector).map(*).reduce(0, +)
                let norm = sqrt(queryVector.map { $0 * $0 }.reduce(0, +) * vector.map { $0 * $0 }.reduce(0, +))
                let cosine = norm > 0 ? dot / norm : 0
                return (key, value, max(wordScore, cosine))
            }
        }
        guard let best = scored.max(by: { $0.2 < $1.2 }), best.2 > 0.35 else { return nil }
        return (best.0, best.1)
    }
    /// Current steps for a routine, for history/undo capture.
    static func peek(_ name: String) -> String? {
        load()[key(name)]
    }

    /// Put a routine back to earlier steps (nil deletes it), for undo.
    static func restore(_ name: String, steps: String?) {
        var all = load()
        if let steps { all[key(name)] = steps } else { all[key(name)] = nil }
        write(all)
    }

    static func list() -> String {
        let all = load()
        return all.isEmpty ? "No routines saved yet" : all.keys.sorted().joined(separator: ", ")
    }
}
