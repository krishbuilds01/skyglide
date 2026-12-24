import Foundation

/// Instant start: act on the first clear intent while the user is still
/// talking, like Skydive. Partial input transcription ("open youtube go
/// mr beast") fires open/search locally at once; the model's later tool
/// call for the same thing is deduped. Only reversible navigation fires
/// here — never click, type, send, pay or delete. Anything unclear waits
/// for the model. Mirror of shared/instant.js; keep the tables in sync.
enum Instant {
    struct Intent: Equatable {
        let tool: String
        let args: [String: String]
        let key: String
        let label: String
    }

    static let sites: [String: String] = [
        "youtube": "https://www.youtube.com", "google": "https://www.google.com",
        "gmail": "https://mail.google.com", "github": "https://github.com",
        "twitter": "https://x.com", "x": "https://x.com",
        "instagram": "https://www.instagram.com", "facebook": "https://www.facebook.com",
        "amazon": "https://www.amazon.in", "flipkart": "https://www.flipkart.com",
        "netflix": "https://www.netflix.com", "chatgpt": "https://chatgpt.com",
        "linkedin": "https://www.linkedin.com", "reddit": "https://www.reddit.com",
        "twitch": "https://www.twitch.tv", "maps": "https://maps.google.com",
        "drive": "https://drive.google.com", "leetcode": "https://leetcode.com",
        "codechef": "https://www.codechef.com",
        "stackoverflow": "https://stackoverflow.com",
        "wikipedia": "https://www.wikipedia.org",
    ]
    static let sitePhrases: [String: String] = [
        "prime video": "https://www.primevideo.com",
        "google maps": "https://maps.google.com",
        "google drive": "https://drive.google.com",
        "google calendar": "https://calendar.google.com",
        "google docs": "https://docs.google.com",
        "whatsapp web": "https://web.whatsapp.com",
        "stack overflow": "https://stackoverflow.com",
    ]
    static let apps: Set<String> = [
        "chrome", "safari", "firefox", "edge", "finder", "explorer", "files",
        "terminal", "settings", "mail", "calendar", "notes", "calculator",
        "photos", "music", "spotify", "whatsapp", "telegram", "discord",
        "slack", "zoom", "code", "vscode", "cursor", "word", "excel",
        "powerpoint", "notepad", "paint", "camera", "clock", "weather",
        "store", "xcode", "android studio", "file explorer", "task manager",
        "control panel", "system settings", "app store", "play store",
        "vlc", "obs", "figma", "notion", "obsidian",
    ]

    static func clean(_ text: String) -> String {
        var s = text.lowercased()
        while let last = s.last, ".!?,;:".contains(last) { s.removeLast() }
        return s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func nav(_ url: String, _ label: String) -> Intent {
        Intent(tool: "browser_open", args: ["url": url], key: "nav:\(url)", label: label)
    }

    private static func search(_ query: String, _ where_: String) -> Intent {
        let encoded = query.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~")))?
            .replacingOccurrences(of: "%20", with: "+") ?? query
        let url = where_ == "youtube"
            ? "https://www.youtube.com/results?search_query=\(encoded)"
            : "https://www.google.com/search?q=\(encoded)"
        return Intent(tool: "browser_open", args: ["url": url],
                      key: "search:\(where_):\(query)", label: query)
    }

    /// One segment ("open youtube", "search mr beast on youtube") -> intent
    /// or nil. `complete` = a following segment exists, so this segment's
    /// words are final and a bare search query may fire.
    static func segmentIntent(_ raw: String, complete: Bool, opened: String = "") -> Intent? {
        var seg = clean(raw)
        for prefix in ["hey skyglide ", "skyglide ", "please ", "can you ", "could you ", "just "]
        where seg.hasPrefix(prefix) { seg = String(seg.dropFirst(prefix.count)) }
        let blocked = ["don't", "do not", "never", "should", "what", "why", "how",
                       "when", "where", "who", "is", "are", "did", "stop", "wait", "no"]
        guard !seg.isEmpty, !blocked.contains(where: { seg == $0 || seg.hasPrefix($0 + " ") })
        else { return nil }

        for verb in ["open ", "launch ", "start ", "go to ", "goto ", "visit ",
                     "show me ", "bring up "] where seg.hasPrefix(verb) {
            var target = String(seg.dropFirst(verb.count))
            if target.hasPrefix("the ") { target = String(target.dropFirst(4)) }
            for suffix in [" app", " website", " site", " page"] where target.hasSuffix(suffix) {
                target = String(target.dropLast(suffix.count))
            }
            if let url = sitePhrases[target] { return nav(url, target) }
            if let url = sites[target] { return nav(url, target) }
            if target.range(of: "^[a-z0-9-]+(\\.[a-z]{2,})+(/\\S*)?$",
                            options: .regularExpression) != nil {
                return nav("https://\(target)", target)
            }
            if apps.contains(target) {
                return Intent(tool: "open_app", args: ["name": target],
                              key: "open_app:\(target)", label: target)
            }
            return nil // unknown target: could still grow ("open you…"), wait
        }

        for verb in ["search for ", "search ", "google ", "look up "] where seg.hasPrefix(verb) {
            var query = String(seg.dropFirst(verb.count))
            var where_: String?
            for site in ["youtube", "google"] where query.hasSuffix(" on \(site)") {
                where_ = site
                query = String(query.dropLast(site.count + 4))
            }
            guard !query.isEmpty, !["for", "on", "the", "a"].contains(query) else { return nil }
            // A bare partial query may still grow; fire when the site is
            // named, the segment ended, or two words are unmistakable.
            if where_ == nil, !complete, query.split(separator: " ").count < 2 { return nil }
            return search(query, where_ ?? (opened == "youtube" ? "youtube" : "google"))
        }

        if seg.hasPrefix("play ") {
            var query = String(seg.dropFirst(5))
            let onYouTube = query.hasSuffix(" on youtube")
            if onYouTube { query = String(query.dropLast(11)) }
            if onYouTube || opened == "youtube" { return search(query, "youtube") }
        }
        return nil
    }

    /// Whole partial transcript -> every clear intent in order. Segments
    /// split on "and then / then / and" and on the next verb ("open
    /// youtube go mr beast"); a trailing "go <words>" after an open is a
    /// search on whatever was opened.
    static func parseIntents(_ text: String) -> [Intent] {
        let cleaned = clean(text)
        var parts: [String] = []
        let rest = cleaned
        // Split before go/search/play verbs and on conjunctions.
        let boundary = try! NSRegularExpression(
            pattern: "\\s+(?:and then|then|and)\\s+|,\\s+|\\s+(?=(?:go|search|play)\\s+\\w)")
        var last = rest.startIndex
        for match in boundary.matches(in: rest, range: NSRange(rest.startIndex..., in: rest)) {
            guard let range = Range(match.range, in: rest) else { continue }
            parts.append(String(rest[last..<range.lowerBound]))
            last = range.upperBound
        }
        parts.append(String(rest[last...]))
        parts = parts.filter { !$0.isEmpty }

        var out: [Intent] = []
        var opened = ""
        for (index, part) in parts.enumerated() {
            let complete = index < parts.count - 1
            var intent = segmentIntent(part, complete: complete, opened: opened)
            if intent == nil, !opened.isEmpty, part.hasPrefix("go ") {
                let query = String(part.dropFirst(3))
                if complete || query.split(separator: " ").count >= 2 {
                    intent = search(query, opened == "youtube" ? "youtube" : "google")
                }
            }
            if let intent {
                out.append(intent)
                if intent.key.hasPrefix("nav:") { opened = intent.label }
            }
        }
        if out.isEmpty, parts.count > 1, let whole = segmentIntent(cleaned, complete: false) {
            return [whole]
        }
        return out
    }

    /// Bare stop while working = barge-in, not a task for the model.
    static func isStop(_ text: String) -> Bool {
        ["stop", "cancel", "never mind", "nevermind", "wait stop", "stop it", "ruk jao"]
            .contains(clean(text))
    }

    /// Model tool call that repeats a fast-path fire within the window:
    /// answer it without doing it again. fired = key -> fire time.
    static func isDupe(_ call: ToolCall, fired: [String: Date], now: Date = Date()) -> Bool {
        for (key, at) in fired where now.timeIntervalSince(at) <= 20 {
            if call.name == "open_app",
               key == "open_app:\(clean(call.args["name"] as? String ?? ""))" { return true }
            guard call.name == "browser_open" || call.name == "navigate",
                  let raw = call.args["url"] as? String else { continue }
            let url = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
            if key == "nav:\(url)" { return true }
            if key.hasPrefix("search:") {
                let query = key.split(separator: ":").dropFirst(2).joined(separator: ":")
                if let components = URLComponents(string: url),
                   let got = components.queryItems?.first(
                       where: { $0.name == "search_query" || $0.name == "q" })?.value,
                   clean(got) == query { return true }
            }
            // Model reopening the site we just opened (any path on it).
            if key.hasPrefix("nav:"),
               let host = URL(string: url)?.host,
               host == URL(string: String(key.dropFirst(4)))?.host { return true }
        }
        return false
    }

    // Async tool contract (Gemini Live): acting tools NON_BLOCKING so the
    // model keeps listening while they run; confirm/end_call BLOCKING —
    // nothing proceeds past a hard gate or a goodbye. Scheduling rides on
    // the response: SILENT for intermediate results, WHEN_IDLE for the
    // batch-final one the model must continue from.
    static let blocking: Set<String> = ["confirm", "end_call"]
    static func behavior(for name: String) -> String {
        blocking.contains(name) ? "BLOCKING" : "NON_BLOCKING"
    }
    static func scheduling(for name: String, isLast: Bool) -> String? {
        blocking.contains(name) ? nil : isLast ? "WHEN_IDLE" : "SILENT"
    }
}
