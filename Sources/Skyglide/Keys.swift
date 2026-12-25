import CoreGraphics

/// Key names the model may use, mapped to virtual key codes.
enum Keys {
    static let modifiers: [String: (code: CGKeyCode, flag: CGEventFlags)] = [
        "cmd": (55, .maskCommand), "shift": (56, .maskShift), "option": (58, .maskAlternate), "ctrl": (59, .maskControl),
        "fn": (63, .maskSecondaryFn),
    ]

    static let codes: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25,
        "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
        "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50, " ": 49,
        "enter": 36, "tab": 48, "backspace": 51, "escape": 53, "forwarddelete": 117, "home": 115, "end": 119,
        "pageup": 116, "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126, "capslock": 57, "clear": 71,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109,
        "f11": 103, "f12": 111, "f13": 105, "f14": 107, "f15": 113, "f16": 106,
        "f17": 64, "f18": 79, "f19": 80, "f20": 90,
        // Numpad (Linux/Windows numpad0-9 parity) + Help = Insert.
        "numpad0": 82, "numpad1": 83, "numpad2": 84, "numpad3": 85,
        "numpad4": 86, "numpad5": 87, "numpad6": 88, "numpad7": 89,
        "numpad8": 91, "numpad9": 92, "numpaddecimal": 65,
        "numpadenter": 76, "numpadplus": 69, "numpadminus": 78,
        "numpadmultiply": 67, "numpaddivide": 75, "numpadequal": 81,
        "insert": 114,
    ]

    /// Other names for the same keys. Every key has one name from here on, so that "command"
    /// lets go of a held "cmd".
    private static let aliases: [String: String] = [
        "command": "cmd", "meta": "cmd", "super": "cmd", "opt": "option", "alt": "option", "control": "ctrl",
        "return": "enter", "delete": "backspace", "esc": "escape", "space": " ", "spacebar": " ",
        "arrowleft": "left", "arrowright": "right", "arrowdown": "down", "arrowup": "up",
        "leftarrow": "left", "rightarrow": "right", "downarrow": "down", "uparrow": "up",
        "minus": "-", "equal": "=", "equals": "=", "comma": ",", "period": ".", "slash": "/",
        "semicolon": ";", "apostrophe": "'", "grave": "`", "backslash": "\\",
        "bracketleft": "[", "bracketright": "]", "win": "cmd",
        "del": "forwarddelete", "pgup": "pageup", "pgdn": "pagedown",
        "printscreen": "f13", "print_screen": "f13", "numlock": "clear",
        "num_lock": "clear", "clear": "clear",
        "kp0": "numpad0", "kp1": "numpad1", "kp2": "numpad2", "kp3": "numpad3",
        "kp4": "numpad4", "kp5": "numpad5", "kp6": "numpad6", "kp7": "numpad7",
        "kp8": "numpad8", "kp9": "numpad9", "ins": "insert",
        "kpadd": "numpadplus", "kpplus": "numpadplus",
        "numpadadd": "numpadplus", "kpsubtract": "numpadminus",
        "kpminus": "numpadminus", "numpadsubtract": "numpadminus",
        "kpmultiply": "numpadmultiply", "kpdivide": "numpaddivide",
        "kpdecimal": "numpaddecimal", "kpenter": "numpadenter",
        "kpequal": "numpadequal", "backtick": "`",
        // Sided modifiers (Linux/Windows left_ctrl parity): Mac flags
        // do not distinguish sides here, the plain modifier is meant.
        "leftalt": "option", "rightalt": "option",
        "leftctrl": "ctrl", "rightctrl": "ctrl",
        "leftshift": "shift", "rightshift": "shift",
        "leftsuper": "cmd", "rightsuper": "cmd",
        "leftcmd": "cmd", "rightcmd": "cmd",
        // "left_option" / "left_command" / "altgr" spellings (JS parity):
        // names arrive with underscores stripped.
        "altgr": "option", "leftoption": "option", "rightoption": "option",
        "leftcommand": "cmd", "rightcommand": "cmd",
        "leftwin": "cmd", "rightwin": "cmd",
        "leftmeta": "cmd", "rightmeta": "cmd",
        "leftcontrol": "ctrl", "rightcontrol": "ctrl",
        "numpadperiod": "numpaddecimal", "kpperiod": "numpaddecimal",
        // "prtsc" / "caps" / "lshift" / "shiftleft" spellings (JS parity).
        "prtsc": "f13", "caps": "capslock",
        "shiftleft": "shift", "shiftright": "shift",
        "ctrlleft": "ctrl", "ctrlright": "ctrl",
        "altleft": "option", "altright": "option",
        "superleft": "cmd", "superright": "cmd",
        "lshift": "shift", "rshift": "shift", "lctrl": "ctrl",
        "rctrl": "ctrl", "lalt": "option", "ralt": "option",
        "lsuper": "cmd", "rsuper": "cmd", "lwin": "cmd", "rwin": "cmd",
        // The globe key is fn; Electron's CommandOrControl is cmd here.
        "globe": "fn", "function": "fn", "mod": "cmd",
        "commandorcontrol": "cmd", "cmdorctrl": "cmd",
        "controlorcommand": "cmd", "ctrlorcmd": "cmd",
    ]

    /// What a real keyboard sends along with arrows, F-keys and the like. Apps don't care, but
    /// macOS ignores its own shortcuts without it: Ctrl+arrow between Spaces, F11, Ctrl+Up.
    static func hardwareFlags(for code: CGKeyCode) -> CGEventFlags {
        switch code {
        case 123, 124, 125, 126: return [.maskSecondaryFn, .maskNumericPad]
        case 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90, 115, 116, 117, 119, 121, 114, 71: return .maskSecondaryFn
        // Numpad keys carry the numeric-pad flag on real hardware;
        // apps that tell numpad Enter from Return need it.
        case 65, 67, 69, 75, 76, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92: return .maskNumericPad
        default: return []
        }
    }

    private static let shifted: [Character: String] = [
        "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0",
        "_": "-", "+": "=", "{": "[", "}": "]", "|": "\\", ":": ";", "\"": "'", "<": ",", ">": ".", "?": "/", "~": "`",
    ]

    /// The physical key behind a character on a US keyboard, if there is one.
    static func stroke(for character: Character) -> (code: CGKeyCode, shift: Bool)? {
        if let base = shifted[character] { return codes[base].map { ($0, true) } }
        guard character.isASCII, let code = codes[character.lowercased()] else { return nil }
        return (code, character.isUppercase)
    }

    struct Combo: Equatable {
        var modifiers: [String] = []
        var key: String?
    }

    // Symbol names people say ("cmd+underscore"): names arrive with
    // spaces/underscores stripped, so keys here have neither. Built
    // once, not a 34-entry dictionary literal per parse.
    private static let symbolNames = ["underscore": "_", "tilde": "~", "pipe": "|",
            "colon": ":", "quote": "\"", "doublequote": "\"",
            "singlequote": "'", "less": "<", "greater": ">",
            "question": "?", "exclaim": "!", "exclamation": "!",
            "at": "@", "hash": "#", "pound": "#", "dollar": "$",
            "percent": "%", "caret": "^", "ampersand": "&",
            "asterisk": "*", "star": "*", "leftparen": "(",
            "openparen": "(", "rightparen": ")", "closeparen": ")",
            "leftbrace": "{", "rightbrace": "}",
            "leftbracket": "[", "rightbracket": "]",
            "dot": ".", "fullstop": ".", "hyphen": "-", "dash": "-",
            "greaterthan": ">", "lessthan": "<", "questionmark": "?",
            "exclamationmark": "!", "atsign": "@", "hashsign": "#",
            "dollarsign": "$", "percentsign": "%", "openbracket": "[",
            "closebracket": "]", "squarebracketleft": "[",
            "squarebracketright": "]", "curlybraceleft": "{",
            "curlybraceright": "}"]

    private static let symbolKeys: [Character: String] = [
        "\u{2318}": "cmd", "\u{2325}": "option",
        "\u{2303}": "ctrl", "\u{21E7}": "shift",
        "\u{21A9}": "enter", "\u{232B}": "backspace",
        "\u{2326}": "forwarddelete", "\u{238B}": "escape",
        "\u{21E5}": "tab", "\u{2191}": "up",
        "\u{2193}": "down", "\u{2190}": "left",
        "\u{2192}": "right", "\u{2423}": "space",
        "\u{23CE}": "enter", "\u{2327}": "clear",
        "\u{21EA}": "capslock", "\u{2324}": "enter",
        "\u{2196}": "home", "\u{2198}": "end",
        "\u{21DE}": "pageup", "\u{21DF}": "pagedown",
    ]

    /// Parses "cmd+shift+t", "enter" or "cmd++".
    static func parse(_ rawText: String) throws -> Combo {
        // A pasted book lowercased/split whole to throw Unknown key.
        // Trim, then cap: leading spaces pushed the combo past 200.
        // A lone space is the space key, not an empty combo.
        let trimmedText = Settings.trimmed(rawText, cap: 200)
        let head = rawText.prefix(100_001)
        var text = trimmedText.isEmpty && head.contains(" ")
            && head.allSatisfy({ $0.isWhitespace }) ? " " : trimmedText
        // Symbol combos the model copies from shortcut lists:
        // "\u{2318}\u{21E7}T", "\u{2318}+t", "\u{2318}" alone
        // (key_down) all threw Unknown key.
        if text.contains(where: { Self.symbolKeys[$0] != nil }) {
            var expanded = ""
            for character in text {
                if let name = Self.symbolKeys[character] {
                    if !expanded.isEmpty, !expanded.hasSuffix("+") {
                        expanded += "+"
                    }
                    expanded += name
                    if modifiers[name] != nil { expanded += "+" }
                } else if !(character == "+"
                                && expanded.hasSuffix("+")) {
                    expanded.append(character)
                }
            }
            while expanded.hasSuffix("+") { expanded.removeLast() }
            text = expanded
        }
        // One pass: split, strip, symbol-name and shifted-symbol
        // expansion used to build three intermediate arrays.
        // A lone capital is shift+letter ("A" typed "a" before);
        // in a combo cmd+A means cmd+a, so only the bare key shifts.
        let bare = text.trimmingCharacters(in: .whitespaces)
        // "cmd+" / "+t" is a typo, not a modifier-only press or a
        // bare t: both used to run as something else entirely.
        if bare != "+", bare != "++",
           bare.hasPrefix("+")
               || (bare.hasSuffix("+") && !bare.hasSuffix("++")) {
            throw ActionError("Unknown key \"\(bare)\"")
        }
        if bare.count == 1, let stroke = stroke(for: Character(bare)),
           stroke.shift, codes[bare.lowercased()] != nil {
            return Combo(modifiers: ["shift"], key: bare.lowercased())
        }
        var names: [String] = []
        // "cmd shift t" said with spaces is the same combo; a
        // joined name that is itself a key ("page down") wins.
        let lowered = text.lowercased()
        // Separators people/model actually send: space, underscore
        // and hyphen ("cmd page down", "cmd_page_down",
        // "cmd-page-down", "cmd-shift-t"). A joined name that is
        // itself a key ("page down", "left-arrow") wins; otherwise
        // a modifier prefix plus the rest joined as one key name
        // ("cmd left arrow" = cmd+left, was Unknown key).
        // A lone "-" is the minus key, not a separator: only
        // hyphens inside a word split it.
        var pieces: [String]
        // The common "cmd+shift+t" path skips the word scan the
        // old code paid on every parse (bench/cont23-mac.js).
        if lowered.contains("+") {
            pieces = lowered.split(separator: "+",
                                   omittingEmptySubsequences: true)
                .map(String.init)
        } else {
            var words: [String] = []
            for token in lowered.split(whereSeparator: {
                $0.isWhitespace || $0 == "_"
            }) {
                let word = String(token)
                if word.count > 1, !word.hasPrefix("-"),
                   !word.hasSuffix("-"), !word.contains("--") {
                    words += word.split(separator: "-").map(String.init)
                } else {
                    words.append(word)
                }
            }
            // "cmd plus t" said out loud: plus between words is
            // the separator; a trailing plus is the plus key
            // itself ("cmd plus" = cmd+shift+=, kept).
            if words.count >= 3 {
                words = words.enumerated().compactMap { index, word in
                    word == "plus" && index < words.count - 1
                        ? nil : word
                }
            }
            let joined = words.joined()
            if words.count <= 1 {
                pieces = [lowered]
            } else if codes[joined] != nil || aliases[joined] != nil
                || symbolNames[joined] != nil {
                pieces = [joined]
            } else if let split = (1..<words.count).first(where: { k in
                words[..<k].allSatisfy {
                    modifiers[aliases[$0] ?? $0] != nil
                } && {
                    let rest = words[k...].joined()
                    return codes[rest] != nil || aliases[rest] != nil
                        || symbolNames[rest] != nil || rest == "plus"
                }()
            }) {
                pieces = Array(words[..<split])
                    + [words[split...].joined()]
            } else if words.dropLast().allSatisfy({
                modifiers[aliases[$0] ?? $0] != nil
            }) {
                pieces = words
            } else {
                pieces = [lowered]
            }
        }
        for raw in pieces {
            // One strip pass (was three replacingOccurrences copies
            // per name, bench/cont17-mac.js); newlines strip too, so
            // "page\ndown" parses like "page down".
            var name = raw.count == 1 ? String(raw)
                : String(raw.filter { $0 != " " && $0 != "\t" && $0 != "_"
                    && $0 != "\n" && $0 != "\r" })
            if name.isEmpty { continue }
            name = symbolNames[name] ?? name
            // Shifted symbols are shift+base ("cmd+!" = cmd+shift+1):
            // they used to throw Unknown key while "+" expanded.
            if name == "plus" {
                names.append("shift"); names.append("=")
            } else if name.count == 1,
                      let base = shifted[Character(name)] {
                names.append("shift"); names.append(base)
            } else {
                names.append(aliases[name] ?? name)
            }
        }
        // "+" itself is shift+= on a US layout.
        if text == "+" || text.hasSuffix("++") {
            names.append("shift"); names.append("=")
        }
        var combo = Combo()
        for name in names {
            if modifiers[name] != nil {
                if !combo.modifiers.contains(name) { combo.modifiers.append(name) }
            } else if codes[name] != nil, combo.key == nil {
                combo.key = name
            } else {
                throw ActionError(combo.key == nil ? "Unknown key \"\(name)\"" : "Only one non-modifier key is allowed in \"\(text)\"")
            }
        }
        guard combo.key != nil || !combo.modifiers.isEmpty else { throw ActionError("No key given") }
        return combo
    }
}
