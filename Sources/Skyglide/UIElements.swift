import AppKit
import ApplicationServices

/// Something on screen with its exact center, on the model's 0-999 scale.
struct ScreenElement: Sendable, Equatable, Hashable {
    let role: String
    let label: String
    let x: Int
    let y: Int
    /// Size on the same 0-999 scale (0 when unknown, e.g. OCR): the snap
    /// radius and pre-move confidence scale with how big the target is.
    let width: Int
    let height: Int
    /// Disabled controls are named for the model but never cached,
    /// marked or snapped to: clicking one only earns a miss.
    let enabled: Bool

    init(role: String, label: String, x: Int, y: Int, width: Int = 0, height: Int = 0,
         enabled: Bool = true) {
        self.role = role; self.label = label; self.x = x; self.y = y
        self.width = width; self.height = height; self.enabled = enabled
    }

    /// Compact, because up to a hundred of these go out after every action.
    var line: String {
        // A quote or newline in a label (OCR, icon grounding) forged
        // extra element lines for the model. AX labels are already
        // flattened; this is the one gate every source passes.
        // Tab/bidi/control forge lines too, not just quote/newline.
        func forger(_ character: Character) -> Bool {
            // Every scalar, not just the first: a bidi mark riding
            // a letter as a combining scalar slipped the first-only
            // check. Zero-width marks forge spacing the same way.
            character == "\"" || character.unicodeScalars.contains {
                $0.value < 0x20 || $0.value == 0x7F
                    || (0x200B...0x200F).contains($0.value)
                    || (0x2028...0x202E).contains($0.value)
                    || (0x2066...0x2069).contains($0.value)
                    || $0.value == 0xFEFF
            }
        }
        // Cap first: a 10k label from some source was scanned and
        // mapped whole, then sent whole, in a list meant to be
        // compact (bench/cont27-mac.js).
        let capped = String(label.prefix(120))
        let safe = capped.contains(where: forger)
            ? String(capped.map {
                $0 == "\"" ? Character("'") : forger($0) ? Character(" ") : $0
              })
            : capped
        return "\(role) \"\(safe)\"\(enabled ? "" : " (disabled)") @\(x),\(y)"
    }
}

/// An element plus its live AX handle, for click verification by
/// value/focus change instead of screenshot where the app allows it.
struct ElementRef: @unchecked Sendable {
    let element: ScreenElement
    let ax: AXUIElement?
    /// Hashed value/selected/focus state at read time (never the raw
    /// value: field contents can be private).
    let signature: String
}

/// Reads the front app's controls through Accessibility, with exact positions. The model
/// can tell what a screenshot in a tool result shows, but not where things are in it.
enum UIElements {
    private static let maxElements = 48
    // 1.5 s of AX walking after every action on a huge tree was the
    // single biggest local wait; partial lists still beat none, and a
    // sparse result earns the picture anyway.
    private static let timeBudget: TimeInterval = 0.7
    private static let floatingRoles: Set<String> = ["AXMenu", "AXSheet", "AXPopover"]
    private static let textRoles: Set<String> = ["AXStaticText", "AXImage"]
    private static let interesting: Set<String> = [
        "AXButton", "AXLink", "AXTextField", "AXTextArea", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
        "AXComboBox", "AXMenuItem", "AXMenuBarItem", "AXTab", "AXSlider", "AXDisclosureTriangle", "AXSearchField",
        "AXRow", "AXCell", "AXImage", "AXStaticText",
    ]
    private static let attributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute,
        kAXValueAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute, kAXSelectedAttribute, kAXFocusedAttribute,
        kAXEnabledAttribute,
    ] as [String]
    /// Focus/signature polls need no children, position or size: copying
    /// a window's whole child list to read its title was the poll cost.
    private static let lightAttributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
        kAXPlaceholderValueAttribute, kAXValueAttribute, kAXSelectedAttribute, kAXFocusedAttribute,
    ] as [String]

    /// How long an app may take to answer one question. Set on the system-wide element it counts
    /// for all of them; set on an app it would leave its controls at the default of 6 seconds.
    private static let limitWaiting: Void = { _ = AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.08) }()

    /// Electron/Chromium apps keep their tree empty until asked:
    /// AXManualAccessibility builds it, AXEnhancedUserInterface is the
    /// Chromium variant; non-Electron apps refuse both, silently.
    /// Attributes themselves are read batched, one
    /// AXUIElementCopyMultipleAttributeValues round trip per element
    /// (Node below), never one question per attribute.
    /// Re-asking an app to build its tree on every read/focus was
    /// three AX round trips before any walking started. Once per app
    /// per 30 s is enough; a relaunched app gets a new pid anyway.
    private static var enabledAt: [pid_t: Double] = [:]
    private static let enabledLock = NSLock()

    static func enableTree(_ app: AXUIElement, pid: pid_t) {
        enabledLock.lock()
        // Monotonic: a Date reset kept every tree "fresh" forever.
        let now = ProcessInfo.processInfo.systemUptime
        let fresh = enabledAt[pid].map { now - $0 >= 0 && now - $0 < 30 } ?? false
        if !fresh {
            if enabledAt.count > 64 { enabledAt.removeAll() }
            enabledAt[pid] = now
        }
        enabledLock.unlock()
        guard !fresh else { return }
        AXUIElementSetMessagingTimeout(app, 0.08)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }

    private static func application(_ pid: pid_t) -> AXUIElement {
        limitWaiting
        return AXUIElementCreateApplication(pid)
    }

    /// Only what can be seen and clicked: anything scrolled out of view is left out, along with
    /// everything in it. Blocking; call off the main thread.
    static func read(pid: pid_t, in bounds: CGRect) -> [ScreenElement] {
        readDetailed(pid: pid, in: bounds).map(\.element)
    }

    static func readDetailed(pid: pid_t, in bounds: CGRect) -> [ElementRef] {
        let app = application(pid)
        enableTree(app, pid: pid)
        let focused: AXUIElement? = attribute(kAXFocusedWindowAttribute, of: app)

        // Monotonic: a wall-clock setback stretched the 0.7 s walk
        // budget by the size of the setback.
        let deadline = ProcessInfo.processInfo.systemUptime + timeBudget
        // Each with the part of the screen it can show up in.
        var queue = [(element: app, area: bounds)]
        var next = 0
        var found: [ElementRef] = []
        var centresByLabel: [String: [(x: Int, y: Int)]] = [:]
        var menuBarItems = 0
        // Clock check every 8 nodes, not per node — but each node
        // can block 80 ms on AX, so every 32 overshot the budget
        // by up to 2.5 s on a hung app.
        while next < queue.count, found.count < maxElements {
            if next % 8 == 0,
               ProcessInfo.processInfo.systemUptime >= deadline { break }
            var (element, area) = queue[next]
            next += 1
            let node = Node(element)
            if node.role == "AXWindow", let focused, !CFEqual(element, focused) { continue }
            // These float over whatever they belong to.
            if Self.floatingRoles.contains(node.role) { area = bounds }
            // Web pages have empty boxes whose contents lie outside them, so those prove nothing.
            if let frame = node.frame, frame.width > 2, frame.height > 2 {
                let visible = frame.intersection(area)
                guard visible.width > 2, visible.height > 2 else { continue }
                // Text-heavy screens filled all 48 slots with static
                // text before BFS reached the buttons: past 40, only
                // controls earn a slot (children still walk).
                let textOnly = Self.textRoles.contains(node.role)
                // Menu titles (File/Edit/View…) ate slots the window's
                // own controls needed; ten is plenty to name the menus.
                let menuFull = node.role == "AXMenuBarItem" && menuBarItems >= 10
                if interesting.contains(node.role), let label = node.label, !menuFull,
                   !(textOnly && found.count >= 40) {
                    let center = Screen.toNormalized(CGPoint(x: visible.midX, y: visible.midY), in: bounds)
                    // A button's own caption is usually listed again as text inside it.
                    // Same-label centres only: scanning all 48 found
                    // per element was O(n^2) label compares per read.
                    if !(centresByLabel[label] ?? []).contains(where: {
                        abs($0.x - center.x) < 12 && abs($0.y - center.y) < 12 }) {
                        centresByLabel[label, default: []].append(center)
                        let size = Screen.toNormalized(CGPoint(x: bounds.minX + visible.width,
                                                               y: bounds.minY + visible.height), in: bounds)
                        let screenElement = ScreenElement(role: String(node.role.dropFirst(2)), label: label,
                                                          x: center.x, y: center.y,
                                                          width: size.x, height: size.y,
                                                          enabled: node.enabled)
                        if node.role == "AXMenuBarItem" { menuBarItems += 1 }
                        found.append(ElementRef(element: screenElement, ax: element,
                                                signature: node.signature))
                    }
                }
                if node.role == "AXScrollArea" { area = visible }
            }
            // A closed menu still lists its items; only open ones are on screen.
            if node.role == "AXMenuBarItem", !node.selected { continue }
            // A cyclic/huge AX tree queued children without bound;
            // the deadline only checked every 32 nodes.
            if queue.count < 4000 {
                // One node with 100k children blew past the cap in
                // a single append.
                let room = 4000 - queue.count
                queue += visibleChildren(of: element, node).prefix(room)
                    .map { ($0, area) }
            }
        }
        return found
    }

    /// Asking a list of thousands for every row would use up all the time before the first one on
    /// screen. Short ones aren't worth the extra question.
    private static func visibleChildren(of element: AXUIElement, _ node: Node) -> [AXUIElement] {
        guard node.children.count > 50 else { return node.children }
        let name = (node.role == "AXTable" || node.role == "AXOutline") ? kAXVisibleRowsAttribute : kAXVisibleChildrenAttribute
        guard let visible: [AXUIElement] = attribute(name, of: element), !visible.isEmpty else { return node.children }
        let header: AXUIElement? = attribute(kAXHeaderAttribute, of: element)
        return [header].compactMap { $0 } + visible
    }

    private static func attribute<T>(_ name: String, of element: AXUIElement) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    /// What is in front and where the keyboard goes: facts the model can check itself against.
    struct Focus: @unchecked Sendable {
        var window: String?
        var field: String?
        /// Whether the focused field contains the given text; nil when it can't be read.
        var containsText: Bool?
        /// window|element signature, same format as focusSignature:
        /// observe derives it here instead of re-asking AX for it.
        var signature = ""
        /// The focused field itself.
        fileprivate(set) var element: AXUIElement?
    }

    /// Blocking; call off the main thread.
    static func focus(pid: pid_t, lookingFor text: String? = nil) -> Focus {
        let app = application(pid)
        enableTree(app, pid: pid)
        var focus = Focus()
        var elementSignature = ""
        if let window: AXUIElement = attribute(kAXFocusedWindowAttribute, of: app) { focus.window = Node(light: window).label }
        if let element: AXUIElement = attribute(kAXFocusedUIElementAttribute, of: app) {
            let node = Node(light: element)
            elementSignature = node.signature
            focus.element = element
            let roleName = node.role.hasPrefix("AX") ? String(node.role.dropFirst(2)) : node.role
            focus.field = [roleName.isEmpty ? nil : roleName, node.label].compactMap { $0 }.joined(separator: ": ")
            if let text { focus.containsText = node.contains(text) }
        }
        focus.signature = "\(focus.window ?? "")|\(elementSignature)"
        return focus
    }

    /// Whether a field still contains the given text; nil when it is gone or can't be read. Blocking.
    static func field(_ element: AXUIElement, contains text: String) -> Bool? { Node(light: element).contains(text) }

    /// Pure signature builder (tests, and Node above).
    static func stateSignature(role: String, label: String, value: String?,
                               selected: Bool, focused: Bool) -> String {
        Node.signature(role: role, label: label, value: value,
                       selected: selected, focused: focused)
    }

    /// Current signature of one element. Blocking.
    static func signature(of element: AXUIElement) -> String { Node(light: element).signature }

    /// What has focus and in which window, as one comparable string.
    /// Two AX questions, no tree walk. Blocking; call off the main thread.
    static func focusSignature(pid: pid_t) -> String {
        let app = application(pid)
        let window: AXUIElement? = attribute(kAXFocusedWindowAttribute, of: app)
        let element: AXUIElement? = attribute(kAXFocusedUIElementAttribute, of: app)
        return "\(window.map { Node(light: $0).label ?? "" } ?? "")|\(element.map { Node(light: $0).signature } ?? "")"
    }

    /// open_app on a minimized app activated it and reported success
    /// with no window on screen. Restore one when every window is
    /// minimized; a visible window means activation already worked.
    static func unminimizeIfNeeded(pid: pid_t) {
        let windows: [AXUIElement] = attribute(kAXWindowsAttribute, of: application(pid)) ?? []
        var minimized: [AXUIElement] = []
        for window in windows.prefix(64) {
            if attribute(kAXMinimizedAttribute, of: window) == true {
                minimized.append(window)
            } else { return } // one visible window is enough
        }
        if let first = minimized.first {
            AXUIElementSetAttributeValue(first, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementSetAttributeValue(first, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
    }

    static func minimizeWindows(pid: pid_t) {
        // Cap the AX round trips on a window-spamming app.
        let windows: [AXUIElement] = attribute(kAXWindowsAttribute, of: application(pid)) ?? []
        for window in windows.prefix(64) {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        }
    }

    private struct Node {
        var role = ""
        var label: String?
        var frame: CGRect?
        var children: [AXUIElement] = []
        var selected = false
        var focused = false
        var enabled = true
        var isSecure = false
        var value: String?

        /// Change detector for click verification: role, label, hashed
        /// value, selected/focused. A checkbox toggling, a field taking
        /// focus or a button renaming itself all move this; a blinking
        /// caret does not.
        var signature: String {
            Self.signature(role: role, label: label ?? "", value: isSecure ? nil : value,
                           selected: selected, focused: focused)
        }

        static func signature(role: String, label: String, value: String?,
                              selected: Bool, focused: Bool) -> String {
            // A text area's whole document hashed on every poll was
            // unbounded work; prefix + length still moves on any edit
            // that matters (bench/cont4-mac.js: 48x on 200k chars).
            let text = value ?? ""
            var hash: UInt64 = 1469598103934665603
            for byte in text.utf8.prefix(4096) {
                hash ^= UInt64(byte); hash &*= 1099511628211
            }
            // utf8.count, not count: grapheme-counting a whole document
            // to hash its length undid the prefix cap above.
            hash ^= UInt64(text.utf8.count); hash &*= 1099511628211
            return "\(role)|\(label.prefix(200))|\(hash)|\(selected)|\(focused)"
        }

        func contains(_ text: String) -> Bool? {
            guard !isSecure, let value else { return nil }
            return Self.contains(value: value, text: text)
        }

        static func contains(value: String, text: String) -> Bool {
            // Whitespace-only text verified true against any field
            // holding a space: the verbatim search found the space
            // before the plain() empty check below ever ran.
            guard text.contains(where: { !$0.isWhitespace })
            else { return false }
            // Typed text sits at the start or cursor (end); head
            // and tail substrings share storage, so capping the
            // verbatim scan too costs no copy. The uncapped scan
            // walked a whole document on every verify miss.
            let huge = value.utf8.count > 65536
            let head = huge ? value.prefix(32768) : value[...]
            let tail = huge ? value.suffix(32768) : value[...]
            // Verbatim first (the usual case): stripping whitespace
            // and lowercasing a whole document to find typed text
            // was the verify cost on text areas (bench/cont8-mac.js).
            // Autocorrect turns typed cafe into café in the field;
            // case-only matching called that a failed type.
            let needle = String(text.prefix(4096))
            let options: String.CompareOptions = [.caseInsensitive,
                                                  .diacriticInsensitive]
            if head.range(of: needle, options: options) != nil
                || (huge && tail.range(of: needle,
                                       options: options) != nil) {
                return true
            }
            func plain(_ s: String) -> String {
                s.filter { !$0.isWhitespace }
                    .folding(options: [.diacriticInsensitive,
                                       .caseInsensitive], locale: nil)
            }
            let wanted = plain(needle)
            guard !wanted.isEmpty else { return false }
            // plain() copied a whole document to verify one typed
            // line. Head+tail only (bench/cont17-mac.js: 2.6x).
            let capped = huge ? String(head) + String(tail) : value
            return plain(capped).contains(wanted)
        }

        init(_ element: AXUIElement) {
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, AXCopyMultipleAttributeOptions(), &raw) == .success,
                  let values = raw as? [AnyObject], values.count == attributes.count else { return }
            role = values[0] as? String ?? ""
            selected = values[9] as? Bool ?? false
            focused = values.count > 10 ? (values[10] as? Bool ?? false) : false
            enabled = values.count > 11 ? (values[11] as? Bool ?? true) : true
            isSecure = (values[1] as? String) == "AXSecureTextField"
            // Checkboxes/sliders report NSNumber values; the signature
            // hashes it, so a toggle still registers as a change.
            value = values[5] as? String ?? (values[5] as? NSNumber)?.stringValue
            // Cap before filter/map: one node with 100k children
            // built a 100k array to queue at most 4000 of them.
            children = (values[8] as? [AnyObject] ?? []).prefix(4000)
                .filter { CFGetTypeID($0) == AXUIElementGetTypeID() }
                .map { $0 as! AXUIElement }

            label = Self.makeLabel(role: role, isSecure: isSecure, value: value,
                                   texts: [values[2], values[3], values[4]]
                                       .compactMap { $0 as? String })

            var origin = CGPoint.zero, size = CGSize.zero
            if CFGetTypeID(values[6]) == AXValueGetTypeID(), CFGetTypeID(values[7]) == AXValueGetTypeID(),
               AXValueGetValue(values[6] as! AXValue, .cgPoint, &origin), AXValueGetValue(values[7] as! AXValue, .cgSize, &size) {
                frame = CGRect(origin: origin, size: size)
            }
        }

        static func makeLabel(role: String, isSecure: Bool, value: String?,
                              texts raw: [String]) -> String? {
            // Field contents can be private; only plain on-screen
            // text is read back, and it wins over title/description.
            var texts = raw
            if role == "AXStaticText", let value {
                texts.insert(value, at: 0)
            }
            for text in texts {
                if let label = flatten(text) { return label }
            }
            if role.hasPrefix("AXText") || role == "AXComboBox" {
                return isSecure ? "password field" : "unlabeled field"
            }
            return nil
        }

        /// One lazy pass, stop at 80: cap-then-trim copied a title
        /// whole to keep 80 chars, and a title that was 1000 spaces
        /// then "Save" read as no label at all (bench/cont27-mac.js).
        /// Newlines flatten: they forge extra element lines.
        private static func flatten(_ text: String) -> String? {
            var out = ""
            var space = true
            var scanned = 0
            for character in text {
                scanned += 1
                // A whitespace flood is not a label; stop scanning
                // it, but never mid-label.
                if scanned > 100_000, out.isEmpty { break }
                if character.isWhitespace {
                    if !space { out.append(" "); space = true }
                } else {
                    out.append(character); space = false
                    if out.count >= 80 { break }
                }
            }
            while out.hasSuffix(" ") { out.removeLast() }
            return out.isEmpty ? nil : out
        }

        /// Label/value/state only, for focus and signature polls.
        init(light element: AXUIElement) {
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, lightAttributes as CFArray, AXCopyMultipleAttributeOptions(), &raw) == .success,
                  let values = raw as? [AnyObject], values.count == lightAttributes.count else { return }
            role = values[0] as? String ?? ""
            selected = values[6] as? Bool ?? false
            focused = values[7] as? Bool ?? false
            isSecure = (values[1] as? String) == "AXSecureTextField"
            value = values[5] as? String ?? (values[5] as? NSNumber)?.stringValue
            label = Self.makeLabel(role: role, isSecure: isSecure, value: value,
                                   texts: [values[2], values[3], values[4]]
                                       .compactMap { $0 as? String })
        }
    }

    /// Pure label/contains builders, split out for tests.
    static func makeLabel(role: String, value: String?,
                          texts: [String]) -> String? {
        Node.makeLabel(role: role, isSecure: false, value: value,
                       texts: texts)
    }

    static func fieldContains(value: String, text: String) -> Bool {
        Node.contains(value: value, text: text)
    }
}
