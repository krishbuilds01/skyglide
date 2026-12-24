import Foundation

/// Tells a user reaching for the mouse from a nudge of the desk. Fed only with the real
/// mouse; the events Skyglide posts are tagged and left out.
struct Takeover {
    /// Points from where the movement began. The net distance, so a jittery sensor never adds up to it.
    private static let distance = 40.0
    /// Movement after a pause this long is a new one.
    private static let pause = 0.3
    /// People often still move the mouse while asking for something. That isn't taking over.
    private static let grace = 1.0

    private var offset = (x: 0.0, y: 0.0)
    private var lastMove = -Double.infinity
    private var countsFrom = -Double.infinity

    mutating func taskStarted(at now: Double) {
        guard now.isFinite else { return }
        offset = (0, 0)
        // lastMove in the future is a clock reset, not a recent move.
        let sinceMove = now - lastMove
        countsFrom = sinceMove >= 0 && sinceMove < Self.pause ? now + Self.grace : now
    }

    /// True when this movement means the user wants the mouse.
    mutating func moved(x: Double, y: Double, at now: Double) -> Bool {
        // A NaN delta poisoned offset for the rest of the task.
        guard x.isFinite, y.isFinite, now.isFinite else { return false }
        // Clock reset (now < lastMove): start the movement over.
        if now < lastMove || now - lastMove > Self.pause { offset = (0, 0) }
        lastMove = now
        guard now >= countsFrom else { return false }
        // One glitch event (desk bump, sensor spike) is not a reach:
        // cap each event so takeover needs sustained movement.
        let cap = 25.0
        offset = (offset.x + min(max(x, -cap), cap),
                  offset.y + min(max(y, -cap), cap))
        return (offset.x * offset.x + offset.y * offset.y).squareRoot() >= Self.distance
    }

    /// Whether there is anything to take over. Pointing something out or explaining it leaves the
    /// mouse to the user.
    static func isPossible(usedHands: Bool, isWorking: Bool, isTalking: Bool) -> Bool {
        usedHands && (isWorking || !isTalking)
    }
}

/// Keeps a stopped task stopped until the user asks for something new.
struct Halt {
    /// Why, in words for the model.
    enum Reason: String {
        case escape = "The user pressed Esc to stop you. Stop and wait for them."
        case mouse = "The user took the mouse. Stop, leave the screen to them and say nothing until they ask for something."
        case typing = "The user stopped you to type something. Say nothing and wait for it."

        /// Only Esc means "be quiet". Otherwise the hands stop and the sentence is finished,
        /// because a voice that breaks off sounds like a fault.
        var silences: Bool { self == .escape }
    }

    /// The transcript of what the user said before the stop can trail in for this long.
    private static let transcriptDelay = 3.0

    private(set) var reason: Reason?
    private var stoppedAt = 0.0
    private var userSpoke = false
    /// Calls that were running or lined up at the time. They stay stopped whatever comes next.
    private var calls: [String: Reason] = [:]

    mutating func stop(_ reason: Reason, calls ids: [String], at now: Double) {
        // A NaN stop time stored as 0 let trailing transcript clear
        // the halt at once; infinity only clears on real new speech.
        (self.reason, stoppedAt, userSpoke) =
            (reason, now.isFinite ? now : .infinity, false)
        // Answered ids are removed; unanswered ones from long-dead
        // batches must not accumulate for the whole call.
        if calls.count > 256 { calls.removeAll() }
        for id in ids.prefix(256) where !id.isEmpty { calls[id] = reason }
    }

    /// The mic picked up speech.
    mutating func userIsSpeaking() { if reason != nil { userSpoke = true } }

    /// Words arrived. Only ones spoken after the stop are a new request.
    mutating func heardWords(at now: Double) {
        // Clock reset backwards past the delay also ends it; the
        // halt otherwise waited for a time that already passed.
        if userSpoke || (now.isFinite
            && abs(now - stoppedAt) > Self.transcriptDelay
            && stoppedAt != .infinity) { reason = nil }
    }

    /// The model has answered to the stop, or the user typed something new.
    mutating func end() { reason = nil }

    func reason(for call: String) -> Reason? { calls[call] ?? reason }
    mutating func answered(_ ids: [String]) { ids.forEach { calls[$0] = nil } }
}

/// Esc, Skydive-style: first press stops whatever is running, a second one
/// right after hangs up. Idle and connected, the first press only arms the
/// second; disconnected, Esc is not ours to act on.
struct EscapeKey {
    enum Action: Equatable { case stop, disconnect, ignore }
    private static let window = 1.5
    private var armedAt = -Double.infinity

    mutating func press(at now: Double, busy: Bool, connected: Bool) -> Action {
        // A NaN clock armed armedAt=NaN: every later press compared
        // false against it and Esc never disconnected again.
        guard now.isFinite else { return .ignore }
        guard connected else { armedAt = -Double.infinity; return .ignore }
        // now < armedAt is a clock reset, not a fast second press.
        if now >= armedAt, now - armedAt <= Self.window {
            armedAt = -Double.infinity; return .disconnect
        }
        armedAt = now
        return busy ? .stop : .ignore
    }
}
