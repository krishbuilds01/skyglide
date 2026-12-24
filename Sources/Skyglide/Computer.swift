import AppKit

/// Mouse, keyboard and app control. All points are global top-left points.
@MainActor
final class Computer {
    /// Stamped on every event we post, so the Esc-to-stop monitor can tell the
    /// model pressing Esc from the user pressing it.
    nonisolated static let eventTag: Int64 = 0x5D1E

    private let source = CGEventSource(stateID: .privateState)
    private var isHoldingMouse = false
    private var heldKeys: [String] = []

    private var heldFlags: CGEventFlags {
        heldKeys.reduce(into: CGEventFlags()) { flags, name in
            if let modifier = Keys.modifiers[name] { flags.insert(modifier.flag) }
        }
    }

    // MARK: Mouse

    /// Glide duration, mirrored exactly in shared/perf.js glideMs: grows
    /// with log distance (Fitts), capped 72 ms balanced / 44 ms fast, so a
    /// short hop is near-instant and a cross-screen flight still lands
    /// fast. The click fires when the last step lands, with no sleep after.
    static func glideMs(distance: Double, fast: Bool) -> Double {
        guard distance > 2 else { return 0 }
        let ms = 14 + 24 * log2(1 + distance / 160)
        return (min(fast ? 44 : 72, ms * (fast ? 0.62 : 1))).rounded()
    }

    /// Glides, so the user can follow it and hover effects get their events.
    /// easeOutCubic starts fast (no perceived lag) and decelerates into the
    /// exact target with no overshoot; steps land on an 8 ms clock (125 Hz,
    /// fresh position every frame at 60 or 120 Hz) scheduled by deadline,
    /// so sleep jitter does not stretch the glide.
    func move(to target: CGPoint) async throws {
        let start = Screen.pointer
        let distance = hypot(target.x - start.x, target.y - start.y)
        // What is dragged, and what it is dragged over, need some time to
        // notice: a held drag glides slower, but not the old flat +200 ms.
        let duration = (Self.glideMs(distance: distance, fast: Settings.speedMode == .fast)
            + (isHoldingMouse && distance > 2 ? 120 : 0)) / 1000
        guard duration > 0 else {
            postMouse(isHoldingMouse ? .leftMouseDragged : .mouseMoved, at: target, button: .left)
            return
        }
        let steps = max(2, Int((duration / 0.008).rounded()))
        let began = ProcessInfo.processInfo.systemUptime
        for step in 1...steps {
            try Task.checkCancellation()
            let progress = Double(step) / Double(steps)
            let eased = 1 - pow(1 - progress, 3)
            let point = step == steps ? target
                : CGPoint(x: start.x + (target.x - start.x) * eased,
                          y: start.y + (target.y - start.y) * eased)
            postMouse(isHoldingMouse ? .leftMouseDragged : .mouseMoved, at: point, button: .left)
            if step < steps {
                let wait = began + duration * progress - ProcessInfo.processInfo.systemUptime
                if wait > 0 { try await pause(wait) }
            }
        }
    }

    func click(at point: CGPoint, button: CGMouseButton = .left, count: Int = 1) async throws {
        for n in 1...count {
            try Task.checkCancellation()
            postMouse(Self.downType(button), at: point, button: button, clicks: n)
            await hold(0.012)
            postMouse(Self.upType(button), at: point, button: button, clicks: n)
            if n < count { try await pause(0.04) }
        }
    }

    func mouseDown(at point: CGPoint) {
        postMouse(.leftMouseDown, at: point, button: .left)
        isHoldingMouse = true
    }

    func mouseUp(at point: CGPoint) {
        isHoldingMouse = false
        postMouse(.leftMouseUp, at: point, button: .left)
    }

    func scroll(dx: Int, dy: Int) async throws {
        let steps = max(1, min(20, max(abs(dx), abs(dy)) / 60))
        var sent = (x: 0, y: 0)
        for step in 1...steps {
            try Task.checkCancellation()
            let x = dx * step / steps, y = dy * step / steps
            // Positive wheel values move the content down/right, hence the minus.
            let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                wheel1: Int32(-(y - sent.y)), wheel2: Int32(-(x - sent.x)), wheel3: 0)
            post(event, flags: heldFlags)
            sent = (x, y)
            if step < steps { try await pause(0.006) }
        }
    }

    private static func downType(_ b: CGMouseButton) -> CGEventType { b == .left ? .leftMouseDown : b == .right ? .rightMouseDown : .otherMouseDown }
    private static func upType(_ b: CGMouseButton) -> CGEventType { b == .left ? .leftMouseUp : b == .right ? .rightMouseUp : .otherMouseUp }

    private func postMouse(_ type: CGEventType, at point: CGPoint, button: CGMouseButton, clicks: Int = 1) {
        let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        if type != .mouseMoved { event?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
        post(event, flags: heldFlags)
    }

    // MARK: Keyboard

    func press(_ text: String, times: Int = 1) async throws {
        let combo = try Keys.parse(text)
        // "cmd+shift" alone presses nothing; key_down holds modifiers.
        guard combo.key != nil else {
            throw ActionError("\"\(text)\" is only modifiers — add a key, or use key_down to hold them")
        }
        let count = max(1, min(times, 50))
        for n in 0..<count {
            try Task.checkCancellation()
            await tap(combo)
            if n < count - 1 { try await pause(0.012) }
        }
    }

    private func tap(_ combo: Keys.Combo) async {
        var flags = heldFlags
        for name in combo.modifiers {
            flags.insert(Keys.modifiers[name]!.flag)
            postKey(Keys.modifiers[name]!.code, down: true, flags: flags)
        }
        if let key = combo.key {
            postKey(Keys.codes[key]!, down: true, flags: flags)
            await hold(0.008)
            postKey(Keys.codes[key]!, down: false, flags: flags)
        }
        for name in combo.modifiers.reversed() {
            flags.remove(Keys.modifiers[name]!.flag)
            postKey(Keys.modifiers[name]!.code, down: false, flags: flags.union(heldFlags))
        }
    }

    func keyDown(_ text: String) throws {
        let combo = try Keys.parse(text)
        for name in combo.modifiers + [combo.key].compactMap({ $0 }) where !heldKeys.contains(name) {
            heldKeys.append(name)
            postKey(Self.code(name), down: true, flags: heldFlags)
        }
    }

    func keyUp(_ text: String) throws {
        let combo = try Keys.parse(text)
        for name in combo.modifiers + [combo.key].compactMap({ $0 }) {
            heldKeys.removeAll { $0 == name }
            postKey(Self.code(name), down: false, flags: heldFlags)
        }
    }

    private static func code(_ name: String) -> CGKeyCode { Keys.modifiers[name]?.code ?? Keys.codes[name]! }

    func type(_ text: String) async throws {
        // Typed line breaks would submit chat boxes and search fields halfway
        // through, so multi-line text goes in as one paste. Long text too:
        // per-character events were seconds for a paragraph (Win pastes).
        if text.contains(where: \.isNewline) || text.count > 80 { return try await paste(text) }
        var first = true
        for character in text {
            try Task.checkCancellation()
            // Pause between characters, not after the last one.
            if !first { try await pause(0.002) }
            first = false
            // One real key press per character: apps that read keys rather than text,
            // like Calculator, only see the first character of anything longer.
            let stroke = Keys.stroke(for: character)
            let units = Array(String(character).utf16)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: stroke?.code ?? 0, keyDown: down)
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                post(event, flags: stroke?.shift == true ? .maskShift : [])
            }
        }
    }

    private func paste(_ text: String) async throws {
        let board = NSPasteboard.general
        let saved = (board.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to record it.
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        board.writeObjects([item])
        let ours = board.changeCount
        await tap(Keys.Combo(modifiers: ["cmd"], key: "v"))

        // Give the app time to read it, then put the user's clipboard back,
        // even if this action is cancelled meanwhile.
        try? await pause(0.3)
        guard board.changeCount == ours else { return }
        board.clearContents()
        board.writeObjects(saved.map { entries in
            let restored = NSPasteboardItem()
            for (type, data) in entries { restored.setData(data, forType: type) }
            return restored
        })
        try Task.checkCancellation()
    }

    private func postKey(_ code: CGKeyCode, down: Bool, flags: CGEventFlags) {
        post(CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down), flags: flags.union(Keys.hardwareFlags(for: code)))
    }

    /// Keys that aren't on the key map: volume, brightness, playback.
    static let systemKeys: [String: Int] = [
        "volume_up": 0, "volume_down": 1, "mute": 7, "brightness_up": 2, "brightness_down": 3,
        "play_pause": 16, "next_track": 17, "previous_track": 18,
        "fast_forward": 19, "rewind": 20,
    ]

    func pressSystemKey(_ name: String, times: Int) async throws {
        // "volume up" / "Volume-Up" like Linux/Windows system_key.
        var norm = name.lowercased().replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "-", with: "_")
        // "volumeup" / "vol up" / "play" like Linux/Windows system_key.
        norm = ["volumeup": "volume_up", "vol_up": "volume_up",
                "volumedown": "volume_down", "vol_down": "volume_down",
                "playpause": "play_pause", "play": "play_pause",
                "pause_media": "play_pause", "nexttrack": "next_track",
                "previoustrack": "previous_track", "prev_track": "previous_track",
                "brightnessup": "brightness_up",
                "brightnessdown": "brightness_down",
                "media_next": "next_track",
                "media_previous": "previous_track",
                "media_prev": "previous_track",
                "media_play": "play_pause", "media_pause": "play_pause",
                "volume_mute": "mute"][norm] ?? norm
        guard let key = Self.systemKeys[norm] else { throw ActionError("Unknown key \"\(name)\"") }
        let count = max(1, min(times, 16))
        for n in 0..<count {
            try Task.checkCancellation()
            for state in [0xA, 0xB] { // down, up
                let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)),
                                               timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: key << 16 | state << 8, data2: -1)
                post(event?.cgEvent, flags: CGEventFlags(rawValue: UInt64(state << 8)))
            }
            if n < count - 1 { try await pause(0.04) }
        }
    }

    private func post(_ event: CGEvent?, flags: CGEventFlags) {
        event?.flags = flags
        event?.setIntegerValueField(.eventSourceUserData, value: Self.eventTag)
        event?.post(tap: .cghidEventTap)
    }

    /// Lets go of anything still held, so a stopped task can't leave Cmd or the mouse stuck.
    func releaseAll() {
        if isHoldingMouse { mouseUp(at: Screen.pointer) }
        while let name = heldKeys.popLast() { postKey(Self.code(name), down: false, flags: heldFlags) }
    }

    // MARK: Desktop

    /// Goes to the desktop from anywhere and moves what covers it out of the way. Returns what
    /// is still in front of it.
    func showDesktop() async throws -> [String] {
        let display = CGDisplayBounds(Screen.displayUnderPointer())
        // Hiding the front app can hand over to a full screen one, in another Space.
        for _ in 0..<2 {
            try await goToDesktopSpace(on: display)
            let covering = Desktop.appsInFront(on: display)
            if covering.isEmpty { break }
            for app in covering {
                // Finder draws the desktop itself, so only its windows may go.
                if app == Desktop.finder { UIElements.minimizeWindows(pid: app.processIdentifier) } else { app.hide() }
            }
            for _ in 0..<6 where !Desktop.appsInFront(on: display).isEmpty { try await pause(0.1) }
        }
        guard Desktop.isShowing(on: display) else { throw ActionError("Another Space came back to the front. Try once more.") }
        return Desktop.appsInFront(on: display).compactMap(\.localizedName)
    }

    /// A full screen app has a Space of its own, where there is no desktop. Walks left and then
    /// right, because macOS has no shortcut that goes to it directly.
    private func goToDesktopSpace(on display: CGRect) async throws {
        var direction = "left"
        for _ in 0..<24 {
            if Desktop.isShowing(on: display) { return }
            let before = Desktop.windowNumbers()
            try await press("ctrl+" + direction)
            var moved = false
            for _ in 0..<12 where !moved {
                try await pause(0.1)
                moved = Desktop.windowNumbers() != before
            }
            if moved {
                try await pause(0.5) // the slide
            } else if direction == "left" {
                direction = "right"
            } else {
                break
            }
        }
        guard !Desktop.isShowing(on: display) else { return }
        throw ActionError("Couldn't get to the desktop. Leave full screen with ctrl+cmd+f and try again.")
    }

    // MARK: Apps and links

    func openURL(_ text: String) throws -> String {
        // Browser.webURL is the shared webUrl parity check (localhost/LAN
        // http, no credentials, no scheme-without-//): navigate used its
        // own weaker copy and sent localhost:3000 to https, TLS-failing.
        guard let full = Browser.webURL(text), let url = URL(string: full) else {
            throw ActionError("Only http and https links can be opened")
        }
        guard NSWorkspace.shared.open(url) else { throw ActionError("Couldn't open \(full)") }
        return "Opened \(full) in the default browser"
    }

    func openApp(_ name: String) async throws -> String {
        guard let url = Self.findApp(name) else { throw ActionError("No app called \"\(name)\" is installed") }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        return "Opened \(url.deletingPathExtension().lastPathComponent)"
    }

    /// Exact name first, then the shortest installed name containing it ("chrome" finds Google
    /// Chrome). Spaces don't count, because speech turns WhatsApp into "Whats App".
    static func findApp(_ name: String) -> URL? {
        func plain(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }
        let wanted = plain(name.replacingOccurrences(of: ".app", with: ""))
        guard !wanted.isEmpty else { return nil }
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                       "/System/Library/CoreServices", "/System/Volumes/Preboot/Cryptexes/App/System/Applications",
                       NSHomeDirectory() + "/Applications"]
        let apps = folders.flatMap { folder in
            (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? []
        }.filter { $0.pathExtension == "app" }
        func title(_ url: URL) -> String { plain(url.deletingPathExtension().lastPathComponent) }
        return apps.first { title($0) == wanted }
            ?? apps.filter { title($0).contains(wanted) }.min { title($0).count < title($1).count }
    }

    func pause(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// Between down and up. When the task is stopped this only gets shorter, so the up always
    /// follows and nothing is left stuck.
    private func hold(_ seconds: Double) async { try? await pause(seconds) }
}
