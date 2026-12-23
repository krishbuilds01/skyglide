import Foundation

/// Saved routines and preferences, on-device only. Skydive forgets; Skyglide remembers.
enum Routines {
    private static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".skyglide-memory.json")
    }
    private static func load() -> [String: String] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: String]) ?? [:]
    }
    static func save(_ name: String, _ steps: String) -> String {
        var all = load(); all[name.lowercased()] = steps
        if let data = try? JSONSerialization.data(withJSONObject: all) { try? data.write(to: file) }
        return "saved: \(name)"
    }
    static func get(_ name: String) -> String {
        load()[name.lowercased()] ?? "No routine named \(name). Saved: \(load().keys.sorted().joined(separator: ", "))"
    }
    static func list() -> String {
        let all = load()
        return all.isEmpty ? "No routines saved yet" : all.keys.sorted().joined(separator: ", ")
    }
}
