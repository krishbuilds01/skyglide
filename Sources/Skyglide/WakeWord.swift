import AVFoundation
import Speech
import os

/// Waits for "Hey Skyglide" while the call is disconnected. Runs entirely on this Mac: it uses
/// Apple's on-device recognition and has no online fallback.
@MainActor
final class WakeListener {
    /// What the user calls the assistant. Picked by testing: the recognizer gets it right in
    /// Indian, British and American voices, and everyday Hindi or English doesn't trigger it.
    nonisolated static let name = "Skyglide"

    /// Called with the audio from the wake phrase on, so that a request made in the same
    /// breath isn't lost.
    var onWake: (([Data]) -> Void)?
    private var gate = MicGate()
    /// Whether anything was said after the name. Keeps up for as long as `hear` is called.
    private(set) var heardMore = false
    private var isAwake = false

    private let recognizer: SFSpeechRecognizer? = {
        let locales = Locale.current.region?.identifier == "IN" ? ["en-IN", "en-US"] : ["en-US", "en-IN"]
        return locales.lazy.compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }.first { $0.supportsOnDeviceRecognition }
    }()
    private var attempt: Attempt?
    /// Already at the end of their sound, but the recognizer still owes an answer. On a busy
    /// Mac it can take longer than the pause that ended them.
    private var finishing: [Attempt] = []
    private var lastFailure = -Double.infinity
    private let log = Logger(subsystem: "com.krishbuilds01.skyglide", category: "wake word")

    // MARK: Permission

    static var isDenied: Bool { [.denied, .restricted].contains(SFSpeechRecognizer.authorizationStatus()) }
    var isUsable: Bool { recognizer != nil && SFSpeechRecognizer.authorizationStatus() == .authorized }

    static func askPermission(then done: @escaping @MainActor () -> Void) {
        SFSpeechRecognizer.requestAuthorization { _ in DispatchQueue.main.async { done() } }
    }

    // MARK: Listening

    func hear(_ chunk: Data, isSound: Bool) {
        switch gate.pass(chunk, isSound: isSound) {
        case .send(let chunks):
            let current = attempt ?? begin()
            for chunk in chunks { current?.add(chunk, isSound: isSound) }
            // Long stretches of talk or television: start over now and then, with a
            // second of overlap in case the name falls on the seam.
            if let current, current.seconds > 15 {
                finishAttempt()
                let next = begin()
                for chunk in current.audio.suffix(10) { next?.add(chunk, isSound: true) }
            }
        case .endStream:
            finishAttempt()
        case .keepAlive, .nothing:
            break
        }
    }

    private func finishAttempt() {
        guard let attempt else { return }
        attempt.finish()
        finishing.append(attempt)
        self.attempt = nil
        // A recognizer that never answers must not pile up attempts
        // (and their audio) for the whole disconnected stretch.
        while finishing.count > 2 { finishing.removeFirst().cancel() }
    }

    func reset() {
        (finishing + [attempt].compactMap { $0 }).forEach { $0.cancel() }
        (attempt, finishing) = (nil, [])
        gate = MicGate()
        (isAwake, heardMore) = (false, false)
    }

    private func begin() -> Attempt? {
        guard let recognizer, isUsable, ProcessInfo.processInfo.systemUptime - lastFailure > 1 else { return nil }
        let new = Attempt()
        new.task = recognizer.recognitionTask(with: new.request) { [weak self, weak new] result, error in
            // Every guess counts, not only the likeliest.
            let texts = result?.transcriptions.map(\.formattedString) ?? []
            MainActor.assumeIsolated {
                guard let self, let new, !new.isOver else { return }
                if let error { self.failed(new, error as NSError) } else if result?.isFinal == true { self.finishing.removeAll { $0 === new } }
                guard let rest = texts.lazy.compactMap(Self.wordsAfterCall).first else { return }
                self.heardMore = !rest.isEmpty
                guard !self.isAwake else { return }
                self.isAwake = true
                self.onWake?(new.audioFromWakePhrase)
            }
        }
        attempt = new
        return new
    }

    private func failed(_ dead: Attempt, _ error: NSError) {
        finishing.removeAll { $0 === dead }
        // 1110: there was sound, but no speech in it.
        if error.code != 1110 { log.error("\(error.domain, privacy: .public) \(error.code)") }
        // A finishing attempt failing the same way also backs off:
        // only stamping the live one let a broken recognizer retry
        // at full speed through the finishing queue.
        if error.code != 1110 {
            lastFailure = ProcessInfo.processInfo.systemUptime
        }
        guard attempt === dead else { return }
        // It would go on swallowing sound. The next sound starts over.
        attempt = nil
    }

    // "Play" is what the recognizer makes of "hey" in some American voices.
    private nonisolated static let greetings: Set<String> = ["hey", "hi", "hello", "ok", "okay", "he", "hay", "oh", "are", "arre", "arey", "play", "oye", "suno", "suniye", "please", "heyy", "hii", "yo",
        "namaste", "um", "uh", "erm", "hmm", "well", "right", "alright", "anyway", "so", "now", "then", "look", "okayy", "hallo", "eh", "aey", "bhai",
        "heya", "hiya", "acha", "accha", "namaskar", "helloo",
        "heyyy", "hiii",
        "salaam", "adaab", "ram",
        "sun", "sunn", "bro", "dost", "bhaiya", "zara",
        "dekho", "sunna",
        // "yaar skyglide" / "chalo skyglide" is a call too.
        "yaar", "chalo", "dekh", "oi", "oy",
        // "good morning skyglide" / "shubh prabhat skyglide".
        "good", "morning", "evening", "afternoon", "shubh",
        // "sir/boss/dada skyglide" is a call too.
        "sir", "madam", "boss", "dada", "didi",
        // "excuse me/listen/buddy skyglide" is a call too.
        "excuse", "listen", "buddy", "chacha", "dear",
        "friend", "mama", "uncle",
        // "guruji/teacher/yaaron/doston/bhaiyon skyglide".
        "guruji", "teacher", "yaaron", "doston", "bhaiyon",
        // "papa/mummy/behen/chotu/raja skyglide" is a call.
        "papa", "mummy", "behen", "chotu", "raja",
        // "papaji/mummyji/bhabhi/beta skyglide" is a call.
        "papaji", "mummyji", "bhabhi", "beta",
        // "chachaji/dadi/bua/beti skyglide" is a call.
        "chachaji", "mamaji", "dadaji", "nanaji",
        "dadi", "nani", "bua", "mausi", "tauji", "beti",
        // "chachi/taiji/phuphi/jijaji skyglide" is a call.
        "chachi", "mami", "taiji", "phuphi", "phupha",
        "jijaji", "devar", "nanad",
        // "jeth/saas/bhanja skyglide" is a call too.
        "jeth", "jethani", "saas", "sasur", "sala", "saali", "samdhi", "samdhan", "bhanja", "bhanji", "bhatija", "bhatiji", "pota", "poti",
        // "nana/kaka/tau/munna skyglide" is a call too.
        "nana", "kaka", "kaki", "tau", "tai", "mausa", "fufa", "mausaji", "phuphaji", "chachiji", "mamiji", "munna", "munni", "babu",
        // "behna/captain/ustad skyglide" is a call too.
        "behna", "captain", "ustad", "baba", "mataji", "pitaji", "naniji", "chhote", "bade", "behnji", "bhaiji", "didiji", "maaji", "pardada", "pardadi", "parnana", "parnani",
        // "amma/anna/akka/paaji skyglide" is a call too.
        "amma", "appa", "anna", "akka", "thangai", "thambi", "machan", "machi", "annan", "chechi", "chettan", "bhava", "bhauji", "vahini", "paaji", "veere", "veerji", "gurudev", "swamiji", "maharaj", "panditji", "bhaisaab", "dostji", "mitra", "sakhi", "ladle", "gudiya", "sonu", "monu", "chintu",
        // "aai/bhua/veer/praji skyglide" is a call too.
        "aai", "ajji", "ajja", "ajoba", "aaji", "bhua", "massi", "masad",
        "fufad", "taya", "tayi", "veer", "bhenji", "praji", "puttar", "jethu",
        "jethima", "pishi", "dadu", "thamma", "boudi", "mavshi", "atya", "baa",
        "bapa", "foi", "masa", "masi", "ben", "thangi", "doddamma", "chikkamma",
        "atte", "mava", "pinni", "babai", "periyamma", "athai", "paati", "thatha",
        "ammaji", "sardarji",
        // "jija/bahu/guru skyglide" is a call too.
        "jija", "sali", "bahu", "guru", "shishya", "mosaji", "mosiji", "kaku", "kakima", "dewrani", "nanand", "nawasa", "nawasi", "parpota", "babuji", "buaji", "fufaji", "mausiji", "dadiji", "bhaiyya", "bhau", "kakaji", "kakiji",
        // "parpoti/saasuma skyglide" is a call too.
        "parpoti", "parnati", "saasuma", "sasurji", "salaji", "bahurani", "bahuji", "devrani", "nand", "bhabhiji", "sakha", "bandhu", "thangachi", "annachi", "appachi", "ammayi", "aniyan", "aniyathi", "maman", "maami", "periyappa", "chithappa", "chithi", "pishemoshai", "mesho", "mashima", "thakurda", "thakurma", "bhainji", "bebe", "bapu", "tayaji", "derani", "nandoi", "jethji", "devarji",
        // "nanaaji/saheli skyglide" is a call too.
        "nanaaji", "daadaji", "daadiji", "saala", "damad", "saheli", "padosi", "padosan", "shagird", "chela", "swami", "sant", "abba", "achan", "valyamma", "valyachan", "cheriyamma", "ilayachan", "kochachan", "ammavan", "ammavi", "appoppan", "ammomma", "muthassan", "muthassi", "didima", "dadabhai", "bon", "thakur", "thakurani", "masu", "pisi",
        // "khala/baaji skyglide" is a call too.
        "khala", "khalu", "mamu", "phuppo", "taaya", "taayi", "aapa", "baaji", "bhaijaan", "abbu", "ammi", "didun", "mejda", "sejda", "borda", "mejdi", "chordi", "jamai", "shoshur", "shashuri", "chinnamma", "anni", "nanna", "pedananna", "mavayya", "attayya", "vadina", "bava", "ammachi", "appachan", "muthachan", "foiba", "dodappa", "chikkappa", "annayya", "akkayya",
        // "khalaaji/chaacha skyglide" is a call too.
        "khalaaji", "chaacha", "chaachi", "taau", "dadaa", "naana", "naani", "maasi", "fufaa", "pardadaa", "ustaad", "ladka", "ladki", "bachcha", "maama", "kaaka", "kaaki", "taayaa", "mamajaan", "khalajaan", "phuphajaan", "dadajaan", "nanajaan", "bhaiyaji", "behenji", "betaji", "betiji", "aapaji", "baajiji", "ammijaan", "abbujaan", "yaarji",
        // "parnaana/nanadji skyglide" is a call too.
        "parnaana", "parnaani", "parchaacha", "nanadji", "saasji", "khaluji", "mausaa", "phuphaa", "jeeja", "saaliji", "bhateeja",
        "bhateeji", "nawaasa", "rishtedaar", "mehmaan", "sahebji", "madamji", "sirji", "aacharya", "maulvi", "paadri",
        // "buaaji/taaiji skyglide" is a call too.
        "buaaji", "phuphiji", "taaiji", "taayaji", "khalaji", "naati", "naatin", "ustaadji", "maulana", "imam", "granthi", "pujari", "babaji", "saalaji", "fufiji", "maulviji", "paadriji", "aacharyaji", "buaa", "taai", "parnaati",
        // "taaijii/jeeju skyglide" is a call too.
        "taaijii", "khaliji", "mousiji", "naaniji", "bhatijaa", "bhatijii", "potaa", "potii", "jeeju", "jiju", "bahnoi", "bahenoi", "bahan", "daadii", "naanaa", "naanii", "chaachaa", "chaachii", "maamaa", "maamii", "khaalaa", "khaaluu", "phuphii", "taayii",
        // "chaachiji/maamiji skyglide" is a call too.
        "chaachiji", "maamiji", "naanaji", "taaujii", "buaajii", "khalaajii", "mausijii", "phuphijii", "jeejajii", "bahanji", "bahenji", "bhaiyaa", "didii", "jiji", "jijii", "saalaa", "saalii", "bhabhii", "mausii", "daadijii", "taayajii", "khaalujii", "maamaajii", "chaachaajii",
        // "chaachijii/maamijii skyglide" is a call too.
        "chaachijii", "maamijii", "naanajii", "taaujiii",
        "buaajiii", "khalaajiii", "mausijiii", "phuphijiii",
        "jeejajiii", "bahanjii", "bahenjii", "bhaiyajii",
        "didijii", "jijajii", "saalajii", "saalijii",
        "bhabhijii", "daadijiii", "taayajiii", "khaalujiii",
        "maamaajiii", "chaachaajiii",
        // "chaachijiii/maamijiii skyglide" is a call too.
        "chaachijiii", "maamijiii", "naanajiii", "taaujiiii",
        "buaajiiii", "khalaajiiii", "mausijiiii", "phuphijiiii",
        "jeejajiiii", "bahanjiii", "bahenjiii", "bhaiyajiii",
        "didijiii", "jijajiii", "saalajiii", "saalijiii",
        "bhabhijiii", "daadijiiii", "taayajiiii", "khaalujiii",
        "maamaajiii", "chaachaajiii",
        // "chaachijiiii/maamijiiii skyglide" is a call too.
        "chaachijiiii", "maamijiiii", "naanajiiii", "taaujiiiii",
        "buaajiiiii", "khalaajiiiii", "mausijiiiii", "phuphijiiiii",
        "jeejajiiiii", "bahanjiiii", "bahenjiiii", "bhaiyajiiii",
        "didijiiii", "jijajiiii", "saalajiiii", "saalijiiii",
        "bhabhijiiii", "daadijiiiii", "taayajiiiii", "khaalujiiii", "maamaajiiii", "chaachaajiiii",
        // "thanks/great/wow/sup skyglide" is a call too.
        "thanks", "thank", "great", "perfect", "awesome",
        "wow", "sup",
        // "hola/bonjour/howdy/vanakkam skyglide" is a call.
        "hola", "bonjour", "ciao", "aloha", "shalom",
        "howdy", "ahoy", "greetings", "vanakkam",
        // "bravo/shabash/wah/ready skyglide" is a call.
        "bravo", "shabash", "wah", "badhiya", "ready",
        // "yes/sure/bilkul/haan skyglide" is a call too.
        "yes", "yeah", "yep", "yup", "sure",
        "absolutely", "definitely", "certainly",
        "anyways", "btw", "theek", "thik", "bilkul",
        "zaroor", "haan", "han", "pakka", "chalega",
        // "gladly/honestly/exactly/mast skyglide" is a call.
        "gladly", "happily", "anytime", "honestly",
        "frankly", "seriously", "literally", "obviously",
        "clearly", "naturally", "surely", "exactly",
        "precisely", "correct", "mast", "shandaar",
        "kamaal", "sahi",
        // "shukriya/sorry/maaf skyglide" is a call too.
        "shukriya", "dhanyavaad", "dhanyawad",
        "meherbani", "sorry", "pardon", "maaf",
        // "cool/nice/amazing skyglide" is a call too.
        "cool", "nice", "amazing", "brilliant",
        "fantastic", "excellent", "wonderful",
        "lovely", "superb",
        // "simply/sirf skyglide" is a call too.
        "simply", "merely", "sirf", "keval",
        // "guzaarish/arz skyglide" is a call too.
        "guzaarish", "arz",
        // "immediately/fatafat/jaldi skyglide" is a call.
        "immediately", "fatafat", "jhatpat", "jaldi",
        // "carefully/slowly/gently skyglide" is a call.
        "carefully", "slowly", "gently", "quietly",
        "calmly", "patiently",
        // "here/yahi/idhar skyglide" is a call too.
        "here", "yahi", "yahin", "idhar",
        // "filhaal/meanwhile skyglide" is a call too.
        "filhaal", "filhal", "meanwhile", "meantime"]
    /// Spelled another way, it has to come right after a greeting.
    private nonisolated static let soundsLike: Set<String> = ["skyglide", "skyglides", "skyglyde", "skylide", "skylight", "skyglid",
        "skyglided", "skyglied", "skyglider", "skyglidee",
        "skyglydes", "skygliding", "skylights",
        "skyglade", "skiglide", "skylgide", "skyglidde",
        "skyglite", "skylite", "skyglyd",
        "skiglyd", "skyglayd", "skyglaide",
        "skyglight", "skiglaide",
        "skyglaid", "skiglaid", "skyglaied",
        "skyglyder", "skygliders",
        "skiglade", "skiglyder", "skyglyding",
        "skygliide", "skigliide", "skyglede",
        "skyglyid", "skyglideee", "skyglydeee",
        "skygliid", "skyglidd", "skyglyide",
        "skyglydd", "skygliddee", "skyglydee",
        "skyglyidde", "skyglayde",
        "skyglydde", "skyglaydee", "skiglydde",
        "skygliidee", "skyglyiddee",
        "skyglyidee", "skyglidddee", "skyglaidee",
        "skygliidd", "skyglaydd", "skiglidee", "skyglaidd",
        "skyglad", "skyglaiid", "skyglayid", "skyglaydde",
        "skygladde", "skyglaiide", "skyglaade",
        "skygladd", "skyglaiidde", "skygladdee",
        "skygladdi", "skyglaiidi", "skyglaadi", "skygladi",
        "skygladdii", "skyglaadii", "skygladii",
        "skygladdiii", "skyglaadiii", "skygladiii",
        "skygladdiiii", "skyglaadiiii", "skygladiiii",
        "skygladdiiiii", "skyglaadiiiii", "skygladiiiii",
        "skygladdiiiiii", "skyglaadiiiiii", "skygladiiiiii",
        "skygladdiiiiiii", "skyglaadiiiiiii", "skygladiiiiiii",
        "skygladdiiiiiiii", "skyglaadiiiiiiii", "skygladiiiiiiii",
        "skygladdiiiiiiiii", "skyglaadiiiiiiiii", "skygladiiiiiiiii"]
    // Built once, not a Set literal per partial per alternative.
    private nonisolated static let fillers: Set<String> = ["there", "so", "then", "now",
        "you", "um", "uh", "please", "ji",
        // "suno na skyglide" / "hey yaar skyglide".
        "na", "toh", "yaar", "dost", "bro", "bhai", "zara", "bhaiya",
        // "acha suno skyglide": the listen word is filler here.
        "suno", "sun", "dekh", "sunna",
        "morning", "evening", "afternoon",
        "prabhat", "sandhya",
        // "good night/day", "shubh ratri", "bhai sahab".
        "night", "day", "ratri", "sahab",
        // "excuse me skyglide" / "hey buddy skyglide".
        "me", "buddy", "friend"]

    /// Letter runs of 3+ squeezed for matching only: vowels
    /// and l/s/f/z keep 2, other consonants keep 1, so any
    /// elongation of a listed greeting/name form matches.
    private nonisolated static func squeezed(_ word: String) -> String {
        let bytes = [UInt8](word.utf8)
        var out: [UInt8] = []
        var index = 0
        while index < bytes.count {
            var end = index
            while end < bytes.count, bytes[end] == bytes[index] {
                end += 1
            }
            let run = end - index
            let keep = [97, 101, 105, 111, 117, 108, 115, 102, 122]
                .contains(bytes[index]) ? 2 : 1
            let kept = run < 3 ? run : keep
            out.append(contentsOf: bytes[index..<(index + kept)])
            index = end
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// What follows "Hey Skyglide" anywhere, or the name at the start of a sentence. Nil without it.
    nonisolated static func wordsAfterCall(in textIn: String) -> [String]? {
        // A runaway partial was tokenized whole on every update,
        // and count walked it first. Head+tail cap: the name at
        // the end of a long stretch of talk was past the old
        // head-only cap and never heard (bench/cont18-mac.js).
        let text: String
        if textIn.utf8.count > 4000 {
            // A seam token, not a space: head ending "hey" joined
            // to a tail starting "skyglide" 2000 bytes later forged
            // a greeting+name that was never said together.
            text = String(decoding: textIn.utf8.prefix(2000), as: UTF8.self)
                + " zzzseam "
                + String(decoding: textIn.utf8.suffix(2000), as: UTF8.self)
        } else { text = textIn }
        // Sets built once: this runs per transcription alternative,
        // per partial, while the wake word listens.
        // Join sky+glide as tokens: "sky-glide" and "sky  glide"
        // slipped past the exact "sky glide" replacement.
        // ASCII fast path (recognizer output, per partial): one
        // utf8 pass lowercasing into tokens, no whole-string
        // lowercased() + split + map copies (bench/cont10-mac.js).
        // Non-ASCII letters fall back to the exact old path.
        let raw: [String]
        // Sentence starts: "…done. Skyglide, open chrome" calls
        // the name at a sentence start, greeting or not.
        var sentenceStarts: Set<Int> = [0]
        if text.utf8.allSatisfy({ $0 < 128 }) {
            var tokens: [String] = []
            var token: [UInt8] = []
            var nextIsStart = false
            func flush() {
                guard !token.isEmpty else { return }
                if nextIsStart { sentenceStarts.insert(tokens.count) }
                nextIsStart = false
                tokens.append(String(decoding: token, as: UTF8.self))
                token.removeAll(keepingCapacity: true)
            }
            for byte in text.utf8 {
                switch byte {
                case 65...90: token.append(byte + 32)
                case 97...122, 48...57: token.append(byte)
                default:
                    flush()
                    if byte == 46 || byte == 33 || byte == 63
                        || byte == 10 {
                        nextIsStart = true
                    }
                }
            }
            flush()
            raw = tokens
        } else {
            // Same sentence-start tracking as the ASCII path: one
            // non-ASCII word anywhere ("café done. Skyglide, open…")
            // used to lose every sentence start in the partial.
            var tokens: [String] = []
            var token = ""
            var nextIsStart = false
            func flush() {
                guard !token.isEmpty else { return }
                if nextIsStart { sentenceStarts.insert(tokens.count) }
                nextIsStart = false
                tokens.append(token)
                token = ""
            }
            for character in text.lowercased() {
                if character.isLetter || character.isNumber {
                    token.append(character)
                } else {
                    flush()
                    if character == "." || character == "!"
                        || character == "?" || character == "\n"
                        || character == "।" {
                        nextIsStart = true
                    }
                }
            }
            flush()
            raw = tokens
        }
        var words: [String] = []
        // Matching uses squeezed tokens ("chaachijiiiii",
        // "skygladdiiiiiiiiii", "heyyy" -> the listed forms);
        // returned words stay exactly as heard.
        var match: [String] = []
        var wordStarts: Set<Int> = []
        words.reserveCapacity(raw.count)
        var index = 0
        while index < raw.count {
            if sentenceStarts.contains(index) {
                wordStarts.insert(words.count)
            }
            // "sky glides" / "sky glyde" are the name split in two.
            // "sky light" is what some voices make of the name.
            // "skye glide" / "skai glide" are the same split.
            if ["sky", "skye", "skai", "skyg", "skygl", "skygli",
                "skyglid"].contains(squeezed(raw[index])),
               index + 1 < raw.count,
               soundsLike.contains(squeezed(raw[index + 1])) {
                // "hey sky skyglide" / "hey skygl skyglide":
                // cut-off first try, then the whole name.
                words.append("skyglide"); match.append("skyglide")
                index += 2
            } else if ["sky", "skye", "skai"]
                .contains(squeezed(raw[index])),
               index + 2 < raw.count,
               ["gli", "glid", "gly", "gla"]
                .contains(squeezed(raw[index + 1])),
               ["glide", "glides", "glyde", "light", "guide",
                "glade", "glaide"].contains(squeezed(raw[index + 2])) {
                // "hey sky gli glide": cut-off second half too.
                words.append("skyglide"); match.append("skyglide")
                index += 3
            } else if ["sky", "skye", "skai"].contains(squeezed(raw[index])),
               index + 2 < raw.count,
               ["um", "uh", "erm", "hmm", "please", "yaar", "ji",
                "toh", "na"].contains(squeezed(raw[index + 1])),
               ["glide", "glides", "glyde", "light", "guide",
                "glade", "glaide", "gladdii", "glaadii", "gladii"]
                .contains(squeezed(raw[index + 2])) {
                // "hey sky um glide": filler inside the split name.
                words.append("skyglide"); match.append("skyglide")
                index += 3
            } else if ["sky", "skye", "skai"]
                .contains(squeezed(raw[index])),
               index + 2 < raw.count,
               ["sky", "skye", "skai"].contains(squeezed(raw[index + 1])),
               ["glide", "glides", "glyde", "light", "guide", "glade",
                "glaide", "gladdii", "glaadii", "gladii"]
                .contains(squeezed(raw[index + 2])) {
                // "hey sky sky glide": stuttered first half.
                words.append("skyglide"); match.append("skyglide")
                index += 3
            } else if ["sky", "skye", "skai"].contains(squeezed(raw[index])),
               index + 1 < raw.count,
               ["glide", "glides", "glyde", "glydes", "light", "guide", "glided",
                "glider", "glyder", "lights", "glidee", "glydee",
                "glidd", "glyd", "glayd", "glaid", "lite",
                "glite", "glyte", "glight",
                "glade", "glades", "glaide", "gliding",
                "glyder", "glyders", "gliders",
                "glyding", "glid", "glede", "gliide",
                "glyid", "glyide", "gliid",
                "glydd", "glidde", "glydee", "glyidde",
                "glayde", "glydde", "glaydee", "gliidee",
                "glyidee", "glidddee", "glaidee",
                "gliidd", "glaydd", "glaidd",
                "glad", "glaiid", "glayid", "glaydde",
                "gladde", "glaiide", "glaade",
                "gladd", "glaiidde", "gladdee",
                "gladdi", "glaadi", "gladi",
                "gladdii", "glaadii", "gladii",
                "gladdiii", "glaadiii", "gladiii",
                "gladdiiii", "glaadiiii", "gladiiii",
                "gladdiiiii", "glaadiiiii", "gladiiiii",
                "gladdiiiiii", "glaadiiiiii", "gladiiiiii",
                "gladdiiiiiii", "glaadiiiiiii", "gladiiiiiii",
                "gladdiiiiiiii", "glaadiiiiiiii", "gladiiiiiiii",
                "gladdiiiiiiiii", "glaadiiiiiiiii", "gladiiiiiiiii"]
                .contains(squeezed(raw[index + 1])) {
                words.append("skyglide"); match.append("skyglide")
                index += 2
            } else {
                words.append(raw[index])
                match.append(squeezed(raw[index])); index += 1
            }
        }
        // Up to two filler words may sit between greeting and
        // name ("hey there you skyglide", "ok so then skyglide",
        // "hey um skyglide"); a real word there ("hey there
        // friend skyglide") is still not a call.
        let fillers = Self.fillers
        guard let call = words.indices.first(where: {
            // A variant at a sentence start ("Skylide, open…")
            // is the call; mid-sentence it still needs a greeting.
            soundsLike.contains(match[$0])
                && (wordStarts.contains($0)
                    || ($0 > 0 && greetings.contains(match[$0 - 1]))
                    || ($0 > 1 && fillers.contains(match[$0 - 1])
                        && greetings.contains(match[$0 - 2]))
                    || ($0 > 2 && fillers.contains(match[$0 - 1])
                        && fillers.contains(match[$0 - 2])
                        && greetings.contains(match[$0 - 3]))
                    // "hey um um um skyglide": three fillers.
                    || ($0 > 3 && fillers.contains(match[$0 - 1])
                        && fillers.contains(match[$0 - 2])
                        && fillers.contains(match[$0 - 3])
                        && greetings.contains(match[$0 - 4])))
        }) else { return nil }
        // Calling twice is still only calling: skip greetings, the name
        // again and a possessive "s" right after the call, but keep
        // later words — "say please" lost its please, and a digit-only
        // request ("hey skyglide 5") read as a bare call.
        var start = call + 1
        while start < words.count,
              soundsLike.contains(match[start]) || greetings.contains(match[start])
                || words[start] == "s"
                // "hey sky glide glide open…": repeated second half.
                || ["glide", "glides", "glyde", "glade", "glaide"]
                    .contains(match[start])
                // "hey skyglide sky/skygl/gli open…": trailing
                // cut-off echo of the name itself.
                || ["sky", "skye", "skai", "skyg", "skygl",
                    "skygli", "skyglid", "gli", "glid"]
                    .contains(match[start]) {
            start += 1
        }
        return start < words.count ? Array(words[start...]) : []
    }

    /// One stretch of sound being recognized.
    private final class Attempt {
        let request = SFSpeechAudioBufferRecognitionRequest()
        var task: SFSpeechRecognitionTask?
        private(set) var audio: [Data] = []
        private(set) var seconds = 0.0
        private(set) var isOver = false
        private var lastSound = 0.0
        private var carry: UInt8?
        private static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!

        init() {
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            request.taskHint = .search
            request.contextualStrings = ["Hey \(WakeListener.name)", WakeListener.name]
        }

        func add(_ chunk: Data, isSound: Bool) {
            // PCM16 split across chunks: an odd byte held back, or
            // every later sample in the attempt is misaligned noise.
            var chunk = chunk
            if let carry { chunk = Data([carry]) + chunk; self.carry = nil }
            if chunk.count % 2 == 1 {
                carry = chunk.last
                chunk = chunk.dropLast()
            }
            guard !chunk.isEmpty else { return }
            audio.append(chunk)
            seconds += Double(chunk.count) / 32000
            if isSound { lastSound = seconds }
            let frames = AVAudioFrameCount(chunk.count / 2)
            guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: frames) else { return }
            buffer.frameLength = frames
            chunk.withUnsafeBytes { raw in
                guard let base = raw.bindMemory(to: Int16.self).baseAddress
                else { return }
                buffer.int16ChannelData![0].update(from: base,
                                                   count: Int(frames))
            }
            request.append(buffer)
        }

        /// Whatever was said well before the name stays on this Mac.
        var audioFromWakePhrase: [Data] {
            var position = 0.0
            // 4 s back from the last sound (recognizer lag ate the
            // start of same-breath requests at 3), never over 8 s.
            let from = max(lastSound - 4, seconds - 8)
            return audio.filter { chunk in
                position += Double(chunk.count) / 32000
                return position > from
            }
        }

        func finish() { request.endAudio() }

        func cancel() {
            isOver = true
            task?.cancel()
        }
    }
}
