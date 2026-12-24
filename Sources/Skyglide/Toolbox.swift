import AppKit
import ApplicationServices

/// What Gemini can do on this Mac: the declarations it sees, and the code behind them.
@MainActor
final class Toolbox {
    let computer = Computer()
    private let overlay: Overlay
    /// Display area of the screenshot the model is looking at; its coordinates refer to this.
    var bounds = CGDisplayBounds(CGMainDisplayID())
    /// The screen right before the running action.
    private var before: [UInt8]?
    /// What was typed last and where, to tell whether a message has left its box.
    private var typed: (text: String, field: AXUIElement)?
    private var lastFingerprint: [UInt8]?
    /// Last AX signature (app|window|focus|elements): when it changes and
    /// controls are rich, observe skips the screenshot entirely (Lane 2:
    /// AX/CDP first, pixels last).
    private var lastAXSignature: String?
    /// Set-of-Mark badges from the last picture sent: mark number ->
    /// control, same app/window only, cleared when an observe sends no
    /// picture (the marks the model can see are the only ones it may
    /// click, and they die with the screen they were drawn on).
    private var lastMarks: [Int: Cached] = [:]
    private var marksWindow = ""
    /// Last AX snapshot of one app/window, for the changed-controls diff.
    private var lastSnapshot: [SnapshotDiff.Entry] = []
    private var snapshotKey = ""
    /// One cached control: normalized centre and size, the app and window
    /// it was seen in, and its AX handle + state signature for verifying
    /// a click by value/focus change instead of screenshot.
    struct Cached {
        var x: Int; var y: Int; var width: Int; var height: Int
        var role: String; var at: Date; var app: String; var window: String
        var ax: AXUIElement?; var signature: String
        var label: String = ""
    }
    /// Element cache: "app|label" -> control, learned from every observe
    /// and prefetched during speech, so click_named is a dictionary hit
    /// with zero AX walking. Only labels unique on screen are cached: two
    /// "Delete" buttons must never resolve to whichever was written last.
    /// Entries carry their window and die on app/window change.
    private var elementCache: [String: Cached] = [:]
    private var cacheWindow = ""
    private var lastFocusSignature = ""
    private var lastFocusAt = Date.distantPast
    private var nextLikely: (x: Int, y: Int)?
    /// Settle baseline glimpse, started in parallel with the glide and
    /// only awaited by settle — never before the click press.
    private var pendingBefore: Task<[UInt8]?, Never>?
    private var prefetchInFlight = false
    private var lastPrefetchAt = Date.distantPast
    private var premove: (label: String, origin: CGPoint, target: CGPoint)?
    private var premoveGeneration = 0
    private var premoveReturn: Task<Void, Never>?
    private var premoveScheduledAt = Date.distantPast
    /// Click awaiting AX verification in settle.
    private var clickVerify: (ax: AXUIElement?, signature: String, pid: pid_t, focus: String)?
    private var axVerified = false
    private var appObserver: NSObjectProtocol?
    /// Region the model asked to zoom into; Agent sends that crop next.
    private var pendingRegion: CGRect?
    /// Field text a clear_first type replaced, for undo capture.
    private var capturedFieldText: String?
    /// Last approved confirm, for the irreversibility tier gate: a
    /// confirm-tier action (Send/Pay/Delete/trash/…) runs only within
    /// 3 min of the user approving, enforced here not just prompted.
    private var confirmApprovedAt = Date.distantPast
    /// The approval was spent on the call now running, so its own
    /// clickAt gate does not demand a second one.
    private var confirmSpentThisCall = false
    /// Where observe tends to land next (TransitionCache), and the
    /// window whose cached controls survive the predicted switch.
    private var transitions = TransitionCache()
    private var lastObserveKey = ""
    private var predictedWindow = ""


    func takePendingRegion() -> CGRect? {
        defer { pendingRegion = nil }
        return pendingRegion
    }

    /// Zoom encode failed: the region goes back for the next frame
    /// instead of being consumed by a picture that never sent.
    func restorePendingRegion(_ region: CGRect) {
        if pendingRegion == nil { pendingRegion = region }
    }
    private var currentApp = ""

    // Built once: cacheKey runs per element on every observe/prefetch
    // (48+ labels), and rebuilding these ~450-entry tables per label
    // was pure allocation on the click path.
    nonisolated private static let glyphs: [String: String] = ["✕": "close", "✖": "close", "×": "close",
        "☰": "menu", "▶": "play", "⏸": "pause", "⏹": "stop",
        "🔍": "search", "⚙": "settings", "🏠": "home",
        "⬇": "download", "⬆": "upload", "🗑": "delete",
        "✏": "edit", "⋯": "more", "⋮": "more", "♥": "like",
        "★": "favorite", "🔒": "lock", "👁": "show",
        "🎤": "microphone", "🔊": "volume", "🔇": "mute",
        "⛶": "fullscreen", "↻": "refresh", "←": "back",
        "→": "next", "✓": "check", "+": "add", "💾": "save", "⭐": "favorite", "🔎": "search", "❌": "close",
        "🛒": "cart", "🔔": "notifications", "✉": "email",
        "📞": "call", "📅": "calendar", "💬": "messages",
        "👤": "profile", "📍": "location", "🎵": "music",
        "🔙": "back", "🖨": "print", "📤": "share",
        "⚠": "warning", "ℹ": "info", "ⓘ": "info", "👍": "like",
        "👎": "dislike", "🛑": "stop", "⛔": "stop", "✚": "add",
        "＋": "add", "－": "remove", "🔕": "mute", "📸": "camera",
        "🎥": "video", "📌": "pin", "📎": "attach", "🔖": "bookmark",
        "🏡": "home", "🔑": "password", "📥": "inbox", "🔄": "refresh",
        "✅": "check", "☑": "check", "➡": "next", "⬅": "back",
        "❓": "help", "📝": "edit", "🌐": "web", "🔧": "settings",
        "👥": "people", "📢": "notifications", "📩": "email",
        "📦": "orders", "🛍": "shop", "💳": "payment", "⏺": "record", "🔴": "record", "🌙": "night", "🔆": "brightness", "🔅": "dim", "✈": "flight", "🚫": "block", "👆": "up", "👇": "down", "👈": "left", "👉": "right", "✋": "stop", "🎙": "microphone", "🖥": "display", "💻": "computer", "📱": "phone", "☎": "call", "🧭": "navigate", "🛎": "notifications", "⏲": "timer", "🟢": "online", "📊": "dashboard", "📈": "chart", "📉": "chart", "🎬": "video", "🔋": "battery", "📶": "signal", "🧾": "receipt", "🗓": "calendar", "📆": "calendar", "🔌": "power", "🔥": "trending", "✨": "sparkles", "🆕": "new", "↖": "top left", "↗": "top right", "↘": "bottom right", "↙": "bottom left", "🗺": "map", "🌍": "web", "☀": "brightness", "🔉": "volume", "🔈": "volume", "📹": "video", "📺": "tv", "🖼": "photo", "🎨": "theme", "📰": "news", "💼": "work", "💰": "money", "🧮": "calculator", "⏳": "wait", "⌛": "wait", "❎": "close", "⚪": "offline", "▲": "up", "▼": "down", "🔂": "repeat", "📴": "off", "🚪": "exit", "🛟": "help", "🏆": "rewards", "🪟": "window", "🎶": "music", "📻": "radio", "🔐": "lock", "💌": "email", "🗞": "news", "🏦": "bank", "💸": "payment", "🔢": "numbers", "🆗": "ok", "➗": "divide", "❔": "help", "❕": "warning", "🧺": "basket", "🕒": "clock", "🗂": "folder", "🎫": "ticket", "🎟": "ticket",
        "⌚": "watch", "⏱": "timer", "🕰": "clock", "🌡": "temperature",
        "☂": "umbrella", "🧳": "luggage", "🎒": "backpack",
        "👓": "glasses", "🕶": "sunglasses", "🧢": "cap", "👕": "shirt",
        "👟": "shoes", "👜": "bag", "🎓": "education", "🏋": "gym",
        "🧘": "yoga", "🚴": "cycling", "🏊": "swimming", "🎾": "tennis",
        "🏸": "badminton", "🏏": "cricket", "🥊": "boxing",
        "♟": "chess", "🃏": "cards", "🎭": "theatre", "🎼": "music",
        "🎹": "piano", "🥁": "drums", "🎺": "trumpet", "🎻": "violin",
        "📽": "projector", "🎞": "film", "📟": "pager", "📠": "fax",
        "🕯": "candle", "🪔": "lamp", "💴": "money", "💶": "money",
        "💷": "money", "🧻": "tissue", "🪥": "toothbrush",
        "🪒": "razor", "🧽": "sponge", "🧸": "teddy", "🎈": "balloon",
        "🎊": "celebrate", "🥇": "gold", "🏅": "medal", "🎖": "medal",
        "🎗": "ribbon", "🎪": "circus", "🤹": "juggle", "🩰": "ballet",
        "🧦": "socks", "🧤": "gloves", "🧣": "scarf", "👗": "dress",
        "👔": "tie", "👠": "heels", "🥾": "boots", "🩴": "sandals",
        "🎩": "hat", "👑": "crown", "💍": "ring", "💎": "diamond"]
    nonisolated private static let synonyms: [String: String] = ["star": "favorite", "stars": "favorite",
        "favourite": "favorite", "favourites": "favorite",
        "favorites": "favorite", "heart": "favorite",
        "mic": "microphone", "notification": "notifications",
        "message": "messages", "setting": "settings",
        "trash": "delete", "bin": "delete", "gear": "settings",
        "preferences": "settings", "house": "home", "plus": "add",
        "basket": "cart", "bell": "notifications", "mail": "email",
        "prev": "previous", "reload": "refresh",
        "hamburger": "menu", "chat": "messages",
        "account": "profile", "user": "profile", "find": "search",
        "pencil": "edit", "cross": "close", "photo": "camera",
        "directory": "folder", "document": "file",
        "printer": "print", "eye": "show", "options": "more",
        "forward": "next", "log in": "sign in", "login": "sign in", "log out": "sign out", "logout": "sign out", "register": "sign up", "create account": "sign up", "okay": "ok", "confirm": "ok", "done": "check", "cancel": "close", "remove": "delete", "modify": "edit", "create": "add", "new": "add", "purchase": "checkout", "buy": "checkout", "pay": "checkout", "reserve": "book", "continue": "next", "back": "previous", "try again": "retry", "expand": "show more", "collapse": "show less", "accept": "agree", "reject": "decline", "allow": "yes", "submit": "send", "copy": "paste", "homepage": "home", "phone": "call", "like": "favorite", "erase": "delete", "lookup": "search", "exit": "close", "launch": "open", "start": "play", "hold": "pause", "halt": "stop", "alerts": "notifications", "alert": "notifications", "support": "help", "sound": "volume", "silence": "mute", "magnify": "zoom in", "duplicate": "copy", "revert": "undo", "place order": "checkout", "shopping cart": "cart", "my account": "profile", "main page": "home", "insert": "add", "change": "edit", "return": "back",
        "dock": "taskbar", "launcher": "dock", "app drawer": "apps",
        "activities": "overview", "workspace": "desktop",
        "reopen": "restore", "incognito": "private",
        "wallpaper": "background", "log off": "sign out",
        "restart": "reboot", "airplane mode": "flight mode",
        "do not disturb": "dnd", "dark mode": "dark theme",
        "light mode": "light theme", "font size": "text size",
        "subtitle": "captions", "subtitles": "captions",
        "lock screen": "lock", "shut down": "shutdown"]
    nonisolated private static let pluralKeep: Set<String> = ["news", "plus", "yes", "this", "gas",
        "bus", "lens", "atlas", "canvas", "alias", "bias", "chaos",
        "iris", "shoes", "does", "goes", "toes", "series", "species",
        "status", "virus", "focus", "bonus", "campus", "likes",
        "loves", "hates", "follows", "subscribes", "shares", "saves",
        "deletes", "removes", "favorites", "bookmarks", "followers"]

    /// Cache key for click_named: "Save…" is "save", an icon-only "✕"
    /// is "close" (shared/perf.js norm parity), spaces collapse.
    nonisolated static func cacheKey(_ label: String) -> String {
        // Already a key ("save", "sign in"): one utf8 scan instead
        // of trim + scalar filter + lowercased + split/join + fold
        // split/map/join, per element per observe (bench/cont7-mac.js).
        if isAlreadyCacheKey(label) { return label }
        var key = label.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "\u{FE0F}", with: "")
        // Skin-tone modifiers: 👍🏽 is the 👍 button (JS norm parity).
        key = String(key.unicodeScalars.filter {
            !(0x1F3FB...0x1F3FF).contains($0.value) })
        // Plural fold (JS norm parity): "Tabs" is "tab", "Downloads"
        // is "download"; status verbs stay ("Likes" is a count).
        func fold(_ phrase: String) -> String {
            return phrase.split(separator: " ").map { raw -> String in
                let t = String(raw)
                if t.count <= 3 || Self.pluralKeep.contains(t)
                    || t.hasSuffix("ss") || t.hasSuffix("us")
                    || t.hasSuffix("is") { return t }
                // -sses/-xes/-zes/-ches/-shes all end "es" after a
                // sibilant; the 5-entry array literal was built per
                // word per label (bench/cont9-mac.js).
                if t.hasSuffix("es") {
                    let stem = t.dropLast(2)
                    if stem.hasSuffix("ss") || stem.hasSuffix("x")
                        || stem.hasSuffix("z") || stem.hasSuffix("ch")
                        || stem.hasSuffix("sh") {
                        return String(stem)
                    }
                }
                return t.hasSuffix("s") ? String(t.dropLast()) : t
            }.joined(separator: " ")
        }
        if let word = Self.glyphs[key] { return fold(word) }
        // Whole-label synonyms (shared/perf.js SYN parity): the ★ button
        // is "favorite", people say "star"; 🔔 is "notifications".
        if let word = Self.synonyms[key.lowercased()] { return fold(word) }
        key = key.lowercased()
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        while key.hasSuffix("…") || key.hasSuffix(".") {
            key = String(key.dropLast())
                .trimmingCharacters(in: .whitespaces)
        }
        return fold(key)
    }

    private nonisolated static func isAlreadyCacheKey(_ label: String) -> Bool {
        guard !label.isEmpty, glyphs[label] == nil, synonyms[label] == nil
        else { return false }
        var wordLength = 0
        var previousWasSpace = true // also rejects a leading space
        var lastByte: UInt8 = 0
        for byte in label.utf8 {
            switch byte {
            case 32:
                if previousWasSpace { return false }
                // A word ending in "s" may plural-fold; not clean.
                if lastByte == 115, wordLength > 3 { return false }
                previousWasSpace = true
                wordLength = 0
            case 97...122, 48...57, 45: // a-z 0-9 -
                previousWasSpace = false
                wordLength += 1
            default:
                return false
            }
            lastByte = byte
        }
        if previousWasSpace { return false } // trailing space
        if lastByte == 115, wordLength > 3 { return false }
        return true
    }

    private nonisolated static let textOnlyRoles: Set<String> = ["StaticText", "Image", "Text"]

    /// Labels safe to click by name alone: exactly one control carries each.
    nonisolated static func cacheable(_ elements: [ScreenElement]) -> [String: (x: Int, y: Int)] {
        var seen: [String: ScreenElement] = [:]
        var ambiguous: Set<String> = []
        func textOnly(_ e: ScreenElement) -> Bool {
            textOnlyRoles.contains(e.role)
        }
        for element in elements where element.enabled {
            let label = cacheKey(element.label)
            if label.isEmpty { continue }
            if let earlier = seen[label] {
                if (earlier.x, earlier.y) == (element.x, element.y) {
                    if textOnly(earlier), !textOnly(element) { seen[label] = element }
                    continue
                }
                // A button and its caption text elsewhere: the button
                // is the click target, not an ambiguity.
                if textOnly(earlier) != textOnly(element) {
                    if textOnly(earlier) { seen[label] = element }
                    continue
                }
                ambiguous.insert(label)
            } else { seen[label] = element }
        }
        return seen.filter { !ambiguous.contains($0.key) }
            .mapValues { ($0.x, $0.y) }
    }


    init(overlay: Overlay) {
        self.overlay = overlay
        // App switch invalidates the cache at once: a remembered "Send"
        // from the last app must never resolve in this one.
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] note in
            let app = (note.userInfo?[NSWorkspace.applicationUserInfoKey]
                as? NSRunningApplication)?.localizedName ?? ""
            MainActor.assumeIsolated {
                guard let self else { return }
                self.elementCache = self.elementCache.filter { $0.value.app == app }
                self.cacheWindow = ""
                self.windowKeyCache = nil
                self.cancelPremoves()
                self.prefetchAX()
            }
        }
    }

    // MARK: Cursor responsiveness (pre-move, prefetch, snap, park)

    /// Identity of the front window without walking AX: owner, window
    /// number and bounds from the window list. Moving or resizing the
    /// window changes it, which is exactly when cached centres go stale.
    /// CGWindowListCopyWindowInfo on every partial/resolve was a
    /// window-server round trip per transcript chunk. 150 ms cache:
    /// a window moved inside that window is re-keyed on the next ask.
    private var windowKeyCache: (pid: pid_t, key: String, at: Date)?

    private func frontWindowKey(pid: pid_t) -> String {
        if let cached = windowKeyCache, cached.pid == pid,
           cached.at.isFresh(within: 0.15) { return cached.key }
        let key = measureFrontWindowKey(pid: pid)
        windowKeyCache = (pid, key, Date())
        return key
    }

    private func measureFrontWindowKey(pid: pid_t) -> String {
        let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? Int) == Int(pid),
                  (window[kCGWindowLayer as String] as? Int) == 0,
                  let number = window[kCGWindowNumber as String] as? Int,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? Double, width > 80 else { continue }
            let x = bounds["X"] as? Double ?? 0, y = bounds["Y"] as? Double ?? 0
            let height = bounds["Height"] as? Double ?? 0
            // Finite is not safe: Int(1e300) traps.
            guard [x, y, width, height].allSatisfy({
                $0.isFinite && abs($0) < 100_000
            }) else { continue }
            return "\(pid)|\(number)|\(Int(x)),\(Int(y)),\(Int(width))x\(Int(height))"
        }
        return "\(pid)|unknown"
    }

    /// Replaces one app's cache with what is on screen now, unique labels
    /// only, and remembers the next likely control for parking.
    private func storeCache(app: String, window: String, refs: [ElementRef]) {
        // One eviction pass, not two whole-cache filters per observe:
        // this app's entries are replaced below, other apps' die at
        // the 120 s freshness limit, and on a window change centres
        // from the old window are stale (except the predicted next
        // window's, transition cache).
        let now = Date()
        let windowChanged = window != cacheWindow
        elementCache = elementCache.filter { entry in
            entry.value.app != app
                && entry.value.at.isFresh(within: 120, now: now)
                && (!windowChanged || entry.value.window == window
                    || entry.value.window == predictedWindow)
        }
        cacheWindow = window
        var seen: [String: ElementRef] = [:]
        var ambiguous: Set<String> = []
        func textOnly(_ e: ScreenElement) -> Bool {
            Self.textOnlyRoles.contains(e.role)
        }
        for ref in refs where ref.element.enabled {
            let label = Self.cacheKey(ref.element.label)
            if label.isEmpty { continue }
            if let earlier = seen[label],
               (earlier.element.x, earlier.element.y) != (ref.element.x, ref.element.y) {
                // Button vs its caption text: keep the button, no
                // ambiguity. Two real controls: ambiguous, neither.
                if textOnly(earlier.element) != textOnly(ref.element) {
                    if textOnly(earlier.element) { seen[label] = ref }
                    continue
                }
                ambiguous.insert(label)
            }
            // Keep the AX-backed ref when OCR repeats the same label:
            // its handle is what click verification polls.
            if seen[label] == nil || (seen[label]?.ax == nil && ref.ax != nil) {
                seen[label] = ref
            }
        }
        for (label, ref) in seen where !ambiguous.contains(label) {
            let e = ref.element
            elementCache["\(app)|\(label)"] = Cached(
                x: e.x, y: e.y, width: e.width, height: e.height, role: e.role,
                at: now, app: app, window: window, ax: ref.ax,
                signature: ref.signature, label: e.label)
        }
        let primary = ["send", "next", "continue", "search", "sign in",
                       "save", "done", "ok", "submit"]
        nextLikely = primary.lazy
            .compactMap { self.elementCache["\(app)|\($0)"] }
            .first.map { ($0.x, $0.y) } ?? nextLikely
    }

    /// AX prefetch during speech: walk the tree while the user is still
    /// talking, so click_named and pre-move resolve from cache with zero
    /// walking when the command lands. Throttled, one at a time, and the
    /// result is dropped if the app or window changed underneath it.
    func prefetchAX() {
        guard !prefetchInFlight,
              !lastPrefetchAt.isFresh(within: 1.0),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != getpid() else { return }
        prefetchInFlight = true
        lastPrefetchAt = Date()
        let pid = app.processIdentifier
        let name = app.localizedName ?? "unknown"
        let area = CGDisplayBounds(Screen.displayUnderPointer())
        let window = frontWindowKey(pid: pid)
        Task { [weak self] in
            let (refs, focus) = await Task.detached {
                (UIElements.readDetailed(pid: pid, in: area),
                 UIElements.focusSignature(pid: pid))
            }.value
            guard let self else { return }
            self.prefetchInFlight = false
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  self.frontWindowKey(pid: pid) == window else { return }
            self.bounds = area
            self.currentApp = name
            self.lastFocusSignature = focus
            self.lastFocusAt = Date()
            self.storeCache(app: name, window: window, refs: refs)
        }
    }

    /// Resolves a label in the front app's cache. Exact by default;
    /// pre-move also accepts a unique prefix of a still-growing partial
    /// ("click set" -> Settings) or a cached label inside a longer
    /// phrase ("click settings page" -> Settings).
    private func resolveCached(_ label: String, allowPrefix: Bool) -> Cached? {
        let front = NSWorkspace.shared.frontmostApplication
        let name = front?.localizedName ?? currentApp
        let window = front.map { frontWindowKey(pid: $0.processIdentifier) } ?? cacheWindow
        let query = Self.cacheKey(label)
        let now = Date()
        func fresh(_ hit: Cached) -> Bool {
            hit.app == name
                && (hit.window == window || window.hasSuffix("|unknown"))
                // 120 s, not 600: same window, scrolled content, and a
                // remembered centre clicks whatever sits there now.
                && hit.at.isFresh(within: 120, now: now)
        }
        if let hit = elementCache["\(name)|\(query)"], fresh(hit) { return hit }
        guard allowPrefix, query.count >= 3 else { return nil }
        // Prefix strings hoisted out of the scan: interpolating
        // "app|query" (and dropFirst + " " per entry) inside the
        // filter rebuilt them for every cached control, and sorting
        // all hits to find the shortest was O(n log n) for a min.
        let prefix = "\(name)|\(query)"
        let appPrefix = "\(name)|"
        var shortest: (key: String, value: Cached)?
        var secondShortest = Int.max
        var longest: (key: String, value: Cached)?
        var secondLongest = -1
        for (key, value) in elementCache where value.app == name && fresh(value) {
            // Word boundary: "save" must not pre-move to "saveas".
            if key == prefix || key.hasPrefix(prefix + " ") {
                if shortest == nil || key.count < shortest!.key.count {
                    secondShortest = shortest?.key.count ?? Int.max
                    shortest = (key, value)
                } else if key.count < secondShortest {
                    secondShortest = key.count
                }
            }
            // "click settings page" -> Settings: cached label is a
            // whole-word prefix of the query.
            if key.hasPrefix(appPrefix) {
                let label = key.dropFirst(appPrefix.count)
                if query.hasPrefix(label), query.dropFirst(label.count).first == " " {
                    if longest == nil || key.count > longest!.key.count {
                        secondLongest = longest?.key.count ?? -1
                        longest = (key, value)
                    } else if key.count > secondLongest {
                        secondLongest = key.count
                    }
                }
            }
        }
        // "set" -> Settings + Settings Page: shortest label is the
        // control being named; a tie stays unresolved (pre-move only).
        if let shortest, shortest.key.count < secondShortest {
            return shortest.value
        }
        if let longest, longest.key.count > secondLongest {
            return longest.value
        }
        return nil
    }

    /// A partial transcript arrived: prefetch AX, and if it names a
    /// likely click target, pre-move the cursor 85% of the way there —
    /// before the model has even finished hearing the sentence. No
    /// click, fully reversible: if nothing consumes the pre-move within
    /// 4 s the cursor glides back to where it started, and a real move
    /// retargets the glide mid-flight with velocity intact.
    func notePartial(_ text: String, busy: Bool, cleaned preCleaned: String? = nil) {
        prefetchAX()
        // Speculative prefetch during speech: a browser-bound partial
        // warms the CDP socket in parallel with the sentence.
        let lower = preCleaned ?? text.lowercased()
        if Self.wantsBrowser(lower) { Browser.warm() }
        guard !busy, let label = Instant.clickCandidate(text, cleaned: preCleaned),
              let hit = resolveCached(label, allowPrefix: true) else { return }
        let centre = Screen.toScreen(x: Double(hit.x), y: Double(hit.y), in: bounds)
        let pointer = Screen.pointer
        let distance = hypot(centre.x - pointer.x, centre.y - pointer.y)
        guard distance > 140 else { return }
        let target = CGPoint(x: pointer.x + (centre.x - pointer.x) * 0.85,
                             y: pointer.y + (centre.y - pointer.y) * 0.85)
        if premove?.label == label {
            schedulePremoveReturn()
            return
        }
        premove = (label, pointer, target)
        computer.retarget(to: target)
        schedulePremoveReturn()
    }

    /// Whole words only: substring matching warmed Chrome on
    /// "display settings" ("play" inside display) and scanned the
    /// partial seven times to do it.
    // Built once: this runs per partial transcript.
    private nonisolated static let browserWords: Set<Substring> = ["chrome",
        "browser", "youtube", "google", "search", "website", "play",
        "gaana", "video"]

    nonisolated static func wantsBrowser(_ cleaned: String) -> Bool {
        let warm = browserWords
        // Manual word scan, no split array per partial.
        var wordStart: String.Index?
        for index in cleaned.indices {
            let c = cleaned[index]
            if c.isLetter || c.isNumber {
                if wordStart == nil { wordStart = index }
            } else if let start = wordStart {
                if warm.contains(cleaned[start..<index]) { return true }
                wordStart = nil
            }
        }
        return wordStart.map { warm.contains(cleaned[$0...]) } ?? false
    }

    private func schedulePremoveReturn() {
        // Partials arrive many times a second for the same label;
        // cancelling and recreating the 4 s task each time was churn
        // for a deadline that only needs refreshing once a second.
        guard !premoveScheduledAt.isFresh(within: 1) else { return }
        premoveScheduledAt = Date()
        premoveReturn?.cancel()
        premoveGeneration += 1
        let generation = premoveGeneration
        premoveReturn = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, let self,
                  self.premoveGeneration == generation,
                  let premove = self.premove else { return }
            self.premove = nil
            // Only glide back if the cursor is still where the pre-move
            // left it; anything else means someone else owns it now.
            let pointer = Screen.pointer
            if hypot(pointer.x - premove.target.x, pointer.y - premove.target.y) < 10 {
                self.computer.retarget(to: premove.origin)
            }
        }
    }

    /// The pre-move is consumed (a real action is running) or abandoned
    /// (Esc, user grabbed the mouse): cancel the glide-back, leave the
    /// cursor where it is.
    func cancelPremoves() {
        premoveGeneration += 1
        premoveReturn?.cancel()
        premoveReturn = nil
        premoveScheduledAt = .distantPast
        premove = nil
    }

    /// Park after a turn: never leave the cursor in a hot corner. It
    /// stays at the last target, or glides to the next likely control;
    /// a cursor the user placed mid-screen is left alone.
    func parkCursor() {
        let area = CGDisplayBounds(Screen.displayUnderPointer())
        let pointer = Screen.pointer
        let nearCorner = [area.minX, area.maxX].contains { abs(pointer.x - $0) < 28 }
            && [area.minY, area.maxY].contains { abs(pointer.y - $0) < 28 }
        guard nearCorner else { return }
        let next = nextLikely.map {
            Screen.toScreen(x: Double($0.x), y: Double($0.y), in: area)
        }
        let park = Computer.parkPoint(pointer: pointer, last: computer.lastTarget,
                                      next: next, in: area)
        if hypot(park.x - pointer.x, park.y - pointer.y) > 12 {
            computer.retarget(to: park)
        }
    }

    /// Magnetic snap: nearest AX centre within a radius scaled by the
    /// element's own size (big targets pull from further, small ones
    /// only when the guess is already close). Score is distance over
    /// radius, so a big neighbour cannot steal a point meant for a
    /// small control; two equally good pulls mean no snap at all.
    private nonisolated static let noSnapRoles: Set<String> = ["Slider", "StaticText", "Text"]

    nonisolated static func snapped(
        _ point: CGPoint,
        candidates: [(centre: CGPoint, size: CGSize, role: String)]
    ) -> CGPoint? {
        // Best and second-best in one pass: sorting every candidate
        // to read the first two was O(n log n) per click
        // (bench/cont6-mac.js).
        var best: (centre: CGPoint, score: Double)?
        var second: (centre: CGPoint, score: Double)?
        for candidate in candidates {
            guard !noSnapRoles.contains(candidate.role) else { continue }
            let biggest = max(candidate.size.width, candidate.size.height)
            let radius = biggest > 0 ? min(64, max(20, 0.65 * biggest)) : 24
            let distance = hypot(candidate.centre.x - point.x,
                                 candidate.centre.y - point.y)
            guard distance <= radius else { continue }
            let score = Double(distance / radius)
            if best == nil || score < best!.score {
                second = best
                best = (candidate.centre, score)
            } else if second == nil || score < second!.score {
                second = (candidate.centre, score)
            }
        }
        guard let best else { return nil }
        if let second, second.score - best.score < 0.12,
           hypot(second.centre.x - best.centre.x,
                 second.centre.y - best.centre.y) > 12 {
            return nil
        }
        return best.centre
    }

    // MARK: Declarations

    private static func number(_ text: String) -> [String: Any] { ["type": "NUMBER", "description": text] }
    private static func string(_ text: String) -> [String: Any] { ["type": "STRING", "description": text] }
    private static func flag(_ text: String) -> [String: Any] { ["type": "BOOLEAN", "description": text] }
    private static let x: [String: Any] = ["type": "NUMBER"]
    private static let y = x

    private static func tool(_ name: String, _ description: String, _ properties: [String: Any] = [:], required: [String] = []) -> [String: Any] {
        // Mutating BLOCKING, read-only NON_BLOCKING (Instant.readOnly):
        // the model never chains past a state change it hasn't seen,
        // while lookups stream and it keeps listening.
        var declaration: [String: Any] = ["name": name, "description": description,
                                          "behavior": Instant.behavior(for: name)]
        if !properties.isEmpty {
            var schema: [String: Any] = ["type": "OBJECT", "properties": properties]
            if !required.isEmpty { schema["required"] = required }
            declaration["parameters"] = schema
        }
        return declaration
    }

    /// Handled by the agent, which owns the connection.
    static let endCall = "end_call"
    /// These only look or point and leave the mouse and keyboard alone.
    static let handsOff: Set<String> = ["highlight", "write", "clear_annotations", "confirm", "look_again", "list_displays", "look_display", "save_screenshot", "wait", "browser_open", "browser_read", "browser_click", "browser_type", endCall]
    /// After these the screen is the same, so another picture of it would only cost time and tokens.
    // Browser/file results already describe the outcome, so observing
    // after them only re-sends a picture (Win/Linux NO_SHOT parity).
    // look_display is NOT here: the model must see the new display.
    static let changesNothing: Set<String> = ["highlight", "write", "clear_annotations", "confirm", "demo", "list_displays", "save_screenshot", "key_down", "key_up", "browser_read", "browser_open", "browser_click", "browser_type", "list_files", "find_files", "move_file", "make_folder", "trash_file", "read_file", "get_clipboard", "set_clipboard", "save_routine", "get_routine", "list_routines", "history", "undo", "schedule_routine", "list_schedules", "cancel_schedule", endCall]

    /// Sent along with the prompt on every turn and tool step, hence the short wording.
    static let functions: [[String: Any]] = [
        tool("click", "Left click.", ["x": x, "y": y], required: ["x", "y"]),
        tool("click_named", "Click a control by exact label from elements. Prefer over click.", ["label": string("Exact control label")], required: ["label"]),
        tool("click_mark", "Click the numbered badge [n] from the last picture/elements. Prefer over click coordinates.", ["mark": number("Badge number")], required: ["mark"]),
        tool("double_click", "Double click. Use to open files in Finder or select a word.", ["x": x, "y": y], required: ["x", "y"]),
        tool("triple_click", "Triple click. Use to select a line or paragraph.", ["x": x, "y": y], required: ["x", "y"]),
        tool("right_click", "Right click. Use for context menus.", ["x": x, "y": y], required: ["x", "y"]),
        tool("middle_click", "Middle click. Use to open a link in a new tab.", ["x": x, "y": y], required: ["x", "y"]),
        tool("move", "Move the pointer. Use to reveal hover controls.", ["x": x, "y": y], required: ["x", "y"]),
        tool("mouse_down", "Press and hold the left button.", ["x": x, "y": y]),
        tool("mouse_up", "Release the left button.", ["x": x, "y": y]),
        tool("drag_and_drop", "Drag from x, y to the destination.", [
            "x": x, "y": y, "destination_x": x, "destination_y": y,
        ], required: ["x", "y", "destination_x", "destination_y"]),
        tool("scroll", "Scroll the area under x, y.", [
            "x": x, "y": y,
            "direction": ["type": "STRING", "enum": ["up", "down", "left", "right"]] as [String: Any],
            "amount": number("Points, default 500, about half a screen"),
        ], required: ["direction"]),
        tool("type", "Type text into the focused field. With x and y it clicks there first.", [
            "text": string("Exactly the text to type"), "x": x, "y": y,
            "clear_first": flag("Replace what the field contains"),
            "press_enter": flag("Press Return after. Submits forms and sends messages."),
        ], required: ["text"]),
        tool("press_key", "Press one key: enter, tab, escape, backspace, arrows, f5...", [
            "key": string("Key name"), "times": number("Default 1"),
        ], required: ["key"]),
        tool("hotkey", "Press a macOS shortcut. ctrl+left and ctrl+right move between Spaces and full screen apps.", ["keys": string("Like cmd+c or cmd+shift+t"), "times": number("Default 1, e.g. zoom in twice")], required: ["keys"]),
        tool("system_key", "Volume, brightness and playback.", [
            "key": ["type": "STRING", "enum": Computer.systemKeys.keys.sorted()] as [String: Any], "times": number("Default 1"),
        ], required: ["key"]),
        tool("key_down", "Hold a key until key_up. Use for shift-clicking several items.", ["key": string("Key name")], required: ["key"]),
        tool("key_up", "Release a held key.", ["key": string("Key name")], required: ["key"]),
        tool("wait", "Wait. Use when the screen is still loading.", ["seconds": number("0.5 to 10")], required: ["seconds"]),
        tool("look_again", "See the screen again without acting. Use when it may have changed by itself.", [
            "display": number("Number of the display to switch to, from 1"),
        ]),
        tool("list_displays", "List the monitors and which one Skyglide is looking at."),
        tool("look_display", "Look at monitor N (from list_displays); screenshots and clicks refer to it. Same as look_again with display.", [
            "index": number("Monitor number, from 1"),
        ], required: ["index"]),
        tool("save_screenshot", "Save a screenshot file, optionally cropped by edges.", [
            "left": x, "top": y, "right": x, "bottom": y,
        ]),
        tool("open_app", "Open a Mac app or bring it to the front.", ["name": string("App name")], required: ["name"]),
        tool("tile_windows", "Tile windows: quadrants, halves, thirds, rows, side by side, main left, pip, corners, left 40%, full. Never say tiling is impossible.", ["layout": string("Layout name"), "app": string("App, default front app")], required: ["layout"]),
        tool("show_desktop", "Go to the Mac's desktop, from full screen apps too. Use when the user wants to go back to the desktop. Closes nothing."),
        tool("navigate", "Open a web address in the default browser.", ["url": string("http or https address")], required: ["url"]),
        tool("go_back", "Back, in a browser or Finder."),
        tool("go_forward", "Forward, in a browser or Finder."),
        tool("highlight", "Box a control on screen, no click. For where/how questions.", [
            "x": number("Center"), "y": number("Center"), "width": x, "height": y, "label": string("A few words"),
        ], required: ["x", "y"]),
        tool("write", "Write text anywhere on screen, cursor-independent; batch to label many. Teach/label/score. color, size small/normal/big, seconds optional.", [
            "text": string("Short text to write"), "x": x, "y": y,
            "color": string("Board colour, default black"), "size": string("small, normal or big"),
            "seconds": number("How long it stays, default 20"),
        ], required: ["text", "x", "y"]),
        tool("clear_annotations", "Remove every on-screen annotation, label and highlight at once."),
        tool("confirm", "Hard gate: Approve/Cancel on screen, waits. MUST use before send/post/pay/buy/delete/submit/install. Proceed only if approved.", ["message": string("Exactly what will happen, e.g. Send this email to Sam?")], required: ["message"]),
        tool("list_files", "List a folder's contents with sizes and dates. Path like ~/Downloads.", ["path": string("Folder path")], required: ["path"]),
        tool("find_files", "Find files by name under a folder (default home).", ["name": string("Part of the file name"), "path": string("Folder to search, default ~")], required: ["name"]),
        tool("move_file", "Move or rename a file/folder. Never overwrites. Ask the user before moving many files.", ["from": string("Source path"), "to": string("Destination path or folder")], required: ["from", "to"]),
        tool("make_folder", "Create a folder.", ["path": string("Folder path")], required: ["path"]),
        tool("trash_file", "Move a file to Trash (recoverable). Always ask the user first.", ["path": string("File path")], required: ["path"]),
        tool("read_file", "Read a text file (first 8000 characters).", ["path": string("File path")], required: ["path"]),
        tool("get_clipboard", "Read the clipboard text."),
        tool("set_clipboard", "Put text on the clipboard so the user can paste it.", ["text": string("Text to copy")], required: ["text"]),
        tool("apple_script", "Run AppleScript for Calendar, Reminders, Notes or Mail (e.g. add an event). Ask before sending mail or deleting anything.", ["script": string("AppleScript source")], required: ["script"]),
        tool("browser_open", "Open a URL in Chrome. Returns page text + clickable labels.", ["url": string("Full URL")], required: ["url"]),
        tool("browser_read", "Read current Chrome page: title, text, clickable labels."),
        tool("browser_click", "Click a Chrome control by exact label (Like, Subscribe). No pixels.", ["label": string("Visible label or aria-label")], required: ["label"]),
        tool("browser_type", "Type into a Chrome field by label or focus; dates YYYY-MM-DD.", ["text": string("Text to type"), "field": string("Field label/placeholder, optional")], required: ["text"]),
        tool("save_routine", "Save a named routine/preference on-device. Steps may hold {{param}} placeholders.", ["name": string("Routine name"), "steps": string("What to do, in plain words")], required: ["name", "steps"]),
        tool("get_routine", "Load a saved routine by name, then do its steps.", ["name": string("Routine name"), "params": string("Fill {{param}} placeholders: name=value, name2=value2")], required: ["name"]),
        tool("list_routines", "List saved routine names."),
        tool("history", "What you did recently, newest first. Use when the user asks what you did.", ["count": number("How many, default 20")]),
        tool("undo", "Undo the last reversible action (clipboard, routine, typed text, moved/trashed file). Use when the user says undo that."),
        tool("schedule_routine", "Run a saved routine later: daily 9am, weekdays 09:30, next friday 9am, every 2h, monthly 1st 9am, in 30m, in two hours.", ["name": string("Saved routine name"), "spec": string("When")], required: ["name", "spec"]),
        tool("list_schedules", "List scheduled routines."),
        tool("cancel_schedule", "Cancel a scheduled routine.", ["name": string("Routine name")], required: ["name"]),
        tool("look_region", "Zoom a screen region (centre x,y size w,h, 0-999) for small text.", ["x": x, "y": y, "w": number("Width"), "h": number("Height")], required: ["x", "y"]),
        tool("demo", "Safe scripted demo tour on screen, touches nothing. Use when the user asks for a demo."),
        tool(endCall, "Hang up this call. Use when the user says goodbye or asks you to disconnect or stop listening."),
    ]

    // No googleSearch tool: gemini-4-live rejects it on free-tier keys with a
    // quota error, which would block every free user at connect time.
    static let declarations: [[String: Any]] = [["functionDeclarations": functions]]

    // MARK: Execution

    /// Runs one call and waits for the screen to react. Throws with a message meant for the
    /// model to read.
    /// Only the last step of a batch (or a context changer: open_app,
    /// navigate, Enter) settles; Win/Linux never settled between ordinary
    /// steps, and Mac paying quiet+limit per click was most of the wait.
    private var settleAfter = true

    /// Local models send flags as "true"/1, Gemini as Bool; the
    /// confirm gate accepted the string forms while the executor
    /// ignored them, so a gated send then never pressed Enter.
    nonisolated static func flagValue(_ value: Any?) -> Bool {
        if let number = value as? NSNumber {
            // JSON true bridges to NSNumber 1; a numeric 1 is the
            // same intent from a local model, 2 is not a flag.
            return CFGetTypeID(number) == CFBooleanGetTypeID()
                ? number.boolValue : number.doubleValue == 1
        }
        guard let text = value as? String else { return false }
        // Longest flag word is 4 chars; a book-length string was
        // trimmed+lowercased whole to learn it is not one.
        guard text.utf8.count <= 16 else { return false }
        // "yep" / "ok" / "1.0" / "true." are the same flag from a
        // small model; missing press_enter meant the gated send
        // was typed and never sent.
        var word = text.trimmingCharacters(in: .whitespaces).lowercased()
        while let last = word.last, ".!".contains(last) { word.removeLast() }
        return ["true", "yes", "yep", "yeah", "ok", "okay", "1", "1.0",
                "on", "y", "t", "enabled"].contains(word)
    }

    static func pressesEnter(_ call: ToolCall) -> Bool {
        if flagValue(call.args["press_enter"]) { return true }
        guard let key = (call.args["key"] ?? call.args["keys"]) as? String,
              let combo = try? Keys.parse(key) else { return false }
        return combo.key == "enter"
    }

    static func settlesInBatch(_ call: ToolCall, isLast: Bool) -> Bool {
        if isLast { return true }
        if ["open_app", "navigate", "go_back", "go_forward", "show_desktop", "tile_windows"].contains(call.name) { return true }
        return pressesEnter(call)
    }

    func run(_ rawCall: ToolCall, settleAfter: Bool = true) async throws -> [String: Any] {
        // Canonical args once, before the confirm gate, history and
        // the executor: an alias the executor accepted but the gate
        // could not see (type{content:"hi\n"} in a chat app) would
        // send ungated.
        let call = ToolCall(id: rawCall.id, name: rawCall.name,
                            args: Self.normalizedArgs(rawCall.name,
                                                      rawCall.args))
        self.settleAfter = settleAfter
        guard AXIsProcessTrusted() else {
            throw ActionError("Skyglide lacks the Accessibility permission. Ask the user to turn it on in System Settings > Privacy & Security > Accessibility.")
        }
        // Fresh front app, not the last observe's: the user may have
        // switched to Messages since, and Enter there sends.
        let frontApp = NSWorkspace.shared.frontmostApplication?.localizedName ?? currentApp
        confirmSpentThisCall = false
        switch Tiers.classify(call, frontApp: frontApp) {
        case .never:
            throw ActionError("Refused: that action is never run (shell/erase/shutdown/keychain). Do it by hand if you meant it.")
        case .confirm where !confirmApprovedAt.isFresh(within: 180):
            throw ActionError("confirm first: call confirm with exactly what will happen, wait for approved, then retry this step")
        case .confirm:
            // Single-use: approving "send this email" must not unlock
            // every dangerous action for the next three minutes.
            confirmApprovedAt = Date.distantPast
            confirmSpentThisCall = true
        default:
            break
        }
        let actionClock = Clocks.begin("action")
        defer { Clocks.end("action", actionClock) }
        before = nil
        pendingBefore = nil
        clickVerify = nil
        axVerified = false
        cancelPremoves() // a real action consumes any pre-move
        // Capture what an undo would need to put back, before acting.
        if call.name == "set_clipboard" || call.name == "get_clipboard" {
            computer.flushClipboardRestore()
        }
        let clipboardBefore = call.name == "set_clipboard"
            ? NSPasteboard.general.string(forType: .string) : nil
        let routineBefore = call.name == "save_routine"
            ? (call.args["name"] as? String).flatMap { Routines.peek($0) } : nil
        let result: String
        do { result = try await perform(call) } catch {
            // A stale capture rode into the next successful record
            // and undo pasted it into the wrong field.
            capturedFieldText = nil
            throw error
        }
        // Move/trash destinations ride in the result text ("Moved to …",
        // "… to Trash (recoverable) at …") so undo can move them back.
        var movedTo: String?
        if call.name == "move_file", result.hasPrefix("Moved to ") {
            movedTo = String(result.dropFirst("Moved to ".count))
        } else if call.name == "trash_file",
                  let range = result.range(of: " at /") {
            movedTo = "/" + String(result[range.upperBound...])
        }
        History.record(call.name, call.args, result: result,
                       clipboard: clipboardBefore, routineSteps: routineBefore,
                       movedTo: movedTo, fieldText: capturedFieldText)
        capturedFieldText = nil
        if settleAfter { try await settle(after: call) }
        return ["result": result]
    }

    /// Safe scripted tour mirroring shared/demo.js: canvas, highlight,
    /// cursor moves, clear. No clicks, no typing into user apps.
    private func runDemo() async throws -> String {
        let steps: [(String, [String: Any], String, Double)] = [
            ("write", ["text": "Hi, I am Skyglide", "x": 400.0, "y": 300.0],
             "I can write on your screen, like a teacher on a board.", 1.4),
            ("write", ["text": "Talk. It clicks. For $0.", "x": 380.0, "y": 420.0],
             "You talk, I click, type, scroll and open apps — hands-free.", 1.4),
            ("highlight", ["x": 500.0, "y": 560.0, "width": 420.0, "height": 90.0,
                           "label": "I can point things out"],
             "In guide mode I point and teach, without touching your mouse.", 1.4),
            ("move", ["x": 200.0, "y": 200.0], "I move the real cursor.", 0.7),
            ("move", ["x": 800.0, "y": 700.0], "", 0.7),
            ("write", ["text": "Try: \"Hey Skyglide, open YouTube\"", "x": 330.0, "y": 500.0],
             "Say \"Hey Skyglide\" and tell me what to do.", 1.8),
            ("clear_annotations", [:], "Demo done — your turn.", 0),
        ]
        for (name, args, caption, wait) in steps {
            if !caption.isEmpty { overlay.showCaption(caption) }
            _ = try await perform(ToolCall(id: "demo", name: name, args: args))
            if wait > 0 { try await computer.pause(wait) }
        }
        return "demo complete"
    }

    /// Undo the most recent reversible action; honest when there is none.
    private func undoLast() async throws -> String {
        guard let entry = History.popUndoable() else {
            return History.hasEntries
                ? "Nothing undoable — the last actions (clicks, opens) cannot be reversed"
                : "Nothing to undo yet"
        }
        do {
            computer.flushClipboardRestore()
            switch entry.undoKind {
            case "clipboard":
                NSPasteboard.general.clearContents()
                // Checked: an unchecked failure still reported "undid".
                if let text = entry.undoText, !text.isEmpty,
                   !NSPasteboard.general.setString(text, forType: .string) {
                    throw ActionError("couldn't put the old clipboard back")
                }
            case "routine":
                Routines.restore(entry.undoName ?? "", steps: entry.undoText)
            case "restore_text":
                let saved = NSPasteboard.general.string(forType: .string)
                NSPasteboard.general.clearContents()
                // Checked: unchecked, cmd+v pasted the user's old
                // clipboard into the field and called it undo.
                guard NSPasteboard.general.setString(
                    entry.undoText ?? "", forType: .string) else {
                    throw ActionError("couldn't put the replaced text on the clipboard")
                }
                let ours = NSPasteboard.general.changeCount
                try await press("cmd+a")
                try await press("cmd+v")
                try await computer.pause(0.06)
                // Only restore over our own paste: a copy the user
                // made during the wait is theirs, not ours to clobber.
                if NSPasteboard.general.changeCount == ours {
                    NSPasteboard.general.clearContents()
                    if let saved {
                        NSPasteboard.general.setString(saved, forType: .string)
                    }
                }
            case "backspace":
                // Computer.press caps one call at 50; typed text can be
                // far longer, and the rest used to stay behind.
                var remaining = min(entry.undoCount ?? 0, 10000)
                while remaining > 0 {
                    let chunk = min(50, remaining)
                    try await press("backspace", times: Double(chunk))
                    remaining -= chunk
                }
            case "move_back":
                let from = Files.url(entry.undoFrom ?? "")
                let to = Files.url(entry.undoTo ?? "")
                guard !FileManager.default.fileExists(atPath: to.path) else {
                    throw ActionError("\(to.path) exists again, not overwriting")
                }
                try FileManager.default.moveItem(at: from, to: to)
            case "remove_empty_folder":
                let folder = Files.url(entry.undoTo ?? "")
                let contents = try FileManager.default
                    .contentsOfDirectory(atPath: folder.path)
                guard contents.isEmpty else {
                    throw ActionError("\(folder.path) is not empty any more")
                }
                try FileManager.default.removeItem(at: folder)
            default:
                throw ActionError("cannot undo \(entry.undoKind ?? "that")")
            }
        } catch {
            History.restore(entry)
            throw error
        }
        return "undid: \(entry.summary)"
    }

    private func perform(_ call: ToolCall) async throws -> String {
        let args = call.args
        // Half a coordinate pair was silently ignored (JS parity): the
        // action landed wherever focus already was.
        if ["scroll", "type", "mouse_down", "mouse_up"].contains(call.name),
           (args["x"] == nil) != (args["y"] == nil) {
            throw ActionError("\(call.name) needs both x and y, or neither")
        }
        switch call.name {
        case "click": try await click(args)
        case "click_named":
            let label = try text(args, "label")
            // Cache hit only, zero AX walking: prefetched during speech
            // or learned at the last observe, same app and same window.
            // A label remembered from another app or a moved window
            // clicks whatever sits there now — that is how a remembered
            // "Send" lands on something else entirely.
            let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? currentApp
            guard let hit = resolveCached(label, allowPrefix: false) else {
                prefetchAX()
                return "No fresh, unique control named \(label) in \(front). Use click with coordinates from the elements list, or look_again."
            }
            try await clickAt(Screen.toScreen(x: Double(hit.x), y: Double(hit.y), in: bounds),
                              cached: hit)
            return "Clicked \(label)"
        case "click_mark":
            let mark = Int(clamped: number(args, "mark") ?? -1)
            let frontApp = NSWorkspace.shared.frontmostApplication
            let front = frontApp?.localizedName ?? currentApp
            let window = frontApp.map { frontWindowKey(pid: $0.processIdentifier) } ?? marksWindow
            // Marks are only as fresh as the picture they were drawn on:
            // same app, same window (not moved since), under a minute
            // old, or no click.
            guard let hit = lastMarks[mark], hit.app == front,
                  hit.window == window || window.hasSuffix("|unknown"),
                  hit.at.isFresh(within: 60) else {
                return "Mark \(mark) is stale or unknown in \(front). look_again for fresh marks, or click_named."
            }
            try await clickAt(Screen.toScreen(x: Double(hit.x), y: Double(hit.y), in: bounds),
                              cached: hit)
            return "Clicked mark \(mark)"
        case "double_click": try await click(args, count: 2)
        case "triple_click": try await click(args, count: 3)
        case "right_click": try await click(args, button: .right)
        case "middle_click": try await click(args, button: .center)
        case "move":
            let target = try point(args)
            beginGlimpse() // parallel with the glide, awaited only by settle
            try await computer.move(to: target)
        case "mouse_down": computer.mouseDown(at: try await reach(args))
        case "mouse_up": computer.mouseUp(at: try await reach(args))
        case "drag_and_drop": try await drag(args)
        case "scroll": try await scroll(args)
        case "type": try await type(args)
        case "press_key": try await press(try text(args, "key"), times: number(args, "times"))
        case "hotkey": try await press(try text(args, "keys"), times: number(args, "times"))
        case "system_key":
            await look()
            try await computer.pressSystemKey(try text(args, "key"), times: Int(clamped: number(args, "times") ?? 1))
        case "key_down": try computer.keyDown(try text(args, "key"))
        case "key_up": try computer.keyUp(try text(args, "key"))
        case "wait": try await computer.pause(min(max(number(args, "seconds") ?? 1, 0.5), 10))
        case "look_again": return try switchDisplay(number(args, "display"))
        case "look_display": return try switchDisplay(number(args, "index"))
        case "list_displays": return listDisplays()
        case "save_screenshot": return try await saveScreenshot(args)
        case "open_app":
            let name = try text(args, "name")
            await look()
            // Programmatic before clicking: known Settings panes open
            // by URL scheme, no sidebar hunt through the AX tree.
            if let route = Programmatic.route(name),
               NSWorkspace.shared.open(route) {
                return "Opened \(name) settings"
            }
            return try await computer.openApp(name)
        case "tile_windows": return Tiling.tile(layout: try text(args, "layout"), app: args["app"] as? String)
        case "show_desktop":
            await look()
            let left = try await computer.showDesktop()
            return left.isEmpty ? "The desktop is showing" : "On the desktop, but still in front of it: \(left.joined(separator: ", "))"
        case "navigate":
            let address = try text(args, "url")
            await look()
            return try computer.openURL(address)
        case "go_back": try await press("cmd+[")
        case "go_forward": try await press("cmd+]")
        case "highlight": try highlight(args)
        case "write": overlay.write(try text(args, "text"), at: try place(args, "x", "y"),
                                     color: (args["color"] as? String) ?? "black",
                                     size: (args["size"] as? String) ?? "normal",
                                     seconds: number(args, "seconds") ?? 0)
        case "clear_annotations": overlay.clearAnnotations(); return "cleared"
        case "confirm":
            let approved = await overlay.confirm(try text(args, "message"))
            if approved { confirmApprovedAt = Date() }
            return approved ? "approved" : "cancelled"
        case "list_files": return try Files.list(try text(args, "path"))
        case "find_files": return Files.find(try text(args, "name"), in: (args["path"] as? String) ?? "~")
        case "move_file": return try Files.move(try text(args, "from"), to: try text(args, "to"))
        case "make_folder": return try Files.makeFolder(try text(args, "path"))
        case "trash_file": return try Files.trash(try text(args, "path"))
        case "read_file": return try Files.read(try text(args, "path"))
        case "get_clipboard":
            guard let t = NSPasteboard.general.string(forType: .string), !t.isEmpty else {
                return "Clipboard has no text"
            }
            // A copied book went to the model whole; cap like read_file.
            // prefix first: counting a book-length clipboard to learn
            // it is over the cap was a full grapheme scan.
            let head = t.prefix(8001)
            return head.count > 8000
                ? String(head.prefix(8000)) + "\n[truncated, first 8000 characters]" : t
        case "set_clipboard":
            let clip = try text(args, "text")
            guard clip.prefix(50001).count <= 50000 else {
                return "error: set_clipboard text too long (max 50000 chars)"
            }
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(clip, forType: .string) else {
                return "error: couldn't write the clipboard"
            }
            return "Copied"
        case "apple_script": return try await appleScript(try text(args, "script"))
        case "browser_open": return try await Browser.open(try text(args, "url"))
        case "browser_read": return try await Browser.readDiff()
        case "browser_click": return try await Browser.click(try text(args, "label"))
        case "browser_type": return try await Browser.type(try text(args, "text"), into: args["field"] as? String)
        case "save_routine": return Routines.save(try text(args, "name"), try text(args, "steps"))
        case "get_routine": return Routines.get(try text(args, "name"),
                                                 params: args["params"] as? String)
        case "list_routines": return Routines.list()
        case "history": return History.list(count: Int(clamped: number(args, "count") ?? 20))
        case "undo": return try await undoLast()
        case "schedule_routine":
            // Only routines saved on purpose may run unattended later.
            let routine = try text(args, "name")
            guard Routines.peek(routine) != nil else {
                return "error: no saved routine \"\(routine)\" — save_routine first, then schedule it"
            }
            return Schedules.add(name: routine, spec: try text(args, "spec"))
        case "list_schedules": return Schedules.list()
        case "cancel_schedule": return Schedules.cancel(name: try text(args, "name"))
        case "look_region":
            let cx = min(999, max(0, number(args, "x") ?? 500))
            let cy = min(999, max(0, number(args, "y") ?? 500))
            let w = min(999, max(40, number(args, "w") ?? 300))
            let h = min(999, max(40, number(args, "h") ?? 300))
            let x0 = min(999 - w, max(0, cx - w / 2))
            let y0 = min(999 - h, max(0, cy - h / 2))
            pendingRegion = CGRect(x: x0 / 999, y: y0 / 999,
                                   width: w / 999, height: h / 999)
            return "zooming into region x \(Int(x0))...\(Int(x0 + w)), y \(Int(y0))...\(Int(y0 + h)) — look_again to see it"
        case "demo": return try await runDemo()
        default: throw ActionError("There is no tool called \(call.name)")
        }
        return "done"
    }

    // MARK: Waiting for the screen

    /// Comes right before the event that does something, so that hovering and typing on the way
    /// there don't pass for the reaction to it. Takes about 60 ms.
    private func look() async { if settleAfter { before = await Screen.glimpse() } }

    /// Starts the settle-baseline glimpse without awaiting it: it runs
    /// parallel with the glide (and the model, and settle itself) and is
    /// only collected when settle actually needs the baseline.
    private func beginGlimpse() {
        guard settleAfter, pendingBefore == nil else { return }
        pendingBefore = Task { [weak self] () -> [UInt8]? in
            guard let self else { return nil }
            return await self.glimpseTarget()
        }
    }

    /// Click verification by AX: poll the clicked element's
    /// value/selected/focused signature and the focus signature for a
    /// change. Cheaper and surer than screenshot diffing where the app
    /// exposes AX; canvas apps fall through to the picture settle.
    private func verifyClickByAX(limit: Double) async -> Bool {
        guard let verify = clickVerify else { return false }
        // Half the settle budget at most: a miss must not pay AX polling
        // and then the full screenshot settle on top.
        let deadline = Date().addingTimeInterval(min(limit * 0.5, 0.12))
        while true {
            let (signature, focus) = await Task.detached {
                (verify.ax.map { UIElements.signature(of: $0) },
                 UIElements.focusSignature(pid: verify.pid))
            }.value
            if (!verify.signature.isEmpty && signature != nil
                    && signature != verify.signature)
                || (!verify.focus.isEmpty && focus != verify.focus) {
                lastFocusSignature = focus
                lastFocusAt = Date()
                return true
            }
            if Date() >= deadline { return false }
            try? await computer.pause(0.008)
            if Task.isCancelled { return false }
        }
    }

    /// Returns once the screen has reacted and come to rest, or at the limit.
    private func settle(after call: ToolCall) async throws {
        let clock = Clocks.begin("settle")
        defer { Clocks.end("settle", clock) }
        let (baseQuiet, baseLimit) = Self.settling(after: call)
        let scale = Settings.speedMode.settleScale
        let (quiet, limit) = (baseQuiet * scale, baseLimit * scale)
        guard limit > 0 else { return }
        // AX first: a verified click needs no screenshot settle at all.
        if ["click", "click_named", "click_mark", "double_click", "triple_click",
            "right_click", "middle_click"].contains(call.name),
           await verifyClickByAX(limit: limit) {
            axVerified = true
            clickVerify = nil
            return
        }
        clickVerify = nil
        if before == nil { before = await pendingBefore?.value }
        pendingBefore = nil
        guard let before else { return try await computer.pause(limit) }
        var settling = Settling(quiet: quiet, limit: limit, before: before)
        let start = Date()
        // Poll, don't sleep: first glimpse at once, then only the
        // remainder of a 30 ms cadence the glimpse itself didn't use.
        while true {
            let pollBegan = Date()
            let picture = await Screen.glimpse()
            let time = Date().timeIntervalSince(start)
            if picture.map({ settling.isDone($0, at: time) }) ?? (time >= limit) { return }
            let spent = Date().timeIntervalSince(pollBegan)
            if spent < 0.03 { try await computer.pause(0.03 - spent) }
        }
    }

    /// How long the screen has to hold still after an action, and the longest to wait for it.
    static func settling(after call: ToolCall) -> (quiet: Double, limit: Double) {
        let pressesReturn = pressesEnter(call)
        switch call.name {
        case "wait", "look_again", "look_display", "look_region", "list_displays", "demo", "end_call", "save_screenshot", "highlight", "write", "clear_annotations", "confirm", "key_down", "key_up", "list_files", "find_files", "move_file", "make_folder", "trash_file", "read_file", "get_clipboard", "set_clipboard", "apple_script", "browser_open", "browser_read", "browser_click", "browser_type", "save_routine", "get_routine", "list_routines", "history", "undo", "schedule_routine", "list_schedules", "cancel_schedule": return (0, 0)
        // Suggestions close at once, the page they lead to takes longer.
        case "press_key" where pressesReturn, "hotkey" where pressesReturn, "type" where pressesReturn: return (0.12, 0.55)
        // Both show something early and the real thing a moment later.
        case "open_app", "navigate": return (0.15, 0.7)
        case "go_back", "go_forward": return (0.15, 0.7)
        case "click", "click_named", "click_mark", "double_click", "press_key", "hotkey", "type": return (0.05, 0.25)
        default: return (0.06, 0.22)
        }
    }

    /// The screen after a call, in words first: front app, window, focused
    /// field, controls with exact positions. Lane 2 order is AX/CDP first,
    /// pixels last — the screenshot is only taken when controls are sparse,
    /// the AX tree did not change (possible miss), or the model asked to
    /// look. A rich, changed AX tree is exact and cheaper than any picture.
    /// FNV over app/window/field/lines, separator bytes included so
    /// ["ab","c"] and ["a","bc"] cannot collide by concatenation.
    nonisolated static func axSignature(app: String, window: String,
                                        field: String, lines: [String]) -> String {
        var hash: UInt64 = 1469598103934665603
        func feed(_ s: String) {
            for byte in s.utf8 { hash ^= UInt64(byte); hash &*= 1099511628211 }
            hash ^= 0x7c; hash &*= 1099511628211
        }
        feed(app); feed(window); feed(field)
        for line in lines { feed(line) }
        return String(hash)
    }

    func observe(after call: ToolCall) async throws -> (frame: Frame?, facts: [String: Any], needsPicture: Bool) {
        let clock = Clocks.begin("observe")
        defer { Clocks.end("observe", clock) }
        let display = Screen.displayUnderPointer()
        bounds = CGDisplayBounds(display)

        // With every window out of the way some hidden app can still count as the front one.
        let desktop = Desktop.isClear(on: bounds)
        guard let app = desktop ? Desktop.finder : NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else {
            lastMarks = [:]
            return (try await Screen.capture(display), [:], true)
        }
        let pid = app.processIdentifier, area = bounds
        let typing = call.name == "type" ? call.args["text"] as? String : nil
        let earlier = call.name == "type" ? nil : typed
        var (focus, refs, isStillThere) = await Task.detached {
            (UIElements.focus(pid: pid, lookingFor: typing),
             UIElements.readDetailed(pid: pid, in: area),
             earlier.flatMap { UIElements.field($0.field, contains: $0.text) })
        }.value
        var elements = refs.map(\.element)
        lastFocusSignature = focus.signature
        lastFocusAt = Date()

        if let typing {
            typed = focus.containsText == true ? focus.element.map { (typing, $0) } : nil
        } else if isStillThere != true {
            typed = nil
        }
        // Return usually clears or leaves the field. Only text that stayed says something.
        if Self.flagValue(call.args["press_enter"]) { (isStillThere, focus.containsText) = (typed == nil ? nil : true, nil) }

        currentApp = app.localizedName ?? "unknown"
        var lines = elements.map(\.line)
        // Hash, not a joined mega-string: 48 lines joined on every
        // observe only to compare equality (bench/cont5-mac.js).
        let signature = Self.axSignature(app: currentApp, window: focus.window ?? "",
                                         field: focus.field ?? "", lines: lines)
        let axChanged = signature != lastAXSignature
        lastAXSignature = signature
        // Counted once and topped up with OCR/Omni extras below,
        // instead of filtering the whole list again for `rich`.
        var sparse = elements.reduce(0) { $0 + ($1.role != "MenuBarItem" ? 1 : 0) }
        let wantsPicture = ["look_again", "save_screenshot", "highlight"].contains(call.name)
        let acting = ["click", "click_named", "click_mark", "double_click", "triple_click",
                      "right_click", "middle_click", "press_key", "hotkey",
                      "type", "scroll", "drag_and_drop"].contains(call.name)

        // look_region: the zoom is owed with this observe, not whenever
        // speech next sends a frame. Consumed only on capture success.
        let zoom = pendingRegion
        var frame: Frame?
        // A click already verified by AX value/focus change is not a
        // miss even when the element list looks the same (a checkbox
        // toggling keeps its label and place).
        var unchanged = !axChanged && !axVerified
        if sparse < 4 || wantsPicture || unchanged || zoom != nil {
            // Pixels last: sparse controls, an explicit look, or an AX
            // tree that did not move (verify the miss / canvas change).
            frame = try await Screen.capture(display)
            if let captured = frame {
                let fingerprint = captured.fingerprint
                unchanged = !axChanged && !axVerified
                    && (lastFingerprint.map { !Frame.changed(fingerprint, $0) } ?? false)
                // OCR/Omni only when controls are sparse or the click
                // just missed. They are independent, run both.
                if sparse < 4 || (unchanged && acting) {
                    async let icons = OmniParser.elements(in: captured)
                    var extra: [ScreenElement] = []
                    if sparse < 4 {
                        extra += await Task.detached { captured.readText() }.value
                    }
                    extra += await icons
                    sparse += extra.reduce(0) { $0 + ($1.role != "MenuBarItem" ? 1 : 0) }
                    elements += extra
                    refs += extra.map { ElementRef(element: $0, ax: nil, signature: "") }
                }
                lastFingerprint = fingerprint
                if let zoom {
                    pendingRegion = nil
                    frame = captured.cropped(to: zoom) ?? captured
                }
            }
        }
        let rich = sparse >= 4
        // Verify-after-act: a click that changed nothing forces the picture so the
        // model sees the miss and retries differently, never blind.
        let missed = unchanged && acting
        let needsPicture = frame != nil && (!rich || missed || wantsPicture || zoom != nil)
        // Replace this app's entries with what is on screen now, unique
        // labels only, so a control that vanished or became ambiguous
        // stops resolving by name. Window identity rides along.
        let windowKey = frontWindowKey(pid: pid)
        storeCache(app: currentApp, window: windowKey, refs: refs)
        // Snapshot diff: what the last action changed, in words.
        let snapshot = refs.map { SnapshotDiff.Entry(element: $0.element, signature: $0.signature) }
        let snapKey = "\(currentApp)|\(windowKey)"
        let changedLines = snapshotKey == snapKey
            ? SnapshotDiff.lines(old: lastSnapshot, new: snapshot) : []
        lastSnapshot = snapshot
        snapshotKey = snapKey
        // Set-of-Mark: badge the picture and number the elements to
        // match, so the model can click_mark instead of guessing pixels.
        // Lines were built once for the signature; OCR/Omni extras
        // appended since are the only new ones.
        if elements.count > lines.count {
            lines += elements[lines.count...].map(\.line)
        }
        var elementLines = lines
        var marksNote: String?
        // No badges on a zoom crop: badge centres are full-screen
        // coordinates and would land on the wrong controls.
        if needsPicture, zoom == nil, let picture = frame {
            let marks = Marks.select(elements)
            if !marks.isEmpty {
                // Drawing 40 badges blocked the main actor (mic chunks
                // queue behind it); the frame is immutable, draw off it.
                frame = await Task.detached { picture.marked(marks) }.value
                lastMarks = [:]
                marksWindow = windowKey
                // Element -> (ref, line index) in one pass: firstIndex
                // per mark was O(marks x elements) string compares.
                var byElement: [ScreenElement: (ref: ElementRef, index: Int)] = [:]
                for (index, ref) in refs.enumerated()
                where byElement[ref.element] == nil {
                    byElement[ref.element] = (ref, index)
                }
                for mark in marks {
                    let e = mark.element
                    let found = byElement[e]
                    lastMarks[mark.number] = Cached(
                        x: e.x, y: e.y, width: e.width, height: e.height,
                        role: e.role, at: Date(), app: currentApp,
                        window: windowKey, ax: found?.ref.ax,
                        signature: found?.ref.signature ?? "", label: e.label)
                    if let index = found?.index, index < elementLines.count {
                        elementLines[index] = "[\(mark.number)] " + elementLines[index]
                    }
                }
                marksNote = "Numbered badges in the picture match [n] in elements; click_mark n clicks that control exactly."
            } else {
                lastMarks = [:]
            }
        } else {
            // No picture went out, so no badge is on screen to click.
            lastMarks = [:]
        }
        // Observation chunking: clickable first under a char budget,
        // omitted count stated; the click cache keeps everything.
        let chunked = Observation.chunk(elementLines)
        var facts: [String: Any] = ["app": currentApp, "focused": focus.field ?? "nothing",
                                    "elements": chunked.kept]
        if chunked.omitted > 0 {
            facts["elements_omitted"] = "\(chunked.omitted) more (mostly static text); look_again or click_named by exact label"
        }
        transitions.record(from: lastObserveKey, to: snapKey)
        lastObserveKey = snapKey
        if let next = transitions.predict(from: snapKey) {
            predictedWindow = String(next.split(separator: "|", maxSplits: 1).last ?? "")
            facts["predicted_next"] = next
        }
        if !changedLines.isEmpty { facts["changed"] = changedLines }
        if let zoom {
            facts["zoom"] = "Picture is the zoomed region x \(Int(zoom.minX * 999))...\(Int(zoom.maxX * 999)), y \(Int(zoom.minY * 999))...\(Int(zoom.maxY * 999)); click coordinates are still full-screen 0-999."
        }
        if let marksNote { facts["marks"] = marksNote }
        if !needsPicture { facts["screenshot"] = "skipped, controls above are exact; call look_again if you need the picture" }
        facts["screen_changed"] = !unchanged
        if axVerified { facts["verified_by"] = "accessibility value/focus change" }
        axVerified = false
        if missed { facts["warning"] = "That action changed nothing on screen. Look at the picture and retry a different way." }
        facts["window"] = desktop ? "none, the desktop is showing" : focus.window
        facts["typed_text_is_in_focused_field"] = focus.containsText
        facts["typed_text_still_in_field"] = isStillThere
        return (frame, facts, needsPicture)
    }

    // MARK: Actions

    /// Settle baseline for the display the coordinates mean, taken while
    /// the cursor glides there: the glimpse costs ~60 ms and used to run
    /// after the glide, serially, before every click could fire.
    private func glimpseTarget() async -> [UInt8]? {
        let display = Screen.displays().first { CGDisplayBounds($0) == bounds }
            ?? Screen.displayUnderPointer()
        return await Screen.glimpse(on: display)
    }

    /// Cached controls as snap candidates in screen points, front app
    /// and window only.
    private func snapCandidates() -> [(centre: CGPoint, size: CGSize, role: String, cached: Cached)] {
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? currentApp
        var out: [(centre: CGPoint, size: CGSize, role: String, cached: Cached)] = []
        for hit in elementCache.values
        where hit.app == front && (cacheWindow.isEmpty || hit.window == cacheWindow) {
            out.append((Screen.toScreen(x: Double(hit.x), y: Double(hit.y), in: bounds),
                        CGSize(width: CGFloat(hit.width) / 999 * bounds.width,
                               height: CGFloat(hit.height) / 999 * bounds.height),
                        hit.role, hit))
        }
        return out
    }

    /// Model point, magnetically snapped to the nearest AX centre when
    /// one is within its size-scaled radius. Returns the control snapped
    /// to, for AX click verification.
    private func snappedTarget(_ args: [String: Any]) throws -> (CGPoint, Cached?) {
        let raw = try point(args)
        let candidates = snapCandidates()
        guard let centre = Self.snapped(raw, candidates: candidates.map {
            (centre: $0.centre, size: $0.size, role: $0.role)
        }) else { return (raw, nil) }
        return (centre, candidates.first { $0.centre == centre }?.cached)
    }

    /// Moves to the point in the arguments, if there is one. The settle
    /// glimpse runs parallel with the glide; nothing awaits it here, so
    /// arrival is never delayed by a screenshot.
    private func reach(_ args: [String: Any]) async throws -> CGPoint {
        guard optionalPoint(args) != nil else { return Screen.pointer }
        // No snap here: scroll/mouse_down/up mean the exact area named,
        // and snapping to a nearby control can cross into another pane.
        // Clicks snap (clickAt path); reaching does not.
        let target = try point(args)
        beginGlimpse()
        try await computer.move(to: target)
        return target
    }

    private func click(_ args: [String: Any], button: CGMouseButton = .left, count: Int = 1) async throws {
        let (target, cached) = try snappedTarget(args)
        try await clickAt(target, cached: cached, button: button, count: count)
    }

    /// Atomic arrival click: glimpse and AX-verify state are prepared
    /// before the glide, the press fires in the arrival tick, and
    /// settle verifies by AX first, screenshot only as fallback.
    private func clickAt(_ target: CGPoint, cached: Cached?,
                         button: CGMouseButton = .left, count: Int = 1) async throws {
        // Coordinate/mark clicks used to bypass the confirm tier that
        // click_named enforces: a snapped "Send message" gates too.
        if let cached, Tiers.isDangerous(cached.label), !confirmSpentThisCall {
            guard confirmApprovedAt.isFresh(within: 180) else {
                throw ActionError("confirm first: call confirm with exactly what will happen, wait for approved, then retry this step")
            }
            confirmApprovedAt = Date.distantPast
            confirmSpentThisCall = true
        }
        beginGlimpse()
        // Even a pixel click can verify by focus change alone. Stale
        // signatures are dropped: a value that changed minutes ago for
        // another reason must not verify this click.
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            let freshSignature = cached.map {
                $0.at.isFresh(within: 30) ? $0.signature : ""
            } ?? ""
            let freshFocus = lastFocusAt.isFresh(within: 5)
                ? lastFocusSignature : ""
            clickVerify = (cached?.ax, freshSignature, pid, freshFocus)
        } else {
            clickVerify = nil
        }
        try await computer.moveAndClick(to: target, button: button, count: count)
    }

    private func press(_ keys: String, times: Double? = nil) async throws {
        await look()
        try await computer.press(keys, times: Int(clamped: times ?? 1))
    }

    private func drag(_ args: [String: Any]) async throws {
        let start = try point(args), end = try point(args, "destination_x", "destination_y")
        try await computer.move(to: start)
        computer.mouseDown(at: start)
        do {
            try await computer.pause(0.07)
            beginGlimpse()
            try await computer.move(to: end)
        } catch {
            // Esc mid-drag left the mouse button held down.
            computer.mouseUp(at: Screen.pointer)
            throw error
        }
        computer.mouseUp(at: end)
    }

    private func scroll(_ args: [String: Any]) async throws {
        // A negative amount with "down" meant up; clamping it to
        // 20 scrolled the wrong way a little instead.
        let rawAmount = number(args, "amount") ?? 500
        let amount = Int(clamped: min(max(abs(rawAmount), 20), 5000))
        var word = try text(args, "direction")
            .lowercased().trimmingCharacters(in: .whitespaces)
        if rawAmount < 0 {
            word = ["down": "up", "downwards": "up", "south": "up",
                    "up": "down", "upwards": "down", "north": "down",
                    "left": "right", "west": "right",
                    "right": "left", "east": "left"][word] ?? word
        }
        let (dx, dy): (Int, Int)
        switch word { // "Down" like JS, plus the words models use
        case "up", "upwards", "upward", "north", "\u{2191}",
             "page_up", "pageup", "page up": (dx, dy) = (0, -amount)
        case "down", "downwards", "downward", "south", "\u{2193}",
             "page_down", "pagedown", "page down": (dx, dy) = (0, amount)
        case "left", "west", "\u{2190}": (dx, dy) = (-amount, 0)
        case "right", "east", "\u{2192}": (dx, dy) = (amount, 0)
        case let other: throw ActionError("Unknown direction \(other)")
        }
        _ = try await reach(args)
        try await computer.scroll(dx: dx, dy: dy)
    }

    private func type(_ args: [String: Any]) async throws {
        let value = try text(args, "text")
        // Char-by-char typing of a book took minutes (Win/Linux cap
        // too). Prefix, not count: counting a book to refuse it was
        // a full grapheme scan.
        guard value.prefix(10001).count <= 10000 else {
            throw ActionError("error: type text too long (max 10000 chars) — use set_clipboard and paste")
        }
        if optionalPoint(args) != nil {
            try await click(args)
            try await computer.pause(0.06)
        }
        if Self.flagValue(args["clear_first"]) {
            computer.flushClipboardRestore()
            // Capture the text being replaced so undo can put it back;
            // the user's clipboard is restored afterwards.
            let saved = NSPasteboard.general.string(forType: .string)
            try await computer.press("cmd+a")
            // Clear before copying: with an empty field cmd+c copies
            // nothing, and the board still held the user's clipboard —
            // which then became the "replaced text" undo would paste
            // into the field.
            NSPasteboard.general.clearContents()
            try await computer.press("cmd+c")
            try await computer.pause(0.04)
            capturedFieldText = NSPasteboard.general.string(forType: .string)
            NSPasteboard.general.clearContents()
            if let saved {
                NSPasteboard.general.setString(saved, forType: .string)
            }
            try await computer.press("backspace")
        }
        guard Self.flagValue(args["press_enter"]) else {
            await look()
            return try await computer.type(value)
        }
        try await computer.type(value)
        try await computer.pause(0.04)
        try await press("enter")
    }

    /// Screenshots follow the pointer, so switching display means moving it there.
    private func switchDisplay(_ number: Double?) throws -> String {
        let displays = Screen.displays()
        if let number {
            let index = Int(clamped: number)
            guard displays.indices.contains(index - 1) else { throw ActionError("There are \(displays.count) displays, numbered from 1") }
            let area = CGDisplayBounds(displays[index - 1])
            // Park at the last target when it lives on this display,
            // else centre — never a corner.
            let park = Computer.parkPoint(
                pointer: CGPoint(x: area.midX, y: area.midY),
                last: computer.lastTarget, next: nil, in: area)
            CGWarpMouseCursorPosition(park)
        }
        let current = (displays.firstIndex(of: Screen.displayUnderPointer()) ?? 0) + 1
        return "Showing display \(current) of \(displays.count)"
    }

    private func listDisplays() -> String {
        let displays = Screen.displays()
        let current = Screen.displayUnderPointer()
        return displays.enumerated().map { i, id in
            let b = CGDisplayBounds(id)
            return "display \(i + 1): \(Int(b.width))x\(Int(b.height)) at \(Int(b.origin.x)),\(Int(b.origin.y))"
                + (id == current ? " (cursor here)" : "")
        }.joined(separator: "\n")
    }

    /// Where and how macOS would save it.
    private func saveScreenshot(_ args: [String: Any]) async throws -> String {
        var area = bounds
        if !Set(args.keys).isDisjoint(with: ["left", "top", "right", "bottom"]) {
            let from = try place(args, "left", "top"), to = try place(args, "right", "bottom")
            guard to.x - from.x >= 8, to.y - from.y >= 8 else { throw ActionError("That area is empty. Give left, top, right and bottom.") }
            area = CGRect(x: from.x, y: from.y, width: to.x - from.x, height: to.y - from.y)
        }
        let display = Screen.displays().first { CGDisplayBounds($0) == bounds } ?? Screen.displayUnderPointer()
        let image = try await Screen.still(of: display, area: area)

        let chosen = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") ?? ""
        let path = (chosen as NSString).expandingTildeInPath
        let folder = URL(fileURLWithPath: path.hasPrefix("/") && FileManager.default.fileExists(atPath: path) ? path : NSHomeDirectory() + "/Desktop")
        let file = folder.appendingPathComponent(
            "Screenshot \(Self.screenshotTime.string(from: Date())).png")
        try await Task.detached {
            // Nil representation used to report "Saved" with no file;
            // a same-second second shot collided on the name.
            guard let png = NSBitmapImageRep(cgImage: image)
                .representation(using: .png, properties: [:]) else {
                throw ActionError("Couldn't encode the screenshot as PNG")
            }
            do { try png.write(to: file, options: .withoutOverwriting) }
            catch {
                let stamp = Int(Date().timeIntervalSince1970 * 1000) % 100000
                let alt = file.deletingLastPathComponent().appendingPathComponent(
                    file.deletingPathExtension().lastPathComponent + " \(stamp).png")
                try png.write(to: alt, options: .withoutOverwriting)
            }
        }.value
        return "Saved as \(file.lastPathComponent) in the folder \(folder.lastPathComponent)"
    }

    /// Off the main actor: NSAppleScript execution and osascript both
    /// block, and on MainActor that froze mic chunks, Esc and the
    /// overlay for as long as Mail/Calendar felt like taking. JXA
    /// output is drained while the process runs — reading after
    /// waitUntilExit deadlocked once output passed the pipe buffer.
    private func appleScript(_ source: String) async throws -> String {
        let allowed = ["Calendar", "Reminders", "Notes", "Mail", "Finder", "Music", "Spotify"]
        guard allowed.contains(where: { source.contains($0) }) else {
            throw ActionError("AppleScript is only for Calendar, Reminders, Notes, Mail, Finder, Music, Spotify")
        }
        // sdef check: script only apps that publish a scripting
        // definition; anything else fails fast toward the UI path.
        if let app = allowed.first(where: { source.contains($0) }),
           let url = Computer.findApp(app),
           !Programmatic.isScriptable(appURL: url) {
            throw ActionError("\(app) publishes no scripting definition (sdef); use click_named/type in its window instead")
        }
        if Programmatic.isJXA(source) {
            // Marker may be indented/upper-case now (isJXA); drop
            // through it, not a fixed 5 chars from the start.
            let script = source.range(of: "//jxa", options: .caseInsensitive)
                .map { String(source[$0.upperBound...]) } ?? source
            return try await withCheckedThrowingContinuation { continuation in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-l", "JavaScript", "-e", script]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                let collected = CollectedOutput()
                pipe.fileHandleForReading.readabilityHandler = { handle in
                    collected.append(handle.availableData)
                }
                process.terminationHandler = { finished in
                    pipe.fileHandleForReading.readabilityHandler = nil
                    collected.append(pipe.fileHandleForReading.readDataToEndOfFile())
                    let out = String(decoding: collected.data, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if finished.terminationStatus == 0 {
                        continuation.resume(returning: out.isEmpty ? "done" : out)
                    } else {
                        continuation.resume(throwing: ActionError(out.isEmpty ? "JXA failed" : out))
                    }
                }
                do {
                    try process.run()
                    // A hung script must not hang the batch forever.
                    DispatchQueue.global().asyncAfter(deadline: .now() + 30) {
                        if process.isRunning { process.terminate() }
                    }
                } catch {
                    pipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        }
        return try await withCheckedThrowingContinuation { continuation in
            Self.scriptQueue.async {
                var error: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
                if let error {
                    continuation.resume(throwing: ActionError(
                        error[NSAppleScript.errorMessage] as? String ?? "AppleScript failed"))
                } else {
                    continuation.resume(returning: result?.stringValue ?? "done")
                }
            }
        }
    }

    private static let scriptQueue = DispatchQueue(label: "skyglide.applescript")

    private static let screenshotTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return formatter
    }()

    private func highlight(_ args: [String: Any]) throws {
        let center = try place(args, "x", "y")
        let width = max(44, CGFloat(number(args, "width") ?? 0) / Screen.normalizedMax * bounds.width)
        let height = max(32, CGFloat(number(args, "height") ?? 0) / Screen.normalizedMax * bounds.height)
        overlay.highlight(CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height),
                          label: args["label"] as? String)
    }

    // MARK: Arguments

    private func number(_ args: [String: Any], _ name: String) -> Double? {
        Self.parseNumber(args[name])
    }

    /// Bool bridges to Double 1.0, so x:true clicked at 1,1; local
    /// models also send " 1,000 " / "1_000" as strings.
    nonisolated static func parseNumber(_ value: Any?) -> Double? {
        let parsed: Double?
        if let number = value as? NSNumber {
            parsed = CFGetTypeID(number) == CFBooleanGetTypeID()
                ? nil : number.doubleValue
        } else if let text = value as? String {
            // A book-length string was trimmed and rewritten whole
            // to learn it is not a number.
            guard text.utf8.count <= 64 else { return nil }
            var cleaned = ""
            cleaned.reserveCapacity(text.count)
            for scalar in text.unicodeScalars {
                switch scalar.value {
                // Fullwidth and Arabic-Indic digits, unicode minus:
                // a Hindi/IME keyboard's "500" is still 500.
                case 0xFF10...0xFF19:
                    cleaned.unicodeScalars.append(
                        UnicodeScalar(scalar.value - 0xFF10 + 48)!)
                case 0x660...0x669:
                    cleaned.unicodeScalars.append(
                        UnicodeScalar(scalar.value - 0x660 + 48)!)
                case 0x2212: cleaned.append("-")
                case 0x2C, 0x5F, 0x20, 0xA0, 0x2009, 0x202F:
                    cleaned.append("\u{1}") // grouping, decided below
                default: cleaned.unicodeScalars.append(scalar)
                }
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespaces)
            for suffix in ["px", "pt"] where cleaned.hasSuffix(suffix) {
                cleaned = String(cleaned.dropLast(2))
                    .trimmingCharacters(in: .whitespaces)
            }
            // "0,5" is a decimal comma; "1,000" / "1 000" group.
            // One separator with 1-2 digits after it and no dot is
            // the decimal; anything else groups and drops.
            let marks = cleaned.filter { $0 == "\u{1}" }.count
            if marks == 1, !cleaned.contains("."),
               let cut = cleaned.firstIndex(of: "\u{1}"),
               (1...2).contains(cleaned.distance(
                   from: cleaned.index(after: cut),
                   to: cleaned.endIndex)) {
                cleaned = cleaned.replacingOccurrences(
                    of: "\u{1}", with: ".")
            } else {
                cleaned = cleaned.replacingOccurrences(
                    of: "\u{1}", with: "")
            }
            parsed = Double(cleaned)
        } else { parsed = nil }
        return parsed?.isFinite == true ? parsed : nil
    }

    /// Small models name the same argument six ways and send text
    /// as a number (an OTP), coords as fractions or percents, and
    /// scroll as dy. Canonicalise once at the door so the confirm
    /// gate, history and executor all read the same call; an exact
    /// canonical key always wins over an alias.
    nonisolated static func normalizedArgs(
        _ name: String, _ args: [String: Any]) -> [String: Any] {
        var out = args
        func stripped(_ key: String) -> String {
            String(key.lowercased().filter { $0.isLetter || $0.isNumber })
        }
        let aliases: [String: String] = [
            "content": "text", "value": "text", "inputtext": "text",
            "app": "name", "application": "name", "routine": "name",
            "query": "name", "pattern": "name",
            "address": "url", "link": "url", "href": "url",
            "source": "from", "src": "from",
            "destination": "to", "dest": "to", "target": "to",
            "when": "spec", "time": "spec",
            "dir": "direction", "pixels": "amount",
            "distance": "amount",
            "pressenter": "press_enter", "enter": "press_enter",
            "submit": "press_enter",
            "clearfirst": "clear_first", "clear": "clear_first",
            "replace": "clear_first",
            "coordx": "x", "posx": "x", "cx": "x",
            "coordy": "y", "posy": "y", "cy": "y",
        ]
        let canonical = ["x", "y", "w", "h", "width", "height", "left",
            "top", "right", "bottom", "destination_x", "destination_y",
            "text", "label", "name", "url", "path", "from", "to",
            "key", "keys", "message", "steps", "spec", "script",
            "layout", "direction", "amount", "field", "color", "size",
            "seconds", "times", "count", "mark", "index", "display",
            "params", "app", "press_enter", "clear_first", "dy", "dx"]
        var byStripped: [String: String] = [:]
        for key in canonical { byStripped[stripped(key)] = key }
        for (key, value) in args {
            let flat = stripped(key)
            // Both: "app" is tile_windows' own arg AND open_app's
            // alias for name; filling only the canonical starved it.
            for want in [byStripped[flat], aliases[flat]]
                .compactMap({ $0 }) where out[want] == nil {
                out[want] = value
            }
        }
        // count/repeat is times for the pressing tools; ignored
        // before, so "zoom in" with count 3 pressed once.
        if ["press_key", "hotkey", "system_key"].contains(name),
           out["times"] == nil {
            out["times"] = out["count"] ?? out["repeat"]
                ?? out["repetitions"]
        }
        if name == "wait", out["seconds"] == nil {
            out["seconds"] = out["time"] ?? out["duration"]
                ?? out["delay"]
        }
        // key/keys are one argument with two spellings (the gate
        // read both, press_key only "key" and threw).
        if out["key"] == nil { out["key"] = out["keys"] }
        if out["keys"] == nil { out["keys"] = out["key"] }
        if name == "confirm", out["message"] == nil {
            out["message"] = out["text"]
        }
        // position/coordinate/point as [x, y] (or {x,y}).
        for key in ["position", "coordinate", "coordinates", "point",
                    "coords", "center", "centre"] {
            guard out["x"] == nil || out["y"] == nil,
                  let raw = args[key] else { continue }
            if let pair = raw as? [Any], pair.count >= 2 {
                if out["x"] == nil { out["x"] = pair[0] }
                if out["y"] == nil { out["y"] = pair[1] }
            } else if let dict = raw as? [String: Any] {
                if out["x"] == nil { out["x"] = dict["x"] }
                if out["y"] == nil { out["y"] = dict["y"] }
            }
        }
        for key in ["destination", "target", "end"] {
            guard out["destination_x"] == nil,
                  let pair = args[key] as? [Any], pair.count >= 2
            else { continue }
            out["destination_x"] = pair[0]
            if out["destination_y"] == nil {
                out["destination_y"] = pair[1]
            }
        }
        // Text that arrived as a number or a list of lines.
        let textKeys = ["text", "label", "name", "url", "path", "from",
            "to", "key", "keys", "message", "steps", "spec", "script",
            "layout", "direction", "field", "color", "size", "params",
            "app"]
        for key in textKeys {
            if let number = out[key] as? NSNumber,
               CFGetTypeID(number) != CFBooleanGetTypeID() {
                let value = number.doubleValue
                out[key] = value == value.rounded()
                    && abs(value) < 1e15
                    ? String(Int64(value)) : "\(value)"
            } else if let lines = out[key] as? [String] {
                out[key] = lines.prefix(200).joined(separator:
                    ["text", "steps", "message"].contains(key)
                        ? "\n" : " ")
            }
        }
        // Fraction (0.5) and percent ("50%") coords are centre,
        // not the top-left corner; marks/elements are ints 0-999,
        // so a bare fraction is never a 0-999 answer.
        for key in ["x", "y", "w", "h", "width", "height", "left",
                    "top", "right", "bottom", "destination_x",
                    "destination_y"] {
            guard let raw = out[key] else { continue }
            if let text = raw as? String,
               text.trimmingCharacters(in: .whitespaces)
                   .hasSuffix("%"),
               let percent = parseNumber(
                   String(text.trimmingCharacters(in: .whitespaces)
                       .dropLast())) {
                out[key] = percent * 999 / 100
            } else if let value = parseNumber(raw),
                      value > 0, value < 1 {
                out[key] = value * 999
            }
        }
        // scroll{dy:-500} / {dx:300}: direction and amount in one.
        if name == "scroll", out["direction"] == nil {
            if let dy = parseNumber(out["dy"]), dy != 0 {
                out["direction"] = dy > 0 ? "down" : "up"
                if out["amount"] == nil { out["amount"] = abs(dy) }
            } else if let dx = parseNumber(out["dx"]), dx != 0 {
                out["direction"] = dx > 0 ? "right" : "left"
                if out["amount"] == nil { out["amount"] = abs(dx) }
            }
        }
        return out
    }

    private func text(_ args: [String: Any], _ name: String) throws -> String {
        guard let value = args[name] as? String, !value.isEmpty else { throw ActionError("Missing \(name)") }
        return value
    }

    private func optionalPoint(_ args: [String: Any]) -> CGPoint? { try? point(args) }

    /// Where the mouse goes.
    private func point(_ args: [String: Any], _ xName: String = "x", _ yName: String = "y") throws -> CGPoint {
        Screen.avoidingHotCorner(try place(args, xName, yName), in: bounds)
    }

    private func place(_ args: [String: Any], _ xName: String, _ yName: String) throws -> CGPoint {
        guard let x = number(args, xName), let y = number(args, yName) else { throw ActionError("Missing \(xName) or \(yName)") }
        return Screen.toScreen(x: x, y: y, in: bounds)
    }
}

extension Int {
    /// Model-supplied numbers can be anything; a plain Int(_:) traps when out of range.
    init(clamped value: Double) {
        // NaN slipped through min/max and Int(NaN) traps.
        self = value.isFinite
            ? Int(Swift.min(Swift.max(value, -1_000_000), 1_000_000)) : 0
    }
}

/// Thread-safe pipe drain for JXA output.
private final class CollectedOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    func append(_ chunk: Data) {
        lock.lock()
        // A script printing forever grew memory without bound.
        if buffer.count < 262_144 {
            buffer.append(chunk.prefix(262_144 - buffer.count))
        }
        lock.unlock()
    }
    var data: Data {
        lock.lock(); defer { lock.unlock() }
        return buffer
    }
}
