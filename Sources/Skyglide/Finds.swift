import Foundation
import os
#if canImport(CoreML)
import CoreML
#endif

/// Best-finds batch (docs/finds.md logs sources + licences): endpoint
/// heuristic with an optional Smart Turn slot, irreversibility tiers,
/// observation chunking, CDP label diffs, programmatic routes,
/// transition cache, and the six os_signpost clocks. Pure logic here;
/// Toolbox/Agent/Browser wire it in, fail-soft everywhere.

// MARK: Endpointing (Smart Turn v3.2 evaluated, heuristic shipped)

/// Smart Turn v3.2 (Pipecat/Daily) is BSD-2-Clause, 8M params, last
/// 8 s of 16 kHz audio in, turn-complete probability out; int8 ONNX
/// ~8.7-11 MB, CoreML export ~16.8 MB. That is 3-6x the whole DMG, so
/// it is NOT bundled. Drop a CoreML export at the path below (or set
/// SKYGLIDE_SMART_TURN_MODEL) and `probability` uses it; absent or
/// unloadable, the transcript heuristic below is the authority and
/// nothing breaks. Gemini's own VAD (200/250 ms silence) still ends
/// the turn either way; this only sets how long the mic gate holds
/// the stream open before flushing, so a dangling "open chrome and…"
/// is not cut and a finished sentence flushes early.
enum Endpoint {
    private static let dangling: Set<Substring> = [
        "and", "then", "or", "but", "to", "the", "a", "an", "for",
        "with", "on", "in", "at", "of", "my", "me", "um",
        "uh", "like", "so", "because", "if", "when", "after", "before",
        "aur", "phir", "toh", "ke", "ko", "se", "mein", "wala", "wali",
        "lekin", "kyunki", "agar", "jab", "matlab", "bhi",
        "mera", "meri", "mere", "ek", "koi", "kuch", "usko", "isko",
        "is", "are", "was", "were", "will", "would", "can", "could",
        "should", "shall", "may", "might", "has", "have", "had",
        "usse", "isse", "unko", "inke", "unke",
        "about", "into", "onto", "from", "by", "as", "than", "over",
        "under", "between", "through", "during", "per", "via",
    ]
    private static let completeEndings: Set<Substring> = [
        "now", "please", "thanks", "ok", "okay", "done", "it", "that",
        "this", "there", "up", "down", "back", "again",
        "karo", "kholo", "chalao", "badhao", "jao", "do",
        "lagao", "dabao", "banao", "dikhao",
        "sunao", "rakho", "abhi", "jaldi", "turant", "yaar", "bhai",
        "pleasee", "plz", "pls", "hai", "hoga", "chahiye", "bas",
        "theek", "thik", "gaya", "gayi", "khatam", "hogaya",
        "shukriya", "dhanyavaad", "thankyou",
    ]

    /// 0 = clearly mid-sentence, 1 = clearly finished.
    static func score(_ text: String) -> Double {
        // Tail only: trimming + grapheme-counting the whole partial
        // on every partial to read its last word was the tax
        // (bench/cont16-mac.js). Walk back over trailing space,
        // then read at most 64 chars before it.
        var end = text.endIndex
        while end > text.startIndex {
            let prev = text.index(before: end)
            guard text[prev].isWhitespace else { break }
            end = prev
        }
        guard end > text.startIndex else { return 0 }
        let start = text.index(end, offsetBy: -64,
                               limitedBy: text.startIndex)
            ?? text.startIndex
        let trimmed = text[start..<end]
        // Trailing off ("open chrome and...") is mid-sentence, however
        // final the punctuation looks.
        if trimmed.hasSuffix("...") || trimmed.hasSuffix("\u{2026}") {
            return 0.1
        }
        // "thanks :)" / "open chrome \u{1F44D}": the last token is
        // decoration, not the last word said.
        var core = trimmed
        while let last = core.last, !last.isLetter, !last.isNumber,
              !".!?".contains(last) {
            core = core.dropLast()
        }
        let cleaned = Instant.clean(String(core))
        guard !cleaned.isEmpty else { return 0 }
        let last = cleaned.lastIndex(of: " ")
            .map { cleaned[cleaned.index(after: $0)...] } ?? cleaned[...]
        // "open chrome and." ends on a dangling word, period or not.
        if dangling.contains(last) { return 0.1 }
        if completeEndings.contains(last) { return 0.85 }
        // Quoted/bracketed endings: "\"open chrome.\"" is finished.
        var tail = core
        while let last = tail.last, "\"')]}".contains(last) {
            tail = tail.dropLast()
        }
        if let lastChar = tail.last, ".!?".contains(lastChar) {
            return 0.95
        }
        // Two words or fewer (tabs/newlines count too): only a
        // short tail can be that, and the tail is all we read.
        guard start == text.startIndex else { return 0.7 }
        var spaces = 0
        for character in trimmed where character.isWhitespace {
            spaces += 1
            if spaces > 1 { break }
        }
        return spaces <= 1 ? 0.55 : 0.7
    }

    /// Mic-gate tail before audioStreamEnd flush. Was a flat 1.0 s.
    static func tail(for text: String) -> Double {
        switch score(text) {
        case 0.8...: return 0.45
        case ..<0.3: return 1.4
        default: return 0.8
        }
    }
}

enum SmartTurn {
    /// Read once: the env lookup + path build ran per probability call.
    static let modelURL: URL = {
        if let env = ProcessInfo.processInfo
            .environment["SKYGLIDE_SMART_TURN_MODEL"],
           !env.trimmingCharacters(in: .whitespaces).isEmpty {
            return URL(fileURLWithPath: env)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Skyglide/smart-turn-v3.2.mlmodelc")
    }()

    /// Present and plausibly a model (>1 MB), never downloaded by us.
    /// Cached 60 s: the stat ran per probability call while absent.
    private static var availableCache: (value: Bool, at: Date)?
    static var isAvailable: Bool {
        if let cached = availableCache,
           cached.at.isFresh(within: 60) {
            return cached.value
        }
        let size = (try? FileManager.default.attributesOfItem(
            atPath: modelURL.path)[.size] as? Int) ?? nil
        let value = (size ?? 0) > 1_000_000
        availableCache = (value, Date())
        return value
    }

    #if canImport(CoreML)
    /// Loaded once: MLModel(contentsOf:) per call re-read ~17 MB from
    /// disk and recompiled the graph on the audio path.
    private static var cachedModel: MLModel?
    private static var cachedAt: URL?
    private static func model() -> MLModel? {
        if let cachedModel, cachedAt == modelURL { return cachedModel }
        guard isAvailable, let loaded = try? MLModel(contentsOf: modelURL)
        else { return nil }
        cachedModel = loaded
        cachedAt = modelURL
        return loaded
    }
    #endif

    /// Turn-complete probability for up to 8 s of 16 kHz PCM16, or nil
    /// when no usable model is installed (the normal case today).
    static func probability(pcm16k: Data) -> Double? {
        #if canImport(CoreML)
        guard let model = model(),
              let input = model.modelDescription.inputDescriptionsByName.keys.sorted().first,
              let array = try? MLMultiArray(shape: [1, 128000], dataType: .float32)
        else { return nil }
        let samples = min(pcm16k.count / 2, 128000)
        let offset = 128000 - samples // zero-pad at the front, per spec
        // Raw float writes: subscripting boxed an NSNumber per sample,
        // 128k allocations on the audio path (bench/cont12-mac.js).
        let floats = array.dataPointer.bindMemory(to: Float32.self,
                                                  capacity: 128000)
        floats.initialize(repeating: 0, count: 128000)
        pcm16k.withUnsafeBytes { raw in
            let pcm = raw.bindMemory(to: Int16.self)
            for i in 0..<samples {
                floats[offset + i] = Float(pcm[pcm.count - samples + i]) / 32768
            }
        }
        guard let provider = try? MLDictionaryFeatureProvider(
                dictionary: [input: MLFeatureValue(multiArray: array)]),
              let out = try? model.prediction(from: provider),
              let name = model.modelDescription.outputDescriptionsByName.keys.sorted().first,
              let value = out.featureValue(for: name)
        else { return nil }
        let probability = value.multiArrayValue.flatMap {
            $0.count > 0 ? $0[0].doubleValue : nil
        } ?? value.doubleValue
        // A model returning NaN/1.7 must not poison the tail maths.
        return probability.isFinite ? min(1, max(0, probability)) : nil
        #else
        return nil
        #endif
    }
}

// MARK: Irreversibility tiers (enforced in code, not just the prompt)

enum Tier: String, Equatable {
    case reversible   // speculative/instant may fire; undo or redo exists
    case confirm      // needs a fresh approved confirm before it runs
    case never        // refused outright, confirm or not
}

enum Tiers {
    private static let dangerousLabels: Set<String> = [
        "send", "pay", "buy", "checkout", "place order", "submit",
        "post", "delete", "transfer", "purchase", "confirm payment",
        "empty trash", "erase", "factory reset", "unsubscribe",
        "withdraw", "donate", "subscribe", "confirm order",
        "cancel subscription", "confirm booking", "book now",
        "remove account", "sign up", "pay now", "order now",
        "place your order", "place an order", "confirm your order",
        "sign out", "log out", "close account", "deactivate account",
        "clear history", "clear browsing data", "reset settings",
        "shut down", "restart", "shutdown", "install", "uninstall",
        "allow", "authorize", "authorise", "grant access",
        "approve payment", "confirm purchase", "delete everything",
        // Permission/consent and destructive verbs that gated
        // nothing bare: "Approve", "Remove", "Discard changes".
        "approve", "accept", "remove", "discard", "overwrite",
        "format", "wipe", "reserve now", "place bid", "confirm bid",
    ]
    /// Whole-word / whole-phrase sets: checking 14 labels x 3 affix
    /// forms (42 prefix/suffix/contains scans) per click to answer
    /// "is a dangerous word in here" was repeat work. One split,
    /// word + bigram lookup, same whole-word meaning.
    private static let dangerousWords: Set<Substring> =
        Set(dangerousLabels.filter { !$0.contains(" ") }.map { $0[...] })
    private static let dangerousPhrases: Set<String> =
        Set(dangerousLabels.filter { $0.filter { $0 == " " }.count == 1 })
    private static let dangerousTrigrams: Set<String> =
        Set(dangerousLabels.filter { $0.filter { $0 == " " }.count == 2 })
    private static let neverScript = [
        "do shell script", "doshellscript", "rm -rf", "rm -fr",
        "rm -r -f", "rm -f -r", "rm --recursive", "rm${ifs}",
        "security delete", "diskutil erase",
        // JXA reaches the same places without AppleScript words:
        // $.NSTask / ObjC.import('Foundation') is a shell by another name.
        "nstask", "objc.import", "objc.bridge", "$.system",
    ]
    /// Driving another app's UI by script bypasses the click tiers.
    private static let confirmScript = [
        "empty trash", "move to trash", "keychain",
        "system events", "keystroke", "key code",
    ]
    /// Single words matched whole: "deleted items" / "sender" /
    /// "restartCount" in a legit script gated like the real thing.
    private static let confirmWords = ["delete", "send"]
    private static let neverWords = ["shutdown", "restart"]
    private static let messagingApps = [
        "mail", "messages", "whatsapp", "telegram", "slack", "discord",
        // Type+enter sends in these too; missing them left the
        // send ungated (Teams/Outlook are the work defaults).
        "teams", "microsoft teams", "signal", "messenger", "outlook",
        "microsoft outlook", "google chat", "thunderbird", "skype",
        "wechat", "line", "viber", "spark", "airmail", "mimestream",
        "element", "zulip", "mattermost", "beeper", "rocketchat",
        "kakaotalk", "kakao talk",
    ]

    /// "Send message" / "Delete account" / "Pay now" gate like "Send";
    /// whole words only, so "Deleted items" and "Payment methods" do not.
    static func isDangerous(_ label: String) -> Bool {
        let label = Instant.clean(label)
        if dangerousLabels.contains(label) { return true }
        // Substring words, no String copy per word per click.
        // "pay-now" / "send!" / "(delete)" are the dangerous word
        // with punctuation stuck to it, not a different word.
        let words = label.split(whereSeparator: {
            !$0.isLetter && !$0.isNumber
        })
        if words.contains(where: dangerousWords.contains) { return true }
        guard words.count > 1 else { return false }
        if zip(words, words.dropFirst())
            .contains(where: { dangerousPhrases.contains($0 + " " + $1) }) {
            return true
        }
        // "Place your order" is three words; bigrams alone missed it.
        guard words.count > 2 else { return false }
        for index in 0..<(words.count - 2) {
            let phrase: String = words[index] + " " + words[index + 1]
                + " " + words[index + 2]
            if dangerousTrigrams.contains(phrase) { return true }
        }
        return false
    }

    /// Lowercase + collapse whitespace in one byte pass: lowercased()
    /// + split + joined was three whole-script allocations per call
    /// (bench/cont16-mac.js). Non-ASCII bytes pass through untouched;
    /// every pattern matched against it is ASCII.
    static func normalizedScript(_ script: String) -> String {
        var out: [UInt8] = []
        out.reserveCapacity(min(script.utf8.count, 65_536))
        var pendingSpace = false
        for byte in script.utf8 {
            if byte == 32 || byte == 9 || byte == 10 || byte == 13 {
                pendingSpace = !out.isEmpty
                continue
            }
            if pendingSpace { out.append(32); pendingSpace = false }
            out.append(byte >= 65 && byte <= 90 ? byte + 32 : byte)
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func hasWord(_ text: String, _ word: String) -> Bool {
        var search = text[...]
        while let range = search.range(of: word) {
            // Digits bind too: "send2"/"2send" is an identifier,
            // not the send command.
            let before = range.lowerBound == text.startIndex
                ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex
                ? nil : text[range.upperBound]
            let beforeOK = before == nil
                || (!before!.isLetter && !before!.isNumber)
            let afterOK = after == nil
                || (!after!.isLetter && !after!.isNumber)
            if beforeOK && afterOK { return true }
            search = text[range.upperBound...]
        }
        return false
    }

    /// Whole-name match: "Mailbox" is not Mail, "Gmail" is not either.
    static func isMessagingApp(_ frontApp: String) -> Bool {
        // Leading flood read as no app: type+enter in WhatsApp
        // slipped the confirm gate.
        let app = Instant.clean(Settings.trimmed(frontApp, cap: 80))
        return messagingApps.contains(app)
            || messagingApps.contains { app.hasPrefix($0 + " ") }
    }

    static func classify(_ call: ToolCall, frontApp: String = "") -> Tier {
        let label = Instant.clean(
            (call.args["label"] as? String) ?? "")
        switch call.name {
        case "apple_script":
            // "do  shell\tscript" / "rm\n-rf" dodged the substring
            // lists with doubled whitespace; collapse it first.
            let script = Self.normalizedScript(
                (call.args["script"] as? String) ?? "")
            if neverScript.contains(where: script.contains)
                || neverWords.contains(where: { Self.hasWord(script, $0) }) {
                return .never
            }
            // rm flag spellings the substring list cannot hold:
            // "rm -vrf", "rm --force --recursive", "/bin/rm -Rf".
            // Recursive+force never runs; recursive alone confirms.
            var recursive = false
            let tokens = script.split(separator: " ")
            for (index, rawToken) in tokens.enumerated() {
                // "'rm'" / "\"rm\"" / "\\rm" is still rm.
                var token = rawToken
                while let first = token.first,
                      "'\"\\".contains(first) { token = token.dropFirst() }
                while let last = token.last,
                      "'\"\\".contains(last) { token = token.dropLast() }
                guard token == "rm" || token.hasSuffix("/rm") else { continue }
                var force = false, deep = false
                for flag in tokens.dropFirst(index + 1) {
                    // "--" ends the flags: "rm -- -rf" deletes a
                    // file named -rf, it is not a recursive wipe.
                    guard flag.hasPrefix("-"), flag != "--" else { break }
                    // "--recursive=true" spelling dodged the exact
                    // match; "=false" is not the flag at all.
                    func longFlag(_ name: String) -> Bool {
                        flag == name || flag == name + "=true"
                            || flag == name + "=yes" || flag == name + "=1"
                    }
                    if longFlag("--recursive") { deep = true }
                    else if longFlag("--force") { force = true }
                    else if !flag.hasPrefix("--") {
                        if flag.contains("r") { deep = true }
                        if flag.contains("f") { force = true }
                    }
                }
                if deep && force { return .never }
                if deep { recursive = true }
            }
            if recursive
                || confirmScript.contains(where: script.contains)
                || confirmWords.contains(where: { Self.hasWord(script, $0) }) {
                return .confirm
            }
            return .reversible
        case "trash_file":
            return .confirm
        case "click_named", "browser_click":
            return isDangerous(label) ? .confirm : .reversible
        case "type":
            // Enter in a chat/mail box sends; Enter in a search box
            // just searches. Only the former needs the gate.
            let enters = Toolbox.flagValue(call.args["press_enter"])
            // A newline inside the typed text sends in a chat box
            // just like press_enter, gate or no flag.
            // Whole text: a newline past 8192 spaces still sends.
            // Byte scan, no copy; type text is tool-arg sized.
            let newline = (call.args["text"] as? String)?.utf8
                .contains { $0 == 10 || $0 == 13 } ?? false
            return (enters || newline) && Self.isMessagingApp(frontApp)
                ? .confirm : .reversible
        case "hotkey", "press_key":
            // One split on every separator spelling, not five
            // replacingOccurrences copies: "cmd shift enter",
            // "cmd_enter" and "command-enter" dodged the old
            // space-deleting match (no "+" left to split on).
            let rawKeys = (call.args["keys"] as? String)
                ?? (call.args["key"] as? String) ?? ""
            let parts = Set(Instant.clean(Settings.trimmed(rawKeys, cap: 120))
                .split(whereSeparator: { "+ _-\t".contains($0) })
                .map { part -> String in
                    switch part {
                    case "command", "meta", "super", "win", "\u{2318}":
                        return "cmd"
                    case "control": return "ctrl"
                    case "return", "numpadenter", "kpenter":
                        return "enter"
                    default: return String(part)
                    }
                })
            // "enter+cmd" and "cmd+shift+enter" send too.
            if parts.contains("enter"),
               parts.contains("cmd") || parts.contains("ctrl") {
                return .confirm
            }
            // Plain Enter in a chat/mail box sends, same as type+enter.
            return parts == ["enter"] && Self.isMessagingApp(frontApp)
                ? .confirm : .reversible
        default:
            return .reversible
        }
    }
}

// MARK: Tool result failure

/// One classifier for Gemini batches, the local loop and history:
/// the three copies drifted, and the local loop's narrower,
/// case-sensitive list let a failed step's successor run anyway.
enum ToolResult {
    private static let failurePrefixes = ["error:", "failed:", "failure:",
        "not found", "ambiguous", "no field", "partial:", "no fresh",
        "nothing matching", "no routine named", "cannot read", "overlay gone",
        "couldn't", "could not", "no such", "permission denied",
        "timed out", "timeout", "unavailable", "blocked:",
        // Returned (not thrown) failures the batch ran past:
        "clipboard has no", "nothing to undo", "nothing undoable",
        "cannot ", "unable to", "no app called",
        // Same failures without the colon: "Error opening…",
        // "Failed to click…", "Access denied" ran the batch on.
        "error ", "failed ", "failure ", "access denied",
        "not available", "not permitted", "operation not permitted",
        "no window", "no display", "unsupported", "invalid ",
        // Local brain unreachable ran the batch on as if it worked.
        "no local server"]

    static func failed(_ raw: String) -> Bool {
        // Head only: this runs on every tool result, and trimming +
        // lowercasing a whole 8000-char read_file result to check its
        // first word was the batch's quiet tax (bench/cont6-mac.js).
        var result = raw[...]
        while let first = result.first, first.isWhitespace { result = result.dropFirst() }
        // Exact only: "cancelled schedule …" is a success. Trailing
        // trim only matters for that short check; scanning a huge
        // trailing-whitespace tail per result was waste.
        if result.utf8.count <= 64 {
            var whole = result
            while let last = whole.last, last.isWhitespace { whole = whole.dropLast() }
            let lowered = whole.lowercased()
            if lowered == "cancelled" || lowered == "canceled" { return true }
        }
        let head = result.prefix(32)
        // "Mark 3 is stale or unknown…" is a failed click.
        let loweredHead = head.lowercased()
        if loweredHead.hasPrefix("mark "),
           loweredHead.contains("stale") { return true }
        // Already-lowercase heads (the norm) check the head itself.
        if !head.utf8.contains(where: { $0 >= 65 && $0 <= 90 }) {
            return failurePrefixes.contains(where: head.hasPrefix)
        }
        return failurePrefixes.contains(where: loweredHead.hasPrefix)
    }
}

// MARK: Observation chunking

/// Elements go out in chunks under a character budget: clickable
/// controls first (the model acts on those), static text last, the
/// omitted count stated so a missing label reads as "look again",
/// never as "does not exist". The click cache keeps every element.
enum Observation {
    static func chunk(_ lines: [String], budget: Int = 2600)
        -> (kept: [String], omitted: Int) {
        guard budget > 0 else { return ([], lines.count) }
        func rank(_ line: String) -> Int {
            // Marked lines start "[3] StaticText …": rank by the role.
            // Substring view, no copied/trimmed string per line.
            var rest = line[...]
            if rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                rest = rest[rest.index(after: close)...]
                while rest.first == " " { rest = rest.dropFirst() }
            }
            // First letter picks the only prefix worth checking.
            switch rest.first {
            case "S": return rest.hasPrefix("StaticText") ? 2 : 0
            case "I": return rest.hasPrefix("Image") ? 2 : 0
            case "T": return rest.hasPrefix("Text ") ? 2 : 0
            case "M": return rest.hasPrefix("MenuBarItem") ? 1 : 0
            default: return 0
            }
        }
        // Three ranks only: partition in order, no sort at all
        // (bench/cont7-mac.js). Stable, so in-rank order is kept.
        var buckets: [[String]] = [[], [], []]
        buckets[0].reserveCapacity(lines.count)
        for line in lines { buckets[rank(line)].append(line) }
        var kept: [String] = []
        var used = 0
        // Nested buckets, not buckets[0]+[1]+[2]: the concatenation
        // copied every line reference before the budget walk began.
        for bucket in buckets {
            for line in bucket {
                // utf8 count is stored; grapheme count walked the line.
                if used + line.utf8.count > budget {
                    // A huge first line was kept whole past the budget
                    // (one 50k AX title blew the observation).
                    if kept.isEmpty {
                        // Byte budget: prefix(budget) graphemes of
                        // emoji blew it several times over.
                        kept.append(String(decoding:
                            line.utf8.prefix(budget), as: UTF8.self))
                        used = budget
                    }
                    continue
                }
                kept.append(line)
                used += line.utf8.count + 1
            }
        }
        return (kept, lines.count - kept.count)
    }
}

// MARK: CDP compressed diffs

/// browser_read on the same page returns only what changed in the
/// clickable set (+added / -gone) instead of re-sending every label.
enum CDPDiff {
    static func labels(in readOutput: String) -> [String] {
        // Anchored to its own line: page text containing
        // "Clickable: " earlier forged the label set.
        let range = readOutput.range(of: "\nClickable: ")
            ?? (readOutput.hasPrefix("Clickable: ")
                ? readOutput.range(of: "Clickable: ") : nil)
        guard let range else { return [] }
        // Substring walk: components + trim + filter copied every
        // label twice on every browser_read.
        var out: [String] = []
        var rest = readOutput[range.upperBound...]
        // Labels end at the line end; following sections were
        // swallowed into the last label.
        if let nl = rest.firstIndex(of: "\n") { rest = rest[..<nl] }
        while true {
            let cut = rest.range(of: " | ")
            var piece = cut.map { rest[..<$0.lowerBound] } ?? rest
            while piece.first == " " || piece.first == "\t" { piece = piece.dropFirst() }
            while piece.last == " " || piece.last == "\t" || piece.last == "\n" {
                piece = piece.dropLast()
            }
            if !piece.isEmpty {
                out.append(String(piece.prefix(80)))
                if out.count >= 60 { return out }
            }
            guard let cut else { break }
            rest = rest[cut.upperBound...]
        }
        return out
    }

    static func url(in readOutput: String) -> String {
        // First line, last " | " field: splitting the whole read
        // (every line, every field) to read one URL was waste.
        let lineEnd = readOutput.firstIndex(of: "\n") ?? readOutput.endIndex
        let line = readOutput[..<lineEnd]
        guard let cut = line.range(of: " | ", options: .backwards)
        else { return String(line.prefix(2048)) }
        return String(line[cut.upperBound...].prefix(2048))
    }

    /// Nil when a diff would not save anything (new page, big churn):
    /// caller sends the full read.
    static func compress(old: [String], new: [String]) -> [String]? {
        guard !old.isEmpty, !new.isEmpty else { return nil }
        let oldSet = Set(old), newSet = Set(new)
        // Count first, build strings only for a diff worth sending:
        // most reads churn too much and the + / - strings were built
        // just to be thrown away.
        // Unique churn: duplicate labels counted per copy, so a page
        // with two new "Save" buttons read as twice the churn and
        // the diff (which dedupes) was refused for nothing.
        var churn = 0
        var counted: Set<String> = []
        for label in new where !oldSet.contains(label) {
            if counted.insert(label).inserted { churn += 1 }
        }
        counted.removeAll(keepingCapacity: true)
        for label in old where !newSet.contains(label) {
            if counted.insert(label).inserted { churn += 1 }
        }
        guard churn <= max(4, new.count / 2) else { return nil }
        var out: [String] = []
        out.reserveCapacity(churn)
        // Duplicate labels on a page used to repeat in the diff.
        var seen: Set<String> = []
        for label in new where !oldSet.contains(label) {
            if seen.insert(label).inserted { out.append("+ \(label)") }
        }
        seen.removeAll(keepingCapacity: true)
        for label in old where !newSet.contains(label) {
            if seen.insert(label).inserted { out.append("- \(label)") }
        }
        return out
    }
}

// MARK: Transition cache (app/window state)

/// Remembers where actions tend to land: "Chrome|Inbox" -> "Chrome|
/// Compose" seen twice predicts the next window, so its cached
/// controls survive the switch instead of being evicted and re-walked.
struct TransitionCache {
    private var counts: [String: [String: Int]] = [:]
    private var order: [String] = []
    static let cap = 64

    mutating func record(from rawFrom: String, to rawTo: String) {
        // Keys are app|window titles: a newline or a 10k title in
        // the cache forged rows and bloated every lookup.
        let from = Self.key(rawFrom), to = Self.key(rawTo)
        guard !from.isEmpty, !to.isEmpty, from != to else { return }
        if counts[from] == nil {
            order.append(from)
            if order.count > Self.cap {
                counts.removeValue(forKey: order.removeFirst())
            }
        }
        if var inner = counts[from], inner[to] == nil, inner.count >= 16 {
            // Keep the strongest destinations; inner map was unbounded.
            if let weakest = inner.min(by: {
                ($0.value, $1.key) < ($1.value, $0.key)
            }) {
                inner.removeValue(forKey: weakest.key)
                counts[from] = inner
            }
        }
        counts[from, default: [:]][to, default: 0] += 1
    }

    static func key(_ raw: String) -> String {
        Settings.trimmed(raw, cap: 160)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// Most-seen next state, only once it has happened at least twice:
    /// one coincidence is not a prediction worth keeping cache for.
    func predict(from rawFrom: String) -> String? {
        guard let seen = counts[Self.key(rawFrom)],
              // Ties break by name, not dictionary hash order.
              let best = seen.max(by: {
                  ($0.value, $1.key) < ($1.value, $0.key)
              }),
              best.value >= 2 else { return nil }
        return best.key
    }
}

// MARK: Programmatic before clicking (sdef / JXA / URL schemes)

/// Known-safe programmatic routes tried before pixel clicking:
/// System Settings panes by URL scheme (no sidebar hunting), and
/// scriptability checked from the app's own .sdef before AppleScript
/// is attempted, so a non-scriptable app fails fast with a hint
/// instead of an opaque AppleScript error. JXA rides the same tool:
/// a script starting "//jxa" runs via osascript -l JavaScript.
enum Programmatic {
    private static let settingsPanes: [String: String] = [
        "wifi": "com.apple.wifi-settings-extension",
        "wi-fi": "com.apple.wifi-settings-extension",
        "bluetooth": "com.apple.BluetoothSettings",
        "display": "com.apple.Displays-Settings.extension",
        "displays": "com.apple.Displays-Settings.extension",
        "sound": "com.apple.Sound-Settings.extension",
        "battery": "com.apple.Battery-Settings.extension",
        "privacy": "com.apple.settings.PrivacySecurity.extension",
        "accessibility": "com.apple.settings.PrivacySecurity.extension",
        "notifications": "com.apple.Notifications-Settings.extension",
        "general": "com.apple.systempreferences.GeneralSettings",
        "appearance": "com.apple.Appearance-Settings.extension",
        "wallpaper": "com.apple.Wallpaper-Settings.extension",
        "keyboard": "com.apple.Keyboard-Settings.extension",
        "trackpad": "com.apple.Trackpad-Settings.extension",
        "users": "com.apple.Users-Groups-Settings.extension",
        "software update": "com.apple.Software-Update-Settings.extension",
        "update": "com.apple.Software-Update-Settings.extension",
        "wi fi": "com.apple.wifi-settings-extension",
        "mic": "com.apple.settings.PrivacySecurity.extension",
        "microphone": "com.apple.settings.PrivacySecurity.extension",
        "camera": "com.apple.settings.PrivacySecurity.extension",
        "focus": "com.apple.Focus-Settings.extension",
        "do not disturb": "com.apple.Focus-Settings.extension",
        "dnd": "com.apple.Focus-Settings.extension",
        "screen time": "com.apple.Screen-Time-Settings.extension",
        "screentime": "com.apple.Screen-Time-Settings.extension",
        "vpn": "com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension",
        "network": "com.apple.Network-Settings.extension",
        "printers": "com.apple.Print-Scan-Settings.extension",
        "printer": "com.apple.Print-Scan-Settings.extension",
        "mouse": "com.apple.Mouse-Settings.extension",
        "accessibility settings": "com.apple.settings.PrivacySecurity.extension",
        "lock screen": "com.apple.Lock-Screen-Settings.extension",
        "screen saver": "com.apple.Wallpaper-Settings.extension",
        "screensaver": "com.apple.Wallpaper-Settings.extension",
        "apple id": "com.apple.systempreferences.AppleIDSettings",
        "icloud": "com.apple.systempreferences.AppleIDSettings",
        "date and time": "com.apple.Date-Time-Settings.extension",
        "language": "com.apple.Localization-Settings.extension",
        "sharing": "com.apple.Sharing-Settings.extension",
        "storage": "com.apple.settings.Storage",
        "airdrop": "com.apple.AirDrop-Handoff-Settings.extension",
        "handoff": "com.apple.AirDrop-Handoff-Settings.extension",
        "hotspot": "com.apple.wifi-settings-extension",
        "night shift": "com.apple.Displays-Settings.extension",
        "true tone": "com.apple.Displays-Settings.extension",
        "airplay": "com.apple.Displays-Settings.extension",
        "energy saver": "com.apple.Battery-Settings.extension",
        "low power mode": "com.apple.Battery-Settings.extension",
        "screen sharing": "com.apple.Sharing-Settings.extension",
        "file sharing": "com.apple.Sharing-Settings.extension",
        "remote login": "com.apple.Sharing-Settings.extension",
        "passwords": "com.apple.settings.PrivacySecurity.extension",
        "touch id": "com.apple.settings.PrivacySecurity.extension",
        "face id": "com.apple.settings.PrivacySecurity.extension",
        "location": "com.apple.settings.PrivacySecurity.extension",
        "location services": "com.apple.settings.PrivacySecurity.extension",
        "full disk access": "com.apple.settings.PrivacySecurity.extension",
        "automation": "com.apple.settings.PrivacySecurity.extension",
        "apple intelligence": "com.apple.systempreferences.GeneralSettings",
        "siri": "com.apple.systempreferences.GeneralSettings",
        "spotlight": "com.apple.systempreferences.GeneralSettings",
        "time machine": "com.apple.systempreferences.GeneralSettings",
        "login items": "com.apple.systempreferences.GeneralSettings",
        "startup disk": "com.apple.systempreferences.GeneralSettings",
        "extensions": "com.apple.systempreferences.GeneralSettings",
        "fonts": "com.apple.systempreferences.GeneralSettings",
        "internet accounts": "com.apple.systempreferences.GeneralSettings",
        "game center": "com.apple.systempreferences.GeneralSettings",
        "desktop and dock": "com.apple.Wallpaper-Settings.extension",
        "dock": "com.apple.Wallpaper-Settings.extension",
        "mission control": "com.apple.Wallpaper-Settings.extension",
        "gestures": "com.apple.Trackpad-Settings.extension",
        "scroll direction": "com.apple.Trackpad-Settings.extension",
        "natural scrolling": "com.apple.Trackpad-Settings.extension",
        "dictation": "com.apple.Keyboard-Settings.extension",
        "input sources": "com.apple.Keyboard-Settings.extension",
        "text replacements": "com.apple.Keyboard-Settings.extension",
    ]
    private static let routeSuffixes = [" settings", " setting",
                                        " preferences", " pane"]

    /// "wifi settings" / "bluetooth" -> settings pane URL, else nil.
    static func route(_ name: String) -> URL? {
        // "settings wifi" / "wifi-setting" / "screen-time" are
        // the same pane said the other way round.
        var key = Instant.clean(Settings.trimmed(name, cap: 120))
            .replacingOccurrences(of: "-", with: " ")
        for tail in [" please", " pls"] where key.hasSuffix(tail) {
            key = String(key.dropLast(tail.count))
        }
        if key == "system settings" || key == "settings" { key = "general" }
        for prefix in ["system settings ", "settings ", "preferences "]
        where key.hasPrefix(prefix) {
            key = String(key.dropFirst(prefix.count))
            break
        }
        // "wifi settings preferences": strip until none is left.
        var stripped = true
        while stripped {
            stripped = false
            for suffix in routeSuffixes where key.hasSuffix(suffix) {
                key = String(key.dropLast(suffix.count))
                stripped = true
            }
        }
        guard let pane = settingsPanes[key] else { return nil }
        return URL(string: "x-apple.systempreferences:\(pane)")
    }

    static func isJXA(_ script: String) -> Bool {
        // Head only: trimming + lowercasing a whole script to read
        // five characters (bench/cont16-mac.js).
        var rest = script[...]
        // BOM and "// jxa" are the same marker said with paste dust.
        while let first = rest.first,
              first.isWhitespace || first == "\u{FEFF}" {
            rest = rest.dropFirst()
        }
        let head = rest.prefix(6).lowercased()
        return head.hasPrefix("//jxa") || head.hasPrefix("// jxa")
    }

    /// An app is scriptable when its bundle carries an .sdef (the
    /// scripting definition AppleScript/JXA compile against).
    private static var scriptableCache: [String: Bool] = [:]

    static func isScriptable(appURL: URL) -> Bool {
        // Listing Contents/Resources (thousands of files in big apps)
        // ran per apple_script call; the answer cannot change while
        // the app sits there. ".SDEF" counts too.
        if let cached = scriptableCache[appURL.path] { return cached }
        let resources = appURL.appendingPathComponent("Contents/Resources")
        // Lazy enumerator, stop at the first .sdef: listing a big
        // app's Resources whole (thousands of names) to find one.
        var result = false
        if let walk = FileManager.default.enumerator(
            at: resources, includingPropertiesForKeys: nil,
            options: [.skipsSubdirectoryDescendants]) {
            for case let url as URL in walk
            where url.pathExtension.lowercased() == "sdef" {
                result = true
                break
            }
        }
        if scriptableCache.count >= 64,
           let oldest = scriptableCache.keys.first {
            scriptableCache.removeValue(forKey: oldest)
        }
        scriptableCache[appURL.path] = result
        return result
    }
}

// MARK: Six clocks (os_signpost)

/// speech -> partial -> action -> settle -> observe -> model, as
/// signpost intervals (Instruments / `log stream` subsystem
/// com.krishbuilds01.skyglide, category clocks). Zero cost when
/// nobody is recording; bench/finds-mac.js mirrors the budget.
enum Clocks {
    static let signposter = OSSignposter(
        subsystem: "com.krishbuilds01.skyglide", category: "clocks")

    static func begin(_ name: StaticString) -> OSSignpostIntervalState {
        signposter.beginInterval(name)
    }
    static func end(_ name: StaticString, _ state: OSSignpostIntervalState) {
        signposter.endInterval(name, state)
    }
    static func event(_ name: StaticString) {
        signposter.emitEvent(name)
    }
}
