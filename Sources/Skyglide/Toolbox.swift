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
    /// Element cache: "app|label" -> normalized center, learned from every observe.
    /// click_named hits known controls instantly, no screenshot guessing. Only labels
    /// that were unique on screen are cached: two "Delete" buttons must never resolve
    /// to whichever one happened to be written last. Entries expire, because windows move.
    private var elementCache: [String: (x: Int, y: Int, at: Date)] = [:]
    /// Region the model asked to zoom into; Agent sends that crop next.
    private var pendingRegion: CGRect?
    /// Field text a clear_first type replaced, for undo capture.
    private var capturedFieldText: String?

    func takePendingRegion() -> CGRect? {
        defer { pendingRegion = nil }
        return pendingRegion
    }
    private var currentApp = ""

    /// Cache key for click_named: "Save…" is "save", an icon-only "✕"
    /// is "close" (shared/perf.js norm parity), spaces collapse.
    nonisolated static func cacheKey(_ label: String) -> String {
        let glyphs = ["✕": "close", "✖": "close", "×": "close",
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
        var key = label.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "\u{FE0F}", with: "")
        // Skin-tone modifiers: 👍🏽 is the 👍 button (JS norm parity).
        key = String(key.unicodeScalars.filter {
            !(0x1F3FB...0x1F3FF).contains($0.value) })
        // Plural fold (JS norm parity): "Tabs" is "tab", "Downloads"
        // is "download"; status verbs stay ("Likes" is a count).
        func fold(_ phrase: String) -> String {
            let keep: Set<String> = ["news", "plus", "yes", "this", "gas",
                "bus", "lens", "atlas", "canvas", "alias", "bias", "chaos",
                "iris", "shoes", "does", "goes", "toes", "series", "species",
                "status", "virus", "focus", "bonus", "campus", "likes",
                "loves", "hates", "follows", "subscribes", "shares", "saves",
                "deletes", "removes", "favorites", "bookmarks", "followers"]
            return phrase.split(separator: " ").map { raw -> String in
                let t = String(raw)
                if t.count <= 3 || keep.contains(t)
                    || t.hasSuffix("ss") || t.hasSuffix("us")
                    || t.hasSuffix("is") { return t }
                if ["sses", "xes", "zes", "ches", "shes"]
                    .contains(where: { t.hasSuffix($0) }) {
                    return String(t.dropLast(2))
                }
                return t.hasSuffix("s") ? String(t.dropLast()) : t
            }.joined(separator: " ")
        }
        if let word = glyphs[key] { return fold(word) }
        // Whole-label synonyms (shared/perf.js SYN parity): the ★ button
        // is "favorite", people say "star"; 🔔 is "notifications".
        let synonyms = ["star": "favorite", "stars": "favorite",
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
        if let word = synonyms[key.lowercased()] { return fold(word) }
        key = key.lowercased()
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        while key.hasSuffix("…") || key.hasSuffix(".") {
            key = String(key.dropLast())
                .trimmingCharacters(in: .whitespaces)
        }
        return fold(key)
    }

    /// Labels safe to click by name alone: exactly one control carries each.
    nonisolated static func cacheable(_ elements: [ScreenElement]) -> [String: (x: Int, y: Int)] {
        var seen: [String: (x: Int, y: Int)] = [:]
        var ambiguous: Set<String> = []
        for element in elements {
            let label = cacheKey(element.label)
            if label.isEmpty { continue }
            if let earlier = seen[label], earlier != (element.x, element.y) { ambiguous.insert(label) }
            seen[label] = (element.x, element.y)
        }
        return seen.filter { !ambiguous.contains($0.key) }
    }


    init(overlay: Overlay) { self.overlay = overlay }

    // MARK: Declarations

    private static func number(_ text: String) -> [String: Any] { ["type": "NUMBER", "description": text] }
    private static func string(_ text: String) -> [String: Any] { ["type": "STRING", "description": text] }
    private static func flag(_ text: String) -> [String: Any] { ["type": "BOOLEAN", "description": text] }
    private static let x: [String: Any] = ["type": "NUMBER"]
    private static let y = x

    private static func tool(_ name: String, _ description: String, _ properties: [String: Any] = [:], required: [String] = []) -> [String: Any] {
        // NON_BLOCKING: the model keeps listening while tools run, so the
        // user can queue the next step mid-task. confirm/end_call stay
        // BLOCKING: nothing proceeds past a hard gate or a goodbye.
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
        tool("click_named", "Click a control by its exact label from the elements list or memory. Faster and exact; prefer over click when you know the label.", ["label": string("Exact control label")], required: ["label"]),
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
        tool("hotkey", "Press a macOS shortcut. ctrl+left and ctrl+right move between Spaces and full screen apps.", ["keys": string("Like cmd+c or cmd+shift+t")], required: ["keys"]),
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
        tool("save_screenshot", "Save a screenshot as a file for the user, cropped to one part of the screen if you give its edges. Use when they ask for a screenshot.", [
            "left": x, "top": y, "right": x, "bottom": y,
        ]),
        tool("open_app", "Open a Mac app or bring it to the front.", ["name": string("App name")], required: ["name"]),
        tool("tile_windows", "Tile windows: quadrants, halves, thirds, rows, side by side, main left, pip, left/right/top/bottom, corners, left_third, left 40%, full. For split screen; never say tiling is impossible.", ["layout": string("Layout name"), "app": string("App, default front app")], required: ["layout"]),
        tool("show_desktop", "Go to the Mac's desktop, from full screen apps too. Use when the user wants to go back to the desktop. Closes nothing."),
        tool("navigate", "Open a web address in the default browser.", ["url": string("http or https address")], required: ["url"]),
        tool("go_back", "Back, in a browser or Finder."),
        tool("go_forward", "Forward, in a browser or Finder."),
        tool("highlight", "Draw a box on screen without clicking. Use when the user asks where something is or how to do it themselves.", [
            "x": number("Center"), "y": number("Center"), "width": x, "height": y, "label": string("A few words"),
        ], required: ["x", "y"]),
        tool("write", "Canvas annotation: write text anywhere on screen, independent of the cursor. Many boards can be on screen at once — batch several write calls to label several things. Use to teach, label, score, explain. Optional color black/red/blue/green/yellow/white, size small/normal/big, seconds to stay.", [
            "text": string("Short text to write"), "x": x, "y": y,
            "color": string("Board colour, default black"), "size": string("small, normal or big"),
            "seconds": number("How long it stays, default 20"),
        ], required: ["text", "x", "y"]),
        tool("clear_annotations", "Remove every on-screen annotation, label and highlight at once."),
        tool("confirm", "Hard review pause: shows Approve/Cancel on screen and waits. MUST use before sending, posting, paying, buying, deleting, submitting or installing. Returns approved or cancelled; only proceed if approved.", ["message": string("Exactly what will happen, e.g. Send this email to Sam?")], required: ["message"]),
        tool("list_files", "List a folder's contents with sizes and dates. Path like ~/Downloads.", ["path": string("Folder path")], required: ["path"]),
        tool("find_files", "Find files by name under a folder (default home).", ["name": string("Part of the file name"), "path": string("Folder to search, default ~")], required: ["name"]),
        tool("move_file", "Move or rename a file/folder. Never overwrites. Ask the user before moving many files.", ["from": string("Source path"), "to": string("Destination path or folder")], required: ["from", "to"]),
        tool("make_folder", "Create a folder.", ["path": string("Folder path")], required: ["path"]),
        tool("trash_file", "Move a file to Trash (recoverable). Always ask the user first.", ["path": string("File path")], required: ["path"]),
        tool("read_file", "Read a text file (first 8000 characters).", ["path": string("File path")], required: ["path"]),
        tool("get_clipboard", "Read the clipboard text."),
        tool("set_clipboard", "Put text on the clipboard so the user can paste it.", ["text": string("Text to copy")], required: ["text"]),
        tool("apple_script", "Run AppleScript for Calendar, Reminders, Notes or Mail (e.g. add an event). Ask before sending mail or deleting anything.", ["script": string("AppleScript source")], required: ["script"]),
        tool("browser_open", "Open a URL in Chrome (exact browser control). Returns page text and clickable labels. Prefer for all web tasks.", ["url": string("Full URL")], required: ["url"]),
        tool("browser_read", "Read current Chrome page: title, text, clickable labels."),
        tool("browser_click", "Click a link/button/checkbox/radio/switch/dropdown option/custom control in Chrome by its exact label (e.g. Like, Subscribe, Remember me). Exact, no pixels.", ["label": string("Visible label or aria-label")], required: ["label"]),
        tool("browser_type", "Type into a Chrome field by label/placeholder, or the focused field; dropdown text is the option name, date fields YYYY-MM-DD.", ["text": string("Text to type"), "field": string("Field label/placeholder, optional")], required: ["text"]),
        tool("save_routine", "Save a named routine/preference on-device (e.g. morning setup = open Mail, Calendar, lofi).", ["name": string("Routine name"), "steps": string("What to do, in plain words")], required: ["name", "steps"]),
        tool("get_routine", "Load a saved routine by name, then do its steps.", ["name": string("Routine name")], required: ["name"]),
        tool("list_routines", "List saved routine names."),
        tool("history", "What you did recently, newest first. Use when the user asks what you did.", ["count": number("How many, default 20")]),
        tool("undo", "Undo the last reversible action (clipboard, routine, typed text, moved/trashed file). Use when the user says undo that."),
        tool("schedule_routine", "Run a saved routine later: daily 9am, weekdays 09:30, mon-fri 9am, next friday 9am, tomorrow morning, every 2h, monthly on the 1st 9am, fortnightly 9am, daily half past nine am, in 30m, in two hours.", ["name": string("Saved routine name"), "spec": string("When")], required: ["name", "spec"]),
        tool("list_schedules", "List scheduled routines."),
        tool("cancel_schedule", "Cancel a scheduled routine.", ["name": string("Routine name")], required: ["name"]),
        tool("look_region", "Zoom into a screen region (centre x, y, size w, h in 0-999) to read small text; the next screenshot is that crop.", ["x": x, "y": y, "w": number("Width"), "h": number("Height")], required: ["x", "y"]),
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
    static func settlesInBatch(_ call: ToolCall, isLast: Bool) -> Bool {
        if isLast { return true }
        if ["open_app", "navigate", "go_back", "go_forward", "show_desktop", "tile_windows"].contains(call.name) { return true }
        let key = (call.args["key"] ?? call.args["keys"]) as? String
        return call.args["press_enter"] as? Bool == true
            || key.flatMap { try? Keys.parse($0).key } == "enter"
    }

    func run(_ call: ToolCall, settleAfter: Bool = true) async throws -> [String: Any] {
        self.settleAfter = settleAfter
        guard AXIsProcessTrusted() else {
            throw ActionError("Skyglide lacks the Accessibility permission. Ask the user to turn it on in System Settings > Privacy & Security > Accessibility.")
        }
        before = nil
        // Capture what an undo would need to put back, before acting.
        let clipboardBefore = call.name == "set_clipboard"
            ? NSPasteboard.general.string(forType: .string) : nil
        let routineBefore = call.name == "save_routine"
            ? (call.args["name"] as? String).flatMap { Routines.peek($0) } : nil
        let result = try await perform(call)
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
            switch entry.undoKind {
            case "clipboard":
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.undoText ?? "", forType: .string)
            case "routine":
                Routines.restore(entry.undoName ?? "", steps: entry.undoText)
            case "restore_text":
                let saved = NSPasteboard.general.string(forType: .string)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.undoText ?? "", forType: .string)
                try await press("cmd+a")
                try await press("cmd+v")
                try await computer.pause(0.06)
                NSPasteboard.general.clearContents()
                if let saved {
                    NSPasteboard.general.setString(saved, forType: .string)
                }
            case "backspace":
                try await press("backspace", times: Double(min(entry.undoCount ?? 0, 10000)))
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
            // Same app only, and fresh: a label remembered from another app, or from
            // before the window moved, clicks whatever sits there now. That is how a
            // remembered "Send" lands on something else entirely.
            let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? currentApp
            guard let hit = elementCache["\(front)|\(Self.cacheKey(label))"],
                  Date().timeIntervalSince(hit.at) < 600 else {
                return "No fresh, unique control named \(label) in \(front). Use click with coordinates from the elements list, or look_again."
            }
            try await click(["x": Double(hit.x), "y": Double(hit.y)])
            return "Clicked \(label)"
        case "double_click": try await click(args, count: 2)
        case "triple_click": try await click(args, count: 3)
        case "right_click": try await click(args, button: .right)
        case "middle_click": try await click(args, button: .center)
        case "move":
            let target = try point(args)
            async let shot = glimpseTarget()
            try await computer.move(to: target)
            before = await shot
        case "mouse_down": computer.mouseDown(at: try await reach(args))
        case "mouse_up": computer.mouseUp(at: try await reach(args))
        case "drag_and_drop": try await drag(args)
        case "scroll": try await scroll(args)
        case "type": try await type(args)
        case "press_key": try await press(try text(args, "key"), times: number(args, "times"))
        case "hotkey": try await press(try text(args, "keys"))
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
        case "confirm": return await overlay.confirm(try text(args, "message")) ? "approved" : "cancelled"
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
            return t.count > 8000
                ? String(t.prefix(8000)) + "\n[truncated, \(t.count) chars total]" : t
        case "set_clipboard":
            guard try text(args, "text").count <= 50000 else {
                return "error: set_clipboard text too long (max 50000 chars)"
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(try text(args, "text"), forType: .string)
            return "Copied"
        case "apple_script": return try appleScript(try text(args, "script"))
        case "browser_open": return try await Browser.open(try text(args, "url"))
        case "browser_read": return try await Browser.read()
        case "browser_click": return try await Browser.click(try text(args, "label"))
        case "browser_type": return try await Browser.type(try text(args, "text"), into: args["field"] as? String)
        case "save_routine": return Routines.save(try text(args, "name"), try text(args, "steps"))
        case "get_routine": return Routines.get(try text(args, "name"))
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

    /// Returns once the screen has reacted and come to rest, or at the limit.
    private func settle(after call: ToolCall) async throws {
        let (baseQuiet, baseLimit) = Self.settling(after: call)
        let scale = Settings.speedMode.settleScale
        let (quiet, limit) = (baseQuiet * scale, baseLimit * scale)
        guard limit > 0 else { return }
        guard let before else { return try await computer.pause(limit) }
        var settling = Settling(quiet: quiet, limit: limit, before: before)
        let start = Date()
        while true {
            try await computer.pause(0.02)
            let picture = await Screen.glimpse()
            let time = Date().timeIntervalSince(start)
            if picture.map({ settling.isDone($0, at: time) }) ?? (time >= limit) { return }
        }
    }

    /// How long the screen has to hold still after an action, and the longest to wait for it.
    static func settling(after call: ToolCall) -> (quiet: Double, limit: Double) {
        let key = (call.args["key"] ?? call.args["keys"]) as? String
        let pressesReturn = call.args["press_enter"] as? Bool == true || key.flatMap { try? Keys.parse($0).key } == "enter"
        switch call.name {
        case "wait", "look_again", "look_display", "look_region", "list_displays", "demo", "end_call", "save_screenshot", "highlight", "write", "clear_annotations", "confirm", "key_down", "key_up", "list_files", "find_files", "move_file", "make_folder", "trash_file", "read_file", "get_clipboard", "set_clipboard", "apple_script", "browser_open", "browser_read", "browser_click", "browser_type", "save_routine", "get_routine", "list_routines", "history", "undo", "schedule_routine", "list_schedules", "cancel_schedule": return (0, 0)
        // Suggestions close at once, the page they lead to takes longer.
        case "press_key" where pressesReturn, "hotkey" where pressesReturn, "type" where pressesReturn: return (0.12, 0.55)
        // Both show something early and the real thing a moment later.
        case "open_app", "navigate": return (0.15, 0.7)
        case "go_back", "go_forward": return (0.15, 0.7)
        case "click", "click_named", "double_click", "press_key", "hotkey", "type": return (0.05, 0.25)
        default: return (0.06, 0.22)
        }
    }

    /// The screen after a call, as a picture and in words: the front app and window, the focused
    /// field, whether typed text landed there, and the controls with their exact positions.
    func observe(after call: ToolCall) async throws -> (frame: Frame, facts: [String: Any], needsPicture: Bool) {
        let display = Screen.displayUnderPointer()
        bounds = CGDisplayBounds(display)
        async let picture = Screen.capture(display)

        // With every window out of the way some hidden app can still count as the front one.
        let desktop = Desktop.isClear(on: bounds)
        guard let app = desktop ? Desktop.finder : NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else {
            return (try await picture, [:], true)
        }
        let pid = app.processIdentifier, area = bounds
        let typing = call.name == "type" ? call.args["text"] as? String : nil
        let earlier = call.name == "type" ? nil : typed
        var (focus, elements, isStillThere) = await Task.detached {
            (UIElements.focus(pid: pid, lookingFor: typing), UIElements.read(pid: pid, in: area),
             earlier.flatMap { UIElements.field($0.field, contains: $0.text) })
        }.value
        let frame = try await picture
        // Rich AX list is exact: OCR/Omni only when controls are sparse
        // or the click just missed. They are independent, run both.
        let sparse = elements.filter { $0.role != "MenuBarItem" }.count
        let unchangedEarly = lastFingerprint.map { !Frame.changed(frame.fingerprint, $0) } ?? false
        let missedEarly = unchangedEarly && ["click", "click_named", "double_click",
            "triple_click", "right_click", "middle_click", "press_key", "hotkey",
            "type", "scroll", "drag_and_drop"].contains(call.name)
        if sparse < 4 || missedEarly {
            async let ocr: [ScreenElement] = sparse < 4 ? await Task.detached { frame.readText() }.value : []
            async let icons = OmniParser.elements(in: frame)
            elements += await ocr
            elements += await icons
        }

        if let typing {
            typed = focus.containsText == true ? focus.element.map { (typing, $0) } : nil
        } else if isStillThere != true {
            typed = nil
        }
        // Return usually clears or leaves the field. Only text that stayed says something.
        if call.args["press_enter"] as? Bool == true { (isStillThere, focus.containsText) = (typed == nil ? nil : true, nil) }

        // Accessibility first: a rich control list is exact and cheap, so the picture
        // (the slow, token-heavy part) is sent only when controls are sparse or asked for.
        let rich = elements.filter { $0.role != "MenuBarItem" }.count >= 4
        // Verify-after-act: a click that changed nothing forces the picture so the
        // model sees the miss and retries differently, never blind.
        let unchanged = lastFingerprint.map { !Frame.changed(frame.fingerprint, $0) } ?? false
        let missed = unchanged && ["click", "click_named", "double_click", "triple_click",
            "right_click", "middle_click", "press_key", "hotkey", "type", "scroll",
            "drag_and_drop"].contains(call.name) // shared/perf.js missedClick parity
        let needsPicture = !rich || missed || ["look_again", "save_screenshot", "highlight"].contains(call.name)
        currentApp = app.localizedName ?? "unknown"
        // Replace this app's entries with what is on screen now, unique labels only,
        // so a control that vanished or became ambiguous stops resolving by name.
        elementCache = elementCache.filter { !$0.key.hasPrefix("\(currentApp)|") }
        for (label, point) in Self.cacheable(elements) {
            elementCache["\(currentApp)|\(label)"] = (point.x, point.y, Date())
        }
        var facts: [String: Any] = ["app": currentApp, "focused": focus.field ?? "nothing",
                                    "elements": elements.map(\.line)]
        if !needsPicture { facts["screenshot"] = "skipped, controls above are exact; call look_again if you need the picture" }
        facts["screen_changed"] = !unchanged
        if missed { facts["warning"] = "That action changed nothing on screen. Look at the picture and retry a different way." }
        lastFingerprint = frame.fingerprint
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

    /// Moves to the point in the arguments, if there is one, and looks at the screen.
    private func reach(_ args: [String: Any]) async throws -> CGPoint {
        // Snap to the nearest known element centre within 30px: model
        // pixel guesses land a few px off, AX centres are exact.
        var target = optionalPoint(args)
        if let point = target {
            let scaleX = 999 / max(bounds.width, 1), scaleY = 999 / max(bounds.height, 1)
            let near = elementCache.values
                .map { (x: Double($0.x), y: Double($0.y)) }
                .filter { abs($0.x - point.x) <= 30 * scaleX && abs($0.y - point.y) <= 30 * scaleY }
                .min { hypot($0.x - point.x, $0.y - point.y) < hypot($1.x - point.x, $1.y - point.y) }
            if let near { target = CGPoint(x: near.x, y: near.y) }
        }
        async let shot = glimpseTarget()
        if let target { try await computer.move(to: target) }
        before = await shot
        return target ?? Screen.pointer
    }

    private func click(_ args: [String: Any], button: CGMouseButton = .left, count: Int = 1) async throws {
        _ = try point(args)
        try await computer.click(at: try await reach(args), button: button, count: count)
    }

    private func press(_ keys: String, times: Double? = nil) async throws {
        await look()
        try await computer.press(keys, times: Int(clamped: times ?? 1))
    }

    private func drag(_ args: [String: Any]) async throws {
        let start = try point(args), end = try point(args, "destination_x", "destination_y")
        try await computer.move(to: start)
        computer.mouseDown(at: start)
        try await computer.pause(0.07)
        async let shot = glimpseTarget()
        try await computer.move(to: end)
        before = await shot
        computer.mouseUp(at: end)
    }

    private func scroll(_ args: [String: Any]) async throws {
        let amount = Int(clamped: min(max(number(args, "amount") ?? 500, 20), 5000))
        let (dx, dy): (Int, Int)
        switch try text(args, "direction").lowercased().trimmingCharacters(in: .whitespaces) { // "Down" like JS
        case "up": (dx, dy) = (0, -amount)
        case "down": (dx, dy) = (0, amount)
        case "left": (dx, dy) = (-amount, 0)
        case "right": (dx, dy) = (amount, 0)
        case let other: throw ActionError("Unknown direction \(other)")
        }
        _ = try await reach(args)
        try await computer.scroll(dx: dx, dy: dy)
    }

    private func type(_ args: [String: Any]) async throws {
        let value = try text(args, "text")
        // Char-by-char typing of a book took minutes (Win/Linux cap too).
        guard value.count <= 10000 else {
            throw ActionError("error: type text too long (max 10000 chars) — use set_clipboard and paste")
        }
        if optionalPoint(args) != nil {
            try await click(args)
            try await computer.pause(0.06)
        }
        if args["clear_first"] as? Bool == true {
            // Capture the text being replaced so undo can put it back;
            // the user's clipboard is restored afterwards.
            let saved = NSPasteboard.general.string(forType: .string)
            try await computer.press("cmd+a")
            try await computer.press("cmd+c")
            try await computer.pause(0.04)
            capturedFieldText = NSPasteboard.general.string(forType: .string)
            NSPasteboard.general.clearContents()
            if let saved {
                NSPasteboard.general.setString(saved, forType: .string)
            }
            try await computer.press("backspace")
        }
        guard args["press_enter"] as? Bool == true else {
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
            CGWarpMouseCursorPosition(CGPoint(x: area.midX, y: area.midY))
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
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let file = folder.appendingPathComponent("Screenshot \(time.string(from: Date())).png")
        try await Task.detached {
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: file, options: .withoutOverwriting)
        }.value
        return "Saved as \(file.lastPathComponent) in the folder \(folder.lastPathComponent)"
    }

    private func appleScript(_ source: String) throws -> String {
        let allowed = ["Calendar", "Reminders", "Notes", "Mail", "Finder", "Music", "Spotify"]
        guard allowed.contains(where: { source.contains($0) }) else {
            throw ActionError("AppleScript is only for Calendar, Reminders, Notes, Mail, Finder, Music, Spotify")
        }
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { throw ActionError(error[NSAppleScript.errorMessage] as? String ?? "AppleScript failed") }
        return result?.stringValue ?? "done"
    }

    private func highlight(_ args: [String: Any]) throws {
        let center = try place(args, "x", "y")
        let width = max(44, CGFloat(number(args, "width") ?? 0) / Screen.normalizedMax * bounds.width)
        let height = max(32, CGFloat(number(args, "height") ?? 0) / Screen.normalizedMax * bounds.height)
        overlay.highlight(CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height),
                          label: args["label"] as? String)
    }

    // MARK: Arguments

    private func number(_ args: [String: Any], _ name: String) -> Double? {
        let value = args[name] as? Double ?? (args[name] as? String).flatMap(Double.init)
        return value?.isFinite == true ? value : nil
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
    init(clamped value: Double) { self = Int(Swift.min(Swift.max(value, -1_000_000), 1_000_000)) }
}
