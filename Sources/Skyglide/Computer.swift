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
        // Asked on every glide tick (4 ms); usually nothing is held.
        guard !heldKeys.isEmpty else { return CGEventFlags() }
        return heldKeys.reduce(into: CGEventFlags()) { flags, name in
            if let modifier = Keys.modifiers[name] { flags.insert(modifier.flag) }
        }
    }

    // MARK: Mouse

    /// Where the cursor last landed on purpose. Parking stays here (or at
    /// the next likely control), never a corner: the next command then
    /// starts near the work, not across the screen from it.
    private(set) var lastTarget: CGPoint?
    /// Current glide, if any. One engine owns the cursor: a new target
    /// retargets the running glide instead of restarting it, so velocity
    /// carries through the turn (pre-move -> real target, model changing
    /// its mind mid-flight) with no stop-start the eye can catch.
    private var segment: GlideSegment?
    private var glideTask: Task<Void, Never>?
    private var glideGeneration = 0
    private var waiters: [UUID: (target: CGPoint, continuation: CheckedContinuation<Void, Error>)] = [:]
    /// Click to fire in the same tick the glide arrives: zero gap between
    /// landing and pressing, no await in between for a glimpse or a timer.
    private var arrivalClick: (target: CGPoint, button: CGMouseButton)?

    struct GlideSegment: Equatable {
        var from: CGPoint
        var velocity: CGVector // points per second at `from`
        var to: CGPoint
        var duration: Double
        var began: Double

        /// Cubic Hermite from (from, velocity) to (to, at rest): retargeting
        /// samples the old segment and seeds the new one with that exact
        /// velocity, so position and velocity are both continuous.
        func sample(at now: Double) -> (point: CGPoint, velocity: CGVector) {
            guard duration > 0 else { return (to, .zero) }
            let t = min(max((now - began) / duration, 0), 1)
            if t >= 1 { return (to, .zero) }
            let t2 = t * t, t3 = t2 * t
            // End velocity is zero (at rest on the target), so the
            // h11/d11 Hermite terms drop out.
            let h00 = 2 * t3 - 3 * t2 + 1, h10 = t3 - 2 * t2 + t
            let h01 = -2 * t3 + 3 * t2
            let d00 = 6 * t2 - 6 * t, d10 = 3 * t2 - 4 * t + 1
            let d01 = -6 * t2 + 6 * t
            func axis(_ a: CGFloat, _ v: CGFloat, _ b: CGFloat) -> (CGFloat, CGFloat) {
                let m = v * CGFloat(duration)
                return (h00 * a + h10 * m + h01 * b,
                        (d00 * a + d10 * m + d01 * b) / CGFloat(duration))
            }
            let x = axis(from.x, velocity.dx, to.x)
            let y = axis(from.y, velocity.dy, to.y)
            return (CGPoint(x: x.0, y: y.0), CGVector(dx: x.1, dy: y.1))
        }
    }

    /// Glide duration, Mac-tuned shorter than shared/perf.js: log distance
    /// (Fitts), capped 56 ms balanced / 34 ms fast. A short hop is a few
    /// frames; a cross-screen flight still lands before a blink. Fast mode
    /// teleports past 800 pt instead (see `teleports`): at that distance
    /// the trail teaches nothing and only delays the click.
    nonisolated static func glideMs(distance: Double, fast: Bool) -> Double {
        guard distance.isFinite, distance > 2 else { return 0 }
        let ms = 10 + 18 * log2(1 + distance / 160)
        return (min(fast ? 34 : 56, ms * (fast ? 0.62 : 1))).rounded()
    }

    nonisolated static func teleports(distance: Double, fast: Bool, holding: Bool) -> Bool {
        fast && !holding && distance > 800
    }

    /// Fire-and-forget retarget for pre-moves: joins the running glide
    /// with its velocity intact, never clicks, never teleports (a
    /// speculative jump across the screen would read as a glitch).
    func retarget(to target: CGPoint) {
        guard target.x.isFinite, target.y.isFinite else { return }
        aim(at: target, allowTeleport: false)
    }

    /// Glides, so the user can follow it and hover effects get their
    /// events. Steps land on a 4 ms deadline clock; if a glide is already
    /// running (a pre-move, say) this retargets it mid-flight and waits
    /// for arrival at the new target. Superseded or cancelled waits
    /// throw, so a click chained on arrival can never fire at a target
    /// the cursor was diverted from.
    func move(to target: CGPoint) async throws {
        try await arrive(at: target, click: nil)
    }

    /// Glide + click as one atomic arrival: the press is posted in the
    /// same tick as the final move event. Screenshot/settle work runs in
    /// parallel elsewhere and is never awaited before the press.
    func moveAndClick(to target: CGPoint, button: CGMouseButton = .left, count: Int = 1) async throws {
        // count <= 0 trapped on 1...0; a NaN target glided forever.
        guard target.x.isFinite, target.y.isFinite else {
            throw ActionError("That point is not on any screen")
        }
        for n in 1...max(1, min(count, 5)) {
            try Task.checkCancellation()
            if n == 1 {
                try await arrive(at: target, click: button) // down posted on arrival
            } else {
                try await pause(0.04)
                postMouse(Self.downType(button), at: target, button: button, clicks: n)
            }
            await hold(0.012)
            postMouse(Self.upType(button), at: target, button: button, clicks: n)
        }
        lastTarget = target
    }

    private func arrive(at target: CGPoint, click button: CGMouseButton?) async throws {
        guard target.x.isFinite, target.y.isFinite else {
            throw ActionError("That point is not on any screen")
        }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                MainActor.assumeIsolated {
                    // A newer target supersedes older waits: they throw
                    // rather than resolve at the wrong place.
                    let stale = waiters
                    waiters = [id: (target, continuation)]
                    arrivalClick = button.map { (target, $0) }
                    for (_, waiter) in stale {
                        waiter.continuation.resume(throwing: CancellationError())
                    }
                    aim(at: target, allowTeleport: true)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancelWaiter(id) }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        if waiters.isEmpty {
            arrivalClick = nil
            segment = nil
            glideGeneration += 1
            glideTask?.cancel()
            glideTask = nil
        }
        waiter.continuation.resume(throwing: CancellationError())
    }

    /// Points the glide at a target from wherever it is now, at whatever
    /// speed it is doing now. With no glide running it starts from the
    /// real pointer at rest.
    private func aim(at target: CGPoint, allowTeleport: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        let (start, velocity) = segment?.sample(at: now) ?? (Screen.pointer, .zero)
        let distance = hypot(target.x - start.x, target.y - start.y)
        let fast = Settings.speedMode == .fast
        if distance <= 2 || (allowTeleport && Self.teleports(distance: distance, fast: fast, holding: isHoldingMouse)) {
            segment = nil
            glideGeneration += 1
            glideTask?.cancel()
            glideTask = nil
            postMouse(isHoldingMouse ? .leftMouseDragged : .mouseMoved, at: target, button: .left)
            finishArrival(at: target)
            return
        }
        // What is dragged, and what it is dragged over, need some time to
        // notice: a held drag glides slower, but not the old flat +200 ms.
        var duration = (Self.glideMs(distance: distance, fast: fast)
            + (isHoldingMouse ? 90 : 0)) / 1000
        // Flying away from the new target: give the turn room so the
        // Hermite curve bends instead of snapping back.
        let speed = hypot(velocity.dx, velocity.dy)
        if speed > 0 {
            let toward = (velocity.dx * (target.x - start.x)
                + velocity.dy * (target.y - start.y)) / max(distance, 1)
            if toward < 0 { duration = min(duration * 1.35, 0.09) }
        }
        // A glide from rest seeds an ease-out launch velocity toward
        // the target (Hermite from zero velocity is smoothstep: slow
        // start, perceived lag). Mid-flight retargets keep their real
        // velocity; only a barely-moving cursor gets the launch boost,
        // with its sideways component preserved.
        var seeded = velocity
        let launch = 2.2 * distance / max(duration, 0.001)
        if speed < launch * 0.55, distance > 0 {
            let dirX = (target.x - start.x) / distance
            let dirY = (target.y - start.y) / distance
            let toward = velocity.dx * dirX + velocity.dy * dirY
            seeded = CGVector(dx: velocity.dx + dirX * (launch - toward),
                              dy: velocity.dy + dirY * (launch - toward))
        }
        // Clamp only the pathological case (huge speed, tiny hop) where
        // Hermite would overshoot far past the target; direction and as
        // much magnitude as the hop can absorb carry through.
        let cap = 2.8 * distance / max(duration, 0.001)
        let seededSpeed = hypot(seeded.dx, seeded.dy)
        if seededSpeed > cap, seededSpeed > 0 {
            seeded = CGVector(dx: seeded.dx * cap / seededSpeed,
                              dy: seeded.dy * cap / seededSpeed)
        }
        segment = GlideSegment(from: start, velocity: seeded, to: target,
                               duration: duration, began: now)
        startGlideLoop()
    }

    private func startGlideLoop() {
        guard glideTask == nil else { return }
        glideGeneration += 1
        let generation = glideGeneration
        glideTask = Task { @MainActor [weak self] in
            while let self, self.glideGeneration == generation, let segment = self.segment {
                let now = ProcessInfo.processInfo.systemUptime
                let (point, _) = segment.sample(at: now)
                self.postMouse(self.isHoldingMouse ? .leftMouseDragged : .mouseMoved,
                               at: point, button: .left)
                if now - segment.began >= segment.duration {
                    self.segment = nil
                    self.glideTask = nil
                    self.finishArrival(at: segment.to)
                    return
                }
                // Deadline clock, not sleep-per-step: jitter in one tick
                // does not stretch the glide.
                let next = min(segment.began + segment.duration, now + 0.004)
                let wait = next - ProcessInfo.processInfo.systemUptime
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                if Task.isCancelled { return }
            }
            if self?.glideGeneration == generation { self?.glideTask = nil }
        }
    }

    /// Arrival: press first (same tick as the final move), then release
    /// the waits. Nothing is awaited between landing and pressing.
    private func finishArrival(at target: CGPoint) {
        lastTarget = target
        if let click = arrivalClick, click.target == target {
            postMouse(Self.downType(click.button), at: target, button: click.button)
        }
        arrivalClick = nil
        let done = waiters
        waiters = [:]
        for (_, waiter) in done {
            // Diverted waits throw: a chained click must not fire here.
            if waiter.target == target { waiter.continuation.resume() }
            else { waiter.continuation.resume(throwing: CancellationError()) }
        }
    }

    /// Stops any glide where it is (Esc, user takeover): waits throw and
    /// no arrival click can fire after the stop.
    func stopGlide() {
        segment = nil
        glideGeneration += 1
        glideTask?.cancel()
        glideTask = nil
        arrivalClick = nil
        let done = waiters
        waiters = [:]
        for (_, waiter) in done {
            waiter.continuation.resume(throwing: CancellationError())
        }
    }

    /// Park point: last target if it is usable, else the next likely
    /// control, else where the cursor already is — inset from any hot
    /// corner. Pure, so the choice is testable without a screen.
    nonisolated static func parkPoint(pointer: CGPoint, last: CGPoint?,
                                      next: CGPoint?, in bounds: CGRect) -> CGPoint {
        func usable(_ point: CGPoint?) -> CGPoint? {
            guard let point, bounds.contains(point) else { return nil }
            let inset = bounds.insetBy(dx: 28, dy: 28)
            return inset.contains(point) ? point : nil
        }
        if let last = usable(last) { return last }
        if let next = usable(next) { return next }
        return Screen.avoidingHotCorner(pointer, in: bounds)
    }

    func click(at point: CGPoint, button: CGMouseButton = .left, count: Int = 1) async throws {
        try await moveAndClick(to: point, button: button, count: count)
    }

    func mouseDown(at point: CGPoint) {
        guard point.x.isFinite, point.y.isFinite else { return }
        postMouse(.leftMouseDown, at: point, button: .left)
        isHoldingMouse = true
    }

    func mouseUp(at point: CGPoint) {
        isHoldingMouse = false
        // mouseDown guarded NaN, mouseUp posted it.
        guard point.x.isFinite, point.y.isFinite else { return }
        postMouse(.leftMouseUp, at: point, button: .left)
    }

    func scroll(dx: Int, dy: Int) async throws {
        // abs(Int.min) and dx * step overflowed on model numbers.
        let dx = max(-20000, min(20000, dx)), dy = max(-20000, min(20000, dy))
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
            if step < steps { try await pause(0.003) }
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
            throw ActionError("\"\(text.prefix(80))\" is only modifiers — add a key, or use key_down to hold them")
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
        // Modifiers already held via key_down stay held: posting
        // their up here released the user's Cmd while heldKeys
        // still claimed it (key_down cmd, then press cmd+t).
        let fresh = combo.modifiers.filter { !heldKeys.contains($0) }
        for name in fresh {
            flags.insert(Keys.modifiers[name]!.flag)
            postKey(Keys.modifiers[name]!.code, down: true, flags: flags)
        }
        if let key = combo.key {
            postKey(Keys.codes[key]!, down: true, flags: flags)
            await hold(0.008)
            postKey(Keys.codes[key]!, down: false, flags: flags)
        }
        for name in fresh.reversed() {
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
        // Key first, modifiers after: releasing Cmd before the key
        // it modified read as a stray keypress in some apps.
        for name in [combo.key].compactMap({ $0 }) + combo.modifiers.reversed() {
            // Only release what is held: a stray key_up posted a key
            // release into whatever app happened to be front.
            guard heldKeys.contains(name) else { continue }
            heldKeys.removeAll { $0 == name }
            postKey(Self.code(name), down: false, flags: heldFlags)
        }
    }

    private static func code(_ name: String) -> CGKeyCode { Keys.modifiers[name]?.code ?? Keys.codes[name]! }

    func type(_ text: String) async throws {
        // Typed line breaks would submit chat boxes and search fields halfway
        // through, so multi-line text goes in as one paste. Long text too:
        // per-character events were seconds for a paragraph. Short text stays
        // key events for apps that read keys, not text (Calculator).
        // prefix(41), not count: counting a 10000-char text to learn
        // it is over 40 was a full grapheme scan for a yes/no.
        if text.contains(where: \.isNewline) || text.prefix(41).count > 40 { return try await paste(text) }
        var first = true
        for character in text {
            try Task.checkCancellation()
            // Pause between characters, not after the last one.
            if !first { try await pause(0.001) }
            first = false
            // One real key press per character: apps that read keys rather than text,
            // like Calculator, only see the first character of anything longer.
            let stroke = Keys.stroke(for: character)
                ?? (character == "\t" ? (code: CGKeyCode(48), shift: false) : nil)
            let units = Array(character.utf16)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: stroke?.code ?? 0, keyDown: down)
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                // Held modifiers count too: key_down cmd then type
                // used to drop the Cmd the model was holding.
                post(event, flags: heldFlags.union(stroke?.shift == true ? .maskShift : []))
            }
        }
    }

    /// Clipboard to put back after a paste, and when. Restoring used to
    /// block the tool for 300 ms after every long type; now only 60 ms
    /// (the app reading the paste) is waited out, the restore lands at
    /// 300 ms in the background, and anything that touches the clipboard
    /// flushes it first so it can never clobber a newer copy.
    private var pendingRestore: (saved: [[(NSPasteboard.PasteboardType, Data)]],
                                 ours: Int, task: Task<Void, Never>)?

    func flushClipboardRestore() {
        pendingRestore?.task.cancel()
        restorePendingClipboard()
    }

    private func restorePendingClipboard() {
        guard let pending = pendingRestore else { return }
        pendingRestore = nil
        let board = NSPasteboard.general
        guard board.changeCount == pending.ours else { return }
        board.clearContents()
        board.writeObjects(pending.saved.map { entries in
            let restored = NSPasteboardItem()
            for (type, data) in entries { restored.setData(data, forType: type) }
            return restored
        })
    }

    private func paste(_ text: String) async throws {
        flushClipboardRestore()
        let board = NSPasteboard.general
        // A copied video was duplicated whole in memory to paste a
        // paragraph; past ~20 MB the restore copy is not worth it.
        var savedBytes = 0
        let saved: [[(NSPasteboard.PasteboardType, Data)]] =
            (board.pasteboardItems ?? []).map { item in
                item.types.compactMap { type in
                    guard let data = item.data(forType: type),
                          savedBytes + data.count <= 20_000_000 else { return nil }
                    savedBytes += data.count
                    return (type, data)
                }
            }
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to record it.
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        // Unchecked, a failed write pasted the user's old clipboard
        // into the field and reported success.
        guard board.writeObjects([item]) else {
            throw ActionError("Couldn't put the text on the clipboard to paste it")
        }
        let ours = board.changeCount
        // Arm the restore before waiting: Esc during the 60 ms used
        // to cancel the paste with the user's clipboard never put back.
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.restorePendingClipboard()
        }
        pendingRestore = (saved, ours, task)
        await tap(Keys.Combo(modifiers: ["cmd"], key: "v"))
        // Give the app time to read it before the next step (Enter, a
        // click elsewhere) can race the paste; restore in background.
        try? await pause(0.06)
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

    /// Built once, not rebuilt as a dictionary literal per press.
    private static let systemKeyAliases: [String: String] = [
        "volumeup": "volume_up", "vol_up": "volume_up",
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
        "volume_mute": "mute",
    ]

    func pressSystemKey(_ name: String, times: Int) async throws {
        // "volume up" / "Volume-Up" like Linux/Windows system_key.
        var norm = String(name.prefix(80)).lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "_" })
            .joined(separator: "_")
        // "volumeup" / "vol up" / "play" like Linux/Windows system_key.
        norm = Self.systemKeyAliases[norm] ?? norm
        guard let key = Self.systemKeys[norm] else {
            throw ActionError("Unknown key \"\(name.prefix(80))\"")
        }
        let count = max(1, min(times, 16))
        for n in 0..<count {
            try Task.checkCancellation()
            for state in [0xA, 0xB] { // down, up
                let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)),
                                               timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: key << 16 | state << 8, data2: -1)
                post(event?.cgEvent, flags: CGEventFlags(rawValue: UInt64(state << 8)))
            }
            if n < count - 1 { try await pause(0.015) }
        }
    }

    private func post(_ event: CGEvent?, flags: CGEventFlags) {
        event?.flags = flags
        event?.setIntegerValueField(.eventSourceUserData, value: Self.eventTag)
        event?.post(tap: .cghidEventTap)
    }

    /// Lets go of anything still held, so a stopped task can't leave Cmd or the mouse stuck.
    func releaseAll() {
        stopGlide()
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
        guard let url = Self.match(name, in: cachedApps()) else {
            throw ActionError("No app called \"\(name.prefix(80))\" is installed")
        }
        // Already running: activating directly skips LaunchServices.
        if let running = NSWorkspace.shared.runningApplications
            .first(where: { $0.bundleURL == url }), running.activate() {
            // All windows minimized: activation alone shows nothing.
            UIElements.unminimizeIfNeeded(pid: running.processIdentifier)
            return "Opened \(url.deletingPathExtension().lastPathComponent)"
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        return "Opened \(url.deletingPathExtension().lastPathComponent)"
    }

    /// Installed apps with plain titles, rescanned at most every 2 min:
    /// listing 7 folders and re-plain-ing every title on each open_app
    /// (instant path included) was pure repeat work.
    private static var appList: (at: Date, apps: [(plain: String, url: URL)])?

    private func cachedApps() -> [(plain: String, url: URL)] { Self.cachedApps() }

    static func cachedApps() -> [(plain: String, url: URL)] {
        if let appList, appList.at.isFresh(within: 120) { return appList.apps }
        let apps = scanApps()
        appList = (Date(), apps)
        return apps
    }

    static func scanApps() -> [(plain: String, url: URL)] {
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                       "/System/Library/CoreServices", "/System/Volumes/Preboot/Cryptexes/App/System/Applications",
                       NSHomeDirectory() + "/Applications"]
        var found: [(plain: String, url: URL)] = []
        var seen = Set<String>()
        for folder in folders {
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? []
            for entry in entries {
                // One level down too: Adobe/Photoshop.app and friends
                // were invisible to open_app. Extension case varies.
                let candidates = Self.isApp(entry) ? [entry]
                    : ((try? FileManager.default.contentsOfDirectory(
                        at: entry, includingPropertiesForKeys: nil)) ?? [])
                        .filter { Self.isApp($0) }
                for app in candidates {
                    let key = plain(app.deletingPathExtension().lastPathComponent)
                    if seen.insert(key).inserted { found.append((plain: key, url: app)) }
                }
            }
        }
        return found
    }

    /// ".app" in any case, without lowercasing the extension of
    /// every entry in every app folder on each rescan.
    private static func isApp(_ url: URL) -> Bool {
        let ext = url.pathExtension
        return ext.count == 3
            && ext.caseInsensitiveCompare("app") == .orderedSame
    }

    static func plain(_ name: String) -> String {
        // ASCII fast path (most app names): one utf8 pass, no
        // lowercased copy + grapheme filter (bench/cont9-mac.js).
        if name.utf8.allSatisfy({ $0 < 128 }) {
            var out = ""
            out.reserveCapacity(name.utf8.count)
            for byte in name.utf8 {
                switch byte {
                case 65...90: out.append(Character(UnicodeScalar(byte + 32)))
                case 97...122, 48...57: out.append(Character(UnicodeScalar(byte)))
                default: break
                }
            }
            return out
        }
        // Fold accents: "cafe" never matched an app called Café,
        // and a spoken "café" never matched Cafe.
        return name.folding(options: [.diacriticInsensitive, .caseInsensitive],
                            locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    /// Spoken/Windows names for Mac apps, built once not per open_app.
    private static let appAliases: [String: [String]] = [
        "code": ["visualstudiocode", "vscode"],
        "vscode": ["visualstudiocode", "vscode"],
        "vs": ["visualstudiocode", "vscode"],
        "files": ["finder"], "explorer": ["finder"],
        "fileexplorer": ["finder"],
        "settings": ["systemsettings"], "controlpanel": ["systemsettings"],
        "store": ["appstore"], "word": ["microsoftword"],
        "excel": ["microsoftexcel"], "powerpoint": ["microsoftpowerpoint"],
        "notepad": ["textedit"], "camera": ["photobooth"],
        "paint": ["preview"], "clock": ["clock"], "weather": ["weather"],
        "terminal": ["terminal"], "activitymonitor": ["activitymonitor"],
        "taskmanager": ["activitymonitor"],
    ]

    /// Exact name first, then the shortest installed name containing it ("chrome" finds Google
    /// Chrome). Spaces don't count, because speech turns WhatsApp into "Whats App".
    static func match(_ name: String, in apps: [(plain: String, url: URL)]) -> URL? {
        // ".app" only as a suffix: replacing it anywhere mangled names
        // that merely contain it.
        // A book-length name lowercased/filtered whole per open_app.
        // Trim first: " Chrome.app " kept its suffix, plain() made
        // "chromeapp", and no installed name matched it.
        let capped = String(name.prefix(200))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var base = capped.lowercased().hasSuffix(".app") ? String(capped.dropLast(4)) : capped
        // "photos app", "chrome browser", "the chrome": the filler
        // word made plain() longer than any installed name. Only
        // whole words go, so WhatsApp keeps its tail.
        var words = base.split(whereSeparator: { $0.isWhitespace })
            .map { $0.lowercased() }
        if words.count > 1, words.first == "the" { words.removeFirst() }
        if words.count > 1,
           ["app", "application", "browser"].contains(words.last ?? "") {
            words.removeLast()
        }
        if words.count > 1 || base.contains(where: { $0.isWhitespace }) {
            base = words.joined(separator: " ")
        }
        let wanted = plain(base)
        guard !wanted.isEmpty else { return nil }
        // Spoken/Windows names for Mac apps, and "code" is VS Code,
        // not the shortest name containing it (Xcode).
        if let preferred = Self.appAliases[wanted] {
            for plainName in preferred {
                if let hit = apps.first(where: { $0.plain == plainName }) {
                    return hit.url
                }
            }
        }
        // Fuzzy needs 3+ chars: "open a" prefix-matched the shortest
        // app starting with A and opened it. Exact/alias still find
        // one-letter apps (X).
        let fuzzy = wanted.count >= 3
        // One pass tracking the shortest prefix/contains hit, instead
        // of filter+min over the whole list twice (bench/cont6-mac.js).
        var prefixHit: (plain: String, url: URL)?
        var containsHit: (plain: String, url: URL)?
        for app in apps {
            if app.plain == wanted { return app.url }
            if fuzzy, app.plain.hasPrefix(wanted) {
                if prefixHit == nil || app.plain.count < prefixHit!.plain.count {
                    prefixHit = app
                }
            } else if fuzzy, app.plain.contains(wanted) {
                if containsHit == nil || app.plain.count < containsHit!.plain.count {
                    containsHit = app
                }
            }
        }
        return prefixHit?.url ?? containsHit?.url
    }

    static func findApp(_ name: String) -> URL? { match(name, in: cachedApps()) }

    func pause(_ seconds: Double) async throws {
        // NaN/negative seconds trapped the UInt64 conversion.
        let safe = seconds.isFinite ? min(max(seconds, 0), 60) : 0
        try await Task.sleep(nanoseconds: UInt64(safe * 1_000_000_000))
    }

    /// Between down and up. When the task is stopped this only gets shorter, so the up always
    /// follows and nothing is left stuck.
    private func hold(_ seconds: Double) async { try? await pause(seconds) }
}
