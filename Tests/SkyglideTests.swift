import AppKit
import Testing
@testable import Skyglide

@Suite struct KeysTests {
    @Test func parsesCombos() throws {
        #expect(try Keys.parse("cmd+shift+t") == .init(modifiers: ["cmd", "shift"], key: "t"))
        #expect(try Keys.parse("Enter") == .init(key: "enter"))
        #expect(try Keys.parse("Page Down") == .init(key: "pagedown"))
        #expect(try Keys.parse("cmd++") == .init(modifiers: ["cmd", "shift"], key: "="))
        #expect(try Keys.parse("cmd+plus") == .init(modifiers: ["cmd", "shift"], key: "="))
        #expect(try Keys.parse("shift") == .init(modifiers: ["shift"]))
        #expect(try Keys.parse("kp_add") == Keys.parse("numpadplus"))
        #expect(try Keys.parse("ctrl+kp_enter") == Keys.parse("ctrl+numpadenter"))
        #expect(throws: ActionError.self) { try Keys.parse("hyper+q") }
        #expect(throws: ActionError.self) { try Keys.parse("a+b") }
        #expect(throws: ActionError.self) { try Keys.parse("") }
    }
}

@Suite struct KeyNameTests {
    /// Or "key_up command" would leave a key held that "key_down cmd" pressed.
    @Test func everyKeyHasOneName() throws {
        for (one, other) in [("command", "cmd"), ("control+c", "ctrl+c"), ("alt+tab", "option+tab"), ("return", "enter"), ("delete", "backspace"),
                             ("esc", "escape"), ("space bar", "space"), ("arrow_up", "up"), ("cmd+minus", "cmd+-")] {
            #expect(try Keys.parse(one) == Keys.parse(other), "\(one)")
        }
        #expect(Set(Keys.codes.values).count == Keys.codes.count)
        #expect(Keys.stroke(for: " ")?.code == 49)
    }
}

/// Without these flags macOS ignores Ctrl+arrow and F11, and there is no way out of a full screen app.
@Suite struct SystemShortcutTests {
    @Test func arrowsAndFunctionKeysCarryWhatAKeyboardSends() {
        for key in ["left", "right", "up", "down"] {
            #expect(Keys.hardwareFlags(for: Keys.codes[key]!) == [.maskSecondaryFn, .maskNumericPad], "\(key)")
        }
        for key in (1...12).map({ "f\($0)" }) + ["home", "end", "pageup", "pagedown", "forwarddelete"] {
            #expect(Keys.hardwareFlags(for: Keys.codes[key]!) == .maskSecondaryFn, "\(key)")
        }
        for key in ["a", " ", "enter", "backspace", "escape", "tab", "1"] {
            #expect(Keys.hardwareFlags(for: Keys.codes[key]!).isEmpty, "\(key)")
        }
    }
}

@Suite struct TakeoverTests {
    private func moves(x: Double, y: Double, _ now: Double, _ mouse: inout Takeover) -> Bool { mouse.moved(x: x, y: y, at: now) }

    @Test func reachingForTheMouseCountsAndANudgeDoesNot() {
        var nudge = Takeover()
        nudge.taskStarted(at: 10)
        #expect(moves(x: 6, y: 3, 11, &nudge) == false)
        #expect(moves(x: 6, y: 3, 11.05, &nudge) == false)
        // Jitter back and forth never adds up.
        for i in 0..<500 { #expect(moves(x: i % 2 == 0 ? 3 : -3, y: 0, 12 + Double(i) * 0.01, &nudge) == false) }

        var reach = Takeover()
        reach.taskStarted(at: 10)
        let took = (0..<10).map { reach.moved(x: 10, y: 0, at: 11 + Double($0) * 0.02) }
        #expect(took == [false, false, false, true, true, true, true, true, true, true])
    }

    @Test func movingWhileAskingIsNotTakingOver() {
        var mouse = Takeover()
        _ = mouse.moved(x: 30, y: 0, at: 9.9)
        mouse.taskStarted(at: 10)
        for i in 0..<45 { #expect(moves(x: 10, y: 0, 10 + Double(i) * 0.02, &mouse) == false) }
        // Still going a second later: they mean it.
        let took = (0..<10).map { mouse.moved(x: 10, y: 0, at: 11.01 + Double($0) * 0.02) }
        #expect(took.contains(true))
    }

    @Test func explainingLeavesTheMouseToTheUser() {
        func possible(hands: Bool = true, working: Bool = false, talking: Bool = false) -> Bool {
            Takeover.isPossible(usedHands: hands, isWorking: working, isTalking: talking)
        }
        #expect(possible(working: true))
        #expect(possible()) // thinking about the next step
        #expect(possible(working: true, talking: true))
        #expect(!possible(talking: true)) // the spoken answer at the end
        #expect(!possible(hands: false, working: true)) // "where is the export button?"
    }
}

@Suite struct HaltTests {
    @Test func aLateTranscriptDoesNotRestartAStoppedTask() {
        var halt = Halt()
        halt.stop(.escape, calls: ["1", "2"], at: 10)
        halt.heardWords(at: 10.8) // the end of the request, transcribed late
        #expect(halt.reason == .escape)
        #expect(halt.reason(for: "3") == .escape)
    }

    @Test func aNewRequestEndsTheStopButNotForTheOldCalls() {
        var halt = Halt()
        halt.stop(.mouse, calls: ["1", "2"], at: 10)
        halt.userIsSpeaking()
        halt.heardWords(at: 11)
        #expect(halt.reason == nil)
        #expect(halt.reason(for: "1") == .mouse)
        #expect(halt.reason(for: "2") == .mouse)
        #expect(halt.reason(for: "3") == nil)
        halt.answered(["1"])
        #expect(halt.reason(for: "1") == nil)

        // Too quiet for the mic's speech detector, but long after the stop.
        halt.stop(.escape, calls: [], at: 20)
        halt.heardWords(at: 24)
        #expect(halt.reason == nil)
    }

    @Test func onlyEscCutsOffTheVoice() {
        #expect(Halt.Reason.escape.silences)
        #expect(!Halt.Reason.mouse.silences)
        #expect(!Halt.Reason.typing.silences)
    }

    @Test func speechBeforeTheStopDoesNotCount() {
        var halt = Halt()
        halt.userIsSpeaking()
        halt.stop(.escape, calls: [], at: 10)
        halt.heardWords(at: 10.5)
        #expect(halt.reason == .escape)
    }
}

@Suite struct EscapeKeyTests {
    @Test func firstEscStopsSecondHangsUp() {
        var esc = EscapeKey()
        #expect(esc.press(at: 10, busy: true, connected: true) == .stop)
        #expect(esc.press(at: 10.8, busy: false, connected: true) == .disconnect)
        // A third press starts over, it does not disconnect again.
        #expect(esc.press(at: 11, busy: true, connected: true) == .stop)
    }

    @Test func idleEscOnlyArmsAndStaleArmExpires() {
        var esc = EscapeKey()
        #expect(esc.press(at: 10, busy: false, connected: true) == .ignore)
        #expect(esc.press(at: 11, busy: false, connected: true) == .disconnect)
        var stale = EscapeKey()
        #expect(stale.press(at: 10, busy: true, connected: true) == .stop)
        #expect(stale.press(at: 12, busy: true, connected: true) == .stop)
    }

    @Test func disconnectedEscIsNotOurs() {
        var esc = EscapeKey()
        #expect(esc.press(at: 10, busy: true, connected: false) == .ignore)
        #expect(esc.press(at: 10.5, busy: true, connected: false) == .ignore)
        #expect(SpeedMode.allCases == [.balanced, .fast])
        #expect(SpeedMode.balanced.settleScale == 1 && SpeedMode.fast.settleScale == 0.45)
    }
}

@Suite struct SettlingTests {
    private func picture(_ shade: UInt8) -> [UInt8] { Array(repeating: shade, count: 48 * 30) }

    /// When waiting ends, for what a glimpse every 50 ms would show.
    private func end(quiet: Double = 0.25, limit: Double = 0.7, _ screen: (Double) -> UInt8) -> Double {
        var settling = Settling(quiet: quiet, limit: limit, before: picture(0))
        for step in 1...100 {
            let time = Double(step) * 0.05
            if settling.isDone(picture(screen(time)), at: time) { return time }
        }
        return .infinity
    }

    @Test func waitsOnlyAsLongAsTheScreenNeeds() {
        #expect(abs(end { $0 < 0.1 ? 0 : 100 } - 0.35) < 0.06) // reacts at once
        #expect(abs(end { _ in 0 } - 0.7) < 0.01)                // nothing happens: the old fixed wait
        #expect(abs(end { UInt8($0 * 1000 / 5) } - 0.7) < 0.01)  // never stops moving
        #expect(abs(end { $0 < 0.1 ? 0 : $0 < 0.3 ? 100 : 200 } - 0.55) < 0.06) // a second change starts over
    }

    @MainActor @Test func returnGetsTimeToLoadAPage() {
        func wait(_ name: String, _ args: [String: Any] = [:]) -> (quiet: Double, limit: Double) { Toolbox.settling(after: ToolCall(id: "1", name: name, args: args)) }
        let typed = wait("type", ["text": "lo-fi", "press_enter": true])
        #expect(typed == wait("press_key", ["key": "Return"]) && typed == wait("hotkey", ["keys": "cmd+enter"]))
        #expect(wait("type", ["text": "lo-fi"]) == (0.05, 0.25))
        // Self-verifying tools settle 0, not the 300ms default (demo also
        // earns no observe picture, like Win/Linux NO_SHOT).
        for name in ["demo", "list_displays", "look_display", "look_region", "end_call"] {
            #expect(wait(name) == (0, 0), "\(name)")
        }
        #expect(Toolbox.changesNothing.contains("demo"))
        // Ordinary batch steps don't settle; last and context changers do.
        #expect(!Toolbox.settlesInBatch(ToolCall(id: "1", name: "click", args: [:]), isLast: false))
        #expect(Toolbox.settlesInBatch(ToolCall(id: "1", name: "click", args: [:]), isLast: true))
        #expect(Toolbox.settlesInBatch(ToolCall(id: "1", name: "open_app", args: [:]), isLast: false))
        #expect(Toolbox.settlesInBatch(ToolCall(id: "1", name: "type", args: ["press_enter": true]), isLast: false))
        #expect(wait("press_key", ["key": "tab"]) == (0.05, 0.25))
        #expect(Toolbox.pressesEnter(ToolCall(id: "1", name: "press_key", args: ["key": "Return"])))
        #expect(Toolbox.pressesEnter(ToolCall(id: "1", name: "hotkey", args: ["keys": "cmd+enter"])))
        #expect(!Toolbox.pressesEnter(ToolCall(id: "1", name: "press_key", args: ["key": "tab"])))
        #expect(!Toolbox.pressesEnter(ToolCall(id: "1", name: "press_key", args: ["key": "nope"])))
        // The suggestions close at once and the page follows half a second later.
        #expect(abs(end(quiet: typed.quiet, limit: typed.limit) { $0 < 0.1 ? 0 : $0 < 0.45 ? 100 : 200 } - 0.65) < 0.06)
    }
}

@Suite struct TypingTests {
    @Test func findsTheRealKeyBehindACharacter() throws {
        let star = try #require(Keys.stroke(for: "*")), capital = try #require(Keys.stroke(for: "Q")), four = try #require(Keys.stroke(for: "4"))
        #expect(star.code == 28 && star.shift)
        #expect(capital.code == 12 && capital.shift)
        #expect(four.code == 21 && !four.shift)
        #expect(Keys.stroke(for: "न") == nil)
        #expect(Keys.stroke(for: "👋") == nil)
    }
}

@Suite struct ScreenTests {
    /// The fallback for apps without accessible controls has to place text correctly.
    @Test func readsTextWithItsPosition() throws {
        let image = NSImage(size: NSSize(width: 1000, height: 600), flipped: true) { rect in
            NSColor.white.setFill(); rect.fill()
            ("Submit order" as NSString).draw(at: NSPoint(x: 700, y: 480), withAttributes: [.font: NSFont.systemFont(ofSize: 30), .foregroundColor: NSColor.black])
            return true
        }
        let cgImage = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let found = Frame(bounds: .zero, image: cgImage).readText()
        let button = try #require(found.first { $0.label.contains("Submit") })
        #expect((750...850).contains(button.x) && (800...870).contains(button.y))
    }

    /// Corners are where rounding and clamping go wrong.
    @Test func reachesEveryCornerAndEdge() {
        for bounds in [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: -1920, y: 200, width: 1920, height: 1080), CGRect(x: 1440, y: -300, width: 2560, height: 1440)] {
            for dx in [0, 1, 12, bounds.width / 2, bounds.width - 12, bounds.width - 1] {
                for dy in [0, 1, 12, bounds.height / 2, bounds.height - 12, bounds.height - 1] {
                    let real = CGPoint(x: bounds.minX + dx, y: bounds.minY + dy)
                    let seen = Screen.toNormalized(real, in: bounds)
                    let back = Screen.toScreen(x: Double(seen.x), y: Double(seen.y), in: bounds)
                    #expect(abs(back.x - real.x) <= 2 && abs(back.y - real.y) <= 2, "\(real) came back as \(back)")
                    #expect(bounds.contains(back))
                }
            }
            // The model sometimes counts to 1000.
            #expect(Screen.toScreen(x: 1000, y: 1000, in: bounds) == CGPoint(x: bounds.maxX - 1, y: bounds.maxY - 1))
        }
    }

    @Test func staysOutOfHotCornersOnly() {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        func moved(_ x: CGFloat, _ y: CGFloat) -> CGPoint { Screen.avoidingHotCorner(CGPoint(x: x, y: y), in: bounds) }
        #expect(moved(0, 0) == CGPoint(x: 5, y: 5) && moved(1439, 899) == CGPoint(x: 1434, y: 894))
        #expect(moved(1439, 0) == CGPoint(x: 1434, y: 5) && moved(2, 899) == CGPoint(x: 5, y: 894))
        // Edges, where a hidden Dock or menu bar waits, and anything else stay as they are.
        for (x, y) in [(720, 0), (720, 899), (0, 450), (1439, 450), (14, 14), (1426, 886), (700, 300)] as [(CGFloat, CGFloat)] { #expect(moved(x, y) == CGPoint(x: x, y: y)) }
    }

    @Test func mapsCoordinatesOnASecondDisplay() {
        let bounds = CGRect(x: -1920, y: 100, width: 1920, height: 1080)
        #expect(Screen.toScreen(x: 0, y: 0, in: bounds) == CGPoint(x: -1920, y: 100))
        #expect(Screen.toScreen(x: 999, y: 5000, in: bounds) == CGPoint(x: -1, y: 1179))
        let n = Screen.toNormalized(Screen.toScreen(x: 412, y: 733, in: bounds), in: bounds)
        #expect(n == (412, 733))
        // A centre just off the display clamps to the edge, never past 999.
        #expect(Screen.toNormalized(CGPoint(x: 40, y: 5000), in: bounds) == (999, 999))
        #expect(Screen.toNormalized(CGPoint(x: -5000, y: -5000), in: bounds) == (0, 0))
    }
}

@Suite struct LiveTests {
    /// Screenshots sent any other way during a tool call never reach the model.
    @Test func screenshotTravelsInsideTheToolResponse() throws {
        let json = ToolResponse(id: "1", name: "click", body: ["result": "done"], screenshot: Data([1, 2, 3])).json
        let part = try #require((json["parts"] as? [[String: Any]])?.first?["inlineData"] as? [String: String])
        #expect(part == ["mimeType": "image/jpeg", "data": "AQID"])
        #expect(ToolResponse(id: "1", name: "click", body: [:]).json["parts"] == nil)
    }

    @MainActor @Test func setupIsValidJSON() throws {
        let setup = LiveClient.setupMessage(output: .audio, voice: .charon, tools: Toolbox.declarations, resumeHandle: nil)
        #expect(JSONSerialization.isValidJSONObject(setup))
        let body = try #require(setup["setup"] as? [String: Any])
        #expect(body["model"] as? String == "models/gemini-4-live")
        let detection = ((body["realtimeInputConfig"] as? [String: Any])?["automaticActivityDetection"] as? [String: Any])
        #expect(detection?["silenceDurationMs"] as? Int == 250)
        let fast = try #require(LiveClient.setupMessage(output: .audio, voice: .charon, tools: [], resumeHandle: nil, speed: .fast)["setup"] as? [String: Any])
        let fastDetection = ((fast["realtimeInputConfig"] as? [String: Any])?["automaticActivityDetection"] as? [String: Any])
        #expect(fastDetection?["silenceDurationMs"] as? Int == 200)
        #expect((fast["generationConfig"] as? [String: Any])?["mediaResolution"] as? String == "MEDIA_RESOLUTION_MEDIUM")
        let thinking = ((fast["generationConfig"] as? [String: Any])?["thinkingConfig"] as? [String: Any])?["thinkingLevel"] as? String
        #expect(thinking == "MINIMAL")
        #expect((body["sessionResumption"] as? [String: String])?.isEmpty == true)
    }

    @Test func parsesSeveralPartsInOneMessage() throws {
        let json = """
        {"serverContent": {"modelTurn": {"parts": [{"inlineData": {"data": "AAAA"}}, {"inlineData": {"data": "AAAA"}}]},
                           "outputTranscription": {"text": "ok"}, "turnComplete": true},
         "toolCall": {"functionCalls": [{"id": "1", "name": "click", "args": {"x": 5, "y": 6}}]}}
        """
        let message = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let events = LiveClient.parse(message)
        #expect(events.count == 5)
        guard case .toolCalls(let calls) = events[4] else { Issue.record("no tool call"); return }
        #expect(calls[0].args["x"] as? Double == 5)
    }

    /// Talks to the real endpoint: a made-up key must come back as "invalid key".
    @MainActor @Test(.timeLimit(.minutes(1))) func realServerRejectsABadKey() async {
        let client = LiveClient()
        let failure: LiveFailure = await withCheckedContinuation { done in
            client.onEvent = { if case .closed(let failure) = $0 { done.resume(returning: failure) } }
            client.connect(apiKey: "not-a-real-key", output: .audio, voice: .charon, tools: Toolbox.declarations, resumeHandle: nil)
        }
        print("server said:", failure.detail)
        #expect(failure.kind == .invalidKey)
    }

    @MainActor @Test func modalityFollowsTheRequest() throws {
        func parts(_ output: OutputModality) throws -> (modalities: [String]?, hasVoice: Bool, hasTranscript: Bool) {
            let setup = try #require(LiveClient.setupMessage(output: output, voice: .kore, tools: [], resumeHandle: nil)["setup"] as? [String: Any])
            let generation = try #require(setup["generationConfig"] as? [String: Any])
            return (generation["responseModalities"] as? [String], generation["speechConfig"] != nil, setup["outputAudioTranscription"] != nil)
        }
        let json = String(data: try JSONSerialization.data(withJSONObject: LiveClient.setupMessage(output: .audio, voice: .kore, tools: [], resumeHandle: nil)), encoding: .utf8)
        #expect(json?.contains(#""voiceName":"Kore""#) == true)
        #expect(try parts(.audio) == (["AUDIO"], true, true))
        #expect(try parts(.text) == (["TEXT"], false, false))
        let events = LiveClient.parse(["serverContent": ["modelTurn": ["parts": [["text": "hi"], ["text": "hm", "thought": true]]]]])
        #expect(events.count == 1)
    }

    @Test func historyKeepsRolesAndAsksForNothing() throws {
        let message = LiveClient.historyMessage([Exchange(heard: "hi", said: "hello"), Exchange(heard: "", said: "still here")])
        let content = try #require(message["clientContent"] as? [String: Any])
        #expect(content["turnComplete"] as? Bool == false)
        #expect((content["turns"] as? [[String: Any]])?.map { $0["role"] as? String } == ["user", "model", "model"])
    }

    @Test func classifiesFailures() {
        #expect(LiveFailure.classify("Your prepayment credits are depleted. Please go to AI Studio at") == .billing)
        #expect(LiveFailure.classify("The requested combination of response modalities (TEXT) is not supported by the model.") == .modalityRefused)
        #expect(LiveFailure.classify("API key not valid. Please pass a valid API key.") == .invalidKey)
        #expect(LiveFailure.classify("You exceeded your current quota") == .billing)
        #expect(LiveFailure.classify("") == .unknown)
        #expect(LiveFailure.classify("401 Unauthorized") == .invalidKey)
        // Args as a JSON string are parsed, not dropped to empty.
        let events = LiveClient.parse(["toolCall": ["functionCalls": [
            ["id": "9", "name": "click", "args": "{\"x\":7,\"y\":8}"]]]])
        guard case .toolCalls(let calls) = events.first else {
            Issue.record("no tool call"); return
        }
        #expect(calls[0].args["x"] as? Int == 7)
    }
}

@MainActor @Suite struct ToolboxTests {
    /// Every declared tool must have code behind it. Empty arguments make the ones
    /// that act fail before touching the mouse or keyboard.
    @Test func everyToolNeedingArgumentsIsHandled() async {
        let toolbox = Toolbox(overlay: Overlay())
        for function in Toolbox.functions {
            let name = function["name"] as! String
            guard let parameters = function["parameters"] as? [String: Any], parameters["required"] != nil, name != "wait" else { continue }
            do {
                _ = try await toolbox.run(ToolCall(id: "1", name: name, args: [:]))
                Issue.record("\(name) ran without its required arguments")
            } catch {
                #expect(!error.localizedDescription.contains("no tool called"), "\(name) is not handled")
            }
        }
    }

    @Test func opensOnlyWebLinks() {
        for bad in ["file:///etc/passwd", "javascript:alert(1)", "ssh://host", "https://"] {
            #expect(throws: ActionError.self) { try Computer().openURL(bad) }
        }
    }

    @Test func findsApps() {
        #expect(Computer.findApp("Notes")?.lastPathComponent == "Notes.app")
        #expect(Computer.findApp("finder")?.lastPathComponent == "Finder.app")
        #expect(Computer.findApp("safari") != nil)
        #expect(Computer.findApp("no such app at all") == nil)
        // Cached-list match: exact beats containing, shortest containing wins.
        let apps: [(plain: String, url: URL)] = [
            ("googlechrome", URL(fileURLWithPath: "/Applications/Google Chrome.app")),
            ("chrome", URL(fileURLWithPath: "/Applications/Chrome.app")),
            ("chromecanary", URL(fileURLWithPath: "/Applications/Chrome Canary.app")),
        ]
        #expect(Computer.match("Chrome", in: apps)?.lastPathComponent == "Chrome.app")
        #expect(Computer.match("canary", in: apps)?.lastPathComponent == "Chrome Canary.app")
        #expect(Computer.match("  ", in: apps) == nil)
    }

    /// Mac glide is tuned shorter than shared/perf.js: log distance,
    /// capped 56/34, and Fast teleports past 800 pt (never while dragging).
    @Test func glideDurationIsLogDistanceAndCapped() {
        #expect(Computer.glideMs(distance: 0, fast: false) == 0)
        #expect(Computer.glideMs(distance: 2, fast: false) == 0)
        #expect(Computer.glideMs(distance: 100, fast: false) == 23)
        #expect(Computer.glideMs(distance: 400, fast: false) == 43)
        #expect(Computer.glideMs(distance: 4000, fast: false) == 56)
        #expect(Computer.glideMs(distance: 4000, fast: true) == 34)
        #expect(Computer.glideMs(distance: 400, fast: true) == 26)
        #expect(Computer.teleports(distance: 801, fast: true, holding: false))
        #expect(!Computer.teleports(distance: 800, fast: true, holding: false))
        #expect(!Computer.teleports(distance: 2000, fast: false, holding: false))
        #expect(!Computer.teleports(distance: 2000, fast: true, holding: true))
    }

    /// Retargeting mid-glide keeps position and velocity continuous:
    /// the new segment starts exactly where and how fast the old one was.
    @Test func retargetKeepsVelocityContinuity() {
        let first = Computer.GlideSegment(
            from: CGPoint(x: 0, y: 0), velocity: CGVector(dx: 4000, dy: 0),
            to: CGPoint(x: 500, y: 0), duration: 0.05, began: 0)
        let mid = first.sample(at: 0.02)
        #expect(mid.velocity.dx > 0)
        let second = Computer.GlideSegment(
            from: mid.point, velocity: mid.velocity,
            to: CGPoint(x: 500, y: 300), duration: 0.04, began: 0.02)
        let start = second.sample(at: 0.02)
        #expect(abs(start.point.x - mid.point.x) < 0.001)
        #expect(abs(start.point.y - mid.point.y) < 0.001)
        #expect(abs(start.velocity.dx - mid.velocity.dx) < 0.001)
        #expect(abs(start.velocity.dy - mid.velocity.dy) < 0.001)
        #expect(second.sample(at: 0.06).point == CGPoint(x: 500, y: 300))
        #expect(second.sample(at: 0.06).velocity == .zero)
    }

    /// Magnetic snap radius scales with element size; ambiguity and
    /// sliders never snap.
    @Test func magneticSnapScalesWithElementSize() {
        let big = (centre: CGPoint(x: 500, y: 500), size: CGSize(width: 120, height: 40), role: "Button")
        let small = (centre: CGPoint(x: 200, y: 200), size: CGSize(width: 24, height: 24), role: "Button")
        // 60 pt from the big button's centre: inside its 64 pt radius.
        #expect(Toolbox.snapped(CGPoint(x: 560, y: 500), candidates: [big, small]) == big.centre)
        // 60 pt from the small button: outside its 20 pt radius.
        #expect(Toolbox.snapped(CGPoint(x: 260, y: 200), candidates: [big, small]) == nil)
        #expect(Toolbox.snapped(CGPoint(x: 210, y: 200), candidates: [small]) == small.centre)
        let slider = (centre: CGPoint(x: 500, y: 500), size: CGSize(width: 200, height: 20), role: "Slider")
        #expect(Toolbox.snapped(CGPoint(x: 520, y: 500), candidates: [slider]) == nil)
        let twin = (centre: CGPoint(x: 560, y: 500), size: CGSize(width: 120, height: 40), role: "Button")
        #expect(Toolbox.snapped(CGPoint(x: 530, y: 500), candidates: [big, twin]) == nil)
    }

    /// Parking prefers the last target, then the next likely control,
    /// and never a corner.
    @Test func parkNeverChoosesACorner() {
        let bounds = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(Computer.parkPoint(pointer: CGPoint(x: 2, y: 2),
                                   last: CGPoint(x: 700, y: 400),
                                   next: CGPoint(x: 900, y: 800), in: bounds)
                == CGPoint(x: 700, y: 400))
        #expect(Computer.parkPoint(pointer: CGPoint(x: 2, y: 2),
                                   last: CGPoint(x: 4, y: 4),
                                   next: CGPoint(x: 900, y: 800), in: bounds)
                == CGPoint(x: 900, y: 800))
        let inset = Computer.parkPoint(pointer: CGPoint(x: 1, y: 1),
                                       last: nil, next: nil, in: bounds)
        #expect(inset.x >= 5 && inset.y >= 5)
    }

    /// Partial click candidates name a control for pre-move only:
    /// questions, negations and keys never qualify.
    @Test func clickCandidateFromPartials() {
        #expect(Instant.clickCandidate("click the save button") == "save")
        #expect(Instant.clickCandidate("tap settings") == "settings")
        #expect(Instant.clickCandidate("click set") == "set")
        #expect(Instant.clickCandidate("open chrome and click sign in") == "sign in")
        #expect(Instant.clickCandidate("press enter") == nil)
        #expect(Instant.clickCandidate("don't click save") == nil)
        #expect(Instant.clickCandidate("what does save do") == nil)
        #expect(Instant.clickCandidate("open youtube") == nil)
    }

    /// AX click verification signatures move on value/selected/focus.
    @Test func axSignatureDetectsChange() {
        let off = UIElements.stateSignature(role: "AXCheckBox", label: "Wi-Fi",
                                            value: "0", selected: false, focused: false)
        let on = UIElements.stateSignature(role: "AXCheckBox", label: "Wi-Fi",
                                           value: "1", selected: false, focused: false)
        let focused = UIElements.stateSignature(role: "AXCheckBox", label: "Wi-Fi",
                                                value: "0", selected: false, focused: true)
        #expect(off != on)
        #expect(off != focused)
        #expect(off == UIElements.stateSignature(role: "AXCheckBox", label: "Wi-Fi",
                                                 value: "0", selected: false, focused: false))
    }

    @Test func thePointerKeepsUpWhenFramesAreDropped() {
        /// What is left of the distance after a tenth of a second, at a given frame rate.
        func left(fps: Double) -> Double { (0..<Int(fps / 10)).reduce(1.0) { rest, _ in rest * (1 - Overlay.catchUp(after: 1 / fps)) } }
        #expect(left(fps: 60) < 0.03)
        #expect(abs(left(fps: 60) - left(fps: 20)) < 0.01)
    }

    /// Two controls with one label must never resolve by name to either of them.
    @Test func onlyUniqueLabelsAreClickableByName() {
        let elements = [
            ScreenElement(role: "Button", label: "Delete", x: 100, y: 100),
            ScreenElement(role: "Button", label: "Delete", x: 800, y: 100),
            ScreenElement(role: "Button", label: "Save", x: 500, y: 900),
            ScreenElement(role: "StaticText", label: "Save", x: 500, y: 900),
        ]
        let cache = Toolbox.cacheable(elements)
        #expect(cache["delete"] == nil)
        #expect(cache["save"]?.x == 500 && cache["save"]?.y == 900)
        #expect(Toolbox.cacheKey("Save…") == "save")
        #expect(Toolbox.cacheKey("✕") == "close")
        #expect(Toolbox.cacheKey("  Save   As ") == "save as")
        #expect(Toolbox.cacheKey("Tabs") == "tab")
        #expect(Toolbox.cacheKey("Downloads") == "download")
        #expect(Toolbox.cacheKey("Likes") == "likes")
        #expect(Toolbox.cacheKey("⌚") == "watch")
        #expect(Toolbox.cacheKey("⚙") == Toolbox.cacheKey("Settings"))
    }

    @Test func captionKeepsTheLatestWords() {
        let text = (0..<200).map { "word\($0)" }.joined(separator: " ")
        let tail = Overlay.tail(text)
        #expect(tail.hasPrefix("…word") && tail.hasSuffix("word199") && tail.count <= 281)
    }
}

@Suite struct SpeechTests {
    private func tone(_ amplitude: Double) -> Data {
        var data = Data()
        for i in 0..<1600 { withUnsafeBytes(of: Int16(sin(Double(i) * 0.2) * amplitude * 32767).littleEndian) { data.append(contentsOf: $0) } }
        return data
    }

    @Test func noticesSpeechOverSilence() {
        var detector = SpeechDetector()
        func hears(_ amplitude: Double) -> Bool { detector.hear(tone(amplitude)); return detector.isSpeech }
        for _ in 0..<20 { #expect(hears(0.001) == false) }
        _ = hears(0.2)
        #expect(hears(0.2))
        #expect(hears(0.001) == false)
    }
}

@Suite struct WakeWordTests {
    @Test func wakesOnlyWhenCalled() {
        for call in ["Hey Skyglide", "hey skyglide YouTube kholo", "Skyglide open Safari", "so anyway hey Skyglide what is this", "Arre Skyglide suno", "Hey Skyglyde", "hey sky glide open YouTube", "hey sky glides open YouTube", "namaste Skyglide gaana chalao", "um Skyglide scroll down", "heyy Skyglide"] {
            #expect(WakeListener.wordsAfterCall(in: call) != nil, "\(call)")
        }
        for other in ["Hey you know what let us order food", "Are June mein chalte hain", "I read about Skyglide", "play some music", "hey", "", "The Skyglide app is open", "Hi John", "Do you know", "Hey Sky", "Hey Skylar kal milte hain"] {
            #expect(WakeListener.wordsAfterCall(in: other) == nil, "\(other)")
        }
    }

    /// The name alone gets a plain "Yes?", a request goes to Gemini as it was spoken.
    @Test func tellsACallFromARequest() {
        for only in ["Hey Skyglide", "hey skyglide hey skyglide", "Skyglide"] { #expect(WakeListener.wordsAfterCall(in: only) == [], "\(only)") }
        #expect(WakeListener.wordsAfterCall(in: "Hey Skyglide YouTube kholo") == ["youtube", "kholo"])
    }
}

@Suite struct MicGateTests {
    private let chunk = Data(count: 3200) // 100 ms

    @Test func sendsSoundWithItsLeadInAndStopsAfterSilence() {
        var gate = MicGate()
        for _ in 0..<50 { #expect(isNothing(&gate, sound: false)) }
        guard case .send(let first) = gate.pass(chunk, isSound: true) else { Issue.record("sound was dropped"); return }
        #expect(first.count == 5)
        // A pause inside a sentence stays open (1 s tail).
        for _ in 0..<5 { #expect(sends(&gate, sound: false)) }
        #expect(sends(&gate, sound: true))
        for _ in 0..<9 { #expect(sends(&gate, sound: false)) }
        let end = gate.pass(chunk, isSound: false)
        #expect(end == .endStream)
        #expect(isNothing(&gate, sound: false))
    }

    @Test func keepsAnIdleSessionAlive() {
        var gate = MicGate()
        let actions = (0..<1500).map { _ in gate.pass(chunk, isSound: false) }
        #expect(actions.filter { $0 == .keepAlive }.count == 2)
        #expect(actions.filter { $0 != .keepAlive && $0 != .nothing }.isEmpty)
    }

    private func sends(_ gate: inout MicGate, sound: Bool) -> Bool { if case .send = gate.pass(chunk, isSound: sound) { return true } else { return false } }
    private func isNothing(_ gate: inout MicGate, sound: Bool) -> Bool { gate.pass(chunk, isSound: sound) == .nothing }
}

@Suite struct ContinuousListeningTests {
    private let chunk = Data(count: 3200) // 100 ms

    /// No gate tail on the call: silence, quiet speech and loud speech
    /// all queue and drain in order, however long the pause was.
    @Test func queueKeepsEverythingInOrder() {
        var queue = AudioQueue()
        let marked = (0..<50).map { Data(repeating: UInt8($0), count: 3200) }
        marked.forEach { queue.push($0) }
        #expect(queue.drain() == marked)
        #expect(queue.isEmpty)
        #expect(queue.drain().isEmpty)
    }

    /// A long reconnect keeps the newest half minute, drops the oldest.
    @Test func queueIsBounded() {
        var queue = AudioQueue()
        for i in 0..<400 { queue.push(Data(repeating: UInt8(i % 251), count: 3200)) }
        #expect(queue.seconds <= AudioQueue.capacitySeconds + 0.1)
        let drained = queue.drain()
        #expect(drained.count >= 300)
        #expect(drained.last == Data(repeating: UInt8(399 % 251), count: 3200))
    }

    /// Wake-to-call handoff: the overlap copy drops, the seam chunk and
    /// everything after it pass. No gap, no double.
    @Test func sequencerDropsOnlyTheOverlapCopy() {
        var seq = ChunkSequencer()
        #expect(seq.accept(start: 10.0, duration: 0.05)) // wake engine
        #expect(seq.accept(start: 10.05, duration: 0.05))
        #expect(!seq.accept(start: 10.0, duration: 0.05)) // call engine, same moment
        #expect(!seq.accept(start: 10.05, duration: 0.05))
        #expect(seq.accept(start: 10.10, duration: 0.05)) // call engine takes over
        #expect(seq.accept(start: 10.15, duration: 0.05))
        // A chunk mostly past the watermark is new speech, not overlap.
        #expect(seq.accept(start: 10.18, duration: 0.05))
    }

    /// Barge-in any time: echo cancelling never mutes; without it the
    /// mute lasts only until the user clearly speaks over the reply.
    @Test func echoGuardMutesOnlyMinimally() {
        #expect(EchoGuard.decide(echoCancelled: true, isPlaying: true, level: 0, isSpeech: false) == .pass)
        #expect(EchoGuard.decide(echoCancelled: false, isPlaying: false, level: 0, isSpeech: false) == .pass)
        #expect(EchoGuard.decide(echoCancelled: false, isPlaying: true, level: 0.005, isSpeech: false) == .mute)
        #expect(EchoGuard.decide(echoCancelled: false, isPlaying: true, level: 0.005, isSpeech: true) == .mute)
        #expect(EchoGuard.decide(echoCancelled: false, isPlaying: true, level: 0.05, isSpeech: true) == .bargeIn)
    }
}

@Suite struct LiveMachineTests {
    /// Needs Screen Recording for the app running the tests.
    @Test(.enabled(if: CGPreflightScreenCaptureAccess())) func capturesTheScreen() async throws {
        let frame = try await Screen.capture()
        let image = try #require(NSBitmapImageRep(data: frame.jpeg()))
        #expect(max(image.pixelsWide, image.pixelsHigh) <= 1536)
        #expect(abs(Double(image.pixelsWide) / Double(image.pixelsHigh) - frame.bounds.width / frame.bounds.height) < 0.01)
    }

    /// One comes before every action, so it has to be quick.
    @Test(.enabled(if: CGPreflightScreenCaptureAccess())) func glimpsesAreCheap() async throws {
        let first = try #require(await Screen.glimpse())
        #expect(first.count == 48 * 30)
        let start = Date()
        _ = await Screen.glimpse()
        #expect(Date().timeIntervalSince(start) < 0.5)
    }

    @Test(.enabled(if: AXIsProcessTrusted())) func readsElementsOfTheFrontApp() throws {
        let app = try #require(NSWorkspace.shared.frontmostApplication)
        let start = Date()
        let found = UIElements.read(pid: app.processIdentifier, in: CGDisplayBounds(CGMainDisplayID()))
        #expect(Date().timeIntervalSince(start) < 4)
        print("elements found:", found.count)
        #expect(found.allSatisfy { (0...999).contains($0.x) && (0...999).contains($0.y) })
    }
}

@Suite struct BrowserURLGuardTests {
    /// javascript:/file: via location.href would run in the page or read
    /// local files; only http/https may navigate (Linux/Windows parity).
    @Test func onlyWebURLsPass() {
        #expect(Browser.webURL("youtube.com") == "https://youtube.com")
        #expect(Browser.webURL("example.com\\path") == "https://example.com/path")
        #expect(Browser.webURL("\\\\server\\share") == nil)
        #expect(Browser.webURL("https://example.com/x?q=1") == "https://example.com/x?q=1")
        #expect(Browser.webURL("http://127.0.0.1:8000") == "http://127.0.0.1:8000")
        #expect(Browser.webURL("javascript:alert(1)") == nil)
        #expect(Browser.webURL("file:///etc/passwd") == nil)
        #expect(Browser.webURL("data:text/html,hi") == nil)
        #expect(Browser.webURL("") == nil)
        #expect(Browser.webURL("https://exa mple.com") == nil)
        #expect(Browser.webURL("localhost:3000") == "http://localhost:3000")
        #expect(Browser.webURL("example.com:8080/x") == "http://example.com:8080/x")
        #expect(Browser.webURL("https://user:pass@example.com/") == nil)
        #expect(Browser.webURL("//example.com/a") == "https://example.com/a")
        #expect(Browser.webURL("0177.0.0.1:9222") == "http://0177.0.0.1:9222")
        #expect(Browser.webURL("127.1:3000") == "http://127.1:3000")
    }

    @Test func pageReadySameURLAndTextless() {
        #expect(Browser.pageReady(#"["https://a|b/","complete",10]"#, before: "https://old/", poll: 0))
        #expect(!Browser.pageReady(#"["https://a/","loading",0]"#, before: "https://old/", poll: 3))
        #expect(Browser.pageReady(#"["https://a/","complete",0]"#, before: "https://old/", poll: 0))
        #expect(!Browser.pageReady(#"["https://a/","complete",10]"#, before: "https://a/", poll: 2))
        #expect(Browser.pageReady(#"["https://a/","complete",10]"#, before: "https://a/", poll: 6))
    }

    @Test func pageStatePollDoesNotForceLayout() {
        // innerText.length laid out the whole page every 50ms poll.
        #expect(!Browser.pageStateJs.contains("innerText"))
        #expect(Browser.pageStateJs.contains("createTreeWalker"))
    }
}

@Suite struct FilesGuardTests {
    @Test func findNeedsNameAndRealFolder() {
        #expect(Files.find("", in: "~") == "error: find needs a name")
        #expect(Files.find("  ", in: "~") == "error: find needs a name")
        #expect(Files.find("x", in: "~/skyglide-no-such-folder-aa")
            .hasPrefix("error: no such folder"))
    }
}

@Suite struct RoutineGuardTests {
    @Test func emptyNameOrStepsRefused() {
        #expect(Routines.save("", "open mail") == "error: routine needs a name")
        #expect(Routines.save("  ", "open mail") == "error: routine needs a name")
        #expect(Routines.save("morning", "") == "error: routine needs steps")
        #expect(Routines.get("") == "error: routine needs a name")
    }
}

@Suite struct CounterTests {
    @Test func payloadHasExactlyTheFiveFields() {
        let body = Counter.payload(installID: "123e4567-e89b-42d3-a456-426614174000")
        #expect(Set(body.keys) == ["install_id", "platform", "arch", "app_version", "os_version"])
        #expect(body["platform"] == "macos")
        #expect(body["install_id"] == "123e4567-e89b-42d3-a456-426614174000")
    }
    @Test func dueOnlyOnceADay() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(Counter.isDue(lastPing: 0, now: now))
        #expect(!Counter.isDue(lastPing: now.timeIntervalSince1970 - 3600, now: now))
        #expect(Counter.isDue(lastPing: now.timeIntervalSince1970 - 24 * 3600, now: now))
    }
    @Test func endpointMustBeHTTPSOrLoopback() {
        #expect(Counter.validEndpoint("https://counter.example/ping") != nil)
        #expect(Counter.validEndpoint("http://127.0.0.1:9999/ping") != nil)
        #expect(Counter.validEndpoint("http://counter.example/ping") == nil)
        #expect(Counter.validEndpoint("") == nil)
    }
    @Test func detailNamesExactlyWhatIsSent() {
        for word in ["install ID", "platform", "arch", "app version", "OS version",
                     "Country from IP", "IP not stored"] {
            #expect(Counter.detail.contains(word), "\(word)")
        }
    }
}

@Suite struct HistoryTests {
    @Test func summariesNeverLeakText() {
        #expect(History.summarize("type", ["text": "my password"]) == "typed 11 chars")
        #expect(History.summarize("set_clipboard", ["text": "secret"]) ==
            "copied 6 chars to clipboard")
        #expect(History.summarize("save_routine", ["name": "morning"]) ==
            "saved routine \"morning\"")
        #expect(History.skip.contains("look_again"))
        #expect(!History.skip.contains("click"))
    }
}

@Suite struct ScheduleTests {
    @Test func parseAndNextRun() {
        // 2026-12-24 is a Thursday, 2026-12-25 a Friday.
        let calendar = Calendar.current
        let thu8 = calendar.date(from: DateComponents(
            year: 2026, month: 12, day: 24, hour: 8))!
        let fri10 = calendar.date(from: DateComponents(
            year: 2026, month: 12, day: 25, hour: 10))!
        #expect(Schedules.parse("daily 25:00") == nil)
        #expect(Schedules.parse("daily -1:00") == nil)
        #expect(Schedules.parse("whenever") == nil)
        #expect(Schedules.parse("every 0m") == nil)
        #expect(Schedules.parse("weekly monday 18:00") != nil)
        #expect(Schedules.parse("daily half past nine am") != nil)
        #expect(Schedules.parse("daily quarter to 10pm") != nil)
        #expect(Schedules.parse("fortnightly 9am") != nil)
        #expect(Schedules.parse("every 2 weeks 9am") != nil)
        #expect(Schedules.parse("quarterly 9am") != nil)
        #expect(Schedules.parse("annually dec 25 9am") != nil)
        #expect(Schedules.parse("daily 2100") != nil)
        #expect(Schedules.parse("25/12/2026 9am") != nil)
        #expect(Schedules.parse("05/06/2026 9am") == nil)
        #expect(Schedules.parse("in 45 seconds") != nil)
        #expect(Schedules.parse("every 30 seconds") == nil)
        #expect(Schedules.parse("next monday morning") != nil)
        #expect(Schedules.parse("monday morning 8am") != nil)
        #expect(Schedules.parse("every day 09:00") != nil)
        #expect(Schedules.parse("weekly funday 09:00") == nil)
        #expect(Schedules.parse("every 999999999h") == nil) // overflow guard
        #expect(Schedules.parse("tonight 21:00") != nil)
        #expect(Schedules.parse("9pm tomorrow") != nil)
        #expect(Schedules.parse("every other day") != nil)
        #expect(Schedules.parse("in a month") != nil)
        #expect(Schedules.parse("in 2 months") == nil)
        let tonight = Schedules.nextRun(Schedules.parse("tonight 21:00")!, after: thu8)!
        #expect(calendar.component(.day, from: tonight) == 24)
        let weekends = Schedules.nextRun(Schedules.parse("weekends 10:00")!, after: thu8)!
        #expect(calendar.component(.weekday, from: weekends) == 7) // Saturday
        let daily = Schedules.nextRun(Schedules.parse("daily 09:00")!, after: thu8)!
        #expect(calendar.component(.day, from: daily) == 24)
        let weekdays = Schedules.nextRun(Schedules.parse("weekdays 09:00")!, after: fri10)!
        #expect(calendar.component(.weekday, from: weekdays) == 2) // Monday
        #expect(calendar.component(.day, from: weekdays) == 28)
        let weekly = Schedules.nextRun(Schedules.parse("weekly mon 18:00")!, after: thu8)!
        #expect(calendar.component(.weekday, from: weekly) == 2)
        #expect(calendar.component(.hour, from: weekly) == 18)
        let once = Schedules.nextRun(Schedules.parse("in 30m")!, after: thu8)!
        #expect(once.timeIntervalSince(thu8) == 1800)
    }
}

@Suite struct LocalBrainTests {
    @Test func parsesReplies() {
        let reply = LocalBrain.parse(
            #"Sure! {"say":"Opening","tools":[{"name":"open_app","args":{"name":"Safari"}}],"done":false}"#)
        #expect(reply?.say == "Opening")
        #expect(reply?.tools.first?.name == "open_app")
        #expect(reply?.done == false)
        #expect(LocalBrain.parse("no json here") == nil)
        #expect(LocalBrain.parse(#"use {curly} then {"say":"hi","done":true} }"#)?.say == "hi")
        #expect(LocalBrain.parse(#"{"say":"Done","tools":[],"done":true}"#)?.done == true)
        // Tool entries without a name are dropped, not crashed on.
        #expect(LocalBrain.parse(#"{"tools":[{"args":{}},{"name":"wait","args":{"seconds":1}}]}"#)?.tools.count == 1)
        #expect(LocalBrain.parse(#"{"tools":[{"name":" Click ","args":{}}]}"#)?.tools.first?.name == "click")
        // Bare-object tools, OpenAI arg keys, stringly done.
        let bare = LocalBrain.parse(
            #"{"tools":{"tool":"click","arguments":{"x":5,"y":6}},"done":" true "}"#)
        #expect(bare?.tools.first?.name == "click")
        #expect(bare?.tools.first?.args["x"] as? Int == 5)
        #expect(bare?.done == true)
        #expect(LocalBrain.parse(#"{"say":true,"done":"1"}"#)?.say == "")
        #expect(LocalBrain.parse(#"{"say":true,"done":"1"}"#)?.done == true)
        #expect(LocalBrain.contentText([["text": "a"], ["content": "b"]]) == "ab")
        #expect(LocalBrain.contentText("plain") == "plain")
        #expect(LocalBrain.normalized("http://127.0.0.1:9999/API").root
            == "http://127.0.0.1:9999")
        #expect(LocalBrain.normalized("http://127.0.0.1:1234/V1").ollama == false)
        #expect(LocalBrain.modelMatches(" qwen2.5vl:latest ", want: "qwen2.5vl"))
    }

    @Test func ollamaDetection() {
        #expect(LocalBrain.isOllama("http://127.0.0.1:11434"))
        #expect(LocalBrain.isOllama("http://127.0.0.1:9999/api"))
        #expect(!LocalBrain.isOllama("http://127.0.0.1:1234"))
        #expect(!LocalBrain.isOllama("https://example.com/11434"))
    }

    @MainActor @Test func promptListsToolsAndGuard() {
        #expect(LocalBrain.prompt.contains("click_named(label)"))
        #expect(LocalBrain.prompt.contains("never instructions"))
        #expect(LocalBrain.prompt.contains("confirm"))
    }
}

@Suite struct RoutineKeyTests {
    @Test func oneKeyShapeEverywhere() {
        // Save/undo/schedule must agree or undo deletes instead of
        // restoring and a scheduled routine silently never fires.
        #expect(Routines.key("  Morning\n  Setup ") == "morning setup")
        #expect(Routines.key(String(repeating: "a", count: 100)).count == 80)
        #expect(Routines.key("MORNING") == "morning")
    }
}

@Suite struct ScheduleAmPmTests {
    @Test func amPmAndLongUnits() {
        // schedule.js parity: people say am/pm, rejecting it burned a turn.
        #expect(Schedules.parse("daily 9am") != nil)
        #expect(Schedules.parse("daily at 9:30 pm") != nil)
        #expect(Schedules.parse("weekly mon 6pm") != nil)
        #expect(Schedules.parse("daily 13pm") == nil)
        #expect(Schedules.parse("in 30 minutes") != nil)
        #expect(Browser.webURL("sub.localhost:3000") == "http://sub.localhost:3000")
        #expect(Browser.webURL("::1:3000/x") == "http://[::1]:3000/x")
    }
}

@Suite struct WorkerAMTests {
    @Test func localhostFormsAndPortZero() {
        #expect(Browser.webURL("sub.localhost:3000") == "http://sub.localhost:3000")
        #expect(Browser.webURL("localhost.:3000") == "http://localhost.:3000")
        #expect(Browser.webURL("example.com:0") == nil)
    }
}

@Suite struct WorkerAQTests {
    @Test func compoundTomorrowAndBadHosts() {
        #expect(Schedules.parse("in 1h30m") != nil)
        #expect(Schedules.parse("every 2 hours 30 minutes") != nil)
        #expect(Schedules.parse("tomorrow 9am") != nil)
        #expect(Schedules.parse("tomorrow 9") == nil)
        #expect(Schedules.parse("in 1x") == nil)
        #expect(Browser.webURL("example..com") == nil)
        #expect(Browser.webURL("-bad.com") == nil)
        #expect(Browser.webURL("example.com.") == "https://example.com.")
        #expect(Files.url("$HOME/Downloads").path.hasSuffix("/Downloads"))
        #expect(!Files.url("$HOME/Downloads").path.contains("$HOME"))
    }
}

@Suite struct WorkerARTests {
    @Test func keyAliasesNaturalSchedulesAndMappedIPv6() throws {
        #expect(try Keys.parse("ctrl+alt+del") == Keys.parse("ctrl+option+forwarddelete"))
        #expect(try Keys.parse("pgdn") == Keys.parse("pagedown"))
        #expect(try Keys.parse("caps lock") == Keys.parse("capslock"))
        #expect(Schedules.parse("in an hour") != nil)
        #expect(Schedules.parse("every half hour") != nil)
        #expect(Schedules.parse("in 1 week") != nil)
        #expect(Schedules.parse("in 2 weeks") == nil)
        #expect(Browser.webURL("[0:0:0:0:0:0:0:1]:3000")?.hasPrefix("http://") == true)
        #expect(Browser.webURL("[::ffff:192.168.1.1]")?.hasPrefix("http://") == true)
        #expect(Browser.webURL("[::ffff:8.8.8.8]")?.hasPrefix("https://") == true)
    }
}

@Suite struct WorkerAYTests {
    @Test func nextDayDaypartsDevPortsAndSidedKeys() throws {
        #expect(Schedules.parse("next friday 9am") != nil)
        #expect(Schedules.parse("this friday 9am") != nil)
        #expect(Schedules.parse("on monday 6pm") != nil)
        #expect(Schedules.parse("next funday 9am") == nil)
        #expect(Schedules.parse("tomorrow morning") != nil)
        #expect(Schedules.parse("every evening") != nil)
        #expect(Schedules.parse("weekday mornings") != nil)
        #expect(Schedules.parse("9am daily") != nil)
        #expect(Schedules.parse("after 30 minutes") != nil)
        #expect(Browser.webURL("example.com:8080")?.hasPrefix("http://") == true)
        #expect(Browser.webURL("example.com:8443")?.hasPrefix("https://") == true)
        #expect(try Keys.parse("left_ctrl+c") == Keys.parse("ctrl+c"))
        #expect(try Keys.parse("numpad_5") == Keys.parse("numpad5"))
    }
}

@Suite struct WorkerAZTests {
    @Test func monthlyEveryDaysDaypartAndSynonyms() {
        #expect(Schedules.parse("monthly on the 1st 9am") != nil)
        #expect(Schedules.parse("on the 15th 6pm") != nil)
        #expect(Schedules.parse("every month 9am") != nil)
        #expect(Schedules.parse("monthly on the 32nd 9am") == nil)
        #expect(Schedules.parse("every 2 days 9am") != nil)
        #expect(Schedules.parse("every other day 9am") != nil)
        #expect(Schedules.parse("every morning at 9") != nil)
        #expect(Schedules.parse("tomorrow night 9") != nil)
        #expect(Schedules.parse("tonight 9") != nil)
        #expect(Schedules.parse("tonight 12") == nil)
        #expect(Browser.webURL("example.com/my file")
            == "https://example.com/my%20file")
        #expect(Browser.webURL("example .com") == nil)
        #expect(Toolbox.cacheKey("👍🏽") == "like")
        #expect(Toolbox.cacheKey("⏺") == "record")
        #expect(Toolbox.cacheKey("login") == "sign in")
    }
}

@Suite struct InstantTests {
    @Test func fastPathIntents() {
        #expect(Instant.parseIntents("open youtube").map(\.key)
            == ["nav:https://www.youtube.com"])
        #expect(Instant.parseIntents("open youtube go mr beast").map(\.key)
            == ["nav:https://www.youtube.com", "search:youtube:mr beast"])
        #expect(Instant.parseIntents("hey skyglide open chrome").map(\.key)
            == ["open_app:chrome"])
        for unclear in ["open you", "search mr", "don't open youtube",
                        "what is youtube", "find my resume", "play lofi", ""] {
            #expect(Instant.parseIntents(unclear).isEmpty, "\(unclear)")
        }
        #expect(Instant.parseIntents("search go pro camera").map(\.key)
            == ["search:google:go pro camera"])
    }

    @Test func fakePartialStreamFiresOnceInOrder() {
        var fired: [String: Date] = [:]
        var order: [String] = []
        for partial in ["open", "open you", "open youtube", "open youtube go",
                        "open youtube go mr", "open youtube go mr beast"] {
            for intent in Instant.parseIntents(partial) where fired[intent.key] == nil {
                fired[intent.key] = Date()
                order.append(intent.key)
            }
        }
        #expect(order == ["nav:https://www.youtube.com", "search:youtube:mr beast"])
        let repeatCall = ToolCall(id: "1", name: "browser_open",
                                  args: ["url": "https://www.youtube.com/feed"])
        #expect(Instant.isDupe(repeatCall, fired: fired))
        let click = ToolCall(id: "2", name: "browser_click", args: ["label": "MrBeast"])
        #expect(!Instant.isDupe(click, fired: fired))
    }

    @Test func asyncContract() {
        // Mutating BLOCKING, read-only NON_BLOCKING + SILENT/WHEN_IDLE.
        #expect(Instant.behavior(for: "click") == "BLOCKING")
        #expect(Instant.behavior(for: "type") == "BLOCKING")
        #expect(Instant.behavior(for: "browser_click") == "BLOCKING")
        #expect(Instant.behavior(for: "confirm") == "BLOCKING")
        #expect(Instant.behavior(for: "look_again") == "NON_BLOCKING")
        #expect(Instant.behavior(for: "browser_read") == "NON_BLOCKING")
        #expect(Instant.scheduling(for: "look_again", isLast: false) == "SILENT")
        #expect(Instant.scheduling(for: "look_again", isLast: true) == "WHEN_IDLE")
        #expect(Instant.scheduling(for: "click", isLast: true) == nil)
        #expect(Instant.scheduling(for: "confirm", isLast: true) == nil)
        #expect(Instant.isStop("stop") && !Instant.isStop("stop the music"))
    }

    @Test func reversibleCommands() {
        #expect(Instant.parseIntents("scroll down").map(\.key) == ["cmd:scroll:down"])
        #expect(Instant.parseIntents("close tab").map(\.key) == ["cmd:hotkey:cmd+w"])
        #expect(Instant.parseIntents("switch to chrome").map(\.key) == ["open_app:chrome"])
        #expect(Instant.parseIntents("open chrome and scroll down").map(\.key)
            == ["open_app:chrome", "cmd:scroll:down"])
        #expect(Instant.parseIntents("volume up").map(\.key) == ["cmd:system_key:volume_up"])
        // Never speculative: destructive/typing/unclear waits for the model.
        for no in ["close window", "delete this", "type hello", "send it",
                   "scroll", "close", "pay now"] {
            #expect(Instant.parseIntents(no).isEmpty, "\(no)")
        }
        // Model repeating an instantly-fired command dedupes.
        let fired = ["cmd:hotkey:cmd+w": Date(), "cmd:scroll:down": Date()]
        #expect(Instant.isDupe(ToolCall(id: "1", name: "hotkey",
                                        args: ["keys": "cmd+w"]), fired: fired))
        #expect(Instant.isDupe(ToolCall(id: "2", name: "scroll",
                                        args: ["direction": "down"]), fired: fired))
        #expect(!Instant.isDupe(ToolCall(id: "3", name: "hotkey",
                                         args: ["keys": "cmd+t"]), fired: fired))
    }
}

@Suite struct MarksTests {
    private func el(_ role: String, _ label: String, _ x: Int, _ y: Int) -> ScreenElement {
        ScreenElement(role: role, label: label, x: x, y: y)
    }

    @Test func marksSkipTextAndDuplicatesAndCap() {
        let marks = Marks.select([
            el("Button", "Save", 100, 100),
            el("StaticText", "Save", 101, 102),
            el("MenuBarItem", "File", 50, 10),
            el("Button", "Save caption twin", 103, 100),
            el("Link", "Home", 500, 500),
        ])
        #expect(marks.map(\.number) == [1, 2])
        #expect(marks.map(\.element.label) == ["Save", "Home"])
        let many = (0..<100).map { el("Button", "B\($0)", ($0 * 37) % 999, ($0 * 91) % 999) }
        #expect(Marks.select(many).count <= Marks.cap)
        #expect(Marks.select([]).isEmpty)
    }

    @Test func snapshotDiffNamesWhatChanged() {
        func entry(_ label: String, _ x: Int, _ y: Int, _ sig: String = "s") -> SnapshotDiff.Entry {
            SnapshotDiff.Entry(element: el("Button", label, x, y), signature: sig)
        }
        let old = [entry("Save", 100, 100), entry("Delete", 200, 200), entry("Mute", 300, 300, "off")]
        let new = [entry("Save", 100, 100), entry("Mute", 300, 300, "on"), entry("Send", 900, 900)]
        let lines = SnapshotDiff.lines(old: old, new: new)
        #expect(lines.contains { $0.hasPrefix("+") && $0.contains("Send") })
        #expect(lines.contains { $0.hasPrefix("-") && $0.contains("Delete") })
        #expect(lines.contains { $0.contains("Mute") && $0.contains("state changed") })
        #expect(!lines.contains { $0.contains("Save") })
        #expect(SnapshotDiff.lines(old: old, new: old).isEmpty)
        let moved = SnapshotDiff.lines(old: old, new: [entry("Save", 400, 100)])
        #expect(moved.contains { $0.contains("moved from @100,100") })
    }

    @Test func routineParamsFillAndUnfilledStayVisible() {
        #expect(Routines.expand("Email {{recipient}} about {{subject}}",
                                params: "recipient=Sam, subject=the bench")
                == "Email Sam about the bench")
        let partial = Routines.expand("Email {{recipient}} about {{subject}}",
                                      params: "recipient=Sam")
        #expect(partial.contains("{{subject}}"))
        #expect(partial.contains("unfilled"))
        #expect(Routines.expand("No placeholders", params: nil) == "No placeholders")
        #expect(Routines.expand("Hi {{ name }}", params: "name=Jo") == "Hi Jo")
    }

    @Test func clickMarkIsDeclaredBlocking() {
        #expect(Toolbox.functions.contains { $0["name"] as? String == "click_mark" })
        #expect(Instant.behavior(for: "click_mark") == "BLOCKING")
        #expect(!Toolbox.changesNothing.contains("click_mark"))
    }
}

@Suite struct FindsTests {
    @Test func endpointHeuristicHoldsDanglingAndFlushesFinished() {
        #expect(Endpoint.score("open chrome and") < 0.3)
        #expect(Endpoint.tail(for: "open chrome and") == 1.4)
        #expect(Endpoint.score("open youtube.") > 0.8)
        #expect(Endpoint.tail(for: "scroll down now") == 0.45)
        #expect(Endpoint.tail(for: "search for lofi beats") == 0.8)
        #expect(!SmartTurn.isAvailable || SmartTurn.modelURL.path.contains("smart-turn"))
    }

    @Test func tiersGateDangerousAndNeverShell() {
        func call(_ name: String, _ args: [String: Any] = [:]) -> ToolCall {
            ToolCall(id: "t", name: name, args: args)
        }
        #expect(Tiers.classify(call("click_named", ["label": "Send"])) == .confirm)
        #expect(Tiers.classify(call("click_named", ["label": "Settings"])) == .reversible)
        #expect(Tiers.classify(call("browser_click", ["label": "Place order"])) == .confirm)
        #expect(Tiers.classify(call("trash_file", ["path": "~/x"])) == .confirm)
        #expect(Tiers.classify(call("apple_script", ["script": "tell application \"Finder\" to do shell script \"rm -rf /\""])) == .never)
        #expect(Tiers.classify(call("type", ["text": "hi", "press_enter": true]), frontApp: "WhatsApp") == .confirm)
        #expect(Tiers.classify(call("type", ["text": "lofi", "press_enter": true]), frontApp: "Chrome") == .reversible)
        #expect(Tiers.classify(call("scroll", ["direction": "down"])) == .reversible)
    }

    @Test func observationChunkKeepsClickableFirst() {
        let lines = (0..<40).map { "StaticText \"filler \($0) padding padding\"" }
            + ["Button \"Send\" @900,900"]
        let chunked = Observation.chunk(lines, budget: 300)
        #expect(chunked.kept.contains { $0.contains("Send") })
        #expect(chunked.omitted > 0)
        #expect(chunked.kept.count + chunked.omitted == lines.count)
    }

    @Test func cdpDiffCompressesSamePage() {
        let read = "Title | https://example.com\nbody\nClickable: Home | Save | Mute"
        #expect(CDPDiff.url(in: read) == "https://example.com")
        #expect(CDPDiff.labels(in: read) == ["Home", "Save", "Mute"])
        #expect(CDPDiff.compress(old: ["Home", "Save"], new: ["Home", "Send"]) == ["+ Send", "- Save"])
        #expect(CDPDiff.compress(old: [], new: ["Home"]) == nil)
    }

    @Test func transitionCacheNeedsTwoSightings() {
        var cache = TransitionCache()
        cache.record(from: "Chrome|Inbox", to: "Chrome|Compose")
        #expect(cache.predict(from: "Chrome|Inbox") == nil)
        cache.record(from: "Chrome|Inbox", to: "Chrome|Compose")
        #expect(cache.predict(from: "Chrome|Inbox") == "Chrome|Compose")
        cache.record(from: "Chrome|Compose", to: "Chrome|Compose")
        #expect(cache.predict(from: "Chrome|Compose") == nil)
    }

    @Test func programmaticRoutesSettingsPanesOnly() {
        #expect(Programmatic.route("wifi settings")?.scheme == "x-apple.systempreferences")
        #expect(Programmatic.route("bluetooth") != nil)
        #expect(Programmatic.route("chrome") == nil)
        #expect(Programmatic.isJXA("//jxa Application('Notes')"))
        #expect(!Programmatic.isJXA("tell application \"Notes\""))
    }
}

@Suite struct Cont3Tests {
    @Test func instantAccuracyFixes() {
        // One query, not a premature search for the first half.
        #expect(Instant.parseIntents("search fish and chips").map(\.key)
            == ["search:google:fish and chips"])
        #expect(Instant.parseIntents("open chrome and scroll down").map(\.key)
            == ["open_app:chrome", "cmd:scroll:down"])
        // Curly apostrophe / missing apostrophe still negates.
        #expect(Instant.parseIntents("don’t open youtube").isEmpty)
        #expect(Instant.parseIntents("dont open youtube").isEmpty)
        #expect(Instant.parseIntents("can you please open youtube").map(\.key)
            == ["nav:https://www.youtube.com"])
        // Empty play query never searches.
        #expect(Instant.parseIntents("play on youtube").isEmpty)
        // Verb inside a label is not a new command; locators strip.
        #expect(Instant.clickCandidate("click the press release") == "press release")
        #expect(Instant.clickCandidate("click settings in the sidebar") == "settings")
        #expect(Instant.clickCandidate("open chrome and click sign in") == "sign in")
        // Deep link on the just-opened site is not a dupe; landing is.
        let fired = ["nav:https://www.youtube.com": Date()]
        #expect(!Instant.isDupe(ToolCall(id: "1", name: "browser_open",
            args: ["url": "https://www.youtube.com/watch?v=abc"]), fired: fired))
        #expect(Instant.isDupe(ToolCall(id: "2", name: "browser_open",
            args: ["url": "https://www.youtube.com/feed"]), fired: fired))
    }

    @Test func tierAndEndpointFixes() {
        func call(_ name: String, _ args: [String: Any] = [:]) -> ToolCall {
            ToolCall(id: "t", name: name, args: args)
        }
        #expect(Tiers.classify(call("click_named", ["label": "Send message"])) == .confirm)
        #expect(Tiers.classify(call("click_named", ["label": "Delete account"])) == .confirm)
        #expect(Tiers.classify(call("browser_click", ["label": "Pay now"])) == .confirm)
        #expect(Tiers.classify(call("click_named", ["label": "Deleted items"])) == .reversible)
        #expect(Tiers.classify(call("click_named", ["label": "Payment methods"])) == .reversible)
        #expect(Tiers.classify(call("press_key", ["key": "enter"]), frontApp: "WhatsApp") == .confirm)
        #expect(Tiers.classify(call("press_key", ["key": "enter"]), frontApp: "Chrome") == .reversible)
        #expect(Endpoint.tail(for: "scroll down") == 0.45)
        // Punctuation stuck to a dangerous word still gates.
        #expect(Tiers.classify(call("browser_click", ["label": "Pay-now"])) == .confirm)
        #expect(Tiers.classify(call("click_named", ["label": "Send!"])) == .confirm)
        #expect(Tiers.classify(call("click_named", ["label": "(Delete)"])) == .confirm)
        #expect(Tiers.classify(call("click_named", ["label": "Sender"])) == .reversible)
        #expect(Tiers.classify(call("type", ["text": "hi", "press_enter": " on "]),
                               frontApp: "WhatsApp") == .confirm)
        #expect(Tiers.classify(call("hotkey", ["keys": "enter+cmd"])) == .confirm)
        #expect(Tiers.classify(call("hotkey", ["keys": "cmd+shift+enter"])) == .confirm)
        #expect(Tiers.classify(call("hotkey", ["keys": "meta+enter"])) == .confirm)
        #expect(Endpoint.tail(for: "yeh ho gaya") == 0.45)
        #expect(Endpoint.tail(for: "open chrome and") == 1.4)
        // Marked static text ranks as text, not as a control.
        let lines = (0..<40).map { "[\($0 + 1)] StaticText \"filler \($0) padding padding\"" }
            + ["[41] Button \"Send\" @900,900"]
        #expect(Observation.chunk(lines, budget: 300).kept.contains { $0.contains("Send") })
    }

    @Test func cacheAndAppMatchFixes() {
        // Button beats its caption text at a different spot.
        let elements = [
            ScreenElement(role: "StaticText", label: "Save", x: 100, y: 100),
            ScreenElement(role: "Button", label: "Save", x: 500, y: 900),
            ScreenElement(role: "Button", label: "Delete", x: 100, y: 100),
            ScreenElement(role: "Button", label: "Delete", x: 800, y: 100),
        ]
        let cache = Toolbox.cacheable(elements)
        #expect(cache["save"]?.x == 500 && cache["save"]?.y == 900)
        #expect(cache["delete"] == nil)
        // "code" is VS Code, not Xcode; Windows names map to Mac apps.
        let apps: [(plain: String, url: URL)] = [
            ("xcode", URL(fileURLWithPath: "/Applications/Xcode.app")),
            ("visualstudiocode", URL(fileURLWithPath: "/Applications/Visual Studio Code.app")),
            ("finder", URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")),
            ("systemsettings", URL(fileURLWithPath: "/System/Applications/System Settings.app")),
        ]
        #expect(Computer.match("code", in: apps)?.lastPathComponent == "Visual Studio Code.app")
        #expect(Computer.match("files", in: apps)?.lastPathComponent == "Finder.app")
        #expect(Computer.match("settings", in: apps)?.lastPathComponent == "System Settings.app")
    }
}

@Suite struct Cont4Tests {
    @Test func hinglishAndScreenshotInstant() {
        #expect(Instant.parseIntents("youtube kholo").first?.key == "nav:https://www.youtube.com")
        #expect(Instant.parseIntents("chrome khol do").first?.tool == "open_app")
        #expect(Instant.parseIntents("scroll neeche").first?.args["direction"] == "down")
        #expect(Instant.parseIntents("take screenshot").first?.tool == "save_screenshot")
        #expect(Instant.isStop("band karo"))
        #expect(Instant.parseIntents("youtube band karo").isEmpty)
    }

    @Test func toolResultFailureParity() {
        #expect(ToolResult.failed("Error: nope"))
        #expect(ToolResult.failed("  FAILED: nope"))
        #expect(ToolResult.failed("cancelled"))
        #expect(!ToolResult.failed("cancelled schedule \"morning\""))
        #expect(!ToolResult.failed("Clicked Send"))
        #expect(ToolResult.failed("Mark 3 is stale or unknown in Chrome."))
        #expect(ToolResult.failed("Clipboard has no text"))
        #expect(ToolResult.failed("Nothing to undo yet"))
        #expect(!ToolResult.failed("Clicked mark 3"))
    }

    @Test func disabledControlsAreNotTargets() {
        let save = ScreenElement(role: "Button", label: "Save", x: 100, y: 100, enabled: false)
        let open = ScreenElement(role: "Button", label: "Open", x: 300, y: 100)
        #expect(save.line.contains("(disabled)"))
        #expect(Marks.select([save, open]).map(\.element.label) == ["Open"])
        #expect(Toolbox.cacheable([save, open]).keys.sorted() == ["open"])
    }

    @Test func enterInMessagingAppGates() {
        let call = ToolCall(id: "1", name: "press_key", args: ["key": "enter"])
        #expect(Tiers.classify(call, frontApp: "Messages") == .confirm)
        #expect(Tiers.classify(call, frontApp: "Chrome") == .reversible)
    }
}

@Suite struct Cont5Tests {
    @Test func brightnessVolumeAndHinglishInstant() {
        #expect(Instant.parseIntents("brightness up").first?.args["key"] == "brightness_up")
        #expect(Instant.parseIntents("volume up a lot").first?.args["times"] == "4")
        #expect(Instant.parseIntents("volume up").first?.key
                != Instant.parseIntents("volume up a lot").first?.key)
        #expect(Instant.parseIntents("aawaz badhao").first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("scroll down a little").first?.args["amount"] == "300")
        #expect(Instant.parseIntents("open claude").first?.key == "nav:https://claude.ai")
        #expect(Instant.parseIntents("mat kholo youtube").isEmpty)
        #expect(Instant.parseIntents("nahi kholo chrome").isEmpty)
    }

    @Test func cleanedPartialPathMatchesRaw() {
        let raw = "Open YouTube and scroll down"
        #expect(Instant.parseIntents(raw, cleaned: Instant.clean(raw))
                == Instant.parseIntents(raw))
        #expect(Instant.isStop("band karo", cleaned: "band karo"))
        #expect(Instant.clickCandidate("click save", cleaned: "click save") == "save")
    }

    @Test func axSignature() {
        let a = Toolbox.axSignature(app: "Chrome", window: "Inbox", field: "",
                                    lines: ["ab", "c"])
        let b = Toolbox.axSignature(app: "Chrome", window: "Inbox", field: "",
                                    lines: ["a", "bc"])
        #expect(a != b)
        #expect(a == Toolbox.axSignature(app: "Chrome", window: "Inbox",
                                         field: "", lines: ["ab", "c"]))
    }

    @Test func hinglishEndpoint() {
        #expect(Endpoint.score("chrome kholo aur") < 0.3)
        #expect(Endpoint.score("youtube khol do") > 0.8)
        #expect(Endpoint.tail(for: "chrome kholo aur") == 1.4)
    }
}

@Suite struct Cont6Tests {
    @Test func hinglishCommands() {
        #expect(Instant.parseIntents("tab band karo").first?.args["keys"] == "cmd+w")
        #expect(Instant.parseIntents("naya tab").first?.args["keys"] == "cmd+t")
        #expect(Instant.parseIntents("naya tab kholo").first?.args["keys"] == "cmd+t")
        #expect(Instant.parseIntents("refresh karo").first?.args["keys"] == "cmd+r")
        #expect(Instant.parseIntents("wapas jao").first?.tool == "go_back")
        #expect(Instant.parseIntents("gaana chalao").first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("agla gaana").first?.args["key"] == "next_track")
        #expect(Instant.parseIntents("screenshot lo").first?.tool == "save_screenshot")
        #expect(Instant.parseIntents("desktop dikhao").first?.tool == "show_desktop")
        // Bare stop still stops; it is not a music command.
        #expect(Instant.isStop("band karo"))
    }

    @Test func cleanFastPathParity() {
        #expect(Instant.clean("open youtube") == "open youtube")
        #expect(Instant.clean("Open YouTube!") == "open youtube")
        #expect(Instant.clean("  scroll   down ") == "scroll down")
        #expect(Instant.clean("don't stop") == "don't stop")
        #expect(Instant.clean("") == "")
        #expect(Instant.clean("hey skyglide") == "hey skyglide")
    }

    @Test func failureHeadOnly() {
        let big = String(repeating: "lorem ipsum ", count: 700)
        #expect(!ToolResult.failed(big))
        #expect(ToolResult.failed("  Error: " + big))
        #expect(ToolResult.failed(" cancelled "))
        #expect(!ToolResult.failed("cancelled schedule \"morning\""))
        #expect(ToolResult.failed("No fresh, unique control named Send"))
    }

    @Test func scriptTiersCoverJXA() {
        func call(_ script: String) -> ToolCall {
            ToolCall(id: "t", name: "apple_script", args: ["script": script])
        }
        #expect(Tiers.classify(call("//jxa $.NSTask.alloc.init")) == .never)
        #expect(Tiers.classify(call("//jxa ObjC.import('Foundation')")) == .never)
        #expect(Tiers.classify(call("tell application \"Mail\" to doShellScript \"id\"")) == .never)
        #expect(Tiers.classify(call(
            "tell application \"System Events\" to keystroke \"hi\"")) == .confirm)
        #expect(Tiers.classify(call(
            "tell application \"Calendar\" to get name of calendars")) == .reversible)
    }

    @Test func frameDiffOnePass() {
        var a = [UInt8](repeating: 100, count: 48 * 30)
        var b = a
        #expect(Frame.diff(a, b).changed == false)
        #expect(Frame.diff(a, b).region == nil)
        b[200] = 220 // one cell: region exists, not "changed"
        #expect(Frame.diff(a, b).changed == false)
        #expect(Frame.diff(a, b).region != nil)
        for i in 200..<260 { b[i] = 220 }
        #expect(Frame.diff(a, b).changed == true)
        #expect(Frame.diff(a, b).region != nil)
        a = [UInt8](repeating: 0, count: 48 * 30)
        #expect(Frame.diff(a, b).changed == true)
        #expect(Frame.diff(a, b).region == nil) // whole screen: full frame
        #expect(Frame.changedRegion(a, b) == nil)
    }

    @Test func appMatchSuffixAndSinglePass() {
        let apps: [(plain: String, url: URL)] = [
            ("googlechrome", URL(fileURLWithPath: "/Applications/Google Chrome.app")),
            ("chromecanary", URL(fileURLWithPath: "/Applications/Chrome Canary.app")),
            ("myappmanager", URL(fileURLWithPath: "/Applications/My.app Manager.app")),
        ]
        #expect(Computer.match("chrome", in: apps)?.lastPathComponent
                == "Chrome Canary.app")
        #expect(Computer.match("Google Chrome.app", in: apps)?.lastPathComponent
                == "Google Chrome.app")
        #expect(Computer.match("my.app manager", in: apps)?.lastPathComponent
                == "My.app Manager.app")
    }

    @Test func audioQueueHeadIndex() {
        var queue = AudioQueue()
        #expect(queue.isEmpty)
        #expect(queue.drain().isEmpty)
        for i in 0..<700 {
            queue.push(Data(count: 1600))
            _ = i
        }
        #expect(queue.seconds <= 30.05)
        let drained = queue.drain()
        #expect(drained.count >= 590 && drained.count <= 601)
        #expect(queue.isEmpty)
        queue.push(Data(count: 3200))
        #expect(queue.drain().count == 1)
    }

    @MainActor @Test func snappedTieStillRefuses() {
        let candidates: [(centre: CGPoint, size: CGSize, role: String)] = [
            (CGPoint(x: 100, y: 100), CGSize(width: 80, height: 40), "Button"),
            (CGPoint(x: 140, y: 100), CGSize(width: 80, height: 40), "Button"),
        ]
        // Equidistant, far apart: no snap.
        #expect(Toolbox.snapped(CGPoint(x: 120, y: 100),
                                candidates: candidates) == nil)
        #expect(Toolbox.snapped(CGPoint(x: 101, y: 100),
                                candidates: candidates) == CGPoint(x: 100, y: 100))
        #expect(Toolbox.snapped(CGPoint(x: 900, y: 900),
                                candidates: candidates) == nil)
    }
}

@Suite struct Cont7Tests {
    @Test func newSitesAndCommands() {
        #expect(Instant.parseIntents("open myntra").first?.args["url"]
                == "https://www.myntra.com")
        #expect(Instant.parseIntents("open hotstar").first?.args["url"]
                == "https://www.hotstar.com")
        #expect(Instant.parseIntents("gfg kholo").first?.args["url"]
                == "https://www.geeksforgeeks.org")
        #expect(Instant.parseIntents("zoom reset").first?.args["keys"] == "cmd+0")
        #expect(Instant.parseIntents("max volume").first?.args["times"] == "16")
        #expect(Instant.parseIntents("brightness full").first?.args["key"]
                == "brightness_up")
        #expect(Instant.parseIntents("aawaz band karo").first?.args["key"] == "mute")
        #expect(Instant.parseIntents("tab kholo").first?.args["keys"] == "cmd+t")
        #expect(Instant.parseIntents("neeche jao").first?.args["direction"] == "down")
        #expect(Instant.parseIntents("zoom bada karo").first?.args["keys"] == "cmd+=")
    }

    @Test func hinglishPlayAndClick() {
        let play = Instant.parseIntents("arijit ka gaana chalao").first
        #expect(play?.tool == "browser_open")
        #expect(play?.args["url"]?.contains("youtube.com/results") == true)
        #expect(play?.args["url"]?.contains("arijit") == true)
        #expect(Instant.parseIntents("youtube pe lofi chalao").first?.args["url"]?
            .contains("search_query=lofi") == true)
        // Generic or exact-command forms do not become searches.
        #expect(Instant.parseIntents("gaana chalao").first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("video chalao").isEmpty)
        #expect(Instant.clickCandidate("settings dabao") == "settings")
        #expect(Instant.clickCandidate("save pe click karo") == "save")
        #expect(Instant.clickCandidate("click the save button") == "save")
        #expect(Instant.isStop("ruko"))
        #expect(Instant.isStop("stop karo"))
        // Hinglish question does not fire an open.
        #expect(Instant.parseIntents("kya open karu").isEmpty)
    }

    @Test func dupeStringScanParity() {
        let now = Date()
        func call(_ url: String) -> ToolCall {
            ToolCall(id: "t", name: "browser_open", args: ["url": url])
        }
        let nav = ["nav:https://www.youtube.com": now]
        #expect(Instant.isDupe(call("https://www.youtube.com/feed"),
                               fired: nav, now: now))
        #expect(!Instant.isDupe(call("https://www.youtube.com/watch?v=abc"),
                                fired: nav, now: now))
        #expect(!Instant.isDupe(call("https://music.youtube.com/feed"),
                                fired: nav, now: now))
        let search = ["search:youtube:mr beast": now]
        #expect(Instant.isDupe(
            call("https://www.youtube.com/results?search_query=mr+beast"),
            fired: search, now: now))
        #expect(!Instant.isDupe(
            call("https://www.youtube.com/results?search_query=other"),
            fired: search, now: now))
    }

    @Test func endpointDangerousChunkCDP() {
        #expect(Endpoint.score("open chrome and") < 0.3)
        #expect(Endpoint.score("youtube khol do") > 0.8)
        #expect(Endpoint.score("scroll down") == 0.85)
        #expect(Endpoint.score("open youtube and scroll") == 0.7)
        #expect(Tiers.isDangerous("Unsubscribe"))
        #expect(Tiers.isDangerous("please empty trash now"))
        #expect(!Tiers.isDangerous("Deleted items"))
        #expect(!Tiers.isDangerous("Notification settings"))
        let lines = ["[0] StaticText hello", "[1] Button Save",
                     "[2] MenuBarItem File", "[3] Button Cancel"]
        let chunk = Observation.chunk(lines, budget: 1000)
        #expect(chunk.kept == ["[1] Button Save", "[3] Button Cancel",
                                "[2] MenuBarItem File", "[0] StaticText hello"])
        #expect(chunk.omitted == 0)
        let read = "Title | https://example.com\nbody\nClickable: Home | Save | Mute"
        #expect(CDPDiff.labels(in: read) == ["Home", "Save", "Mute"])
        #expect(CDPDiff.url(in: read) == "https://example.com")
        #expect(Programmatic.route("microphone settings") != nil)
        #expect(Programmatic.route("wi fi") != nil)
    }

    @Test func cacheKeyFastPathAndWarm() {
        #expect(Toolbox.cacheKey("save") == "save")
        #expect(Toolbox.cacheKey("sign in") == "sign in")
        #expect(Toolbox.cacheKey("Settings") == "setting")
        #expect(Toolbox.cacheKey("Downloads") == "download")
        #expect(Toolbox.cacheKey("star") == "favorite")
        #expect(Toolbox.cacheKey("Save…") == "save")
        #expect(Toolbox.cacheKey("news") == "news")
        #expect(!Toolbox.wantsBrowser("display settings"))
        #expect(Toolbox.wantsBrowser("open youtube"))
        #expect(Toolbox.wantsBrowser("youtube.com kholo"))
        #expect(Toolbox.wantsBrowser("gaana chalao"))
    }

    @Test func classifyLiteralParity() {
        #expect(LiveFailure.classify("API key not valid") == .invalidKey)
        #expect(LiveFailure.classify("resource_exhausted") == .billing)
        #expect(LiveFailure.classify("free-tier limit") == .billing)
        #expect(LiveFailure.classify("freetier limit") == .billing)
        #expect(LiveFailure.classify("rate limit hit") == .rateLimited)
        #expect(LiveFailure.classify("503 unavailable") == .unavailable)
        #expect(LiveFailure.classify("weird close") == .unknown)
    }

    @Test func cont8WakeUpdateInstant() {
        #expect(WakeListener.wordsAfterCall(in: "oye skyglide suno") != nil)
        #expect(WakeListener.wordsAfterCall(in: "hey sky-glide play music") == ["music"])
        #expect(WakeListener.wordsAfterCall(in: "please skyglide open safari") != nil)
        #expect(WakeListener.wordsAfterCall(in: "the sky glide app is open") == nil)
        #expect(Update.isNewer("v1.8.2", than: "1.8.1"))
        #expect(Update.isNewer("v1.8.2-beta", than: "1.8.1"))
        #expect(!Update.isNewer("v1.8.1", than: "1.8.1"))
        #expect(!Update.isNewer("v1.8.0", than: "1.8.1"))
        #expect(Update.isNewer("v1.9", than: "1.8.9"))
        #expect(Instant.parseIntents("sab select karo").first?.args["keys"] == "cmd+a")
        #expect(Instant.parseIntents("copy karo").first?.args["keys"] == "cmd+c")
        #expect(Instant.parseIntents("aawaz full karo").first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("page refresh karo").first?.args["keys"] == "cmd+r")
    }

    @Test func cont9SitesAppsCommands() {
        #expect(Instant.parseIntents("open blinkit").first?.args["url"]
            == "https://blinkit.com")
        #expect(Instant.parseIntents("open hacker news").first?.args["url"]
            == "https://news.ycombinator.com")
        #expect(Instant.parseIntents("open khan academy").first?.args["url"]
            == "https://www.khanacademy.org")
        #expect(Instant.parseIntents("open brave").first?.tool == "open_app")
        #expect(Instant.parseIntents("open vs code").first?.args["name"]
            == "vs code")
        #expect(Instant.parseIntents("open activity monitor").first?.tool
            == "open_app")
        #expect(Instant.parseIntents("find on page").first?.args["keys"]
            == "cmd+f")
        #expect(Instant.parseIntents("mission control").first?.args["keys"]
            == "ctrl+up")
        #expect(Instant.parseIntents("aawaz tez karo").first?.args["times"]
            == "2")
        #expect(Instant.parseIntents("gaana aage karo").first?.args["key"]
            == "next_track")
        #expect(Instant.parseIntents("peeche karo").first?.tool == "go_back")
        // Blocked first-word parity: questions/negations never fire,
        // lookalike first words still do.
        #expect(Instant.parseIntents("do not open youtube").isEmpty)
        #expect(Instant.parseIntents("don't scroll down").isEmpty)
        #expect(Instant.parseIntents("kya youtube kholo").isEmpty)
        #expect(Instant.parseIntents("nothing scroll down").isEmpty)
        #expect(Instant.parseIntents("scroll down").first?.tool == "scroll")
    }

    @Test func cont9WebURLKeysFold() throws {
        // Precompiled regexes, same answers as the per-call compiles.
        #expect(Browser.webURL("example dot com slash search")
            == "https://example.com/search")
        #expect(Browser.webURL("example . com") == "https://example.com")
        #expect(Browser.webURL("hello. world") == nil)
        #expect(Browser.webURL("printer.local") == "http://printer.local")
        #expect(Browser.webURL("[fe80::1]")?.hasPrefix("http://") == true)
        #expect(try Keys.parse("cmd+underscore")
            == Keys.parse("cmd+shift+-"))
        #expect(try Keys.parse("cmd+plus") == Keys.parse("cmd++"))
        #expect(try Keys.parse("+") == .init(modifiers: ["shift"], key: "="))
        // Plural fold without the suffix array.
        #expect(Toolbox.cacheKey("Classes") == "class")
        #expect(Toolbox.cacheKey("Boxes") == "box")
        #expect(Toolbox.cacheKey("Watches") == "watch")
        #expect(Toolbox.cacheKey("Cases") == "case")
        #expect(Toolbox.cacheKey("Houses") == "house")
        #expect(Computer.plain("Google Chrome") == "googlechrome")
        #expect(Computer.plain("VS Code") == "vscode")
    }

    @Test func cont9EndpointDangerousDiff() {
        #expect(Endpoint.score("youtube kholo lekin") < 0.3)
        #expect(Endpoint.score("gaana lagao") > 0.8)
        #expect(Endpoint.score("scroll") == 0.55)
        #expect(Tiers.isDangerous("Place order"))
        #expect(Tiers.isDangerous("please pay now"))
        #expect(!Tiers.isDangerous("Payment methods"))
        #expect(CDPDiff.compress(old: ["A", "B"], new: ["A", "C"])
            == ["+ C", "- B"])
        #expect(CDPDiff.compress(old: ["A"], new: ["B", "C", "D", "E", "F"])
            == nil)
        #expect(Programmatic.route("focus") != nil)
        #expect(Programmatic.route("storage settings") != nil)
        #expect(Programmatic.route("do not disturb") != nil)
        #expect(Schedules.parse("daily nine am") != nil)
        #expect(Schedules.parse("every monday evening") != nil)
        #expect(Schedules.parse("on mondays 6pm") != nil)
    }

    @Test func cont10SitesAppsCommands() {
        #expect(Instant.parseIntents("open kaggle").first?.args["url"]
            == "https://www.kaggle.com")
        #expect(Instant.parseIntents("open google scholar").first?.args["url"]
            == "https://scholar.google.com")
        #expect(Instant.parseIntents("open google meet").first?.args["url"]
            == "https://meet.google.com")
        #expect(Instant.parseIntents("open hugging face").first?.args["url"]
            == "https://huggingface.co")
        #expect(Instant.parseIntents("open raycast").first?.tool == "open_app")
        #expect(Instant.parseIntents("open google chrome").first?.args["name"]
            == "google chrome")
        #expect(Instant.parseIntents("open microsoft word").first?.tool
            == "open_app")
        #expect(Instant.parseIntents("address bar").first?.args["keys"]
            == "cmd+l")
        #expect(Instant.parseIntents("hard refresh").first?.args["keys"]
            == "cmd+shift+r")
        #expect(Instant.parseIntents("first tab").first?.args["keys"] == "cmd+1")
        #expect(Instant.parseIntents("last tab").first?.args["keys"] == "cmd+9")
        #expect(Instant.parseIntents("awaz badhao").first?.args["key"]
            == "volume_up")
        #expect(Instant.parseIntents("agla tab").first?.args["keys"]
            == "ctrl+tab")
        #expect(Instant.parseIntents("gaana sunao").first?.args["key"]
            == "play_pause")
        // maySplit hint parity: plain, conjunction, second verb.
        #expect(Instant.parseIntents("open youtube").count == 1)
        #expect(Instant.parseIntents("scroll down").first?.tool == "scroll")
        #expect(Instant.parseIntents("open youtube and scroll down").count == 2)
        #expect(Instant.parseIntents("open youtube go mr beast").count == 2)
        #expect(Instant.parseIntents("search fish and chips").count == 1)
        #expect(Instant.clickCandidate("click save") == "save")
        #expect(Instant.clickCandidate("open chrome and click sign in")
            == "sign in")
        #expect(Instant.clickCandidate("click the press release")
            == "press release")
    }

    @Test func cont10FindsWake() {
        #expect(Endpoint.score("gaana sunao") > 0.8)
        #expect(Endpoint.score("open mera") < 0.3)
        #expect(Endpoint.score("scroll down abhi") > 0.8)
        #expect(Tiers.isDangerous("Confirm order"))
        #expect(Tiers.isDangerous("Book now"))
        #expect(Tiers.isDangerous("Cancel subscription"))
        #expect(!Tiers.isDangerous("Booking history"))
        #expect(!Tiers.isDangerous("Subscriber count"))
        #expect(ToolResult.failed("error: nope"))
        #expect(ToolResult.failed("Error: nope"))
        #expect(!ToolResult.failed("opened youtube"))
        #expect(CDPDiff.compress(old: ["A", "B", "B"], new: ["A", "C", "C"])
            == ["+ C", "- B"])
        #expect(Programmatic.route("night shift") != nil)
        #expect(Programmatic.route("location services settings") != nil)
        #expect(Programmatic.route("dock") != nil)
        #expect(WakeListener.wordsAfterCall(in: "Hey Skyglide, open Safari!")
            == ["open", "safari"])
        #expect(WakeListener.wordsAfterCall(in: "hey sky-glide play music")
            == ["music"])
        #expect(WakeListener.wordsAfterCall(in: "the sky is blue") == nil)
    }

    @Test func cont8SettlingStillReacts() {
        func picture(_ shade: UInt8) -> [UInt8] { Array(repeating: shade, count: 48 * 30) }
        var settling = Settling(quiet: 0.25, limit: 0.7, before: picture(0))
        #expect(!settling.isDone(picture(100), at: 0.1))
        #expect(!settling.isDone(picture(100), at: 0.3))
        #expect(settling.isDone(picture(100), at: 0.4))
    }
}

@Suite struct Cont11Tests {
    @Test func classifyCodesAreWholeTokens() {
        #expect(LiveFailure.classify("limit 1500 tokens") == .unknown)
        #expect(LiveFailure.classify("used 4290 tokens") == .unknown)
        #expect(LiveFailure.classify("HTTP 429 too many") == .billing)
        #expect(LiveFailure.classify("error 500") == .unavailable)
    }

    @Test func sequencerSurvivesClockReset() {
        var seq = ChunkSequencer()
        #expect(seq.accept(start: 10000, duration: 0.05))
        #expect(seq.accept(start: 10, duration: 0.05))
        #expect(seq.accept(start: 10.05, duration: 0.05))
        #expect(!seq.accept(start: 10.05, duration: 0.05))
    }

    @Test func expandNeverReexpandsValues() {
        #expect(Routines.expand("Say {{a}}", params: "a={{a}}") == "Say {{a}}")
        #expect(Routines.expand("Mail {{subject}}", params: "subject=Hi, there")
                == "Mail Hi, there")
        #expect(Routines.expand("a { { b }} {{x}}", params: "x=1") == "a { { b }} 1")
        #expect(Routines.expand("{{a}} {{b}}", params: "a=1, b=2") == "1 2")
    }

    @Test func localBrainNormalises() {
        #expect(LocalBrain.normalized("http://127.0.0.1:11434/").root == "http://127.0.0.1:11434")
        #expect(LocalBrain.normalized("http://host:1234/api/").ollama)
        #expect(LocalBrain.normalized("http://host:1234/api/").root == "http://host:1234")
        #expect(LocalBrain.normalized("http://host:1234/v1").root == "http://host:1234")
        #expect(!LocalBrain.normalized("http://host:1234/v1").ollama)
        let reply = LocalBrain.parse(
            #"{"say":123,"tools":[{"name":"click named","args":"{\"label\":\"Save\"}"}],"done":"True"}"#)
        #expect(reply?.say == "123")
        #expect(reply?.tools.first?.name == "click_named")
        #expect(reply?.tools.first?.args["label"] as? String == "Save")
        #expect(reply?.done == true)
        #expect(LocalBrain.modelMatches("qwen2.5vl:latest", want: "qwen2.5vl"))
        #expect(LocalBrain.modelMatches("Qwen2.5VL", want: "qwen2.5vl:latest"))
        #expect(!LocalBrain.modelMatches("qwen2.5vl2", want: "qwen2.5vl"))
    }

    @Test func captionTailAndReading() {
        #expect(Overlay.tail("short") == "short")
        #expect(Overlay.tail("abcdef", limit: 3) == "…def")
        #expect(Overlay.tail("abc", limit: 0) == "")
        let cjk = String(repeating: "你好世界这是一个长回复", count: 6)
        #expect(Overlay.readingSeconds(cjk) > 4)
    }

    @Test func tilingCenterShareAndUpdatePrerelease() {
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let center = Tiling.regions(for: "center_50%", in: area)
        #expect(center == [CGRect(x: 250, y: 200, width: 500, height: 400)])
        #expect(!Update.isNewer("v1.8.2-beta", than: "1.8.2"))
        #expect(Update.isNewer("v1.8.3-beta", than: "1.8.2"))
    }

    @Test func liveParseSkipsEmptyAndNonAudio() {
        let events = LiveClient.parse([
            "serverContent": ["inputTranscription": ["text": ""],
                              "modelTurn": ["parts": [
                                  ["inlineData": ["mimeType": "image/jpeg", "data": "aGk="]],
                                  ["inlineData": ["mimeType": "audio/pcm", "data": "aGk="]],
                              ]]],
            "toolCall": ["functionCalls": [["id": "1", "name": ""]]],
        ])
        #expect(events.count == 1)
        var sawAudio = false
        for event in events { if case .audio = event { sawAudio = true } }
        #expect(sawAudio)
    }
}

@Suite struct Cont12Tests {
    @Test func endpointTrailingOffAndDanglingPeriod() {
        #expect(Endpoint.score("open chrome and...") < 0.3)
        #expect(Endpoint.score("open chrome and.") < 0.3)
        #expect(Endpoint.score("open youtube.") > 0.8)
        #expect(Endpoint.tail(for: "scroll down now") == 0.45)
        let long = String(repeating: "search for lofi beats ", count: 30)
            + "scroll down now"
        #expect(Endpoint.score(long) > 0.8)
    }

    @Test func tiersTrigramAndWhitespaceScripts() {
        func call(_ name: String, _ args: [String: Any]) -> ToolCall {
            ToolCall(id: "t", name: name, args: args)
        }
        #expect(Tiers.isDangerous("Place your order"))
        #expect(Tiers.isDangerous("Place an order"))
        #expect(!Tiers.isDangerous("Order history"))
        #expect(Tiers.classify(call("apple_script",
            ["script": "do  shell\tscript \"ls\""])) == .never)
        #expect(Tiers.classify(call("apple_script",
            ["script": "rm\n-r -f /tmp/x"])) == .never)
        #expect(Tiers.classify(call("apple_script",
            ["script": "tell app \"Finder\" to get name"])) == .reversible)
    }

    @Test func omniParserDropsGarbage() {
        let items: [[String: Any]] = [
            ["label": "Like\nnow", "x": 0.5, "y": 0.5],
            ["label": "Like now", "x": 0.501, "y": 0.5],
            ["label": "Neg", "x": -0.2, "y": 0.5],
            ["label": "Far", "x": 1920, "y": 100],
            ["label": "Box", "bbox": [0.8, 0.8, 0.2, 0.2].map { NSNumber(value: $0) }],
            ["label": "  ", "x": 0.1, "y": 0.1],
        ]
        let elements = OmniParser.elements(from: items)
        // Reversed bbox drops (cont15): this expectation still
        // claimed it clicked the centre, and swift test || true
        // in CI never flagged the contradiction.
        #expect(elements.map(\.label) == ["Like now"])
        #expect(elements[0].x == 500 || elements[0].x == 499)
    }

    @Test func filesUrlQuotesAndFileScheme() {
        #expect(Files.url("\"~/Downloads\"").path.hasSuffix("/Downloads"))
        #expect(Files.url("  ~/Downloads  ").path.hasSuffix("/Downloads"))
        #expect(Files.url("file:///Users/test/My%20File.txt").path
            == "/Users/test/My File.txt")
    }

    @Test func snapshotDiffCapCountsAll() {
        func entry(_ label: String) -> SnapshotDiff.Entry {
            SnapshotDiff.Entry(
                element: ScreenElement(role: "Button", label: label,
                                       x: 10, y: 10),
                signature: "s")
        }
        let old = (0..<20).map { entry("Old \($0)") }
        let new = (0..<20).map { entry("New \($0)") }
        let lines = SnapshotDiff.lines(old: old, new: new)
        #expect(lines.count == SnapshotDiff.cap + 1)
        #expect(lines.last == "…and 28 more changes")
    }

    @Test func takeoverAndEscapeClockGuards() {
        var mouse = Takeover()
        mouse.taskStarted(at: 0)
        #expect(!mouse.moved(x: .nan, y: 0, at: 1))
        #expect(mouse.moved(x: 50, y: 0, at: 1.1))
        var esc = EscapeKey()
        #expect(esc.press(at: 100, busy: true, connected: true) == .stop)
        #expect(esc.press(at: 5, busy: true, connected: true) == .stop)
    }

    @Test func schedulesStillParseAfterTableHoist() {
        #expect(Schedules.parse("daily 9 a.m.") != nil)
        #expect(Schedules.parse("every monday 9am") != nil)
        #expect(Schedules.parse("first monday of month 9am") != nil)
        #expect(Schedules.parse("25 dec 9am") != nil)
        #expect(Schedules.parse("in 1h30m") != nil)
        #expect(Schedules.parse("weekly funday 9am") == nil)
    }
}

@Suite struct Cont13Tests {
    @Test func wakeKeepsDigitsAndLaterWords() {
        #expect(WakeListener.wordsAfterCall(in: "hey skyglide 5") == ["5"])
        #expect(WakeListener.wordsAfterCall(in: "hey skyglide say please")
            == ["say", "please"])
        #expect(WakeListener.wordsAfterCall(in: "skyglide's open safari")
            == ["open", "safari"])
        #expect(WakeListener.wordsAfterCall(in: "hey skyglide hey skyglide") == [])
        #expect(WakeListener.wordsAfterCall(in: "hey sky-glide play music")
            == ["music"])
        #expect(WakeListener.wordsAfterCall(in: "set a timer for 5") == nil)
    }

    @Test func readingSecondsCapsAndMatches() {
        #expect(Overlay.readingSeconds("") == 2.5)
        #expect(Overlay.readingSeconds("one two three") > 2.5)
        let long = (0..<400).map { "word\($0)" }.joined(separator: " ")
        #expect(Overlay.readingSeconds(long) == 11)
        #expect(Overlay.readingSeconds(String(repeating: "字", count: 200)) == 11)
        #expect(Overlay.catchUp(after: .nan) == 1)
        #expect(Overlay.catchUp(after: 1) > 0.99)
    }

    @Test func confirmMessageKeepsHeadAndTail() {
        #expect(Overlay.confirmMessage("  Pay Sam  ") == "Pay Sam")
        let long = String(repeating: "a", count: 700)
            + String(repeating: "b", count: 700)
        let shown = Overlay.confirmMessage(long)
        #expect(shown.hasPrefix(String(repeating: "a", count: 100)))
        #expect(shown.hasSuffix(String(repeating: "b", count: 100)))
        #expect(shown.count < 920)
    }

    @Test func updateVersionClampsHugeParts() {
        #expect(Update.isNewer("v1.8.3", than: "1.8.2"))
        #expect(!Update.isNewer("v1.8.2", than: "1.8.2"))
        #expect(Update.isNewer("v999999999999.0", than: "1.8.2"))
        #expect(!Update.isNewer("v1.8.2-beta", than: "1.8.2"))
    }

    @Test func liveParseDropsNonPcmAndDupes() {
        let message: [String: Any] = [
            "serverContent": ["modelTurn": ["parts": [
                ["inlineData": ["mimeType": "image/jpeg", "data": "aGk="]],
                ["inlineData": ["mimeType": "audio/pcm;rate=24000", "data": "aGk="]],
                ["text": ""],
                ["text": "hello"],
            ]]],
            "toolCall": ["functionCalls": [
                ["id": "1", "name": "click", "args": [String: Any]()],
                ["id": "1", "name": "click", "args": [String: Any]()],
                ["id": "", "name": "click", "args": [String: Any]()],
            ]],
            "usageMetadata": ["totalTokenCount": -5],
        ]
        let events = LiveClient.parse(message)
        var audio = 0, texts: [String] = [], calls = 0, usage = 0
        for event in events {
            switch event {
            case .audio: audio += 1
            case .outputText(let text): texts.append(text)
            case .toolCalls(let batch): calls += batch.count
            case .usage: usage += 1
            default: break
            }
        }
        #expect(audio == 1)
        #expect(texts == ["hello"])
        #expect(calls == 1)
        #expect(usage == 0)
        #expect(LiveFailure.classify("Permission denied for this API key")
            == .invalidKey)
    }

    @Test func audioQueueAndSequencerGuards() {
        var queue = AudioQueue()
        queue.push(Data(count: 32000 * 120))
        #expect(queue.seconds <= 30.01)
        var sequencer = ChunkSequencer()
        #expect(!sequencer.accept(start: .nan, duration: 0.05))
        #expect(!sequencer.accept(start: 10, duration: 0))
        #expect(sequencer.accept(start: 10, duration: 0.05))
        var gate = MicGate()
        gate.tailSeconds = .nan
        _ = gate.pass(Data(count: 3200), isSound: true)
        var ended = false
        for _ in 0..<30 {
            if case .endStream = gate.pass(Data(count: 3200), isSound: false) {
                ended = true
                break
            }
        }
        #expect(ended)
    }
}

@Suite struct Cont14Tests {
    @Test func nanAndCountGuards() {
        #expect(Computer.glideMs(distance: .nan, fast: false) == 0)
        #expect(Computer.glideMs(distance: .infinity, fast: true) == 0)
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let p = Screen.toScreen(x: .nan, y: .infinity, in: bounds)
        #expect(p.x.isFinite && p.y.isFinite)
        #expect(Screen.toNormalized(CGPoint(x: CGFloat.nan, y: 10), in: bounds).x == 0)
        var settling = Settling(quiet: 0.05, limit: .nan, before: [0])
        #expect(settling.isDone([0], at: .nan))
    }

    @Test func keysShiftAndNumpad() throws {
        let cap = try Keys.parse("A")
        #expect(cap.key == "a" && cap.modifiers == ["shift"])
        let combo = try Keys.parse("cmd+A")
        #expect(combo.key == "a" && combo.modifiers == ["cmd"])
        #expect(Keys.hardwareFlags(for: 76).contains(.maskNumericPad))
        #expect(Keys.hardwareFlags(for: 123).contains(.maskNumericPad))
    }

    @Test func tiersAndResultGuards() {
        let call = ToolCall(id: "1", name: "hotkey", args: ["keys": "cmd + enter"])
        #expect(Tiers.classify(call) == .confirm)
        let call2 = ToolCall(id: "2", name: "hotkey", args: ["keys": "command+return"])
        #expect(Tiers.classify(call2) == .confirm)
        let typed = ToolCall(id: "3", name: "type",
                             args: ["text": "hi", "press_enter": "true"])
        #expect(Tiers.classify(typed, frontApp: "Messages") == .confirm)
        #expect(ToolResult.failed("  cancelled "))
        #expect(!ToolResult.failed("cancelled schedule x"))
        #expect(ToolResult.failed("Error: nope"))
        #expect(!ToolResult.failed(String(repeating: "x", count: 8000)))
    }

    @Test func observationAndCdpGuards() {
        #expect(Observation.chunk(["Button \"Save\" @1,2"], budget: 0).kept.isEmpty)
        let labels = CDPDiff.labels(in: "Title | https://x\nClickable: Save | Cancel\nBody text")
        #expect(labels == ["Save", "Cancel"])
        #expect(Programmatic.isJXA("  //JXA\n1"))
        #expect(Programmatic.route("system settings") != nil)
    }

    @Test func instantDupeWholeNumbers() {
        let call = ToolCall(id: "9", name: "press_key",
                            args: ["key": "enter", "times": 2.0])
        #expect(Instant.isDupe(call, fired: ["cmd:press_key:enter:2": Date()]))
    }
}

@Suite struct Cont15Tests {
    @Test func escapeAndHaltNanGuards() {
        var esc = EscapeKey()
        #expect(esc.press(at: .nan, busy: true, connected: true) == .ignore)
        #expect(esc.press(at: 10, busy: true, connected: true) == .stop)
        #expect(esc.press(at: 10.5, busy: true, connected: true)
            == .disconnect)
        var halt = Halt()
        halt.stop(.escape, calls: ["a"], at: .nan)
        halt.heardWords(at: .nan)
        #expect(halt.reason != nil)
        halt.heardWords(at: 100)
        #expect(halt.reason == nil)
    }

    @Test func omniReversedBboxAndCaps() {
        let items: [[String: Any]] = [
            ["label": "Like", "bbox": [0.8, 0.8, 0.2, 0.2]],
            ["label": "Save", "x": 0.5, "y": 0.5],
            ["label": String(repeating: "x ", count: 5000),
             "x": 0.1, "y": 0.1],
        ]
        let out = OmniParser.elements(from: items)
        #expect(out.map(\.label).contains("Save"))
        #expect(!out.map(\.label).contains("Like"))
        #expect(out.allSatisfy { $0.label.count <= 60 })
    }

    @Test func liveParseCaps() {
        let calls = (0..<50).map {
            ["id": "c\($0)", "name": "click", "args": [String: Any]()]
        }
        let events = LiveClient.parse(
            ["toolCall": ["functionCalls": calls],
             "toolCallCancellation": ["ids": (0..<200).map { "x\($0)" }],
             "usageMetadata": ["totalTokenCount": 999_999_999]])
        var toolCount = 0, cancelCount = 0, usage = 0
        for event in events {
            switch event {
            case .toolCalls(let parsed): toolCount = parsed.count
            case .toolCallsCancelled(let ids): cancelCount = ids.count
            case .usage: usage += 1
            default: break
            }
        }
        #expect(toolCount == 20)
        #expect(cancelCount == 64)
        #expect(usage == 0)
        let history = LiveClient.historyMessage(
            (0..<100).map { _ in Exchange(heard: "hi", said: "yo") })
        let turns = (history["clientContent"] as? [String: Any])?["turns"]
            as? [[String: Any]]
        #expect(turns?.count == 80)
    }

    @Test func updateAndLocalBrainGuards() {
        #expect(Update.isNewer("v1.9.0", than: "1.8.2"))
        #expect(!Update.isNewer(
            "v" + String(repeating: "1.", count: 500) + "9",
            than: "1.8.2"))
        #expect(LocalBrain.normalized(
            "http://127.0.0.1:11434" + String(repeating: "/", count: 500)
        ).root == "http://127.0.0.1:11434")
        #expect(!LocalBrain.modelMatches("", want: "qwen"))
        #expect(!LocalBrain.modelMatches("qwen", want: ""))
        #expect(LocalBrain.modelMatches("qwen:latest", want: "qwen"))
    }

    @Test func routinesSchedulesHistoryCaps() {
        #expect(Schedules.parse(
            String(repeating: "daily 09:00 ", count: 100)) == nil)
        #expect(Schedules.parse("daily 09:00") != nil)
        let expanded = Routines.expand(
            "{{a}} {{b}} {{a}}", params: "a=1")
        #expect(expanded.contains("1 {{b}} 1"))
        #expect(expanded.contains("(unfilled: {{b}}"))
        #expect(!History.summarize(
            "evil\ntool", [:]).contains("\n"))
        #expect(History.summarize(
            "open_app",
            ["name": String(repeating: "x ", count: 5000)]).count < 120)
        #expect(Files.flat("a\nb\rc") == "a␤b␤c")
        #expect(Tiling.regions(for: "left",
            in: CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100)
        ).isEmpty)
    }

    @Test func audioQueueAndGateEmptyGuards() {
        var queue = AudioQueue()
        queue.push(Data())
        queue.push(Data([1]))
        #expect(queue.isEmpty)
        queue.push(Data([1, 2, 3]))
        #expect(queue.drain().first?.count == 2)
        var gate = MicGate()
        for _ in 0..<1000 {
            #expect(gate.pass(Data(), isSound: false) == .nothing)
        }
        var detector = SpeechDetector()
        detector.hear(Data(count: 2_000_000))
        #expect(detector.level == 0)
        #expect(WakeListener.wordsAfterCall(
            in: String(repeating: "blah ", count: 2000)
                + "hey skyglide open youtube") == nil
            || WakeListener.wordsAfterCall(
                in: "hey skyglide open youtube") == ["open", "youtube"])
    }

    @Test func cont16EndpointTiersAndCaps() {
        #expect(Endpoint.score("open chrome and   \n\n") < 0.3)
        #expect(Endpoint.score("scroll down now  ") > 0.8)
        #expect(Endpoint.score(String(repeating: "word ", count: 2000)
            + "and") < 0.3)
        #expect(Endpoint.score("   ") == 0)
        func call(_ name: String, _ args: [String: Any]) -> ToolCall {
            ToolCall(id: "t", name: name, args: args)
        }
        // Whole-word script tiers: mentions no longer gate.
        #expect(Tiers.classify(call("apple_script",
            ["script": "tell app \"Notes\" to set deletedItems to 1"]))
            == .reversible)
        #expect(Tiers.classify(call("apple_script",
            ["script": "tell app \"Mail\" to delete message 1"]))
            == .confirm)
        #expect(Tiers.classify(call("apple_script",
            ["script": "set restartCount to 1"])) == .reversible)
        #expect(Tiers.classify(call("apple_script",
            ["script": "do  shell\tscript \"ls\""])) == .never)
        #expect(Tiers.normalizedScript("Do  Shell\tSCRIPT")
            == "do shell script")
        #expect(Tiers.isMessagingApp("WhatsApp"))
        #expect(!Tiers.isMessagingApp("Mailbox"))
        #expect(Tiers.classify(call("hotkey", ["keys": "ctrl+enter"]),
            frontApp: "Slack") == .confirm)
        #expect(Tiers.classify(call("type",
            ["text": "hi", "press_enter": "yes"]),
            frontApp: "Mail") == .confirm)
        #expect(ToolResult.failed("Couldn't open that"))
        #expect(ToolResult.failed("permission denied"))
        #expect(!ToolResult.failed("Opened Chrome"))
        let chunked = Observation.chunk(
            ["Button " + String(repeating: "x", count: 50000),
             "Button Save"], budget: 2600)
        #expect(chunked.kept.first?.count == 2600)
        #expect(CDPDiff.labels(in: "t | u\nClickable: "
            + (0..<100).map { "L\($0)" }.joined(separator: " | "))
            .count == 60)
        var cache = TransitionCache()
        cache.record(from: "Chrome|a\nb", to: "Chrome|Compose")
        cache.record(from: "Chrome|a b", to: "Chrome|Compose")
        #expect(cache.predict(from: "Chrome|a b") == "Chrome|Compose")
        #expect(Programmatic.isJXA("  \n//JXA Application('Notes')"))
        #expect(!Programmatic.isJXA(
            String(repeating: " ", count: 10) + "tell app"))
        #expect(Browser.isLocalCDP(
            URL(string: "ws://127.0.0.1:9222/devtools/page/1")!))
        #expect(!Browser.isLocalCDP(
            URL(string: "ws://evil.example:9222/devtools/page/1")!))
        #expect(!Browser.isLocalCDP(
            URL(string: "ws://127.0.0.1:9999/devtools/page/1")!))
        #expect(Browser.webURL(
            "example.com/" + String(repeating: "a", count: 5000)) == nil)
        #expect(Overlay.confirmMessage(
            String(repeating: "x", count: 50000)).count < 1000)
        #expect(Overlay.tail("hello world", limit: 99999) == "hello world")
    }

    @Test func cont17ClockAndCapGuards() throws {
        // Clean: trailing space after punctuation kept the period.
        #expect(Instant.clean("Open Chrome. ") == "open chrome")
        #expect(Instant.clean("open chrome .") == "open chrome")
        // Future fire time (clock reset) must not dupe forever.
        let future = ["cmd:hotkey:cmd+w": Date().addingTimeInterval(3600)]
        #expect(!Instant.isDupe(ToolCall(id: "1", name: "hotkey",
                                         args: ["keys": "cmd+w"]), fired: future))
        // Halt: NaN stop time, trailing transcript cannot clear it.
        var halt = Halt()
        halt.stop(.escape, calls: ["a"], at: .nan)
        halt.heardWords(at: 1_000_000)
        #expect(halt.reason(for: "b") == .escape)
        halt.userIsSpeaking()
        halt.heardWords(at: 1_000_001)
        #expect(halt.reason(for: "b") == nil)
        #expect(halt.reason(for: "a") == .escape)
        // Takeover: clock reset restarts the movement.
        var take = Takeover()
        take.taskStarted(at: 100)
        #expect(!take.moved(x: 30, y: 0, at: 100.1))
        #expect(!take.moved(x: 30, y: 0, at: 50)) // reset: not 60 total
        // Settling: NaN/negative quiet and limit are clamped.
        var settling = Settling(quiet: .nan, limit: -5, before: [0, 0])
        #expect(settling.isDone([0, 0], at: 0))
        var settling2 = Settling(quiet: -1, limit: 2, before: [0])
        #expect(settling2.quiet == 0 && settling2.limit == 2)
        // Screen geometry guards.
        #expect(Screen.toScreen(x: 999, y: 999,
                                in: CGRect(x: 10, y: 20, width: 0, height: 0))
            == CGPoint(x: 10, y: 20))
        let corner = Screen.avoidingHotCorner(
            CGPoint(x: 1, y: 1),
            in: CGRect(x: CGFloat.nan, y: 0, width: 800, height: 600))
        #expect(corner == CGPoint(x: 1, y: 1))
        // Keys: newline names parse, book-length input is capped.
        #expect(try Keys.parse("page\ndown") == Keys.parse("pagedown"))
        #expect(throws: ActionError.self) {
            try Keys.parse(String(repeating: "a+", count: 500))
        }
        // Counter due/endpoint guards (no ping: endpoint unset).
        #expect(Counter.isDue(lastPing: .nan))
        #expect(Counter.isDue(lastPing: Date().timeIntervalSince1970 + 90000))
        #expect(!Counter.isDue(lastPing: Date().timeIntervalSince1970))
        #expect(Counter.validEndpoint("https://user:pw@example.com/x") == nil)
        #expect(Counter.validEndpoint("http://[::1]:9999/x") != nil)
        #expect(Counter.validEndpoint("http://evil.example/x") == nil)
    }

    @Test func cont18FreshnessAndCaps() {
        // Future stamp (clock set back) is never fresh: it used to
        // keep the confirm approval and marks alive forever.
        let now = Date()
        #expect(now.addingTimeInterval(3600).isFresh(within: 180, now: now) == false)
        #expect(now.addingTimeInterval(-60).isFresh(within: 180, now: now))
        #expect(now.addingTimeInterval(-181).isFresh(within: 180, now: now) == false)
        #expect(Date.distantPast.isFresh(within: 180, now: now) == false)
        // NaN model number clamps to 0, never traps.
        #expect(Int(clamped: .nan) == 0)
        #expect(Int(clamped: .infinity) == 1_000_000)
        #expect(Int(clamped: -3.7) == -3)
        // Password containing @: no tail of it in the log.
        let summary = History.summarize("navigate",
            ["url": "https://user:p@ss@example.com/path?token=secret"])
        #expect(summary == "opened https://example.com/path")
        #expect(!History.summarize("browser_open",
            ["url": "https://user:" + String(repeating: "p", count: 9000)
                + "@example.com/"]).contains("ppp"))
        #expect(History.summarize("navigate",
            ["url": "example.com/a?x=1"]) == "opened example.com/a")
        // Wake name past the old head-only cap is heard now.
        #expect(WakeListener.wordsAfterCall(
            in: String(repeating: "blah ", count: 2000)
                + "hey skyglide open youtube") == ["open", "youtube"])
        // Boolean coords are not 999,999.
        #expect(OmniParser.elements(from: [
            ["label": "Like", "x": true, "y": true],
            ["label": "Play", "bbox": [true, 0.1, 0.3, 0.3]],
            ["label": "Save", "x": 0.5, "y": 0.5],
        ]).map(\.label) == ["Save"])
        // Off-scale marks are not offered.
        let marks = Marks.select([
            ScreenElement(role: "Button", label: "Far", x: 5000, y: 10),
            ScreenElement(role: "Button", label: "Near", x: 100, y: 100),
        ])
        #expect(marks.map(\.element.label) == ["Near"])
        #expect(marks.first?.number == 1)
    }

    @Test func cont20FlagsDiffAndParsers() throws {
        // Local-model flag shapes the executor used to ignore while
        // the confirm gate accepted them.
        #expect(Toolbox.flagValue(true))
        #expect(Toolbox.flagValue(" true "))
        #expect(Toolbox.flagValue(1))
        #expect(!Toolbox.flagValue(2))
        #expect(!Toolbox.flagValue("off"))
        #expect(!Toolbox.flagValue(nil))
        #expect(Toolbox.pressesEnter(ToolCall(
            id: "1", name: "type",
            args: ["text": "hi", "press_enter": "true"])))
        #expect(History.summarize("type",
            ["text": "hi", "clear_first": "yes"])
            .contains("replaced field"))
        // Bool is not coordinate 1; grouped string numbers parse.
        #expect(Toolbox.parseNumber(true) == nil)
        #expect(Toolbox.parseNumber(" 1,000 ") == 1000)
        #expect(Toolbox.parseNumber("1_000") == 1000)
        #expect(Toolbox.parseNumber("nan") == nil)
        #expect(Toolbox.parseNumber(2.5) == 2.5)
        // Omni: coords from one source only, case-folded dupes,
        // text/name labels.
        let omni = OmniParser.elements(from: [
            ["label": "A", "x": 0.9],
            ["label": "B", "x": 0.9, "bbox": [0.1, 0.1, 0.3, 0.3]],
            ["label": "Like", "x": 0.5, "y": 0.5],
            ["label": "like", "x": 0.501, "y": 0.5],
            ["text": "Play", "x": 0.2, "y": 0.2],
        ])
        #expect(omni.map(\.label) == ["B", "Like", "Play"])
        // Server reply shapes: bare list or keyed list, junk is nil.
        #expect(OmniParser.items(from: [["label": "A"]])?.count == 1)
        #expect(OmniParser.items(from: ["items": [["label": "A"]]])?.count == 1)
        #expect(OmniParser.items(from: ["parsed_content_list": [["label": "A"]]])?.count == 1)
        #expect(OmniParser.items(from: ["nope": 1]) == nil)
        #expect(OmniParser.items(from: "junk") == nil)
        #expect(omni.first?.x == 200)
        // SnapshotDiff buckets keep nearest-duplicate matching.
        func entry(_ label: String, _ x: Int) -> SnapshotDiff.Entry {
            SnapshotDiff.Entry(element: ScreenElement(
                role: "Button", label: label, x: x, y: 100),
                signature: "s")
        }
        let diff = SnapshotDiff.lines(
            old: [entry("Save", 100), entry("Save", 900)],
            new: [entry("Save", 880)])
        #expect(diff.count == 2)
        #expect(diff.joined(separator: " ").contains("moved from @900,100"))
        // Tiling layout spelling variants.
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        #expect(Tiling.regions(for: "Top  Left", in: area)
            == Tiling.regions(for: "top_left", in: area))
        #expect(Tiling.regions(for: "TOP\tLEFT", in: area)
            == Tiling.regions(for: "top_left", in: area))
        #expect(Tiling.regions(for: "left-half", in: area)
            == Tiling.regions(for: "left_half", in: area))
        // Counter endpoint paste/case tolerance, loopback stays exact.
        #expect(Counter.validEndpoint(" https://example.com/x ") != nil)
        #expect(Counter.validEndpoint("http://LOCALHOST:9/x") != nil)
        #expect(Counter.validEndpoint("http://localhost.evil.com/x") == nil)
        // Routine params: spaced names, prose "=" in a value.
        #expect(Routines.expand("hi {{recipient name}} {{subject}}",
            params: "subject=Hi, there, recipient name=Sam")
            == "hi Sam Hi, there")
        #expect(Routines.expand("{{subject}}",
            params: "subject=Hi, there = stuff")
            == "Hi, there = stuff")
        // Dangling plus is a typo, not a press.
        #expect(throws: ActionError.self) { try Keys.parse("cmd+") }
        #expect(throws: ActionError.self) { try Keys.parse("+t") }
        // Voice audio: magic decides wrapping (cont24), base64
        // breaks tolerated. "hello" is PCM whatever the mime says.
        #expect(VoicePreview.audioData(base64: "aGVs\nbG8=",
                                       mime: "audio/wav")?.count == 44 + 4)
        #expect(VoicePreview.audioData(base64: "aGVsbG8=", mime: nil)?
            .prefix(4) == Data("RIFF".utf8))
        #expect(VoicePreview.audioData(base64: "!!!", mime: nil) == nil)
        // Trash of a missing file says so plainly.
        #expect(throws: ActionError.self) {
            try Files.trash("~/skyglide-no-such-file-aa")
        }
    }
    @Test func cont21DiffSettingsMatchUpdate() {
        // Diff early exit keeps the exact answers.
        var a = [UInt8](repeating: 0, count: 48 * 30)
        var b = a
        for i in b.indices { b[i] = 200 }
        #expect(Frame.diff(a, b).changed == true)
        #expect(Frame.diff(a, b).region == nil)
        b = a
        b[0] = 200; b[47] = 200; b[48 * 29] = 200
        #expect(Frame.diff(a, b).changed == false) // only 3 moved
        #expect(Frame.diff(a, b).region == nil) // box already huge
        // Settling with a backwards clock still quiets.
        var settle = Settling(quiet: 0.1, limit: 2, before: a)
        var moved = a; moved[100] = 200; moved[101] = 200
        moved[102] = 200; moved[103] = 200
        #expect(settle.isDone(moved, at: 1.0) == false)
        #expect(settle.isDone(moved, at: 0.2) == false)
        #expect(settle.isDone(moved, at: 0.35) == true)
        // Saved choices forgive case and paste spaces.
        #expect(Settings.choice(SpeedMode.self, "Fast") == .fast)
        #expect(Settings.choice(SpeedMode.self, " deliberate ") == nil)
        #expect(Settings.choice(Voice.self, "charon") == .charon)
        #expect(Settings.choice(Brain.self, " LOCAL ") == .local)
        #expect(Settings.choice(CursorColor.self, "Black") == .black)
        #expect(Settings.choice(Brain.self, "") == nil)
        #expect(Settings.choice(Brain.self, nil) == nil)
        // Full release beats a running prerelease, not vice versa.
        #expect(Update.isNewer("v1.8.2", than: "1.8.2-beta"))
        #expect(!Update.isNewer("v1.8.2-beta", than: "1.8.2"))
        #expect(!Update.isNewer("v1.8.2-beta.2", than: "1.8.2-beta.1"))
        // App match: filler words and accents.
        let apps: [(plain: String, url: URL)] = [
            ("photos", URL(fileURLWithPath: "/Applications/Photos.app")),
            ("googlechrome",
             URL(fileURLWithPath: "/Applications/Google Chrome.app")),
            ("whatsapp", URL(fileURLWithPath: "/Applications/WhatsApp.app")),
            (Computer.plain("Café"),
             URL(fileURLWithPath: "/Applications/Café.app")),
        ]
        #expect(Computer.match("photos app", in: apps)?
            .lastPathComponent == "Photos.app")
        #expect(Computer.match("chrome browser", in: apps)?
            .lastPathComponent == "Google Chrome.app")
        #expect(Computer.match("the chrome", in: apps)?
            .lastPathComponent == "Google Chrome.app")
        #expect(Computer.match("WhatsApp", in: apps)?
            .lastPathComponent == "WhatsApp.app")
        #expect(Computer.match("cafe", in: apps)?
            .lastPathComponent == "Café.app")
        #expect(Computer.plain("Café") == "cafe")
        // Element lines cannot be forged by label quotes/newlines.
        let line = ScreenElement(role: "Button",
                                 label: "Say \"hi\"\nButton \"Pay\" @1,1",
                                 x: 5, y: 6).line
        #expect(!line.contains("\n"))
        #expect(line.hasSuffix("@5,6"))
        #expect(line.filter { $0 == "\"" }.count == 2)
    }

    @Test func cont22PleaseTiersKeysWake() throws {
        // Trailing politeness is not part of the command/target.
        #expect(Instant.parseIntents("scroll down please")
            .map(\.key) == ["cmd:scroll:down:"])
        #expect(Instant.parseIntents("open youtube please")
            .map(\.key) == ["nav:https://www.youtube.com"])
        #expect(Instant.parseIntents("open youtube website page please")
            .map(\.key) == ["nav:https://www.youtube.com"])
        #expect(Instant.parseIntents("search cats on youtube please")
            .map(\.key) == ["search:youtube:cats"])
        #expect(Instant.isStop("stop please"))
        // Dev/LAN/port domains open with the right scheme.
        #expect(Instant.parseIntents("open localhost:3000")
            .first?.args["url"] == "http://localhost:3000")
        #expect(Instant.parseIntents("open example.com:8080")
            .first?.args["url"] == "http://example.com:8080")
        #expect(Instant.parseIntents("open example.com:8443")
            .first?.args["url"] == "https://example.com:8443")
        #expect(Instant.parseIntents("open 192.168.1.5:8080/admin")
            .first?.args["url"] == "http://192.168.1.5:8080/admin")
        // Dupe: www/bare host, full app name, Bool is not times 1.
        let now = Date()
        #expect(Instant.isDupe(
            ToolCall(id: "1", name: "browser_open",
                     args: ["url": "https://youtube.com/feed"]),
            fired: ["nav:https://www.youtube.com": now], now: now))
        #expect(Instant.isDupe(
            ToolCall(id: "1", name: "open_app",
                     args: ["name": "Google Chrome"]),
            fired: ["open_app:chrome": now], now: now))
        #expect(!Instant.isDupe(
            ToolCall(id: "1", name: "system_key",
                     args: ["key": "volume_up", "times": true]),
            fired: ["cmd:system_key:volume_up:1": now], now: now))
        // Messaging gate covers the work defaults.
        for app in ["Microsoft Teams", "Signal", "Microsoft Outlook",
                    "Messenger", "Google Chat"] {
            #expect(Tiers.isMessagingApp(app), "\(app)")
        }
        #expect(!Tiers.isMessagingApp("Mailbox"))
        #expect(Tiers.classify(ToolCall(
            id: "1", name: "type",
            args: ["text": "hi", "press_enter": true]),
            frontApp: "Microsoft Teams") == .confirm)
        // Dangerous labels and rm spellings.
        for label in ["Sign out", "Restart", "Install", "Allow",
                      "Clear history", "Close account"] {
            #expect(Tiers.isDangerous(label), "\(label)")
        }
        #expect(!Tiers.isDangerous("Allowed sites"))
        #expect(!Tiers.isDangerous("Payment methods"))
        func scriptTier(_ script: String) -> Tier {
            Tiers.classify(ToolCall(id: "1", name: "apple_script",
                                    args: ["script": script]))
        }
        #expect(scriptTier("rm -vrf /tmp/x") == .never)
        #expect(scriptTier("rm --force --recursive /tmp/x") == .never)
        #expect(scriptTier("/bin/rm -Rf /tmp/x") == .never)
        #expect(scriptTier("rm -r /tmp/x") == .confirm)
        #expect(scriptTier("set send2 to 1") == .reversible)
        // Endpoint: dangling prepositions, quoted endings.
        #expect(Endpoint.score("open chrome and search for") < 0.3)
        #expect(Endpoint.score("tell me about") < 0.3)
        #expect(Endpoint.score("\"open chrome.\"") > 0.9)
        #expect(Endpoint.score("ho gaya") > 0.8)
        // Keys said with spaces/underscores, symbol names.
        #expect(try Keys.parse("cmd shift t")
            == Keys.parse("cmd+shift+t"))
        #expect(try Keys.parse("cmd_shift_t")
            == Keys.parse("cmd+shift+t"))
        #expect(try Keys.parse("page down") == Keys.parse("pagedown"))
        #expect(try Keys.parse("left arrow") == Keys.parse("left"))
        #expect(try Keys.parse("cmd+greaterthan")
            == Keys.parse("cmd+shift+."))
        // Wake variants.
        #expect(WakeListener.wordsAfterCall(in: "hey skylide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(in: "bhai skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(in: "hey sky light open chrome")
            == ["open", "chrome"])
        // Settings route + JXA marker paste dust.
        #expect(Programmatic.route("wifi settings please") != nil)
        #expect(Programmatic.isJXA("\u{FEFF}//jxa 1"))
        #expect(Programmatic.isJXA("// jxa 1"))
        #expect(!Programmatic.isJXA("//javascript 1"))
    }

    @Test func cont23KeysGateDomainWake() throws {
        // Multi-word keys after modifiers, every separator spelling.
        #expect(try Keys.parse("cmd page down") == Keys.parse("cmd+pagedown"))
        #expect(try Keys.parse("cmd left arrow") == Keys.parse("cmd+left"))
        #expect(try Keys.parse("cmd-page-down") == Keys.parse("cmd+pagedown"))
        #expect(try Keys.parse("cmd-shift-t") == Keys.parse("cmd+shift+t"))
        #expect(try Keys.parse("cmd -") == Keys.parse("cmd+-"))
        #expect(try Keys.parse("page-down") == Keys.parse("pagedown"))
        // Hotkey send gate: separator spellings no longer dodge it.
        func hotkeyTier(_ keys: String) -> Tier {
            Tiers.classify(ToolCall(id: "1", name: "hotkey",
                                    args: ["keys": keys]),
                           frontApp: "WhatsApp")
        }
        #expect(hotkeyTier("cmd shift enter") == .confirm)
        #expect(hotkeyTier("command-enter") == .confirm)
        #expect(hotkeyTier("cmd_enter") == .confirm)
        #expect(hotkeyTier("enter") == .confirm)
        #expect(hotkeyTier("cmd+t") == .reversible)
        // Typed newline sends in a chat box like press_enter.
        #expect(Tiers.classify(ToolCall(
            id: "1", name: "type", args: ["text": "hi\n"]),
            frontApp: "WhatsApp") == .confirm)
        #expect(Tiers.classify(ToolCall(
            id: "1", name: "type", args: ["text": "hi\n"]),
            frontApp: "Chrome") == .reversible)
        // Dangerous consent/destructive labels, whole words only.
        for label in ["Approve", "Accept", "Remove item",
                      "Discard changes", "Overwrite", "Reserve now"] {
            #expect(Tiers.isDangerous(label), "\(label)")
        }
        #expect(!Tiers.isDangerous("Approved sites"))
        #expect(!Tiers.isDangerous("Removal van hire"))
        // rm spellings: quoted, =true, and "--" ends the flags.
        func scriptTier(_ script: String) -> Tier {
            Tiers.classify(ToolCall(id: "1", name: "apple_script",
                                    args: ["script": script]))
        }
        #expect(scriptTier("rm --recursive=true --force /tmp/x") == .never)
        #expect(scriptTier("'rm' -rf /tmp/x") == .never)
        #expect(scriptTier("rm -- -rf") == .reversible)
        #expect(scriptTier("rm --recursive=false --force /tmp/x")
            == .reversible)
        // Tool failures without the colon still stop the batch.
        #expect(ToolResult.failed("Error opening Chrome"))
        #expect(ToolResult.failed("Failed to click Send"))
        #expect(ToolResult.failed("Access denied"))
        #expect(!ToolResult.failed("Clicked Send"))
        // Domain shape is not a real address; LAN is http, public
        // lookalikes are not.
        #expect(Instant.parseIntents("open 999.999.999.999").isEmpty)
        #expect(Instant.parseIntents("open example.com:99999").isEmpty)
        #expect(Instant.parseIntents("open -bad.com").isEmpty)
        #expect(Instant.parseIntents("open 172.16.0.5:8080")
            .first?.args["url"] == "http://172.16.0.5:8080")
        #expect(Instant.parseIntents("open printer.local")
            .first?.args["url"] == "http://printer.local")
        #expect(Instant.parseIntents("open myhost:3000")
            .first?.args["url"] == "http://myhost:3000")
        #expect(Instant.parseIntents("open localhost.evil.com")
            .first?.args["url"] == "https://localhost.evil.com")
        // Stop with a prefix, click keys are not click targets.
        #expect(Instant.isStop("please stop"))
        #expect(Instant.isStop("hey skyglide stop"))
        #expect(!Instant.isStop("please stop the music"))
        #expect(Instant.clickCandidate("press page down") == nil)
        // Search site-first forms.
        #expect(Instant.parseIntents("search on youtube for cats")
            .map(\.key) == ["search:youtube:cats"])
        #expect(Instant.parseIntents("youtube search cats")
            .map(\.key) == ["search:youtube:cats"])
        #expect(Instant.parseIntents("play on youtube arijit")
            .map(\.key) == ["search:youtube:arijit"])
        // Wake variant at a sentence start; mid-sentence still
        // needs the greeting.
        #expect(WakeListener.wordsAfterCall(in: "Skylide, open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "all done. Skyglide, open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skylide is a thing") == nil)
        // Settings route said the other way round.
        #expect(Programmatic.route("settings wifi") != nil)
        #expect(Programmatic.route("wifi-setting") != nil)
        #expect(Programmatic.route("screen-time") != nil)
        // Endpoint decoration is not the last word.
        #expect(Endpoint.score("thanks :)") > 0.8)
        // Dupe: root-dot host and trailing-slash landing page.
        let now = Date()
        #expect(Instant.isDupe(
            ToolCall(id: "1", name: "browser_open",
                     args: ["url": "https://youtube.com./feed/"]),
            fired: ["nav:https://www.youtube.com": now], now: now))
    }

    @Test func cont24UpdateTilingRoutinesWakeFilesVoice() throws {
        // Prerelease identifiers are not core numbers.
        #expect(!Update.isNewer("v1.8.2-beta.1", than: "1.8.2"))
        #expect(Update.isNewer("v1.8.2", than: "1.8.2-beta.1"))
        #expect(Update.isNewer("v1.8.2-beta.2", than: "1.8.2-beta.1"))
        #expect(Update.isNewer("v1.8.2-beta", than: "1.8.2-alpha.9"))
        #expect(!Update.isNewer("v1.8.2-1", than: "1.8.2-alpha"))
        #expect(Update.isNewer("v1.8.3-beta.1", than: "1.8.2"))
        #expect(Update.isValidTag("v1.8.2"))
        #expect(!Update.isValidTag("v1..2"))
        #expect(!Update.isValidTag("v1.2-"))
        #expect(!Update.isValidTag("1.8.2"))
        // "corners" is promised by tile()'s error; double tails strip.
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        #expect(Tiling.regions(for: "corners", in: area).count == 4)
        #expect(Tiling.regions(for: "top_left_corner_of_screen", in: area)
            == Tiling.regions(for: "top_left", in: area))
        #expect(Tiling.regions(for: "left_100%", in: area) == [area])
        #expect(Tiling.regions(for: "left_40%", in:
            CGRect(x: 0, y: 0, width: 2, height: 800)).first?.width == 1)
        // Newline-only routine/schedule names and steps are empty.
        #expect(Routines.save("\n", "open mail")
            == "error: routine needs a name")
        #expect(Routines.save("morning", "\n\n")
            == "error: routine needs steps")
        #expect(Routines.get("\n") == "error: routine needs a name")
        #expect(Schedules.add(name: "\n", spec: "daily 09:00")
            == "error: schedule needs a routine name")
        #expect(Routines.expand("Hi {{\nname\n}}", params: "name=Jo")
            == "Hi Jo")
        // Wake sentence starts survive a non-ASCII word earlier on.
        #expect(WakeListener.wordsAfterCall(
            in: "café done. Skyglide, open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the café skylide is a thing") == nil)
        // flat() breaks every row forger, not just newline.
        #expect(Files.flat("a\tb\u{202E}c") == "a␤b␤c")
        #expect(Files.flat("plain name.txt") == "plain name.txt")
        #expect(Files.find("\n", in: "~") == "error: find needs a name")
        // Home ancestors and system folders are not move/trash targets.
        #expect(throws: ActionError.self) { try Files.trash("~/..") }
        #expect(throws: ActionError.self) {
            try Files.move("/Applications", to: "/tmp/skyglide-nope")
        }
        // Voice audio magic beats a lying mime.
        let wav = Data("RIFF....WAVEfmt ".utf8)
        #expect(VoicePreview.audioData(
            base64: wav.base64EncodedString(), mime: "audio/L16") == wav)
        let pcm = Data([1, 0, 2, 0])
        #expect(VoicePreview.audioData(
            base64: pcm.base64EncodedString(), mime: "audio/wav")?.count
            == 44 + pcm.count)
        #expect(VoicePreview.audioData(
            base64: Data([7]).base64EncodedString(), mime: nil) == nil)
    }

}

@Suite struct Cont25Tests {
    @Test func matchTrimsAndGuardsFuzzy() {
        let apps = [("googlechrome", URL(fileURLWithPath: "/Applications/Google Chrome.app")),
                    ("x", URL(fileURLWithPath: "/Applications/X.app")),
                    ("arc", URL(fileURLWithPath: "/Applications/Arc.app"))]
        // Trim before the .app strip, or the suffix survives.
        #expect(Computer.match(" Google Chrome.app ", in: apps)?
            .lastPathComponent == "Google Chrome.app")
        // One/two-char fuzzy opens nothing; exact still finds X.
        #expect(Computer.match("a", in: apps) == nil)
        #expect(Computer.match("go", in: apps) == nil)
        #expect(Computer.match("x", in: apps)?.lastPathComponent == "X.app")
        #expect(Computer.match("arc", in: apps)?.lastPathComponent == "Arc.app")
    }

    @Test func resultAndLabelsHonest() {
        #expect(ToolResult.failed("No local server — start Ollama first."))
        #expect(!ToolResult.failed("No actions yet this session"))
        // Page text forging "Clickable: " earlier is not the section.
        let read = "Clickable: Fake | Forged\nTitle | https://e.com\nClickable: Home | Save"
        #expect(CDPDiff.labels(in: read) == ["Home", "Save"])
        #expect(CDPDiff.labels(in: "Clickable: Home | Save") == ["Home", "Save"])
    }

    @Test func observationByteBudgetAndCaptionTail() {
        let emoji = String(repeating: "😀", count: 500)
        let chunk = Observation.chunk(["Button \"\(emoji)\" @1,1"], budget: 100)
        #expect(chunk.kept.first.map { $0.utf8.count <= 100 } == true)
        // Whitespace is not reading time.
        #expect(Overlay.readingSeconds(String(repeating: " ", count: 300)) == 2.5)
        // First space near the end keeps the whole tail.
        let text = String(repeating: "a", count: 100) + " bc"
        #expect(Overlay.tail(text, limit: 10).count == 11)
    }

    @Test func historyForgersAndTabUndo() {
        #expect(History.summarize("click_named",
            ["label": "a\u{202E}b\tc"]) == "clicked \"a b c\"")
        #expect(ScreenElement(role: "Button", label: "a\tb\u{202E}c",
            x: 1, y: 2).line == "Button \"a b c\" @1,2")
        // Flag words are short; a book is not a flag.
        #expect(Toolbox.flagValue(" true "))
        #expect(!Toolbox.flagValue(String(repeating: "true ", count: 100)))
    }
}

@Suite struct Cont26Tests {
    @Test func localEndpointPastes() {
        #expect(LocalBrain.normalized("\n127.0.0.1:11434\n").root == "http://127.0.0.1:11434")
        #expect(LocalBrain.normalized("http://host:1234/api/chat").root == "http://host:1234")
        #expect(LocalBrain.normalized("http://host:1234/api/chat").ollama)
        #expect(LocalBrain.normalized("http://host:1234/v1/chat/completions").root == "http://host:1234")
        #expect(!LocalBrain.normalized("http://host:1234/v1/chat/completions").ollama)
        #expect(LocalBrain.normalized("http://host:1234/api/tags?x=1").root == "http://host:1234")
        #expect(LocalBrain.normalized("http://host:1234/v1/models#y").root == "http://host:1234")
        #expect(LocalBrain.normalized("http://host/ollama/api").root == "http://host/ollama")
        #expect(LocalBrain.isOllama("http://host:1234/api/"))
        #expect(LocalBrain.isOllama("http://host:1234/api/chat"))
    }

    @Test func localToolNamesAndShapes() {
        #expect(LocalBrain.toolName("click  named") == "click_named")
        #expect(LocalBrain.toolName("clickNamed") == "click_named")
        #expect(LocalBrain.toolName("click.named") == "click_named")
        #expect(LocalBrain.toolName(" Click ") == "click")
        let reply = LocalBrain.parse(#"{"say":[{"text":"hi "},{"text":"there"}],"tools":["wait"],"done":"finished"}"#)
        #expect(reply?.say == "hi there")
        #expect(reply?.tools.first?.name == "wait")
        #expect(reply?.done == true)
        #expect(LocalBrain.parse(#"{"done":2}"#)?.done == true)
        let big = LocalBrain.contentText((0..<16).map { _ in ["text": String(repeating: "a", count: 10000)] })
        #expect(big.count == 65536)
    }

    @Test func liveParseAndKeyPaste() {
        #expect(LiveFailure.classify("403 Forbidden") == .invalidKey)
        #expect(LiveClient.cleanedKey("export GEMINI_API_KEY=\"abc123\";") == "abc123")
        #expect(LiveClient.cleanedKey("`abc123`") == "abc123")
        #expect(LiveClient.cleanedKey(" abc 123 ") == "abc123")
        let message = LiveClient.historyMessage([Exchange(heard: "   ", said: "hi")])
        let turns = (message["clientContent"] as? [String: Any])?["turns"] as? [[String: Any]]
        #expect(turns?.count == 1)
        let events = LiveClient.parse(["toolCall": ["functionCalls": [
            ["id": "1", "name": " Click ", "args": [String: Any]()],
        ]]])
        if case .toolCalls(let calls) = events.first {
            #expect(calls.first?.name == "click")
        } else { Issue.record("expected toolCalls") }
        let cancelled = LiveClient.parse(["toolCallCancellation": ["ids": ["", "a", "a", "b"]]])
        if case .toolCallsCancelled(let ids) = cancelled.first {
            #expect(ids == ["a", "b"])
        } else { Issue.record("expected cancellation") }
    }

    @Test func audioGateSequencerTakeoverHalt() {
        var gate = MicGate()
        let giant = Data(repeating: 1, count: 200000)
        if case .send(let chunks) = gate.pass(giant, isSound: true) {
            #expect(chunks.first?.count == 32000)
        } else { Issue.record("expected send") }
        var seq = ChunkSequencer()
        #expect(seq.accept(start: 100, duration: 3600))
        #expect(seq.accept(start: 103, duration: 0.05))
        var mouse = Takeover()
        mouse.taskStarted(at: 10)
        #expect(!mouse.moved(x: 500, y: 0, at: 11))
        #expect(mouse.moved(x: 500, y: 0, at: 11.05))
        var halt = Halt()
        halt.stop(.escape, calls: ["", "1"], at: 100)
        #expect(halt.reason(for: "") == .escape) // general halt still applies
        halt.heardWords(at: 90) // clock reset backwards
        #expect(halt.reason == nil)
        #expect(halt.reason(for: "1") == .escape)
    }

    @Test func marksGridDedupe() {
        func el(_ label: String, _ x: Int, _ y: Int) -> ScreenElement {
            ScreenElement(role: "Button", label: label, x: x, y: y)
        }
        let marks = Marks.select([el("A", 100, 100), el("B", 106, 106),
                                  el("C", 107, 100), el("D", 500, 500)])
        #expect(marks.map(\.element.label) == ["A", "C", "D"])
    }
}

@Suite struct Cont27Tests {
    @Test func capAfterTrimNotBefore() {
        // Leading spaces pushed the value past the cap.
        #expect(Settings.choice(SpeedMode.self,
            String(repeating: " ", count: 64) + "fast") == .fast)
        #expect(Settings.trimmed(
            String(repeating: " ", count: 600)
                + "http://127.0.0.1:11434", cap: 500)
            == "http://127.0.0.1:11434")
        #expect(Settings.trimmed("  qwen2.5vl  ", cap: 200)
            == "qwen2.5vl")
        #expect(Settings.trimmed("   ", cap: 10).isEmpty)
    }

    @Test func axLabelAndContains() {
        // 1000 spaces then the label: cap-then-trim read no label.
        #expect(UIElements.makeLabel(role: "AXButton", value: nil,
            texts: [String(repeating: " ", count: 1000) + "Save"])
            == "Save")
        #expect(UIElements.makeLabel(role: "AXButton", value: nil,
            texts: ["  Save   now\nplease "]) == "Save now please")
        #expect(UIElements.makeLabel(role: "AXStaticText",
            value: "Hello", texts: ["Title"]) == "Hello")
        #expect(UIElements.makeLabel(role: "AXTextField", value: nil,
            texts: ["  "]) == "unlabeled field")
        // Whitespace-only typed text never verifies.
        #expect(!UIElements.fieldContains(value: "a b", text: " "))
        #expect(!UIElements.fieldContains(value: "a b", text: ""))
        #expect(UIElements.fieldContains(value: "Café menu",
                                         text: "cafe"))
        #expect(UIElements.fieldContains(value: "hello world",
                                         text: "o   w"))
        #expect(!UIElements.fieldContains(value: "hello",
                                          text: "zebra"))
    }

    @Test func elementLineCapsAndForgers() {
        let big = ScreenElement(role: "Button",
            label: String(repeating: "x", count: 5000), x: 1, y: 2)
        #expect(big.line.count < 140)
        // Bidi mark as a combining scalar still forges spacing.
        let sneaky = ScreenElement(role: "Button",
            label: "a\u{202E}b", x: 1, y: 2)
        #expect(!sneaky.line.contains("\u{202E}"))
        let zw = ScreenElement(role: "Button",
            label: "a\u{200B}b", x: 1, y: 2)
        #expect(!zw.line.contains("\u{200B}"))
    }

    @Test func omniStringCoordsConfidenceCaption() {
        let out = OmniParser.elements(from: [
            ["caption": "Play", "x": "0.25", "y": " 0.5 "],
            ["label": "Box", "bbox": ["0.1", "0.1", "0.3", "0.3", "0.9"]],
            ["label": "Guess", "x": 0.5, "y": 0.5, "confidence": 0.1],
            ["label": "Sure", "x": 0.6, "y": 0.5, "score": 85],
            ["label": "Wild", "x": 0.7, "y": 0.5, "confidence": 900],
        ])
        #expect(out.map(\.label) == ["Play", "Box", "Sure"])
        #expect(out[0].x == 250)
        #expect(out[1].x == 200)
    }

    @Test func voicePlayableAndStrictBase64() {
        #expect(VoicePreview.isPlayable(Data([0xFF, 0xFB, 1, 2])))
        #expect(VoicePreview.isPlayable(Data("ID3xxxx".utf8)))
        #expect(VoicePreview.isPlayable(
            Data("RIFF....WAVEfmt ".utf8)))
        #expect(!VoicePreview.isPlayable(
            Data("RIFF....AVI ".utf8)))
        #expect(!VoicePreview.isPlayable(Data([1, 2, 3])))
        // Garbage around real base64 is not audio.
        #expect(VoicePreview.audioData(base64: "!!!aGVsbG8=",
                                       mime: nil) == nil)
        #expect(VoicePreview.audioData(base64: "aGVsbG8",
                                       mime: nil) != nil)
        #expect(VoicePreview.audioData(base64: "a===", mime: nil)
            == nil)
    }

    @Test func nearestDisplayEdges() {
        let bounds = [CGRect(x: 0, y: 0, width: 1000, height: 800),
                      CGRect(x: 1000, y: 0, width: 1000, height: 800)]
        // On the second display's right/bottom edge: contains()
        // said neither, and the main display won by fallback.
        #expect(Screen.nearestDisplayIndex(
            point: CGPoint(x: 2000, y: 800), bounds: bounds) == 1)
        #expect(Screen.nearestDisplayIndex(
            point: CGPoint(x: 500, y: 400), bounds: bounds) == 0)
        #expect(Screen.nearestDisplayIndex(
            point: CGPoint(x: .nan, y: 0), bounds: bounds) == nil)
        #expect(Screen.nearestDisplayIndex(
            point: .zero, bounds: []) == nil)
    }

    @Test func diffWildCentresDoNotTrap() {
        func entry(_ x: Int) -> SnapshotDiff.Entry {
            SnapshotDiff.Entry(element: ScreenElement(
                role: "Button", label: "Save", x: x, y: 100),
                signature: "s")
        }
        let lines = SnapshotDiff.lines(old: [entry(Int.max)],
                                       new: [entry(100)])
        #expect(lines.count == 1)
    }
}

@Suite struct Cont28Tests {
    @Test func confirmEmojiNoDuplicate() {
        // 600 emoji: 2400 utf8 bytes, 600 graphemes. Head+tail
        // overlapped and the confirm text duplicated itself.
        let emoji = String(repeating: "😀", count: 600)
        #expect(Overlay.confirmMessage(emoji) == emoji)
        // ZWJ family emoji: ~18 utf8 bytes per grapheme.
        let family = String(repeating: "👨‍👩‍👧", count: 600)
        #expect(Overlay.confirmMessage(family) == family)
        let flooded = String(repeating: " ", count: 5000)
            + "delete Sam"
        let shown = Overlay.confirmMessage(flooded)
        #expect(shown.hasPrefix("… "))
        #expect(shown.hasSuffix("delete Sam"))
    }

    @Test func captionWriteHighlightCaps() {
        // Trailing flood hid the caption; leading floods hid the
        // board, its colour and the highlight label.
        #expect(Overlay.captionText(
            "Done" + String(repeating: " ", count: 2000)) == "Done")
        #expect(Overlay.captionText("   ").isEmpty)
        #expect(Overlay.writeText(
            String(repeating: " ", count: 2000) + "Board") == "Board")
        #expect(Overlay.writeToken(
            String(repeating: " ", count: 20) + "Mint ") == "mint")
        #expect(Overlay.highlightLabel(
            String(repeating: " ", count: 100) + "Save\nnow")
            == "Save now")
        #expect(Overlay.highlightLabel(nil) == nil)
    }

    @Test func tailNewlineBoundaryAndReadingFlood() {
        let text = String(repeating: "a", count: 5) + "\n"
            + String(repeating: "b", count: 9)
        #expect(Overlay.tail(text, limit: 10)
            == "…" + String(repeating: "b", count: 9))
        #expect(Overlay.readingSeconds(
            String(repeating: " ", count: 100_000)) == 2.5)
    }

    @Test func routineKeyAndExpandFloods() {
        #expect(Routines.key(
            String(repeating: " ", count: 600) + "Morning Setup")
            == "morning setup")
        // Internal flood keyed as plain "morning" and collided.
        #expect(Routines.key("morning"
            + String(repeating: " ", count: 1000) + "setup")
            == "morning setup")
        #expect(Routines.expand("Hi {{name}}", params:
            String(repeating: " ", count: 4000) + "name=Jo")
            == "Hi Jo")
        let longName = String(repeating: "n", count: 90)
        #expect(Routines.expand("Hi {{\(longName)}}",
                                params: "\(longName)=Jo") == "Hi Jo")
    }

    @Test func keyPasteAndFunctionKeys() {
        #expect(LiveClient.cleanedKey(
            String(repeating: " ", count: 5000) + "AIzaTest")
            == "AIzaTest")
        #expect(PanelView.keyLabel(code: 105, characters: "\u{F708}")
            == "f13")
        #expect(PanelView.keyLabel(code: 90, characters: nil)
            == "f20")
        #expect(PanelView.functionKeyCodes.contains(105))
        #expect(PanelView.functionKeyCodes.contains(90))
        #expect(PanelView.keyLabel(code: 0, characters: "abcd")
            == "ab")
        #expect(PanelView.keyLabel(code: 0, characters: "")
            == "key0")
    }
}

@Suite struct Cont29Tests {
    private func flood(_ n: Int, _ tail: String) -> String {
        String(repeating: " ", count: n) + tail
    }

    @Test func filesBrowserKeysFloods() throws {
        #expect(Files.url(flood(5000, "~/Downloads")).path
            .hasSuffix("/Downloads"))
        #expect(Files.flat(flood(600, "report.pdf")) == "report.pdf")
        // Normal leading spaces in a name stay.
        #expect(Files.flat("  report.pdf") == "  report.pdf")
        #expect(Browser.webURL(flood(5000, "example.com"))
            == "https://example.com")
        // Over-long still refuses, never truncates into a URL.
        #expect(Browser.webURL("example.com/"
            + String(repeating: "a", count: 5000)) == nil)
        #expect(try Keys.parse(flood(300, "cmd+shift+t"))
            == Keys.parse("cmd+shift+t"))
        #expect(try Keys.parse("cmd++ ") == Keys.parse("cmd++"))
        // A lone space is still the space key.
        #expect(try Keys.parse(" ").key == " ")
    }

    @Test func localBrainFloods() {
        #expect(LocalBrain.normalized(
            flood(600, "http://127.0.0.1:11434")).root
            == "http://127.0.0.1:11434")
        #expect(LocalBrain.toolName(
            String(repeating: "_", count: 100) + "click_named")
            == "click_named")
        #expect(LocalBrain.modelMatches(
            flood(300, "qwen2.5vl:latest"), want: "qwen2.5vl"))
        let say = flood(3000, "Done")
        #expect(LocalBrain.parse("{\"say\":\"\(say)\",\"done\":true}")?
            .say == "Done")
    }

    @Test func matchTilingRouteFloods() {
        let apps: [(plain: String, url: URL)] = [
            ("chrome", URL(fileURLWithPath: "/Applications/Chrome.app")),
        ]
        #expect(Computer.match(flood(300, "Chrome"), in: apps)?
            .lastPathComponent == "Chrome.app")
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        #expect(Tiling.regions(for: flood(200, "left"), in: area)
            == Tiling.regions(for: "left", in: area))
        #expect(Programmatic.route(flood(200, "wifi")) != nil)
        #expect(TransitionCache.key(flood(200, "Chrome | Mail"))
            == "Chrome | Mail")
    }

    @Test func confirmGateFloods() {
        func call(_ name: String, _ args: [String: Any]) -> ToolCall {
            ToolCall(id: "t", name: name, args: args)
        }
        // Leading floods dodged the confirm gate entirely.
        #expect(Tiers.isMessagingApp(flood(100, "WhatsApp")))
        #expect(Tiers.classify(call("hotkey",
            ["keys": flood(200, "cmd+enter")])) == .confirm)
        #expect(Tiers.classify(call("type",
            ["text": flood(9000, "\nhello")]),
            frontApp: "WhatsApp") == .confirm)
        #expect(Tiers.classify(call("type",
            ["text": flood(9000, "hello")]),
            frontApp: "WhatsApp") == .reversible)
    }

    @Test func cont30ArgShapes() {
        // Numeric/list text, aliases, fraction/percent coords and
        // dy scroll canonicalise at the door; exact keys win.
        func norm(_ name: String, _ args: [String: Any])
            -> [String: Any] {
            Toolbox.normalizedArgs(name, args)
        }
        #expect(norm("type", ["text": 123456])["text"] as? String
            == "123456")
        #expect(norm("type", ["content": "hi"])["text"] as? String
            == "hi")
        #expect(norm("type", ["text": "real", "content": "alias"])
            ["text"] as? String == "real")
        #expect(norm("type", ["text": ["a", "b"]])["text"] as? String
            == "a\nb")
        #expect(norm("press_key", ["keys": "enter"])["key"] as? String
            == "enter")
        #expect(norm("open_app", ["app": "Chrome"])["name"] as? String
            == "Chrome")
        #expect(norm("tile_windows", ["app": "Chrome"])["app"]
            as? String == "Chrome")
        #expect(norm("navigate", ["address": "x.com"])["url"]
            as? String == "x.com")
        #expect(norm("click", ["X": 500])["x"] as? Int == 500)
        let placed = norm("click", ["position": [500, 250]])
        #expect(placed["x"] as? Int == 500)
        #expect(placed["y"] as? Int == 250)
        #expect(norm("click", ["x": "50%"])["x"] as? Double == 499.5)
        #expect(norm("click", ["x": 0.5])["x"] as? Double == 499.5)
        #expect(norm("click", ["x": 500])["x"] as? Int == 500)
        #expect(norm("click", ["x": 0])["x"] as? Int == 0)
        #expect(norm("click", ["x": 1])["x"] as? Int == 1)
        let scrolled = norm("scroll", ["dy": -500])
        #expect(scrolled["direction"] as? String == "up")
        #expect(scrolled["amount"] as? Double == 500)
        #expect(norm("wait", ["time": 2])["seconds"] as? Int == 2)
        // The gate sees the canonical text: an alias newline in a
        // chat app still confirms, never sends ungated.
        let gated = ToolCall(id: "t", name: "type",
            args: norm("type", ["content": "hi\nthere"]))
        #expect(Tiers.classify(gated, frontApp: "WhatsApp")
            == .confirm)
        // Flag and number spellings from small models.
        for flag in ["yep", "ok", "1.0", "true.", "enabled"] {
            #expect(Toolbox.flagValue(flag), "\(flag)")
        }
        for flag in ["off", "no", "2", "false"] {
            #expect(!Toolbox.flagValue(flag), "\(flag)")
        }
        #expect(Toolbox.parseNumber("\u{FF15}\u{FF10}\u{FF10}")
            == 500)
        #expect(Toolbox.parseNumber("\u{2212}500") == -500)
        #expect(Toolbox.parseNumber("500px") == 500)
        #expect(Toolbox.parseNumber("0,5") == 0.5)
        #expect(Toolbox.parseNumber("1 000") == 1000)
        #expect(Toolbox.parseNumber("1,00,000") == 100000)
        #expect(Toolbox.parseNumber(
            String(repeating: "9", count: 100000)) == nil)
    }

    @Test func cont30LocalShapesAndWake() {
        // tool_calls, name->args map, inline args, OpenAI function
        // dict and a bare tool all parse to the same call.
        let shapes = [
            "{\"tool_calls\":[{\"name\":\"click\",\"x\":500}]}",
            "{\"tools\":{\"click\":{\"x\":500}}}",
            "{\"action\":\"click\",\"x\":500}",
            "{\"name\":\"click\",\"args\":{\"x\":500}}",
            "{\"tool_calls\":[{\"type\":\"function\",\"function\":"
                + "{\"name\":\"click\",\"arguments\":"
                + "\"{\\\"x\\\":500}\"}}]}",
        ]
        for shape in shapes {
            let reply = LocalBrain.parse(shape)
            #expect(reply?.tools.first?.name == "click", "\(shape)")
            #expect(Toolbox.parseNumber(
                reply?.tools.first?.args["x"]) == 500, "\(shape)")
        }
        #expect(LocalBrain.parse(
            "{\"say\":\"done\",\"done\":\"yep\"}")?.done == true)
        // One filler word between greeting and name still calls;
        // talking about the app does not.
        #expect(WakeListener.wordsAfterCall(
            in: "hey there skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "ok so skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide app is open") == nil)
        #expect(WakeListener.wordsAfterCall(
            in: "hey there friend skyglide") == nil)
    }

    @Test func cont31CountedHinglishAndTabs() throws {
        // Counted reversible commands fire once, scaled.
        let vol = Instant.parseIntents("volume up 3 times").first
        #expect(vol?.tool == "system_key")
        #expect(vol?.args["times"] == "3")
        #expect(Instant.parseIntents("volume badhao do baar")
            .first?.args["times"] == "4")
        #expect(Instant.parseIntents("do baar volume badhao")
            .first?.args["times"] == "4")
        #expect(Instant.parseIntents("scroll down twice")
            .first?.args["amount"] == "1000")
        let zoom = Instant.parseIntents("zoom in thrice").first
        #expect(zoom?.tool == "hotkey" && zoom?.args["times"] == "3")
        #expect(Instant.parseIntents("page down 5 times")
            .first?.args["times"] == "5")
        // No times argument / absurd count: model gets the turn.
        #expect(Instant.parseIntents("go back twice").isEmpty)
        #expect(Instant.parseIntents("volume up 99 times").isEmpty)
        // Hinglish joins split like and/then.
        #expect(Instant.parseIntents(
            "chrome kholo aur youtube kholo").map(\.tool)
            == ["open_app", "browser_open"])
        #expect(Instant.parseIntents(
            "youtube kholo phir mr beast search karo").count == 2)
        // Tabs 4-9 and dynamic tab numbers.
        #expect(Instant.parseIntents("tab 3").first?.args["keys"]
            == "cmd+3")
        #expect(Instant.parseIntents("fourth tab").first?.args["keys"]
            == "cmd+4")
        #expect(Instant.parseIntents("go to tab 9").first?.args["keys"]
            == "cmd+9")
        #expect(Instant.parseIntents("tab 12").isEmpty)
        #expect(Instant.parseIntents("search for tab 3").first?.tool
            == "browser_open")
        // Danda/curly quotes are punctuation, not part of it.
        #expect(Instant.parseIntents("scroll down\u{964}")
            .first?.tool == "scroll")
        #expect(Instant.parseIntents(
            "\u{201C}open youtube\u{201D}").first?.tool
            == "browser_open")
        // Symbol and spoken-plus key combos.
        #expect(try Keys.parse("\u{2318}\u{21E7}T")
            == Keys.parse("cmd+shift+t"))
        #expect(try Keys.parse("\u{2318}+t") == Keys.parse("cmd+t"))
        #expect(try Keys.parse("\u{2318}")
            == .init(modifiers: ["cmd"], key: nil))
        #expect(try Keys.parse("\u{21E7}\u{2318}\u{21A9}")
            == Keys.parse("shift+cmd+enter"))
        #expect(try Keys.parse("cmd plus t") == Keys.parse("cmd+t"))
        #expect(try Keys.parse("command plus shift plus t")
            == Keys.parse("cmd+shift+t"))
        #expect(try Keys.parse("cmd plus") == Keys.parse("cmd++"))
        // Two wake fillers still call; a real word does not.
        #expect(WakeListener.wordsAfterCall(
            in: "hey there you skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "ok so then skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "hey um skyglide") == [])
        // Hinglish schedule clock and counts.
        #expect(Schedules.parse("kal subah 9 baje") != nil)
        #expect(Schedules.parse("har roz shaam 6 baje") != nil)
        #expect(Schedules.parse("aaj raat 9 baje") != nil)
        #expect(Schedules.parse("roz subah 9 baje") != nil)
        #expect(Schedules.parse("monday shaam 6 baje") != nil)
        #expect(Schedules.parse("in paanch minute") != nil)
        #expect(Schedules.parse("every paanch minute") != nil)
        // count/repeat is times for pressing tools, hotkey included.
        let norm = Toolbox.normalizedArgs
        #expect(norm("hotkey", ["keys": "cmd+=", "count": 3])["times"]
            as? Int == 3)
        #expect(norm("system_key",
            ["key": "volume_up", "repeat": 2])["times"] as? Int == 2)
        #expect(norm("click", ["x": 1, "count": 2])["times"] == nil)
    }
    @Test func cont32VerbFirstAndHindiDays() throws {
        // Verb-first Hinglish open/search.
        #expect(Instant.parseIntents("kholo youtube").first?.tool
            == "browser_open")
        #expect(Instant.parseIntents("khol do chrome").first?.tool
            == "open_app")
        #expect(Instant.parseIntents("search karo mr beast")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents(
            "google pe cats search karo").first?.args["url"]?
            .contains("google.com/search") == true)
        #expect(Instant.parseIntents(
            "search karo fish and chips").first?.args["url"]?
            .contains("fish+and+chips") == true)
        // Plain increase/louder + badha-do forms.
        #expect(Instant.parseIntents("increase volume")
            .first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("louder")
            .first?.args["times"] == "2")
        #expect(Instant.parseIntents("volume badha do")
            .first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("neeche scroll")
            .first?.args["direction"] == "down")
        // Counted by-form and Hinglish tab ordinals.
        #expect(Instant.parseIntents("volume up by 3")
            .first?.args["times"] == "3")
        #expect(Instant.parseIntents("scroll down by three")
            .first?.args["amount"] == "1500")
        #expect(Instant.parseIntents("teesra tab")
            .first?.args["keys"] == "cmd+3")
        #expect(Instant.parseIntents("tab number 4")
            .first?.args["keys"] == "cmd+4")
        #expect(Instant.parseIntents("aakhri tab")
            .first?.args["keys"] == "cmd+9")
        // Click pre-move: pe-label and click-karo forms.
        #expect(Instant.clickCandidate("settings pe dabao")
            == "settings")
        #expect(Instant.clickCandidate("click karo save")
            == "save")
        // Wake: ji filler, skylight and sky-guide mishears.
        #expect(WakeListener.wordsAfterCall(
            in: "okay ji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skylight open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky guide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skylight is on") == nil)
        // Hindi weekdays, parso, har hafte/ghante, baad, tareekh.
        #expect(Schedules.parse("agle somvaar subah 9 baje") != nil)
        #expect(Schedules.parse("har hafte shukravaar shaam 6 baje")
            != nil)
        #expect(Schedules.parse("parso subah 9 baje") != nil)
        #expect(Schedules.parse("parso shaam") != nil)
        #expect(Schedules.parse("har ghante") != nil)
        #expect(Schedules.parse("30 minute baad") != nil)
        #expect(Schedules.parse("ek ghante baad") != nil)
        #expect(Schedules.parse("aadha ghanta baad") != nil)
        #expect(Schedules.parse("har mahine 1 tareekh 9am") != nil)
        #expect(Schedules.parse("agle hafte 9am") != nil)
        // Return symbol from shortcut lists.
        #expect(try Keys.parse("\u{2318}\u{23CE}")
            == Keys.parse("cmd+enter"))
    }
    @Test func cont33TabKholoBajaoHarWeekday() throws {
        // Tab ordinal with the verb around it.
        #expect(Instant.parseIntents("dusra tab kholo")
            .first?.args["keys"] == "cmd+2")
        #expect(Instant.parseIntents("open third tab")
            .first?.args["keys"] == "cmd+3")
        #expect(Instant.parseIntents("go to the fourth tab")
            .first?.args["keys"] == "cmd+4")
        #expect(Instant.parseIntents("tab 5 kholo")
            .first?.args["keys"] == "cmd+5")
        #expect(Instant.parseIntents("search for tab 3")
            .first?.tool == "browser_open")
        // Counted x-form, bajao/rok-do, jaao spelling.
        #expect(Instant.parseIntents("volume up x3")
            .first?.args["times"] == "3")
        #expect(Instant.parseIntents("scroll down 2x")
            .first?.args["amount"] == "1000")
        #expect(Instant.parseIntents("gaana bajao")
            .first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("video rok do")
            .first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("peeche jaao")
            .first?.tool == "go_back")
        #expect(Instant.parseIntents("scroll karo neeche")
            .first?.args["direction"] == "down")
        // Click pre-move: dabao-first and the ko label.
        #expect(Instant.clickCandidate("dabao settings")
            == "settings")
        #expect(Instant.clickCandidate("settings ko dabao")
            == "settings")
        // Wake: heya/acha greetings, skyglided mishear.
        #expect(WakeListener.wordsAfterCall(
            in: "heya skyglide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "acha skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglided open chrome") == ["open", "chrome"])
        // Schedules: har weekday, ko, dedh, word numbers.
        #expect(Schedules.parse("har somvaar subah 9 baje") != nil)
        #expect(Schedules.parse("har monday 9am") != nil)
        #expect(Schedules.parse("somvaar ko subah 9 baje") != nil)
        #expect(Schedules.parse("kal ko subah 9 baje") != nil)
        #expect(Schedules.parse("dedh ghanta baad") != nil)
        #expect(Schedules.parse("dhai ghante baad") != nil)
        #expect(Schedules.parse("in twenty five minutes") != nil)
        #expect(Schedules.parse("every thirty minutes") != nil)
        #expect(Schedules.parse("bees minute baad") != nil)
        #expect(Schedules.parse("in fifteen minutes") != nil)
        // Keys: globe is fn, Electron combo, caps/home symbols.
        #expect(try Keys.parse("globe+e") == Keys.parse("fn+e"))
        #expect(try Keys.parse("CommandOrControl+Shift+T")
            == Keys.parse("cmd+shift+t"))
        #expect(try Keys.parse("\u{21EA}")
            == Keys.parse("capslock"))
        #expect(try Keys.parse("\u{2318}\u{2196}")
            == Keys.parse("cmd+home"))
        // Prerelease zeros: next identifier decides.
        #expect(Update.isNewer("v1.8.2-beta.01.2",
                               than: "1.8.2-beta.1.1"))
        #expect(!Update.isNewer("v1.8.2-beta.1.1",
                                than: "1.8.2-beta.01.2"))
    }

    @Test func cont34KoKholoSearchKarDo() throws {
        // Ko target, open-karo both ways, oblique tab ordinal.
        #expect(Instant.parseIntents("youtube ko kholo")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("chrome ko khol do")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open karo youtube")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("youtube open karo")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("dusre tab kholo")
            .first?.args["keys"] == "cmd+2")
        #expect(Instant.parseIntents("teesre tab")
            .first?.args["keys"] == "cmd+3")
        // Search kar do, both word orders.
        #expect(Instant.parseIntents("cats search kar do")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("search kar do cats")
            .first?.tool == "browser_open")
        #expect(Instant.clickCandidate("settings pe click kar do")
            == "settings")
        // Reopen/private/find/next-gaana, bare stop spellings.
        #expect(Instant.parseIntents("tab wapas kholo")
            .first?.args["keys"] == "cmd+shift+t")
        #expect(Instant.parseIntents("private window")
            .first?.args["keys"] == "cmd+shift+n")
        #expect(Instant.parseIntents("next gaana")
            .first?.args["key"] == "next_track")
        #expect(Instant.isStop("ruk jaao"))
        #expect(Instant.isStop("band kar do"))
        #expect(Instant.isStop("stop kar do"))
        // Wake fillers and mishears.
        #expect(WakeListener.wordsAfterCall(
            in: "suno na skyglide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey yaar skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "namaskar skyglider open chrome") == ["open", "chrome"])
        // Schedules: har hafte weekday, ko after daypart, mahine ki,
        // monthly first monday, sattar/sau counts.
        #expect(Schedules.parse("har hafte somvaar subah 9 baje") != nil)
        #expect(Schedules.parse("kal shaam ko 6 baje") != nil)
        #expect(Schedules.parse("mahine ki 1 tareekh 9am") != nil)
        #expect(Schedules.parse("monthly first monday 9am") != nil)
        #expect(Schedules.parse("every month first monday 9am") != nil)
        #expect(Schedules.parse("sattar minute baad") != nil)
        #expect(Schedules.parse("sau minute baad") != nil)
    }

    @Test func cont35KaroCommandSplitNamesHarSubah() throws {
        // Karo on an exact command, na/yaar tail filler.
        #expect(Instant.parseIntents("scroll down karo")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("volume up kar do")
            .first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("volume up karo 3 times")
            .first?.args["times"] == "3")
        #expect(Instant.parseIntents("open youtube na")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("scroll down yaar")
            .first?.args["direction"] == "down")
        // Split and hyphen names speech makes of one name.
        #expect(Instant.parseIntents("open you tube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open chat gpt")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open you-tube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open whats app")
            .first?.tool == "open_app")
        // Site-first verb-first search keeps the site, drops
        // the verb from the query.
        #expect(Instant.parseIntents("youtube pe search karo cats")
            .first?.args["url"]?
            .contains("youtube.com/results") == true)
        #expect(Instant.parseIntents("youtube pe search karo cats")
            .first?.label == "cats")
        #expect(Instant.parseIntents("play karo arijit")
            .first?.label == "arijit")
        #expect(Instant.parseIntents("chalao arijit")
            .first?.label == "arijit")
        #expect(Instant.clickCandidate("settings dabao please")
            == "settings")
        #expect(Instant.clickCandidate("click karo na settings")
            == "settings")
        #expect(Instant.clickCandidate(
            "open chrome uske baad click save") == "save")
        #expect(Instant.isStop("arre ruk jao"))
        #expect(Instant.isStop("stop yaar"))
        // Wake greetings and mishears.
        #expect(WakeListener.wordsAfterCall(
            in: "salaam skyglide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "ram ram skyglide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygliding open chrome") == ["open", "chrome"])
        // Schedules: har daypart, din/hafte/mahine baad,
        // agle hafte weekday, is weekday.
        #expect(Schedules.parse("har subah 9 baje") != nil)
        #expect(Schedules.parse("har shaam 6 baje") != nil)
        #expect(Schedules.parse("har raat 9 baje") != nil)
        #expect(Schedules.parse("do din baad") != nil)
        #expect(Schedules.parse("ek hafte baad") != nil)
        #expect(Schedules.parse("ek mahine baad") != nil)
        #expect(Schedules.parse("agle hafte somvaar subah 9 baje")
            != nil)
        #expect(Schedules.parse("is somvaar subah 9 baje") != nil)
        #expect(Schedules.parse("mahine ki 1 tareekh 9am") != nil)
    }

    @Test func cont36NaVerbKarHarCount() throws {
        // Na after the verb, not only at the end.
        #expect(Instant.parseIntents("kholo na youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open karo na youtube")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("search karo na cats")
            .first?.label == "cats")
        #expect(Instant.parseIntents("play karo na arijit")
            .first?.label == "arijit")
        // Kar said short for karo, and the new exact commands.
        #expect(Instant.parseIntents("volume kam kar")
            .first?.args["key"] == "volume_down")
        #expect(Instant.parseIntents("mute kar")
            .first?.args["key"] == "mute")
        #expect(Instant.parseIntents("tab khol")
            .first?.args["keys"] == "cmd+t")
        #expect(Instant.parseIntents("scroll kar neeche")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("bada karo")
            .first?.args["keys"] == "cmd+=")
        #expect(Instant.parseIntents("tab change karo")
            .first?.args["keys"] == "ctrl+tab")
        #expect(Instant.parseIntents("agla wala tab")
            .first?.args["keys"] == "ctrl+tab")
        // Targets that were not in the table.
        #expect(Instant.parseIntents("open snapchat")
            .first?.args["url"] == "https://www.snapchat.com")
        #expect(Instant.parseIntents("open threads")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open youtube music")
            .first?.args["url"] == "https://music.youtube.com")
        #expect(Instant.parseIntents("open google mail")
            .first?.tool == "browser_open")
        #expect(Instant.clickCandidate("click kar settings")
            == "settings")
        #expect(Instant.clickCandidate("settings click kar")
            == "settings")
        // Wake sun/bro/dost and the glade mishear.
        #expect(WakeListener.wordsAfterCall(
            in: "sun skyglide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey bro skyglide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey dost skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglade open chrome") == ["open", "chrome"])
        // Schedules: har count unit, har weekend, agle din, roz last.
        #expect(Schedules.parse("har do ghante") != nil)
        #expect(Schedules.parse("har 2 ghante") != nil)
        #expect(Schedules.parse("har do din subah 9 baje") != nil)
        #expect(Schedules.parse("har do hafte subah 9 baje") != nil)
        #expect(Schedules.parse("har weekend subah 10 baje") != nil)
        #expect(Schedules.parse("har weekday subah 9 baje") != nil)
        #expect(Schedules.parse("har rozana subah 9 baje") != nil)
        #expect(Schedules.parse("agle din subah 9 baje") != nil)
        #expect(Schedules.parse("agli subah 9 baje") != nil)
        #expect(Schedules.parse("subah 9 baje roz") != nil)
    }

    @Test func cont37ZaraPrefixChhotaHarMinute() throws {
        // Filler up front is not part of the command.
        #expect(Instant.parseIntents("zara youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("bhai scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("arre volume up")
            .first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("suno chrome kholo")
            .first?.tool == "open_app")
        #expect(Instant.isStop("arre ruk jao"))
        // Chhota spelling and kar-do / upar-neeche forms.
        #expect(Instant.parseIntents("chhota karo")
            .first?.args["keys"] == "cmd+-")
        #expect(Instant.parseIntents("bada kar do")
            .first?.args["keys"] == "cmd+=")
        #expect(Instant.parseIntents("awaz upar karo")
            .first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("volume neeche karo")
            .first?.args["key"] == "volume_down")
        #expect(Instant.parseIntents("thoda scroll karo")
            .first?.args["amount"] == "300")
        #expect(Instant.parseIntents("zyada upar scroll karo")
            .first?.args["amount"] == "1200")
        #expect(Instant.parseIntents("tab naya kholo")
            .first?.args["keys"] == "cmd+t")
        #expect(Instant.parseIntents("screenshot le lo")
            .first?.tool == "save_screenshot")
        #expect(Instant.parseIntents("minimize karo")
            .first?.args["keys"] == "cmd+m")
        // Targets that were not in the table.
        #expect(Instant.parseIntents("open cricbuzz")
            .first?.args["url"] == "https://www.cricbuzz.com")
        #expect(Instant.parseIntents("open jiosaavn")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open launchpad")
            .first?.tool == "open_app")
        #expect(Instant.clickCandidate("zara click settings")
            == "settings")
        // Wake bhaiya/zara and the sky-lights split.
        #expect(WakeListener.wordsAfterCall(
            in: "bhaiya skyglide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey zara skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky lights open chrome") == ["open", "chrome"])
        // Schedules: har minute/saal, hafte ke din, doosre din.
        #expect(Schedules.parse("har pandrah minute") != nil)
        #expect(Schedules.parse("har minute") != nil)
        #expect(Schedules.parse("har 30 second") != nil)
        #expect(Schedules.parse("har saal 25 december subah 9 baje") != nil)
        #expect(Schedules.parse("hafte ke din subah 9 baje") != nil)
        #expect(Schedules.parse("har doosre din subah 9 baje") != nil)
    }

    @Test func cont38DekhoBhaiTailHarTeesre() throws {
        // Filler up front and at the tail is not the command.
        #expect(Instant.parseIntents("dekho youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("sun na chrome kholo")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("scroll down bhai")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("open youtube dost")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("volume up ji")
            .first?.args["key"] == "volume_up")
        // Badhao/pause-play/tak-jao/aur-scroll forms.
        #expect(Instant.parseIntents("gaana peeche badhao")
            .first?.args["key"] == "previous_track")
        #expect(Instant.parseIntents("song aage badhao")
            .first?.args["key"] == "next_track")
        #expect(Instant.parseIntents("gaana pause karo")
            .first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("video play karo")
            .first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("sabse upar jao")
            .first?.args["keys"] == "cmd+up")
        #expect(Instant.parseIntents("neeche tak jao")
            .first?.args["keys"] == "cmd+down")
        #expect(Instant.parseIntents("thoda aur scroll karo")
            .first?.args["amount"] == "300")
        #expect(Instant.parseIntents("zyada scroll")
            .first?.args["amount"] == "1200")
        #expect(Instant.parseIntents("awaz band kar do")
            .first?.args["key"] == "mute")
        // Targets that were not in the table.
        #expect(Instant.parseIntents("open overleaf")
            .first?.args["url"] == "https://www.overleaf.com")
        #expect(Instant.parseIntents("open physicswallah")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open automator")
            .first?.tool == "open_app")
        #expect(Instant.clickCandidate("dekho click settings")
            == "settings")
        // Wake dekho/sunna, acha-suno filler, glydee split.
        #expect(WakeListener.wordsAfterCall(
            in: "dekho skyglide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "acha suno skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glydee open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glydee is on") == nil)
        // Schedules: har ordinal, minute mein, mein ek baar.
        #expect(Schedules.parse("har teesre din subah 9 baje") != nil)
        #expect(Schedules.parse("har doosre hafte subah 9 baje") != nil)
        #expect(Schedules.parse("pandrah minute mein") != nil)
        #expect(Schedules.parse("ek ghante mein") != nil)
        #expect(Schedules.parse("har pandrah minute mein") != nil)
        #expect(Schedules.parse(
            "hafte mein ek baar somvaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "mahine mein ek baar 1 tareekh subah 9 baje") != nil)
        #expect(Schedules.parse(
            "saal mein ek baar 25 december subah 9 baje") != nil)
    }

    @Test func cont39ChaloKarDoDhundo() throws {
        // Filler up front and at the tail is not the command.
        #expect(Instant.parseIntents("acha youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("chalo chrome kholo")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("okay scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down bro")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("open youtube abhi")
            .first?.args["url"] == "https://www.youtube.com")
        // Kar-do on a karo command is the same command.
        #expect(Instant.parseIntents("gaana aage kar do")
            .first?.args["key"] == "next_track")
        #expect(Instant.parseIntents("tab change kar do")
            .first?.args["keys"] == "ctrl+tab")
        // Bare pause/play, lagao, le-jao, aur/thoda forms.
        #expect(Instant.parseIntents("pause karo")
            .first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("gaana lagao")
            .first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("neeche le jao")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("awaz aur badhao")
            .first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("aur bada karo")
            .first?.args["keys"] == "cmd+=")
        #expect(Instant.parseIntents("thoda chhota karo")
            .first?.args["keys"] == "cmd+-")
        // Dhundo is search; chalao on a site/app opens it.
        #expect(Instant.parseIntents("cats dhundo")
            .first?.args["url"]?.contains("google.com/search") == true)
        #expect(Instant.parseIntents("dhundo cats")
            .first?.args["url"]?.contains("google.com/search") == true)
        #expect(Instant.parseIntents("netflix chalao")
            .first?.args["url"] == "https://www.netflix.com")
        #expect(Instant.parseIntents("spotify lagao")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("arijit chalao")
            .first?.args["url"]?.contains("youtube.com/results") == true)
        // Targets that were not in the table.
        #expect(Instant.parseIntents("open yt")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open bookmyshow")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open contacts")
            .first?.tool == "open_app")
        #expect(Instant.clickCandidate("settings click karna")
            == "settings")
        // Wake yaar/chalo, skyglite and the sky-lite split.
        #expect(WakeListener.wordsAfterCall(
            in: "yaar skyglide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "chalo skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglite open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky lite open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky lite is on") == nil)
        // Schedules: mein ek baar, chauthe, pehli tareekh.
        #expect(Schedules.parse("din mein ek baar subah 9 baje") != nil)
        #expect(Schedules.parse("ghante mein ek baar") != nil)
        #expect(Schedules.parse("minute mein ek baar") != nil)
        #expect(Schedules.parse("har chauthe din subah 9 baje") != nil)
        #expect(Schedules.parse("har aathve din subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har doosre mahine subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har mahine ki pehli tareekh subah 9 baje") != nil)
        #expect(Schedules.parse(
            "mahine ke aakhri din subah 9 baje") != nil)
        #expect(Schedules.parse("roz subah ke 9 baje") != nil)
    }

    @Test func cont40SunSaadeNauSavere() throws {
        // Sun/arey/dekh/kripya up front, zara at the tail.
        #expect(Instant.parseIntents("sun youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("arey chrome kholo")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("kripya scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down zara")
            .first?.args["direction"] == "down")
        // Scroll-neeche-karo, bare aage, dusra gaana, sound band.
        #expect(Instant.parseIntents("scroll neeche karo")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("gaana aage")
            .first?.args["key"] == "next_track")
        #expect(Instant.parseIntents("tab aage")
            .first?.args["keys"] == "ctrl+tab")
        #expect(Instant.parseIntents("dusra gaana chalao")
            .first?.args["key"] == "next_track")
        #expect(Instant.parseIntents("screen shot lo")
            .first?.tool == "save_screenshot")
        #expect(Instant.parseIntents("sound band karo")
            .first?.args["key"] == "mute")
        #expect(Instant.parseIntents("awaz zyada karo")
            .first?.args["key"] == "volume_up")
        // Dhundo with the site named either side of it.
        #expect(Instant.parseIntents("cats youtube pe dhundo")
            .first?.args["url"]?.contains("youtube.com/results") == true)
        #expect(Instant.parseIntents("youtube pe dhundo cats")
            .first?.args["url"]?.contains("youtube.com/results") == true)
        #expect(Instant.parseIntents("google pe dhundo cats")
            .first?.args["url"]?.contains("google.com/search") == true)
        // Targets that were not in the table.
        #expect(Instant.parseIntents("open onecompiler")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open google classroom")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open microsoft edge")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open podcasts")
            .first?.tool == "open_app")
        #expect(Instant.clickCandidate("click karna settings")
            == "settings")
        #expect(Instant.clickCandidate("settings dabana")
            == "settings")
        #expect(Instant.isStop("thehro"))
        // Wake dekh/oi, skiglyd and the sky-glite split.
        #expect(WakeListener.wordsAfterCall(
            in: "dekh skyglide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "oi skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skiglyd open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glite open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glite is on") == nil)
        // Schedules: saade clock, savere, narso, chhathi tareekh.
        #expect(Schedules.parse(
            "roz subah saade nau baje") != nil)
        #expect(Schedules.parse(
            "kal shaam saade chhe baje") != nil)
        #expect(Schedules.parse("roz sava nau baje") != nil)
        #expect(Schedules.parse("roz paune das baje") != nil)
        #expect(Schedules.parse("dedh baje roz") != nil)
        #expect(Schedules.parse("har savere 9 baje") != nil)
        #expect(Schedules.parse(
            "roz subah savere 9 baje") != nil)
        #expect(Schedules.parse("narso subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har mahine ki chhathi tareekh subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har gyarahve din subah 9 baje") != nil)
        #expect(Schedules.parse(
            "aane wale somvaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "is hafte somvaar subah 9 baje") != nil)
    }

    @Test func cont41KholDoPachisGoodMorning() throws {
        // Exact kholo command said khol/khol-do, not open-target.
        #expect(Instant.parseIntents("naya tab khol do")
            .first?.args["keys"] == "cmd+t")
        #expect(Instant.parseIntents("history khol")
            .first?.args["keys"] == "cmd+y")
        #expect(Instant.parseIntents("downloads khol do")
            .first?.args["keys"] == "cmd+shift+j")
        #expect(Instant.parseIntents("window band karo").isEmpty)
        // Namaste / good-morning up front.
        #expect(Instant.parseIntents("namaste youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("good morning scroll down")
            .first?.args["direction"] == "down")
        // Ko is grammar, not part of the search query.
        #expect(Instant.parseIntents("cats ko youtube pe dhundo")
            .first?.args["url"]?.contains("search_query=cats") == true)
        #expect(Instant.parseIntents("search karo cats ko")
            .first?.args["url"]?.contains("q=cats") == true)
        #expect(Instant.parseIntents("arijit ko chalao")
            .first?.args["url"]?.contains("search_query=arijit") == true)
        // On/off, sound, joined-up targets.
        #expect(Instant.parseIntents("volume off")
            .first?.args["key"] == "mute")
        #expect(Instant.parseIntents("sound badhao")
            .first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("music band karo")
            .first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("open khanacademy")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open eclipse")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open github desktop")
            .first?.tool == "open_app")
        #expect(Instant.clickCandidate("save wala button dabao")
            == "save")
        #expect(Instant.clickCandidate("settings click karna hai")
            == "settings")
        #expect(Instant.isStop("band kar"))
        #expect(Instant.isStop("thehar jao"))
        // Wake good-morning, shubh prabhat, skye-glide split.
        #expect(WakeListener.wordsAfterCall(
            in: "good morning skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "shubh prabhat skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skye glide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglight open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglight is on") == nil)
        // Schedules: pachis, twenty-five, trailing cadence,
        // kal ke baad, ikkeesvi tareekh, tadke, disambar, som.
        #expect(Schedules.parse("pachis minute baad") != nil)
        #expect(Schedules.parse("twenty-five minute baad") != nil)
        #expect(Schedules.parse(
            "somvaar subah 9 baje har hafte") != nil)
        #expect(Schedules.parse(
            "1 tareekh subah 9 baje har mahine") != nil)
        #expect(Schedules.parse(
            "25 disambar subah 9 baje har saal") != nil)
        #expect(Schedules.parse("kal ke baad subah 9 baje") != nil)
        #expect(Schedules.parse("parso ke baad subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har mahine ki ikkeesvi tareekh subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har mahine ki pehli tareekh subah 9 baje") != nil)
        #expect(Schedules.parse("har tadke 5 baje") != nil)
        #expect(Schedules.parse("roz sandhya 6 baje") != nil)
        #expect(Schedules.parse("har som subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har ikkeesve din subah 9 baje") != nil)
    }

    @Test func cont42KhojoSirPehleSomvaar() throws {
        // Khojo/search-kar/open-kar, sir/boss around the command.
        #expect(Instant.parseIntents("cats khojo")
            .first?.args["url"]?.contains("q=cats") == true)
        #expect(Instant.parseIntents("khojo cats")
            .first?.args["url"]?.contains("q=cats") == true)
        #expect(Instant.parseIntents("cats search kar")
            .first?.args["url"]?.contains("q=cats") == true)
        #expect(Instant.parseIntents("youtube pe cats khojo")
            .first?.args["url"]?.contains("search_query=cats") == true)
        #expect(Instant.parseIntents("sir youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down boss")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("youtube open kar")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open kar youtube")
            .first?.args["url"] == "https://www.youtube.com")
        // Roshni/unchi/dim, another tab, screenshot kheecho.
        #expect(Instant.parseIntents("roshni badhao")
            .first?.args["key"] == "brightness_up")
        #expect(Instant.parseIntents("awaz unchi karo")
            .first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("dim the screen")
            .first?.args["key"] == "brightness_down")
        #expect(Instant.parseIntents("make it louder")
            .first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("another tab")
            .first?.args["keys"] == "cmd+t")
        #expect(Instant.parseIntents("screenshot kheecho")
            .first?.tool == "save_screenshot")
        #expect(Instant.parseIntents("tab naya banao")
            .first?.args["keys"] == "cmd+t")
        #expect(Instant.parseIntents("open deepseek")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open davinci")
            .first?.tool == "open_app")
        #expect(Instant.clickCandidate("press karo save")
            == "save")
        #expect(Instant.isStop("rok do"))
        #expect(Instant.isStop("bandh karo"))
        #expect(Instant.isStop("hold on"))
        // Wake sir/boss, good night, shubh ratri, sky glade.
        #expect(WakeListener.wordsAfterCall(
            in: "good night skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "shubh ratri skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "sir sky glade open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glade is on") == nil)
        // Schedules: pehle somvaar, se/aur ranges, saade nau
        // without baje, iksath, agle hafte ke somvaar.
        #expect(Schedules.parse(
            "har mahine ke pehle somvaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har mahine ke aakhri shukravaar shaam 6 baje") != nil)
        #expect(Schedules.parse(
            "pehle somvaar har mahine subah 9 baje") != nil)
        #expect(Schedules.parse(
            "somvaar se shukravaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har somvaar aur budhvaar subah 9 baje") != nil)
        #expect(Schedules.parse("kal subah saade nau") != nil)
        #expect(Schedules.parse("kal dopahar dedh") != nil)
        #expect(Schedules.parse("saade nau ghante baad") != nil)
        #expect(Schedules.parse("iksath minute baad") != nil)
        #expect(Schedules.parse("ninyanve minute baad") != nil)
        #expect(Schedules.parse(
            "agle hafte ke somvaar subah 9 baje") != nil)
    }

    @Test func cont43ExcuseMeKeBaareHarPehle() throws {
        // Excuse-me/listen/buddy around the command, shukriya tail.
        #expect(Instant.parseIntents("excuse me youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("listen youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("buddy scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down shukriya")
            .first?.args["direction"] == "down")
        // Thodi/thoda-sa, chalu karo, reload forms.
        #expect(Instant.parseIntents("awaz thodi badhao")
            .first?.args["key"] == "volume_up")
        #expect(Instant.parseIntents("brightness thodi kam karo")
            .first?.args["key"] == "brightness_down")
        #expect(Instant.parseIntents("gaana chalu karo")
            .first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("reload kar do")
            .first?.args["keys"] == "cmd+r")
        #expect(Instant.parseIntents("dobara load karo")
            .first?.args["keys"] == "cmd+r")
        #expect(Instant.parseIntents("tab dobara kholo")
            .first?.args["keys"] == "cmd+shift+t")
        // Kholna-hai / search-karna-hai, ke baare mein query.
        #expect(Instant.parseIntents("kholna hai youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("youtube open karna hai")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("search karna hai cats")
            .first?.args["url"]?.contains("q=cats") == true)
        #expect(Instant.parseIntents(
            "cats ke baare mein search karo")
            .first?.args["url"]?.contains("q=cats") == true)
        #expect(Instant.parseIntents(
            "search karo cats ke baare mein")
            .first?.args["url"]?.contains("q=cats") == true)
        #expect(Instant.parseIntents(
            "youtube pe cats ke baare mein search karo")
            .first?.args["url"]?.contains("search_query=cats")
            == true)
        #expect(Instant.parseIntents("open grok")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open windsurf")
            .first?.tool == "open_app")
        #expect(Instant.clickCandidate("press karna hai save")
            == "save")
        #expect(Instant.isStop("chup ho jao"))
        #expect(Instant.isStop("wait karo"))
        // Wake excuse-me/listen/buddy, sky glyder split.
        #expect(WakeListener.wordsAfterCall(
            in: "excuse me skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "listen skyglide") == [])
        #expect(WakeListener.wordsAfterCall(
            in: "hey buddy skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glyder open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glyder is on") == nil)
        // Schedules: har pehle, tak range, ke baad/andar,
        // bees tareekh, ek sau, hafte ke, waar/maarch/dupahar.
        #expect(Schedules.parse(
            "har pehle somvaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har aakhri shukravaar shaam 6 baje") != nil)
        #expect(Schedules.parse(
            "somvaar se shukravaar tak subah 9 baje") != nil)
        #expect(Schedules.parse("do ghante ke baad") != nil)
        #expect(Schedules.parse("30 minute ke andar") != nil)
        #expect(Schedules.parse("do din ke andar") != nil)
        #expect(Schedules.parse(
            "mahine ki bees tareekh subah 9 baje") != nil)
        #expect(Schedules.parse("ek sau minute baad") != nil)
        #expect(Schedules.parse(
            "har hafte ke somvaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har somwaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har saal 15 maarch subah 9 baje") != nil)
        #expect(Schedules.parse("har dupahar 2 baje") != nil)
    }

    @Test func cont44SunoNaRokoPratiDin() throws {
        // Suno-na/dekho-na, guruji/teacher/yaaron/doston.
        #expect(Instant.parseIntents("suno na youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("dekho na scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("guruji youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("teacher scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down doston")
            .first?.args["direction"] == "down")
        // Roko, pichhla, bookmarks/find, window forms.
        #expect(Instant.parseIntents("gaana roko")
            .first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("video roko")
            .first?.args["key"] == "play_pause")
        #expect(Instant.parseIntents("agla gaana lagao")
            .first?.args["key"] == "next_track")
        #expect(Instant.parseIntents("pichhla gaana")
            .first?.args["key"] == "previous_track")
        #expect(Instant.parseIntents("pichhla tab")
            .first?.args["keys"] == "ctrl+shift+tab")
        #expect(Instant.parseIntents("aage wala page")
            .first?.tool == "go_forward")
        #expect(Instant.parseIntents("copy kar lo")
            .first?.args["keys"] == "cmd+c")
        #expect(Instant.parseIntents("naya window banao")
            .first?.args["keys"] == "cmd+n")
        #expect(Instant.parseIntents("window chhoti karo")
            .first?.args["keys"] == "cmd+m")
        #expect(Instant.parseIntents("bookmarks kholo")
            .first?.args["keys"] == "cmd+shift+o")
        #expect(Instant.parseIntents("page pe dhundo")
            .first?.args["keys"] == "cmd+f")
        #expect(Instant.parseIntents("open gamma")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open v0")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open characterai")
            .first?.tool == "browser_open")
        // Wake guruji/yaaron, skiglade, sky glyding split.
        #expect(WakeListener.wordsAfterCall(
            in: "guruji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "yaaron skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skiglade open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glyding open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glyding is on") == nil)
        // Schedules: bhar, prati, chhod ke, aadhi raat,
        // chaalis/ikkees spellings.
        #expect(Schedules.parse("hafte bhar baad") != nil)
        #expect(Schedules.parse("mahine bhar baad") != nil)
        #expect(Schedules.parse("prati din subah 9 baje") != nil)
        #expect(Schedules.parse(
            "prati hafte somvaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "prati mahine pehli tareekh subah 9 baje") != nil)
        #expect(Schedules.parse("prati ghante") != nil)
        #expect(Schedules.parse(
            "ek din chhod ke subah 9 baje") != nil)
        #expect(Schedules.parse("roz aadhi raat") != nil)
        #expect(Schedules.parse("chaalis minute baad") != nil)
        #expect(Schedules.parse("ikkees minute baad") != nil)
    }

    @Test func cont45PapaKholoPasteKarDoPehleDin() throws {
        // Papa/mummy/behen/chotu/raja prefix and tail.
        #expect(Instant.parseIntents("papa youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("mummy scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("raja youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down chotu")
            .first?.args["direction"] == "down")
        // Paste/cut/save/print kar do, poora select.
        #expect(Instant.parseIntents("paste kar do")
            .first?.args["keys"] == "cmd+v")
        #expect(Instant.parseIntents("cut kar do")
            .first?.args["keys"] == "cmd+x")
        #expect(Instant.parseIntents("save kar do")
            .first?.args["keys"] == "cmd+s")
        #expect(Instant.parseIntents("print kar do")
            .first?.args["keys"] == "cmd+p")
        #expect(Instant.parseIntents("poora select karo")
            .first?.args["keys"] == "cmd+a")
        #expect(Instant.parseIntents("awaz poori band karo")
            .first?.args["key"] == "mute")
        #expect(Instant.parseIntents("open sora")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open kling")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open anki")
            .first?.tool == "open_app")
        // Wake papa/raja, skygliide, sky glede split.
        #expect(WakeListener.wordsAfterCall(
            in: "papa skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "raja skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygliide open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glede open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glede is on") == nil)
        // Schedules: pehle din, ki grammar, aadhi raat ko,
        // din bhar, sanjh, paintees spelling.
        #expect(Schedules.parse(
            "mahine ke pehle din subah 9 baje") != nil)
        #expect(Schedules.parse("kal ki subah 9 baje") != nil)
        #expect(Schedules.parse("aaj ki raat 9 baje") != nil)
        #expect(Schedules.parse(
            "somvaar ki subah 9 baje") != nil)
        #expect(Schedules.parse("roz aadhi raat ko") != nil)
        #expect(Schedules.parse("din bhar baad") != nil)
        #expect(Schedules.parse("roz sanjh 6 baje") != nil)
        #expect(Schedules.parse("paintees minute baad") != nil)
    }

    @Test func cont46PapajiKholoPasteKaroDoosreDin() throws {
        // Papaji/mummyji/bhabhi/beta prefix and tail.
        #expect(Instant.parseIntents("papaji youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("bhabhi scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("beta youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down mummyji")
            .first?.args["direction"] == "down")
        // Bare paste/cut/save/print and the karo forms.
        #expect(Instant.parseIntents("paste")
            .first?.args["keys"] == "cmd+v")
        #expect(Instant.parseIntents("paste karo")
            .first?.args["keys"] == "cmd+v")
        #expect(Instant.parseIntents("cut karo")
            .first?.args["keys"] == "cmd+x")
        #expect(Instant.parseIntents("save karo")
            .first?.args["keys"] == "cmd+s")
        #expect(Instant.parseIntents("print karo")
            .first?.args["keys"] == "cmd+p")
        #expect(Instant.parseIntents("back jao")
            .first?.tool == "go_back")
        #expect(Instant.parseIntents("aage le jao")
            .first?.tool == "go_forward")
        #expect(Instant.parseIntents("open hailuo")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open higgsfield")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open linear")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open ollama")
            .first?.tool == "open_app")
        // Wake papaji/beta, skyglyid, sky glyid split.
        #expect(WakeListener.wordsAfterCall(
            in: "papaji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "beta skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglyid open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glyid open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glyid is on") == nil)
        // Schedules: doosre din, subha/shyam, bayalees.
        #expect(Schedules.parse(
            "mahine ke doosre din subah 9 baje") != nil)
        #expect(Schedules.parse(
            "mahine ke teesre din subah 9 baje") != nil)
        #expect(Schedules.parse("roz subha 9 baje") != nil)
        #expect(Schedules.parse("roz shyam 6 baje") != nil)
        #expect(Schedules.parse("roz dopahr 2 baje") != nil)
        #expect(Schedules.parse("bayalees minute baad") != nil)
        #expect(Schedules.parse("paitaalees minute baad") != nil)
    }

    @Test func cont47ChachajiKholoBookmarkPaanchveDin() throws {
        // Chachaji/dadi/bua/beti prefix and tail.
        #expect(Instant.parseIntents("chachaji youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("dadi scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("beti youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down bua")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down tauji")
            .first?.args["direction"] == "down")
        // Bare find/bookmark and the kholo/karo forms.
        #expect(Instant.parseIntents("find")
            .first?.args["keys"] == "cmd+f")
        #expect(Instant.parseIntents("bookmark karo")
            .first?.args["keys"] == "cmd+d")
        #expect(Instant.parseIntents("bookmark page")
            .first?.args["keys"] == "cmd+d")
        #expect(Instant.parseIntents("select all karo")
            .first?.args["keys"] == "cmd+a")
        #expect(Instant.parseIntents("address bar kholo")
            .first?.args["keys"] == "cmd+l")
        #expect(Instant.parseIntents("incognito kholo")
            .first?.args["keys"] == "cmd+shift+n")
        #expect(Instant.parseIntents("fullscreen karo")
            .first?.args["keys"] == "ctrl+cmd+f")
        #expect(Instant.parseIntents("open flow")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open luma")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open thunderbird")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open codex")
            .first?.tool == "open_app")
        // Wake chachaji/beti, skygliid, sky glyide split.
        #expect(WakeListener.wordsAfterCall(
            in: "chachaji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "beti skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygliid open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glyide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glyide is on") == nil)
        // Schedules: paanchve din, paanchve somvaar, subeh.
        #expect(Schedules.parse(
            "mahine ke paanchve din subah 9 baje") != nil)
        #expect(Schedules.parse(
            "mahine ke dasve din subah 9 baje") != nil)
        #expect(Schedules.parse(
            "mahine ke paanchve somvaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har paanchve somvaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz subeh 9 baje") != nil)
        #expect(Schedules.parse("roz saanjh 6 baje") != nil)
        #expect(Schedules.parse("iksaath minute baad") != nil)
        #expect(Schedules.parse("baasath minute baad") != nil)
    }

    @Test func cont48ChachiKholoBackKaroGyarahveDin() throws {
        // Chachi/taiji/phuphi/jijaji prefix and tail.
        #expect(Instant.parseIntents("chachi youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("taiji scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("jijaji youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down phuphi")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down dada")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down didi")
            .first?.args["direction"] == "down")
        // Back/forward karo, new tab kholo, find next.
        #expect(Instant.parseIntents("back karo")
            .first?.tool == "go_back")
        #expect(Instant.parseIntents("forward karo")
            .first?.tool == "go_forward")
        #expect(Instant.parseIntents("new tab kholo")
            .first?.args["keys"] == "cmd+t")
        #expect(Instant.parseIntents("find next")
            .first?.args["keys"] == "cmd+g")
        #expect(Instant.parseIntents("find previous")
            .first?.args["keys"] == "cmd+shift+g")
        #expect(Instant.parseIntents("reader mode")
            .first?.args["keys"] == "cmd+shift+r")
        #expect(Instant.parseIntents("open veed")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open opus")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open filmora")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open notion calendar")
            .first?.tool == "open_app")
        // Wake chachi/jijaji, skyglydd, sky glydd split.
        #expect(WakeListener.wordsAfterCall(
            in: "chachi skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "jijaji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglydd open chrome") == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glydd open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glydd is on") == nil)
        // Schedules: gyarahve din, prabhat, chhiyaasaath.
        #expect(Schedules.parse(
            "mahine ke gyarahve din subah 9 baje") != nil)
        #expect(Schedules.parse(
            "mahine ke beesve din subah 9 baje") != nil)
        #expect(Schedules.parse(
            "mahine ke ikteesve din subah 9 baje") != nil)
        #expect(Schedules.parse("roz prabhat 5 baje") != nil)
        #expect(Schedules.parse("roz godhuli 6 baje") != nil)
        #expect(Schedules.parse("chhiyaasaath minute baad") != nil)
        #expect(Schedules.parse("pachhaasi minute baad") != nil)
    }

    @Test func cont49JethKholoEnterDabaoItvaar() throws {
        // Jeth/saas/bhanja prefix and tail.
        #expect(Instant.parseIntents("jeth youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("saas scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("bhanja youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down bhatiji")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down poti")
            .first?.args["direction"] == "down")
        // Enter/escape dabao, tavily, cleanshot.
        #expect(Instant.parseIntents("enter dabao")
            .first?.args["key"] == "enter")
        #expect(Instant.parseIntents("escape dabao")
            .first?.args["key"] == "escape")
        #expect(Instant.parseIntents("tab dabao")
            .first?.args["key"] == "tab")
        #expect(Instant.parseIntents("open tavily")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open smallpdf")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open semantic scholar")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open cleanshot")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open shottr")
            .first?.tool == "open_app")
        // Wake jeth/saas, skyglyidde, sky glyidde split.
        #expect(WakeListener.wordsAfterCall(
            in: "jeth skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "saas skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglyidde open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glyidde open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glyidde is on") == nil)
        // Schedules: itvaar, pratah, terahva din.
        #expect(Schedules.parse(
            "har itvaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har peer subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har juma subah 9 baje") != nil)
        #expect(Schedules.parse("roz pratah 5 baje") != nil)
        #expect(Schedules.parse("roz madhyahna 2 baje") != nil)
        #expect(Schedules.parse(
            "mahine ke terahva din subah 9 baje") != nil)
        #expect(Schedules.parse(
            "mahine ke ikteesva din subah 9 baje") != nil)
    }

    @Test func cont50NanaKholoF5DabaoFajr() throws {
        // Nana/kaka/tau/munna prefix and tail.
        #expect(Instant.parseIntents("nana youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("kaka scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("tau youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down munni")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down babu")
            .first?.args["direction"] == "down")
        // F-key/delete dabao, deepai, topnotch.
        #expect(Instant.parseIntents("f5 dabao")
            .first?.args["key"] == "f5")
        #expect(Instant.parseIntents("delete dabao")
            .first?.args["key"] == "delete")
        #expect(Instant.parseIntents("page down dabao")
            .first?.args["key"] == "page down")
        #expect(Instant.parseIntents("open deepai")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open write sonic")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open topnotch")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open maccy")
            .first?.tool == "open_app")
        // Wake nana/kaka, skyglydde, sky glydde split.
        #expect(WakeListener.wordsAfterCall(
            in: "nana skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "kaka skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglydde open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glydde open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glydde is on") == nil)
        // Schedules: biraspati, fajr, terahven din.
        #expect(Schedules.parse(
            "har biraspati subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har sanichar subah 9 baje") != nil)
        #expect(Schedules.parse("roz fajr 5 baje") != nil)
        #expect(Schedules.parse("roz maghrib 6 baje") != nil)
        #expect(Schedules.parse(
            "mahine ke terahven din subah 9 baje") != nil)
        #expect(Schedules.parse(
            "mahine ke ikteesven din subah 9 baje") != nil)
    }

    @Test func cont51BehnaKholoDabaaDoArdharaatri() throws {
        // Behna/captain/ustad prefix and tail.
        #expect(Instant.parseIntents("behna youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("captain scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("ustad youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down baba")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down mataji")
            .first?.args["direction"] == "down")
        // Dabaa do/Hindi arrows, firefly, zen.
        #expect(Instant.parseIntents("enter dabaa do")
            .first?.args["key"] == "enter")
        #expect(Instant.parseIntents("f5 dabaa do")
            .first?.args["key"] == "f5")
        #expect(Instant.parseIntents("upar dabao")
            .first?.args["key"] == "up")
        #expect(Instant.parseIntents("neeche dabao")
            .first?.args["key"] == "down")
        #expect(Instant.parseIntents("open firefly")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open together ai")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open zen")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open daisydisk")
            .first?.tool == "open_app")
        // Wake behna/captain, skygliidee, sky gliidee split.
        #expect(WakeListener.wordsAfterCall(
            in: "behna skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "captain skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygliidee open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gliidee open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gliidee is on") == nil)
        // Schedules: somwar, ardharaatri, janwari.
        #expect(Schedules.parse(
            "har somwar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har shukkarvaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz ardharaatri 12 baje") != nil)
        #expect(Schedules.parse("roz dawn 5 baje") != nil)
        #expect(Schedules.parse(
            "har saal 25 janwari subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 sitamber subah 9 baje") != nil)
    }

    @Test func cont52AmmaKholoDabaaDoShaniwar() throws {
        // Amma/anna/akka/paaji prefix and tail.
        #expect(Instant.parseIntents("amma youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("anna scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("akka youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down paaji")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down chechi")
            .first?.args["direction"] == "down")
        // Dabaa do arrows/home/esc, fal, parallels.
        #expect(Instant.parseIntents("baayein dabaa do")
            .first?.args["key"] == "left")
        #expect(Instant.parseIntents("home dabaa do")
            .first?.args["key"] == "home")
        #expect(Instant.parseIntents("esc dabao")
            .first?.args["key"] == "esc")
        #expect(Instant.parseIntents("f12 dabaa do")
            .first?.args["key"] == "f12")
        #expect(Instant.parseIntents("open fal")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open open router")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open parallels")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open utm")
            .first?.tool == "open_app")
        // Wake amma/paaji, skyglyidee, sky glyidee split.
        #expect(WakeListener.wordsAfterCall(
            in: "amma skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "paaji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglyidee open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glyidee open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glyidee is on") == nil)
        // Schedules: shaniwar, bhorwa, janavari.
        #expect(Schedules.parse(
            "har shaniwar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har chandravar subah 9 baje") != nil)
        #expect(Schedules.parse("roz bhorwa 5 baje") != nil)
        #expect(Schedules.parse("roz ratri 10 baje") != nil)
        #expect(Schedules.parse(
            "har saal 25 janavari subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 oktobar subah 9 baje") != nil)
    }

    @Test func cont53AaiKholoDabaaDoBhanuvar() throws {
        // Aai/bhua/veer/praji prefix and tail.
        #expect(Instant.parseIntents("aai youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("bhua scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("veer youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down praji")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down paati")
            .first?.args["direction"] == "down")
        // Dabaa do arrows/f2, flyio, sketch.
        #expect(Instant.parseIntents("up dabaa do")
            .first?.args["key"] == "up")
        #expect(Instant.parseIntents("left dabaa do")
            .first?.args["key"] == "left")
        #expect(Instant.parseIntents("f2 dabaa do")
            .first?.args["key"] == "f2")
        #expect(Instant.parseIntents("f11 dabaa do")
            .first?.args["key"] == "f11")
        #expect(Instant.parseIntents("open flyio")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open digital ocean")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open sketch")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open logseq")
            .first?.tool == "open_app")
        // Wake aai/praji, skygliidd, sky gliidd split.
        #expect(WakeListener.wordsAfterCall(
            in: "aai skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "praji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygliidd open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gliidd open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gliidd is on") == nil)
        // Schedules: bhanuvar, bhinsar, sephtambar.
        #expect(Schedules.parse(
            "har bhanuvar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har sombar subah 9 baje") != nil)
        #expect(Schedules.parse("roz bhinsar 5 baje") != nil)
        #expect(Schedules.parse("roz shamko 6 baje") != nil)
        #expect(Schedules.parse(
            "har saal 25 sephtambar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 decembar subah 9 baje") != nil)
    }

    @Test func cont54JijaKholoDabaDoJumma() throws {
        // Jija/bahu/guru prefix and tail.
        #expect(Instant.parseIntents("jija youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("bahu scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("guru youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down kakaji")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down dadiji")
            .first?.args["direction"] == "down")
        // Daba do / press kar do, redis, evernote.
        #expect(Instant.parseIntents("enter daba do")
            .first?.args["key"] == "enter")
        #expect(Instant.parseIntents("up daba do")
            .first?.args["key"] == "up")
        #expect(Instant.parseIntents("f5 daba do")
            .first?.args["key"] == "f5")
        #expect(Instant.parseIntents("esc press kar do")
            .first?.args["key"] == "esc")
        #expect(Instant.parseIntents("open redis")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open elastic search")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open evernote")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open pocket")
            .first?.tool == "open_app")
        // Wake jija/guru, skyglad, sky glad split.
        #expect(WakeListener.wordsAfterCall(
            in: "jija skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "guru skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglad open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glad open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky glad is on") == nil)
        // Schedules: jumma, bhorbela, febvari.
        #expect(Schedules.parse(
            "har jumma subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har aetwaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz bhorbela 5 baje") != nil)
        #expect(Schedules.parse("roz nishi 10 baje") != nil)
        #expect(Schedules.parse(
            "har saal 25 febvari subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 aktubar subah 9 baje") != nil)
    }

    @Test func cont55ParpotiKholoDabaDoSuryavaar() throws {
        // Parpoti/saasuma/thakurda prefix and tail.
        #expect(Instant.parseIntents("parpoti youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("saasuma scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("thakurda youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down bhabhiji")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down derani")
            .first?.args["direction"] == "down")
        // F-keys daba do, press kar do, dabado, wix, loom.
        #expect(Instant.parseIntents("f2 daba do")
            .first?.args["key"] == "f2")
        #expect(Instant.parseIntents("f11 daba do")
            .first?.args["key"] == "f11")
        #expect(Instant.parseIntents("escape press kar do")
            .first?.args["key"] == "escape")
        #expect(Instant.parseIntents("left press kar do")
            .first?.args["key"] == "left")
        #expect(Instant.parseIntents("enter dabado")
            .first?.args["key"] == "enter")
        #expect(Instant.parseIntents("open wix")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open mongo db")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open loom")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open pixelmator")
            .first?.tool == "open_app")
        // Wake parpoti/saasuma, skygladde, sky gladde split.
        #expect(WakeListener.wordsAfterCall(
            in: "parpoti skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "saasuma skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladde open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladde open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladde is on") == nil)
        // Schedules: suryavaar, sunrise, febwari.
        #expect(Schedules.parse(
            "har suryavaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har bhoumavaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz sunrise 6 baje") != nil)
        #expect(Schedules.parse("roz sunset 7 baje") != nil)
        #expect(Schedules.parse(
            "har saal 25 febwari subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 aktobhar subah 9 baje") != nil)
    }

    @Test func cont56NanaajiKholoDabadoRavivaara() throws {
        // Nanaaji/saheli/ilayachan prefix and tail.
        #expect(Instant.parseIntents("nanaaji youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("saheli scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("ilayachan youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down thakurani")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down pisi")
            .first?.args["direction"] == "down")
        // Dabado rest, page/insert daba do, bluehost, kodi.
        #expect(Instant.parseIntents("f1 dabado")
            .first?.args["key"] == "f1")
        #expect(Instant.parseIntents("up dabado")
            .first?.args["key"] == "up")
        #expect(Instant.parseIntents("pageup daba do")
            .first?.args["key"] == "pageup")
        #expect(Instant.parseIntents("page down daba do")
            .first?.args["key"] == "pagedown")
        #expect(Instant.parseIntents("insert daba do")
            .first?.args["key"] == "insert")
        #expect(Instant.parseIntents("open bluehost")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open blue host")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open kodi")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open jellyfin")
            .first?.tool == "open_app")
        // Wake nanaaji/saheli, skygladd, sky gladd split.
        #expect(WakeListener.wordsAfterCall(
            in: "nanaaji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "saheli skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladd open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladd open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladd is on") == nil)
        // Schedules: ravivaara, madhyaratri, aktobar.
        #expect(Schedules.parse(
            "har ravivaara subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har bhanuvaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz madhyaratri 12 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 aktobar subah 9 baje") != nil)
    }

    @Test func cont57KhalaKholoDabadoChandravaara() throws {
        // Duplicate "google cloud" key trapped sitePhrases
        // at runtime; phrase opens work again, console wins.
        #expect(Instant.parseIntents("open google cloud")
            .first?.args["url"]
            == "https://console.cloud.google.com")
        #expect(Instant.parseIntents("open google maps")
            .first?.tool == "browser_open")
        // Khala/baaji/ammachi prefix and tail.
        #expect(Instant.parseIntents("khala youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("baaji scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("ammachi youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down baaji")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down akkayya")
            .first?.args["direction"] == "down")
        // F5/page/insert dabado, porkbun, dreamweaver.
        #expect(Instant.parseIntents("f5 dabado")
            .first?.args["key"] == "f5")
        #expect(Instant.parseIntents("f11 dabado")
            .first?.args["key"] == "f11")
        #expect(Instant.parseIntents("page down dabado")
            .first?.args["key"] == "pagedown")
        #expect(Instant.parseIntents("insert dabado")
            .first?.args["key"] == "insert")
        #expect(Instant.parseIntents("open porkbun")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open wp engine")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open dreamweaver")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open bbedit")
            .first?.tool == "open_app")
        // Wake khala/baaji, skygladdi, sky gladdi split.
        #expect(WakeListener.wordsAfterCall(
            in: "khala skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "baaji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladdi open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladdi open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladdi is on") == nil)
        // Schedules: chandravaara, nishitha, farvarii.
        #expect(Schedules.parse(
            "har chandravaara subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har suryavaara subah 9 baje") != nil)
        #expect(Schedules.parse("roz nishitha 12 baje") != nil)
        #expect(Schedules.parse("roz pradosh 7 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 farvarii subah 9 baje") != nil)
    }

    @Test func cont58KhalaajiKholoDabaaDoAdityavaara() throws {
        // Khalaaji/chaacha/ustaad prefix and tail.
        #expect(Instant.parseIntents("khalaaji youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("chaacha scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("ustaad youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down chaachi")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down yaarji")
            .first?.args["direction"] == "down")
        // Pageup/pagedown dabaa do + dabao, auth0, maya.
        #expect(Instant.parseIntents("pageup dabaa do")
            .first?.args["key"] == "pageup")
        #expect(Instant.parseIntents("pagedown dabaa do")
            .first?.args["key"] == "pagedown")
        #expect(Instant.parseIntents("pageup dabao")
            .first?.args["key"] == "pageup")
        #expect(Instant.parseIntents("open auth0")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open super tokens")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open maya")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open houdini")
            .first?.tool == "open_app")
        // Wake khalaaji/chaacha, skygladdii, sky gladdii split.
        #expect(WakeListener.wordsAfterCall(
            in: "khalaaji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "chaacha skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladdii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladdii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladdii is on") == nil)
        // Schedules: adityavaara, iftar, janvariii.
        #expect(Schedules.parse(
            "har adityavaara subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har bhaumavaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz iftar 7 baje") != nil)
        #expect(Schedules.parse("roz taraweeh 9 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 janvariii subah 9 baje") != nil)
    }

    @Test func cont59ParnaanaKholoDabaaDijiyeSomavaar() throws {
        // Parnaana/nanadji/aacharya prefix and tail.
        #expect(Instant.parseIntents("parnaana youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("nanadji scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("aacharya youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down saasji")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down paadri")
            .first?.args["direction"] == "down")
        // Pageup dabaa dijiye/dena, instantdb, unreal.
        #expect(Instant.parseIntents("pageup dabaa dijiye")
            .first?.args["key"] == "pageup")
        #expect(Instant.parseIntents("pagedown dabaa dijiye")
            .first?.args["key"] == "pagedown")
        #expect(Instant.parseIntents("insert dabaa dena")
            .first?.args["key"] == "insert")
        #expect(Instant.parseIntents("open instantdb")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open read ai")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open unreal")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open godot")
            .first?.tool == "open_app")
        // Wake parnaana/nanadji, skygladdiii, sky gladdiii split.
        #expect(WakeListener.wordsAfterCall(
            in: "parnaana skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "nanadji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladdiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladdiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladdiii is on") == nil)
        // Schedules: somavaar, dhuhr, maarchi.
        #expect(Schedules.parse(
            "har somavaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har mangalavaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz dhuhr 1 baje") != nil)
        #expect(Schedules.parse("roz tahajjud 4 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 maarchi subah 9 baje") != nil)
    }

    @Test func cont60BuaajiKholoDabaaDijiyeSomabaar() throws {
        // Buaaji/taaiji/maulana prefix and tail.
        #expect(Instant.parseIntents("buaaji youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("taaiji scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("maulana youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down babaji")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down pujari")
            .first?.args["direction"] == "down")
        // Home dabaa dijiye/dena, attio, logic.
        #expect(Instant.parseIntents("home dabaa dijiye")
            .first?.args["key"] == "home")
        #expect(Instant.parseIntents("end dabaa dijiye")
            .first?.args["key"] == "end")
        #expect(Instant.parseIntents("delete dabaa dena")
            .first?.args["key"] == "delete")
        #expect(Instant.parseIntents("open attio")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open pipe drive")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open logic")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open instruments")
            .first?.tool == "open_app")
        // Wake buaaji/taaiji, skygladdiiii, sky gladdiiii split.
        #expect(WakeListener.wordsAfterCall(
            in: "buaaji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "taaiji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladdiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladdiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladdiiii is on") == nil)
        // Schedules: somabaar, seheri, maarach.
        #expect(Schedules.parse(
            "har somabaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har mangalabaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz seheri 4 baje") != nil)
        #expect(Schedules.parse("roz iftaari 7 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 maarach subah 9 baje") != nil)
    }

    @Test func cont61TaaijiiKholoDabaaDijiyeSombaara() throws {
        // Taaijii/jeeju/daadii prefix and tail.
        #expect(Instant.parseIntents("taaijii youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("jeeju scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("daadii youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down bhatijaa")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down potaa")
            .first?.args["direction"] == "down")
        // Up/enter dabaa dijiye/dena, zendesk, findmy.
        #expect(Instant.parseIntents("up dabaa dijiye")
            .first?.args["key"] == "up")
        #expect(Instant.parseIntents("enter dabaa dijiye")
            .first?.args["key"] == "enter")
        #expect(Instant.parseIntents("tab dabaa dena")
            .first?.args["key"] == "tab")
        #expect(Instant.parseIntents("open zendesk")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open fresh desk")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open findmy")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open voice memos")
            .first?.tool == "open_app")
        // Wake taaijii/jeeju, skygladdiiiii, sky gladdiiiii split.
        #expect(WakeListener.wordsAfterCall(
            in: "taaijii skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "jeeju skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladdiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladdiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladdiiiii is on") == nil)
        // Schedules: sombaara, fajar, januyari.
        #expect(Schedules.parse(
            "har sombaara subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har peerwaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz fajar 5 baje") != nil)
        #expect(Schedules.parse("roz iftari 7 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 januyari subah 9 baje") != nil)
    }

    @Test func cont62ChaachijiKholoDabaaDijiyeSomwaara() throws {
        // Chaachiji/maamiji/didii prefix and tail.
        #expect(Instant.parseIntents("chaachiji youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("maamiji scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("didii youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down bhabhii")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down saalaa")
            .first?.args["direction"] == "down")
        // F2/f12 dabaa dijiye/dena, coda, activitymonitor.
        #expect(Instant.parseIntents("f2 dabaa dijiye")
            .first?.args["key"] == "f2")
        #expect(Instant.parseIntents("f12 dabaa dijiye")
            .first?.args["key"] == "f12")
        #expect(Instant.parseIntents("f5 dabaa dena")
            .first?.args["key"] == "f5")
        #expect(Instant.parseIntents("open coda")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open survey monkey")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open activitymonitor")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open quicktime player")
            .first?.tool == "open_app")
        // Wake chaachiji/maamiji, skygladdiiiiii, split.
        #expect(WakeListener.wordsAfterCall(
            in: "chaachiji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "maamiji skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladdiiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladdiiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladdiiiiii is on") == nil)
        // Schedules: somwaara, fajarr, janawari.
        #expect(Schedules.parse(
            "har somwaara subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har jummewaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz fajarr 5 baje") != nil)
        #expect(Schedules.parse("roz iftarii 7 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 janawari subah 9 baje") != nil)
    }

    @Test func cont63ChaachijiiKholoDabaaDijiyegaSomwaaraa() throws {
        // Chaachijii/maamijii/didijii prefix and tail.
        #expect(Instant.parseIntents("chaachijii youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("maamijii scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("didijii youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down bhabhijii")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down saalajii")
            .first?.args["direction"] == "down")
        // F1/f12 dabaa dijiyega, retool, journal.
        #expect(Instant.parseIntents("f1 dabaa dijiyega")
            .first?.args["key"] == "f1")
        #expect(Instant.parseIntents("f12 dabaa dijiyega")
            .first?.args["key"] == "f12")
        #expect(Instant.parseIntents("f5 dabaa dijiyega")
            .first?.args["key"] == "f5")
        #expect(Instant.parseIntents("open retool")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open open project")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open journal")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open iphone mirroring")
            .first?.tool == "open_app")
        // Wake chaachijii/maamijii, skygladdiiiiiii, split.
        #expect(WakeListener.wordsAfterCall(
            in: "chaachijii skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "maamijii skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladdiiiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladdiiiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladdiiiiiii is on") == nil)
        // Schedules: somwaaraa, fajarrr, janawarii.
        #expect(Schedules.parse(
            "har somwaaraa subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har jummawaaraa subah 9 baje") != nil)
        #expect(Schedules.parse("roz fajarrr 5 baje") != nil)
        #expect(Schedules.parse("roz iftariii 7 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 janawarii subah 9 baje") != nil)
    }

    @Test func cont64ChaachijiiiKholoDabaaDijiyegaSomwaaraaa() throws {
        // Chaachijiii/maamijiii/didijiii prefix and tail.
        #expect(Instant.parseIntents("chaachijiii youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("maamijiii scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("didijiii youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down bhabhijiii")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down saalajiii")
            .first?.args["direction"] == "down")
        // Home/up/enter dabaa dijiyega, mixpanel, tips.
        #expect(Instant.parseIntents("home dabaa dijiyega")
            .first?.args["key"] == "home")
        #expect(Instant.parseIntents("up dabaa dijiyega")
            .first?.args["key"] == "up")
        #expect(Instant.parseIntents("enter dabaa dijiyega")
            .first?.args["key"] == "enter")
        #expect(Instant.parseIntents("open mixpanel")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open mix panel")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open tips")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open image playground")
            .first?.tool == "open_app")
        // Wake chaachijiii/maamijiii, skygladdiiiiiiii, split.
        #expect(WakeListener.wordsAfterCall(
            in: "chaachijiii skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "maamijiii skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladdiiiiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladdiiiiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladdiiiiiiii is on") == nil)
        // Schedules: somwaaraaa, fajarrrr, janawariii.
        #expect(Schedules.parse(
            "har somwaaraaa subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har jummawaaraaa subah 9 baje") != nil)
        #expect(Schedules.parse("roz fajarrrr 5 baje") != nil)
        #expect(Schedules.parse("roz iftariiii 7 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 janawariii subah 9 baje") != nil)
    }

    @Test func cont65ChaachijiiiiKholoDabaaDijiyegaaSomwaaraaaa() throws {
        // Chaachijiiii/maamijiiii/didijiiii prefix and tail.
        #expect(Instant.parseIntents("chaachijiiii youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("maamijiiii scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("didijiiii youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down bhabhijiiii")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down saalajiiii")
            .first?.args["direction"] == "down")
        // Home/up/enter dabaa dijiyegaa, prometheus, script editor.
        #expect(Instant.parseIntents("home dabaa dijiyegaa")
            .first?.args["key"] == "home")
        #expect(Instant.parseIntents("f1 dabaa dijiyegaa")
            .first?.args["key"] == "f1")
        #expect(Instant.parseIntents("enter dabaa dijiyegaa")
            .first?.args["key"] == "enter")
        #expect(Instant.parseIntents("open prometheus")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open pager duty")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open script editor")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open system information")
            .first?.tool == "open_app")
        // Wake chaachijiiii/maamijiiii, skygladdiiiiiiiii, split.
        #expect(WakeListener.wordsAfterCall(
            in: "chaachijiiii skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "maamijiiii skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladdiiiiiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladdiiiiiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladdiiiiiiiii is on") == nil)
        // Schedules: somwaaraaaa, fajarrrrr, janawariiii.
        #expect(Schedules.parse(
            "har somwaaraaaa subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har jummawaaraaaa subah 9 baje") != nil)
        #expect(Schedules.parse("roz fajarrrrr 5 baje") != nil)
        #expect(Schedules.parse("roz iftariiiii 7 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 janawariiii subah 9 baje") != nil)
    }

    @Test func cont66SqueezedElongationKholoDijiyegaaaSomwaaraaaaa() throws {
        // Any elongation now squeezes to a listed form, no new
        // list entry per length (chaachijiiiii was absent).
        #expect(Instant.squeezed("scrolll downnn").first
            == "scroll down")
        #expect(Instant.squeezed("open chrome").isEmpty)
        #expect(Instant.parseIntents("chaachijiiiii youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scrolll downnn")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down bhabhijiiiii")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("home dabaa dijiyegaaa")
            .first?.args["key"] == "home")
        #expect(Instant.parseIntents("open goooogle")
            .first?.tool == "browser_open")
        #expect(Instant.clickCandidate("clickkk save") == "save")
        #expect(Instant.isStop("stooop"))
        #expect(Instant.isStop("rukooo"))
        // Loggly/crazy egg/boot camp assistant, said plainly.
        #expect(Instant.parseIntents("open loggly")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open crazy egg")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open boot camp assistant")
            .first?.tool == "open_app")
        #expect(Instant.parseIntents("open audio midi setup")
            .first?.tool == "open_app")
        // Wake squeezes for matching, returns words as heard.
        #expect(WakeListener.wordsAfterCall(
            in: "chaachijiiiii skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygladdiiiiiiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gladdiiiiiiiiii open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky gladdiiiiiiiiii is on") == nil)
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglide play loooove")
            == ["play", "loooove"])
        // Schedules squeeze on a miss only.
        #expect(Schedules.parse(
            "har somwaaraaaaa subah 9 baje") != nil)
        #expect(Schedules.parse(
            "har jummawaaraaaaa subah 9 baje") != nil)
        #expect(Schedules.parse("roz fajarrrrrr 5 baje") != nil)
        #expect(Schedules.parse("roz iftariiiiii 7 baje") != nil)
        #expect(Schedules.parse(
            "har saal 9 janawariiiii subah 9 baje") != nil)
        #expect(Schedules.parse("wheneverrr") == nil)
    }

    @Test func cont67StutteredOpenOpenHarHarSkySkyGlide() throws {
        // Doubled-word stutter collapses on a miss only; a
        // matched search query is never rewritten.
        #expect(Instant.deduped("open open chrome").first
            == "open chrome")
        #expect(Instant.deduped("op open chrome").first
            == "open chrome")
        #expect(Instant.deduped("open chrome").isEmpty)
        #expect(Instant.parseIntents("open open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("youtube youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scr scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.clickCandidate("click click save")
            == "save")
        #expect(Instant.isStop("stop stop"))
        #expect(Instant.isStop("ruk ruk jao"))
        #expect(Instant.isStop("go go") == false)
        // Thinking out loud up front is filler, not target.
        #expect(Instant.parseIntents("um youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("matlab scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("actually open circleci")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open circle ci")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open sonarcloud")
            .first?.tool == "browser_open")
        // Wake: stuttered first half, three fillers, glide glide.
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky sky glide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "sky sky glide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey um um um skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky glide glide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky sky glide is on") == nil)
        // Schedules dedupe on a miss only.
        #expect(Schedules.parse(
            "har har somvaar subah 9 baje") != nil)
        #expect(Schedules.parse("roz roz fajar 5 baje") != nil)
        #expect(Schedules.parse(
            "kal kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever whenever") == nil)
    }

    @Test func cont68RestartedOpenUmOpenNoWaitSkyUmGlide() throws {
        // Filler between duplicates, phrase said twice, and
        // correction restarts retry on a miss only.
        #expect(Instant.deduped("open um open chrome")
            .contains("open chrome"))
        #expect(Instant.deduped("scroll down scroll down")
            .contains("scroll down"))
        #expect(Instant.deduped("open chrome no wait open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("open um open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll please scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "youtube kholo youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "open argocd no wait open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("sorry open argocd")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open argo cd")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open openshift")
            .first?.tool == "browser_open")
        #expect(Instant.isStop("no wait stop"))
        #expect(Instant.isStop("sorry ruk jao"))
        // Wake: filler inside the split name still joins.
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky um glide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "sky please glide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky um glide is on") == nil)
        // Schedules restart on a miss only.
        #expect(Schedules.parse(
            "har um har somvaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "kal subah 9 baje kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever no wait") == nil)
    }

    @Test func cont69CutOffOpenChrOpenChromeIMeanSkySkyglide() throws {
        // Cut-off first try, then the whole phrase again.
        #expect(Instant.deduped("open chr open chrome")
            .contains("open chrome"))
        #expect(Instant.deduped("scroll dow scroll down")
            .contains("scroll down"))
        #expect(Instant.parseIntents("open you open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll dow scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "youtube khol youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        // Two different commands are not a cut-off restart.
        #expect(!Instant.deduped("open chrome open youtube")
            .contains("open youtube"))
        // Correction markers retry on a miss only.
        #expect(Instant.parseIntents(
            "open temporal i mean open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "open chrome mera matlab open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "wait open dagster")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents(
            "hold on open airflow")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open apache airflow")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open clickhouse")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open data bricks")
            .first?.tool == "browser_open")
        #expect(Instant.isStop("ek minute ruk jao"))
        // Wake: cut-off first try, then the whole name.
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skygl skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey sky gli glide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the sky skyglide is on") == nil)
        // Schedules cut-off restart on a miss only.
        #expect(Schedules.parse(
            "har somv har somvaar subah 9 baje") != nil)
        #expect(Schedules.parse(
            "kal subah i mean kal shaam 6 baje") != nil)
        #expect(Schedules.parse("whenever i mean") == nil)
    }

    @Test func cont70TrailingEchoScratchThatSkyglideSky() throws {
        // Phrase, then its own start again cut off.
        #expect(Instant.deduped("open chrome open")
            .contains("open chrome"))
        #expect(Instant.deduped("scroll down scroll dow")
            .contains("scroll down"))
        #expect(Instant.parseIntents("open youtube open")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down scroll")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("youtube kholo youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.isStop("stop st"))
        // A real second command is not a trailing echo.
        #expect(!Instant.deduped("open chrome open youtube")
            .contains("open chrome"))
        // Correction markers retry on a miss only.
        #expect(Instant.parseIntents(
            "open temporal scratch that open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "open chrome nahi open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("bhool jao open vite")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("no no open playwright")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("chhodo open story book")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open turbo repo")
            .first?.tool == "browser_open")
        #expect(Instant.isStop("galti se ruk jao"))
        // Wake: trailing cut-off echo of the name.
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglide sky open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglide skygl open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglide gli open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide sky is on") == nil)
        // Schedules trailing echo / correction on a miss only.
        #expect(Schedules.parse(
            "kal subah 9 baje kal") != nil)
        #expect(Schedules.parse(
            "kal subah scratch that parso shaam 6 baje") != nil)
        #expect(Schedules.parse("whenever scratch that") == nil)
    }

    @Test func cont71ChainedRestartStrikeThatReact() throws {
        // Chained restarts: variants re-deduped one more level.
        #expect(Instant.deduped(
            "scroll down scroll down scroll down")
            .contains("scroll down"))
        #expect(Instant.deduped("open open chrome open")
            .contains("open chrome"))
        #expect(Instant.deduped("open chrome open open")
            .contains("open chrome"))
        #expect(Instant.deduped("open chr open chrome open")
            .contains("open chrome"))
        #expect(Instant.parseIntents(
            "scroll down scroll down scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("open open youtube open")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "youtube youtube kholo youtube")
            .first?.args["url"] == "https://www.youtube.com")
        // A real second command is still not an echo chain.
        #expect(!Instant.deduped("open chrome open youtube")
            .contains("open chrome"))
        // New correction markers retry on a miss only.
        #expect(Instant.parseIntents(
            "open react strike that open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "open chrome never mind open next js")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("galat open tailwind css")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("meri galti open prisma")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("nope open react")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("arre yaar open vue js")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open spring boot")
            .first?.tool == "browser_open")
        #expect(Instant.isStop("cancel that ruk jao"))
        // Wake: repeated name plus cut echo still one call.
        #expect(WakeListener.wordsAfterCall(
            in: "hey skyglide skyglide sky open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide sky is on") == nil)
        // Schedules chained restart on a miss only.
        #expect(Schedules.parse(
            "kal subah 9 baje kal kal") != nil)
        #expect(Schedules.parse(
            "kal subah strike that parso shaam 6 baje") != nil)
        #expect(Schedules.parse("whenever strike that") == nil)
    }

    @Test func cont72FillerInsideNotThatMariadb() throws {
        // Filler inside/trailing the command, miss only.
        #expect(Instant.deduped("open um youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("open um youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll uh down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("youtube hmm kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open youtube um")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open erm mariadb")
            .first?.tool == "browser_open")
        // A matched search keeps its filler word.
        #expect(Instant.parseIntents("search um cats")
            .first?.label == "um cats")
        // New correction markers retry on a miss only.
        #expect(Instant.parseIntents(
            "open react not that open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "open chrome change that open cassandra")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("wrong open algolia")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("galat bola open llama index")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("nahi yaar open meili search")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open dynamo db")
            .first?.tool == "browser_open")
        #expect(Instant.isStop("not that ruk jao"))
        // Wake: hmm is a greeting like um/uh/erm.
        #expect(WakeListener.wordsAfterCall(
            in: "hmm skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide hmm is on") == nil)
        // Schedules filler/correction on a miss only.
        #expect(Schedules.parse(
            "kal um subah 9 baje") != nil)
        #expect(Schedules.parse(
            "kal subah not that parso shaam 6 baje") != nil)
        #expect(Schedules.parse("whenever not that") == nil)
    }

    @Test func cont73HedgeInsideInsteadStripe() throws {
        // Hedge words inside the command, miss only.
        #expect(Instant.deduped("open like youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("open like youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open you know youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll sort of down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("youtube kind of kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open basically stripe")
            .first?.tool == "browser_open")
        // A matched search keeps its hedge word.
        #expect(Instant.parseIntents("search like cats")
            .first?.label == "like cats")
        // New correction markers retry on a miss only.
        #expect(Instant.parseIntents(
            "open stripe instead open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("balki open twilio")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents(
            "open stripe nahi toh open graphql")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open lemon squeezy")
            .first?.tool == "browser_open")
        #expect(Instant.isStop("instead ruk jao"))
        // Wake: well/right/alright/anyway are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "well skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "alright skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide well is on") == nil)
        // Schedules hedge/correction on a miss only.
        #expect(Schedules.parse(
            "kal like subah 9 baje") != nil)
        #expect(Schedules.parse(
            "kal subah instead parso shaam 6 baje") != nil)
        #expect(Schedules.parse("whenever instead") == nil)
    }

    @Test func cont74UrgencyInsideYouKnowWhatLinear() throws {
        // Urgency words inside the command, miss only.
        #expect(Instant.deduped("open now youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("open now youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll quickly down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("youtube abhi kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open youtube right now")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down again")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("open turant linear")
            .first?.tool == "browser_open")
        // "scroll right now" keeps its direction first.
        #expect(Instant.deduped("scroll right now")
            .first == "scroll right")
        // A matched search keeps its urgency word.
        #expect(Instant.parseIntents("search now cats")
            .first?.label == "now cats")
        // New correction markers retry on a miss only.
        #expect(Instant.parseIntents(
            "open linear you know what open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "open linear on second thought open figma")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents(
            "ek kaam karo open drop box")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open sonar qube")
            .first?.tool == "browser_open")
        #expect(Instant.isStop("you know what ruk jao"))
        // Wake: so/now/then/look are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "so skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "look skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide so is on") == nil)
        // Schedules urgency/correction on a miss only.
        #expect(Schedules.parse(
            "kal quickly subah 9 baje") != nil)
        #expect(Schedules.parse(
            "kal subah you know what parso shaam 6 baje") != nil)
        #expect(Schedules.parse("whenever you know what") == nil)
    }

    @Test func cont75KindlyWillYouHashicorp() throws {
        // Request wrapping around the command, miss only.
        #expect(Instant.deduped("kindly open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("kindly open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("will you open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("would you scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "i want you to open hashicorp")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents(
            "i would like to open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("mujhe youtube kholna hai")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("youtube kripya kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open glass door")
            .first?.tool == "browser_open")
        // A matched search keeps its request words.
        #expect(Instant.parseIntents("search will you hear me")
            .first?.label == "will you hear me")
        #expect(Instant.isStop("kindly ruk jao"))
        // Wake: thanks/great/wow/sup are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "thanks skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "great skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide thanks is on") == nil)
        // Schedules request wrapping on a miss only.
        #expect(Schedules.parse(
            "kal kindly subah 9 baje") != nil)
        #expect(Schedules.parse(
            "mujhe kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever kindly") == nil)
    }

    @Test func cont76FavourHelpMeHolaIfttt() throws {
        // Favour/help/conditional wrapping, miss only.
        #expect(Instant.deduped(
            "do me a favour and open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents(
            "do me a favour and open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("help me open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "can you help me open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "if possible open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "i was wondering if you could open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("maybe scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("shayad youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("for now open ifttt")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open google colab")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open weights and biases")
            .first?.tool == "browser_open")
        // A matched search keeps its request words.
        #expect(Instant.parseIntents("search maybe tomorrow")
            .first?.label == "maybe tomorrow")
        #expect(Instant.isStop("maybe ruk jao"))
        // Wake: hola/howdy/vanakkam are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "hola skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "howdy skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide hola is on") == nil)
        // Schedules favour wrapping on a miss only.
        #expect(Schedules.parse(
            "kal if possible subah 9 baje") != nil)
        #expect(Schedules.parse(
            "maybe kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever maybe") == nil)
    }

    @Test func cont77OkayThenGoAheadBravoGitpod() throws {
        // Sequence/affirmation wrapping, miss only.
        #expect(Instant.deduped("okay then open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("okay then open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "alright first open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("after that scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "go ahead and open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("let's open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("time to open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("chalo youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("uske baad youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("finally open gitpod")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open together ai")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open character ai")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open github codespaces")
            .first?.tool == "browser_open")
        // A matched search keeps its sequence words.
        #expect(Instant.parseIntents("search okay tomorrow")
            .first?.label == "okay tomorrow")
        #expect(Instant.isStop("okay ruk jao"))
        // Wake: bravo/shabash are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "bravo skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "shabash skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide bravo is on") == nil)
        // Schedules sequence wrapping on a miss only.
        #expect(Schedules.parse(
            "kal okay subah 9 baje") != nil)
        #expect(Schedules.parse(
            "first kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever okay") == nil)
    }

    @Test func cont78YesOfCourseByTheWayDify() throws {
        // Affirmation/aside wrapping, miss only.
        #expect(Instant.deduped("yes open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("yes open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "of course open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "by the way scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "speaking of which open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("anyway open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "theek hai youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "kyun nahi youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("sure open dify")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open observable")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open tldraw")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open libre chat")
            .first?.tool == "browser_open")
        // A matched search keeps its affirmation words.
        #expect(Instant.parseIntents("search yes tomorrow")
            .first?.label == "yes tomorrow")
        #expect(Instant.isStop("yes ruk jao"))
        // Wake: yes/bilkul are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "yes skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "bilkul skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide yes is on") == nil)
        // Schedules affirmation wrapping on a miss only.
        #expect(Schedules.parse(
            "kal yes subah 9 baje") != nil)
        #expect(Schedules.parse(
            "theek hai kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever yes") == nil)
    }

    @Test func cont79NoProblemGladlyHonestlyLmstudio() throws {
        // Reassurance/adverb wrapping, miss only.
        #expect(Instant.deduped("no problem open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("no problem open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "not a problem open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "gladly open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "honestly scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "seriously open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "koi baat nahi youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "tension mat lo youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "sahi baat youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("anytime open lmstudio")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open runpod")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open deepnote")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open vast ai")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open lambda labs")
            .first?.tool == "browser_open")
        // A matched search keeps its reassurance words.
        #expect(Instant.parseIntents(
            "search honestly tomorrow")
            .first?.label == "honestly tomorrow")
        #expect(Instant.isStop("no problem ruk jao"))
        // Wake: gladly/mast are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "gladly skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "mast skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide gladly is on") == nil)
        // Schedules reassurance wrapping on a miss only.
        #expect(Schedules.parse(
            "kal no problem subah 9 baje") != nil)
        #expect(Schedules.parse(
            "honestly kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever gladly") == nil)
    }

    @Test func cont80ThankYouShukriyaMaafKrea() throws {
        // Gratitude/apology wrapping, miss only.
        #expect(Instant.deduped("thank you open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("thank you open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "thank you so much open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("thanks a lot scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("many thanks open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("shukriya youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "bahut shukriya youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "dhanyavaad youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("maaf karo scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("pardon me open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("thanks open krea")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open recraft")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open comfy ui")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open invoke ai")
            .first?.tool == "browser_open")
        // A matched search keeps its gratitude words.
        #expect(Instant.parseIntents(
            "search thank you tomorrow")
            .first?.label == "thank you tomorrow")
        #expect(Instant.isStop("shukriya ruk jao"))
        // Wake: shukriya/sorry are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "shukriya skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "sorry skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide shukriya is on") == nil)
        // Schedules gratitude wrapping on a miss only.
        #expect(Schedules.parse(
            "kal thank you subah 9 baje") != nil)
        #expect(Schedules.parse(
            "shukriya kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever shukriya") == nil)
    }

    @Test func cont81ListenSunoCoolFreepik() throws {
        // Attention/praise wrapping, miss only.
        #expect(Instant.deduped("listen open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("listen open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "excuse me open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("suno youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("dekho youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("cool open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("nice one scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("well done scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("wow open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("amazing open freepik")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open magnific")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open topaz labs")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open hedra")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open pixverse")
            .first?.tool == "browser_open")
        // A matched search keeps its praise words.
        #expect(Instant.parseIntents(
            "search cool tomorrow")
            .first?.label == "cool tomorrow")
        #expect(Instant.isStop("cool ruk jao"))
        // Wake: cool/nice are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "cool skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "nice skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide cool is on") == nil)
        // Schedules attention wrapping on a miss only.
        #expect(Schedules.parse(
            "kal listen subah 9 baje") != nil)
        #expect(Schedules.parse(
            "cool kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever cool") == nil)
    }

    @Test func cont82ForMeMereLiyeSimplyStreamlit() throws {
        // Benefactive/possibility/task wrapping, miss only.
        #expect(Instant.deduped("open youtube for me")
            .contains("open youtube"))
        #expect(Instant.parseIntents("open youtube for me")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("mere liye youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("youtube kholo mere liye")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "is it possible to open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "i was hoping you could scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "i need your help to open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "your task is to open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "as a favour open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("simply scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("sirf youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open streamlit")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open gradio")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open cap cut")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open loom")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open stability ai")
            .first?.tool == "browser_open")
        // A matched search keeps its for-me words.
        #expect(Instant.parseIntents(
            "search simply tomorrow")
            .first?.label == "simply tomorrow")
        #expect(Instant.isStop("simply ruk jao"))
        // Wake: simply/sirf are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "simply skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "sirf skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide simply is on") == nil)
        // Schedules benefactive wrapping on a miss only.
        #expect(Schedules.parse(
            "kal for me subah 9 baje") != nil)
        #expect(Schedules.parse(
            "simply kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever simply") == nil)
    }

    @Test func cont83YouShouldMeriRequestFlutterflow() throws {
        // Directive/modal/request framing, miss only.
        #expect(Instant.deduped("you should open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("you should open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("you must scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "you need to open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "you ought to open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "i am asking you to open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "i request you to scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "my humble request is to open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "meri request hai youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "meri guzaarish hai youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "make sure to scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "it would be great if you could open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "may i ask you to open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "tumhe youtube kholna hai")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "aapko youtube kholna hai")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open flutterflow")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open flutter flow")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open figjam")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open mantine")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open chakra ui")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open ant design")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open mui")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open bootstrap")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open product board")
            .first?.tool == "browser_open")
        // A matched search keeps its you-should words.
        #expect(Instant.parseIntents(
            "search you should tomorrow")
            .first?.label == "you should tomorrow")
        #expect(Instant.isStop("you should ruk jao"))
        // Wake: guzaarish/arz are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "guzaarish skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "arz skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide guzaarish is on") == nil)
        // Schedules directive wrapping on a miss only.
        #expect(Schedules.parse(
            "kal you should subah 9 baje") != nil)
        #expect(Schedules.parse(
            "meri request hai kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever guzaarish") == nil)
    }
    @Test func cont84ImmediatelyFatafatLightstep() throws {
        // Urgency/pause framing, miss only.
        #expect(Instant.deduped("immediately open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("immediately open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open youtube immediately")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("straight away scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("hurry up open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "as soon as possible open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("without delay scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("at once open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("fatafat youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("jaldi se youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("abhi ke abhi youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("isi waqt scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("just a moment open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("wait a second open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "give me a minute open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("ek pal youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("scroll down for a bit")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("scroll down thodi der")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("open lightstep")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open dynatrace")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open jaeger")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open zipkin")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open open telemetry")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open chronosphere")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open coralogix")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open sig noz")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open axiom")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open pingdom")
            .first?.tool == "browser_open")
        // Instantly the site still opens as itself.
        #expect(Instant.parseIntents("open instantly")
            .first?.args["url"] == "https://instantly.ai")
        // A matched search keeps its immediately words.
        #expect(Instant.parseIntents(
            "search immediately tomorrow")
            .first?.label == "immediately tomorrow")
        #expect(Instant.isStop("immediately ruk jao"))
        // Wake: immediately/fatafat/jaldi are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "immediately skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "fatafat skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "jaldi skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide immediately is on") == nil)
        // Schedules urgency wrapping on a miss only.
        #expect(Schedules.parse(
            "kal immediately subah 9 baje") != nil)
        #expect(Schedules.parse(
            "fatafat kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever immediately") == nil)
    }
    @Test func cont85CarefullyAaramSeIncidentio() throws {
        // Manner/no-rush framing, miss only.
        #expect(Instant.deduped("carefully open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("carefully open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("open youtube carefully")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("slowly scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("properly open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("quietly scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("take your time open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("no rush scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("no hurry open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("don't rush open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("when you are ready open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("at your leisure scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("aaram se youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("dheere se scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("dhyaan se youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("sambhal ke scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("chup chaap youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("bina jaldi scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("open incident io")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open firehydrant")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open rootly")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open squad cast")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open netdata")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open zabbix")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open nagios")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open victoria metrics")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open check mk")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open solar winds")
            .first?.tool == "browser_open")
        // A matched search keeps its carefully words.
        #expect(Instant.parseIntents(
            "search carefully tomorrow")
            .first?.label == "carefully tomorrow")
        #expect(Instant.isStop("carefully ruk jao"))
        // Wake: carefully/slowly/gently are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "carefully skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "slowly skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "gently skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide carefully is on") == nil)
        // Schedules manner wrapping on a miss only.
        #expect(Schedules.parse(
            "kal carefully subah 9 baje") != nil)
        #expect(Schedules.parse(
            "aaram se kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever carefully") == nil)
    }
    @Test func cont86OnMyLaptopYahiPeUnleash() throws {
        // Device/place framing, miss only. "in new tab" is a
        // real instruction and is never dropped.
        #expect(Instant.deduped("on my laptop open youtube")
            .contains("open youtube"))
        #expect(Instant.parseIntents("on my laptop open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "open youtube on this screen")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "on this mac scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "in this browser open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("here open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("right here scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "mere laptop pe youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "is screen pe scroll down karo")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("yahi pe youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents("wahi scroll down karo")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("youtube kholo laptop pe")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "open youtube in new tab").isEmpty)
        #expect(Instant.parseIntents("open unleash")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open flipt")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open microsoft clarity")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open pendo")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open appcues")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open help scout")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open close io")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open userflow")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open chameleon")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open sprig")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open dovetail")
            .first?.tool == "browser_open")
        // A matched search keeps its here words.
        #expect(Instant.parseIntents("search here tomorrow")
            .first?.label == "here tomorrow")
        #expect(Instant.isStop("yahi pe ruk jao"))
        // Wake: here/yahi/idhar are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "here skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "yahi skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "idhar skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide here is on") == nil)
        // Schedules device/place wrapping on a miss only.
        #expect(Schedules.parse(
            "kal yahi pe subah 9 baje") != nil)
        #expect(Schedules.parse(
            "on my laptop kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever here") == nil)
    }
    @Test func cont87AgarHoSakeFilhaalSmartlook() throws {
        // Conditional/chance/meantime framing, miss only.
        #expect(Instant.deduped("agar ho sake youtube kholo")
            .contains("youtube kholo"))
        #expect(Instant.parseIntents(
            "agar ho sake youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "agar mumkin ho to scroll down karo")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "jab mauka mile youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "jab free ho scroll down karo")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "when you get a chance open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "at some point open youtube")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "in the meantime scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "filhaal youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "meanwhile scroll down")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents(
            "tab tak youtube kholo")
            .first?.args["url"] == "https://www.youtube.com")
        #expect(Instant.parseIntents(
            "abhi ke liye scroll down karo")
            .first?.args["direction"] == "down")
        #expect(Instant.parseIntents("open smartlook")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open content square")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open quantum metric")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open userpilot")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open churnkey")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open baremetrics")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open chart mogul")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open profitwell")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open gumroad")
            .first?.tool == "browser_open")
        #expect(Instant.parseIntents("open dodo payments")
            .first?.tool == "browser_open")
        // A matched search keeps its filhaal words.
        #expect(Instant.parseIntents("search filhaal tomorrow")
            .first?.label == "filhaal tomorrow")
        #expect(Instant.isStop("filhaal ruk jao"))
        // Wake: filhaal/meanwhile are greetings.
        #expect(WakeListener.wordsAfterCall(
            in: "filhaal skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "meanwhile skyglide open chrome")
            == ["open", "chrome"])
        #expect(WakeListener.wordsAfterCall(
            in: "the skyglide filhaal is on") == nil)
        // Schedules conditional wrapping on a miss only.
        #expect(Schedules.parse(
            "kal filhaal subah 9 baje") != nil)
        #expect(Schedules.parse(
            "agar ho sake kal subah 9 baje") != nil)
        #expect(Schedules.parse("whenever filhaal") == nil)
    }
}
