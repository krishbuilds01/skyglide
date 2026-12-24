import Foundation

/// Exact web control through Chrome DevTools Protocol: read and click page elements by
/// structure, not pixels. Uses a dedicated Chrome profile so the debug port always opens.
enum Browser {
    private static let port = 9222

    private static func targets() async -> [[String: Any]]? {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/json/list")!)
        request.timeoutInterval = 2
        guard let (data, response) = try? await URLSession.shared
                .data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              // Something else squatting on 9222 could answer with a
              // megabyte of JSON; a target list is a few KB.
              data.count <= 262_144 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    }

    /// The socket must be our own Chrome's debug port: a squatter on
    /// 9222 handing back ws://elsewhere would receive every eval.
    static func isLocalCDP(_ url: URL) -> Bool {
        url.scheme == "ws" && url.port == port
            && ["127.0.0.1", "localhost", "::1"].contains(url.host ?? "")
            && url.user == nil && url.password == nil
    }

    private static func launch() {
        let profile = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".skyglide-chrome").path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", "Google Chrome", "--args",
                       "--remote-debugging-port=\(port)", "--user-data-dir=\(profile)",
                       "--no-first-run", "--no-default-browser-check"]
        try? p.run()
    }


    /// One persistent CDP socket, reused across evals. A fresh WebSocket per
    /// eval meant a handshake per browser tool call — and open() polls every
    /// 50 ms, so a page load paid a handshake per poll. The actor serialises
    /// evals (busy flag) so ids and replies can never interleave; a stale
    /// socket (Chrome restarted, tab closed) is dropped and retried once.
    private actor Connection {
        private var task: URLSessionWebSocketTask?
        private var nextId = 0
        private var busy = false
        private var sent = false
        // /json/list was fetched on every eval; cache the page socket 4s.
        // Inside the actor: a static cache mutated from here raced.
        private var cachedWS: (url: String, at: Date)?

        private func socketURL() async throws -> URL {
            if let cached = cachedWS, cached.at.isFresh(within: 4),
               let url = URL(string: cached.url),
               Browser.isLocalCDP(url) {
                return url
            }
            // 200 attempts x 2 s target timeouts could stall a
            // browser tool for minutes; 12 s total is the budget.
            let deadline = Date().addingTimeInterval(12)
            for attempt in 0..<200 {
                if Date() > deadline { break }
                if let page = await Browser.targets()?.first(where: {
                    ($0["type"] as? String) == "page" &&
                    !(($0["url"] as? String) ?? "").hasPrefix("devtools:") &&
                    !(($0["url"] as? String) ?? "").hasPrefix("chrome")
                }),
                   let ws = page["webSocketDebuggerUrl"] as? String,
                   let url = URL(string: ws), Browser.isLocalCDP(url) {
                    cachedWS = (ws, Date())
                    return url
                }
                if attempt == 0 { Browser.launch() }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            throw ActionError("Chrome did not open. Is Google Chrome installed?")
        }

        func eval(_ js: String) async throws -> String {
            while busy { try await Task.sleep(nanoseconds: 10_000_000) }
            busy = true
            defer { busy = false }
            sent = false
            do { return try await roundTrip(js) }
            catch let e as ActionError { throw e }
            catch {
                // Retry only a stale socket that failed before sending:
                // re-running a click that already landed could toggle it off.
                if sent {
                    task?.cancel(with: .goingAway, reason: nil)
                    task = nil; cachedWS = nil
                    throw ActionError("Browser connection lost")
                }
                task?.cancel(with: .goingAway, reason: nil)
                task = nil
                cachedWS = nil
                return try await roundTrip(js)
            }
        }

        private func roundTrip(_ js: String) async throws -> String {
            if task == nil {
                let t = URLSession.shared.webSocketTask(with: try await socketURL())
                t.resume()
                task = t
            }
            nextId = nextId >= 1_000_000 ? 1 : nextId + 1
            let id = nextId
            let request: [String: Any] = ["id": id, "method": "Runtime.evaluate",
                "params": ["expression": js, "returnByValue": true, "awaitPromise": true]]
            let data = try JSONSerialization.data(withJSONObject: request)
            sent = true
            try await task!.send(.string(String(decoding: data, as: UTF8.self)))
            for _ in 0..<50 {
                // No receive timeout: a page whose promise never
                // resolves parked the tool (and every later browser
                // call behind busy) forever.
                let message = try await Self.receive(task!)
                guard case .string(let text) = message,
                      let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                      (json["id"] as? Int) == id else { continue }
                // A protocol error has no result: it used to return "done".
                if json["error"] != nil { throw ActionError("Browser error — browser_read to see the page") }
                let result = (json["result"] as? [String: Any])?["result"] as? [String: Any]
                if let value = result?["value"] as? String {
                    return String(value.prefix(20_000))
                }
                if let desc = result?["description"] as? String {
                    throw ActionError(String(desc.prefix(500)))
                }
                return "done"
            }
            throw ActionError("Browser did not answer")
        }

        private static func receive(
            _ task: URLSessionWebSocketTask
        ) async throws -> URLSessionWebSocketTask.Message {
            try await withThrowingTaskGroup(
                of: URLSessionWebSocketTask.Message.self
            ) { group in
                group.addTask { try await task.receive() }
                group.addTask {
                    try await Task.sleep(nanoseconds: 20_000_000_000)
                    throw ActionError("Browser did not answer")
                }
                defer { group.cancelAll() }
                guard let message = try await group.next() else {
                    throw ActionError("Browser did not answer")
                }
                return message
            }
        }
    }
    private static let connection = Connection()

    /// Runs JS in the page, returns its string result.
    static func eval(_ js: String) async throws -> String {
        try await connection.eval(js)
    }

    /// Only http/https may be navigated to. A javascript: or file: URL set
    /// via location.href would run in the page or read local files, so it
    /// is refused here in code, same as Linux/Windows browser_open.
    private static let wrapPairs: [Character: Character] = ["<": ">", "(": ")", "{": "}",
                                            "\"": "\"", "'": "'"]
    private static let spokenTLDs: Set<String> = [
        "com", "net", "org", "edu", "gov", "mil", "int", "info", "biz",
        "name", "pro", "museum", "travel", "asia", "mobi", "tel", "app",
        "dev", "page", "site", "online", "tech", "xyz", "store", "shop",
        "cloud", "blog", "news", "art", "live", "media", "network",
        "services", "solutions", "space", "studio", "systems", "today",
        "tools", "video", "website", "wiki", "zone", "academy", "center",
        "city", "clinic", "codes", "coffee", "community", "company",
        "digital", "email", "group", "life", "photography", "agency",
        "ai", "io", "co", "me", "tv", "gg", "fm", "cc", "in"]

    // webURL patterns, compiled once: String.range/replacingOccurrences
    // with .regularExpression recompiled every pattern on every call,
    // and one spoken URL paid for up to ten compiles (bench/cont9-mac.js).
    private static func regex(_ pattern: String,
                              _ options: NSRegularExpression.Options = [])
        -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }
    private static let spokenDotRe = regex("\\s+dot\\s+", .caseInsensitive)
    private static let spokenSlashRe = regex("\\s+slash\\s+", .caseInsensitive)
    private static let dotSpaceAfterRe = regex("\\s*\\.\\s+")
    private static let dotSpaceBeforeRe = regex("\\s+\\.\\s*")
    private static let backslashRe =
        regex("^([A-Za-z][A-Za-z0-9+.-]*://)?[^/?#@\\\\]+\\\\(?![@])")
    private static let schemeRe = regex("^[A-Za-z][A-Za-z0-9+.-]*:(?![0-9])")
    private static let httpRe = regex("^https?://", .caseInsensitive)
    private static let bareV6Re = regex("^([0-9a-fA-F:.]+?)([/?#].*)?$")
    private static let loopbackRe = regex("^::1(:[0-9]+)?([/?#].*)?$")
    private static let localRe = regex("^(localhost|127(\\.\\d+){1,3}|0x7f[0-9a-f]*|0177(\\.\\d+){1,3}|10(\\.\\d+){1,3}|192\\.168(\\.\\d+){1,2}|172\\.(1[6-9]|2\\d|3[01])(\\.\\d+){1,2}|0(\\.0){0,3}|\\[(::1|0:0:0:0:0:0:0:1|::ffff:(127\\.\\d+\\.\\d+\\.\\d+|7f[0-9a-f]{2}:[0-9a-f]+)|f[de][0-9a-f]{2}:[^\\]]*|fe[89ab][0-9a-f]:[^\\]]*)\\]|([a-z0-9-]+\\.)*localhost\\.?|[a-z0-9_-]+(\\.[a-z0-9_-]+)*\\.(local|lan|home|internal|intranet|corp|localdomain|home\\.arpa)\\.?)([:/?#]|$)",
                                       .caseInsensitive)
    private static let ulaRe = regex("^f[cd][0-9a-f]{2}:")
    private static let linkLocalRe = regex("^fe[89ab][0-9a-f]:")

    private static func matches(_ re: NSRegularExpression,
                                _ text: String) -> Bool {
        re.firstMatch(in: text,
                      range: NSRange(text.startIndex..., in: text)) != nil
    }
    private static func replacing(_ re: NSRegularExpression,
                                  in text: String, with template: String)
        -> String {
        re.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text),
            withTemplate: template)
    }

    static func webURL(_ text: String) -> String? {
        // No real URL is longer; the regexes ran over a pasted book.
        // Trim first (bounded scan): leading paste spaces alone
        // pushed a short URL past the guard and it never opened.
        // Cap+1 so an over-long URL still refuses, not truncates.
        var trimmed = Settings.trimmed(text, cap: 4097)
        guard trimmed.utf8.count <= 4096 else { return nil }
        // Copied from chat/markdown: "<example.com>" / "(example.com)"
        // is the URL inside the wrapping (JS parity); a trailing
        // comma/semicolon is sentence punctuation. No '[': [::1]
        // brackets are URL syntax, stripping loops forever.
        if let first = trimmed.first, let last = trimmed.last,
           Self.wrapPairs[first] == last, trimmed.count > 2 {
            trimmed = String(trimmed.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespaces)
        }
        while trimmed.hasSuffix(",") || trimmed.hasSuffix(";") {
            trimmed = String(trimmed.dropLast())
        }
        // Spoken URL: "example dot com" / "google dot com slash
        // search" / "example . com" (JS parity). Spaced dots only
        // when the tail is a real TLD, or "hello. world" is a host.
        if trimmed.contains(where: { $0.isWhitespace }) {
            let spoken = replacing(Self.spokenSlashRe,
                in: replacing(Self.spokenDotRe, in: trimmed, with: "."),
                with: "/")
            let collapsed = replacing(Self.dotSpaceBeforeRe,
                in: replacing(Self.dotSpaceAfterRe, in: spoken, with: "."),
                with: ".")
            let host = collapsed.split(whereSeparator: { "/?#".contains($0) })
                .first.map(String.init) ?? ""
            let tld = host.split(separator: ".").last.map(String.init)?
                .lowercased() ?? ""
            let spokenDot = matches(Self.spokenDotRe, trimmed)
            let realTld = tld.count == 2 || Self.spokenTLDs.contains(tld)
            if !host.contains(where: { $0.isWhitespace }),
               host.contains("."), spokenDot ? tld.count >= 2 : realTld {
                trimmed = collapsed
            }
        }
        // A space in the path ("example.com/my file") is a typed URL
        // (JS parity); a space before the first /?# is two words.
        if trimmed.contains(where: { $0.isWhitespace }) {
            guard let cut = trimmed.firstIndex(where: { "/?#".contains($0) }),
                  !trimmed[..<cut].contains(where: { $0.isWhitespace })
            else { return nil }
            trimmed = trimmed.replacingOccurrences(of: " ", with: "%20")
        }
        if trimmed.isEmpty || trimmed.hasPrefix("\\\\") { return nil }
        // "example.com\path" is a Windows-typed URL (JS parity);
        // a leading \\ above is a UNC share, never a web page.
        if trimmed.contains("\\"),
           !matches(Self.backslashRe, trimmed) { return nil }
        trimmed = trimmed.replacingOccurrences(of: "\\", with: "/")
        // "/path" / "https:///path" has no host: URL() invents host
        // "path" and opens a site nobody named (webUrl parity).
        let lowered = trimmed.lowercased()
        if (trimmed.hasPrefix("/") && !trimmed.hasPrefix("//")) ||
            lowered.hasPrefix("http:///") || lowered.hasPrefix("https:///") ||
            trimmed.hasPrefix("///") { return nil }
        // "tel:123" is a phone link, not host "tel" port 123 (JS parity).
        if ["tel:", "sms:", "callto:", "fax:"].contains(where: { lowered.hasPrefix($0) }) {
            return nil
        }
        // "localhost:3000" is host:port, not a scheme (shared/perf.js webUrl).
        let hasScheme = matches(Self.schemeRe, trimmed)
        if hasScheme, !matches(Self.httpRe, trimmed) { return nil }
        // Bare IPv6 ("fe80::1", "2606:4700::6810:85e5") has colons but
        // no scheme: bracket it or the scheme check refuses a real host.
        if let v6 = Self.bareV6Re.firstMatch(
            in: trimmed,
            range: NSRange(trimmed.startIndex..., in: trimmed)),
           let v6Range = Range(v6.range, in: trimmed) {
            let host = String(trimmed[v6Range])
                .components(separatedBy: CharacterSet(charactersIn: "/?#"))
                .first ?? ""
            // "::1:3000" is loopback+port, handled below, not a host.
            if (host.contains("::") || host.filter({ $0 == ":" }).count == 7),
               !matches(Self.loopbackRe, trimmed) {
                return webURL("[" + host + "]" + String(trimmed.dropFirst(host.count)))
            }
        }
        // Bare IPv6 loopback: "::1" / "::1:3000" is a local dev server.
        if matches(Self.loopbackRe, trimmed) {
            return webURL("[::1]" + String(trimmed.dropFirst(3)))
        }
        let bare = trimmed.hasPrefix("//") ? String(trimmed.dropFirst(2)) : trimmed
        // A local dev server is http: https://localhost:3000 fails TLS.
        // LAN/mDNS hosts too (router/NAS), shared/perf.js parity.
        let local = matches(Self.localRe, bare)
        var full = matches(Self.httpRe, trimmed)
            ? trimmed : (local ? "http://" : "https://") + bare
        // Embedded credentials would land in history summaries and logs.
        guard let url = URL(string: full), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil,
              url.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        // "example..com" / "-bad.com" parse but can never resolve
        // (shared/perf.js parity): labels non-empty, no edge hyphens.
        if !host.contains(":") {
            let labels = (host.hasSuffix(".") ? String(host.dropLast()) : host)
                .split(separator: ".", omittingEmptySubsequences: false)
            guard host.count <= 253, labels.allSatisfy({
                // "(example.com)" / "exa,mple.com" parse as hosts but
                // can never resolve (JS parity): letters/digits/_/-.
                !$0.isEmpty && $0.count <= 63 && !$0.hasPrefix("-") && !$0.hasSuffix("-")
                    && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
            }) else { return nil }
            // Reserved .invalid/.example never resolve, .onion needs
            // Tor, 1-letter TLD is not a TLD (JS parity). .test is
            // local dev: plain http below via full rewrite.
            let tld = labels.last.map(String.init)?.lowercased() ?? ""
            if labels.count > 1,
               ["invalid", "example", "onion"].contains(tld)
                || (tld.count == 1 && tld.first?.isLetter == true) {
                return nil
            }
            if tld == "test", full.hasPrefix("https://"),
               !lowered.hasPrefix("https://") {
                full = "http://" + String(full.dropFirst(8))
            }
        }
        if !hasScheme, full.hasPrefix("https://") {
            // Integer IPs ("2130706433" = 127.0.0.1) and private ranges
            // the regex cannot see (100.64/10 Tailscale, link-local),
            // plus single-label LAN names ("printer"): plain http.
            var octets = host.split(separator: ".").compactMap { Int($0) }
            if octets.count == 1, let n = UInt32(host) {
                octets = [Int(n >> 24), Int(n >> 16 & 255),
                          Int(n >> 8 & 255), Int(n & 255)]
            }
            let priv = octets.count == 4 && (octets[0] == 10 || octets[0] == 127
                || octets[0] == 0
                || (octets[0] == 172 && (16...31).contains(octets[1]))
                || (octets[0] == 192 && octets[1] == 168)
                || (octets[0] == 100 && (64...127).contains(octets[1]))
                || (octets[0] == 169 && octets[1] == 254)
                || (octets[0] == 198 && (18...19).contains(octets[1])))
            // Expanded/mapped IPv6 the regex cannot see (JS parity):
            // [0:0:0:0:0:0:0:1] and [::ffff:192.168.1.1] are private.
            let h6 = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            var priv6 = h6 == "::1" || h6 == "::"
                || matches(Self.ulaRe, h6)
                || matches(Self.linkLocalRe, h6)
            if h6.hasPrefix("::ffff:") {
                let tail = h6.dropFirst(7).split(separator: ":")
                if tail.count == 2, let first = UInt32(tail[0], radix: 16) {
                    let m1 = Int(first >> 8), m2 = Int(first & 255)
                    priv6 = priv6 || [10, 127, 0].contains(m1)
                        || (m1 == 172 && (16...31).contains(m2))
                        || (m1 == 192 && m2 == 168)
                        || (m1 == 100 && (64...127).contains(m2))
                        || (m1 == 169 && m2 == 254)
                } else if tail.count == 1 {
                    // ::ffff:192.168.1.1 form if Foundation keeps it.
                    let o = tail[0].split(separator: ".").compactMap { Int($0) }
                    priv6 = priv6 || (o.count == 4 && ([10, 127, 0].contains(o[0])
                        || (o[0] == 172 && (16...31).contains(o[1]))
                        || (o[0] == 192 && o[1] == 168)))
                }
            }
            // An explicit non-TLS port is plain http (JS parity):
            // :443/:8443 are the TLS ports people actually type.
            if priv || priv6
                || (url.port != nil && url.port != 443 && url.port != 8443)
                || (!host.contains(".") && !host.contains(":")) {
                full = "http://" + String(full.dropFirst(8))
            }
        }
        return full
    }

    /// Done loading? URL changed + parsed, or same-URL reload complete
    /// after a short grace (shared/perf.js pageReady). JSON state, so a
    /// '|' in the URL cannot shift the fields.
    static func pageReady(_ state: String, before: String, poll: Int) -> Bool {
        guard let data = state.data(using: .utf8),
              let parts = try? JSONSerialization.jsonObject(with: data) as? [Any],
              parts.count == 3, let href = parts[0] as? String,
              let ready = parts[1] as? String else { return false }
        if ready == "loading" { return false }
        if href != before { return ((parts[2] as? Int) ?? 0) > 0 || ready == "complete" }
        return poll >= 6 && ready == "complete"
    }
    static let pageStateJs = #"""JSON.stringify([location.href,document.readyState,(()=>{if(!document.body)return 0;const w=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);let n;while(n=w.nextNode()){const p=n.parentElement;if(p&&/^(SCRIPT|STYLE|NOSCRIPT)$/.test(p.tagName))continue;if(n.textContent.trim())return 1}return 0})()])"""#

    static func open(_ url: String) async throws -> String {
        guard let full = webURL(url) else {
            throw ActionError("Only http and https links can be opened")
        }
        let before = (try? await eval("location.href")) ?? ""
        _ = try await eval("location.href = \(quoted(full)); 'opening'")
        // Wait for the URL to actually change: polling readyState alone saw
        // the previous page 'complete' and returned it (Linux/Windows race).
        for poll in 0..<80 {
            guard let state = try? await eval(pageStateJs) else {
                try await Task.sleep(nanoseconds: 50_000_000); continue
            }
            if pageReady(state, before: before, poll: poll) { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        return try await read()
    }

    private static var lastWarm = Date.distantPast
    private static let warmLock = NSLock()
    private static var lastRead: (url: String, labels: [String])?
    private static let readLock = NSLock()

    /// Speculative prefetch during speech: wake the CDP socket while
    /// the user is still naming a site, so browser_open/read does not
    /// pay connect + target-list on the command. Throttled, fail-soft.
    static func warm() {
        // Called from speech partials off the main actor; the
        // throttle stamp was an unsynchronised static.
        warmLock.lock()
        let due = !lastWarm.isFresh(within: 5)
        if due { lastWarm = Date() }
        warmLock.unlock()
        guard due else { return }
        Task { _ = try? await eval("location.href") }
    }

    /// browser_read, compressed: same page as last time returns the
    /// clickable diff (+added/-gone) and a text head, not every label
    /// again. New page or heavy churn returns the full read.
    static func readDiff() async throws -> String {
        let full = try await read()
        let url = CDPDiff.url(in: full)
        let labels = CDPDiff.labels(in: full)
        readLock.lock()
        let previous = lastRead
        lastRead = (url, labels)
        readLock.unlock()
        guard let previous, previous.url == url,
              let diff = CDPDiff.compress(old: previous.labels, new: labels)
        else { return full }
        // First two lines by index: split copied every line of the
        // full read (text + all labels) to keep two.
        var head = full
        var breaks = 0
        for index in full.indices where full[index] == "\n" {
            breaks += 1
            if breaks == 2 { head = String(full[..<index]); break }
        }
        return head + "\nClickable changed: "
            + (diff.isEmpty ? "nothing" : diff.joined(separator: " | "))
            + "\n(\(labels.count) clickable total; browser_click by exact label as before)"
    }

    static func read() async throws -> String {
        // Same page text + Clickable labels JS as shared/perf.js.
        try await eval(#"""
(()=>{const collect=sel=>{const out=[],seen=new Set();const walk=root=>{root.querySelectorAll(sel).forEach(e=>{if(!seen.has(e)){seen.add(e);out.push(e)}});root.querySelectorAll('*').forEach(e=>{if(e.shadowRoot)walk(e.shadowRoot)})};walk(document);return out;};const head=document.title+' | '+location.href+'\n'+
    (document.body?document.body.innerText.slice(0,3000):'');
  // Same targets browser_click/type can act on (custom tabindex, options,
  // shadow buttons, fields), same visibility rules: listing an opacity:0
  // ghost or hiding a duplicate "Save" sent the model into a refusal.
  const els=collect("a,button,[role=button],[role=link],[role=tab],[role=menuitem],[role=menuitemcheckbox],[role=menuitemradio],[role=option],[role=treeitem],[role=checkbox],[role=radio],[role=switch],input[type=submit],input[type=button],input[type=reset],input[type=image],input[type=checkbox],input[type=radio],select,summary,[tabindex]:not([tabindex=\"-1\"]),[onclick],input,textarea,[contenteditable],[role=textbox]")
    .filter(e=>{if(e.type==='password'||e.type==='hidden'||e.disabled)return false;
      if(e.closest('[aria-hidden="true"]'))return false;
      const r=e.getBoundingClientRect();if(r.width<=1||r.height<=1)return false;
      const st=getComputedStyle(e);
      return st.display!=='none'&&st.visibility!=='hidden'&&+st.opacity>0.05;})
    .map(e=>{const lab=(()=>{const l=e.labels&&e.labels[0];if(!l)return '';
        const c=l.cloneNode(true);
        c.querySelectorAll('input,select,textarea,button').forEach(x=>x.remove());
        return c.textContent;})();
      let name=e.getAttribute('aria-label')||lab||
        (e.tagName==='SELECT'?'':(e.textContent||'').trim().slice(0,80))||
        e.placeholder||(/^(submit|button|reset)$/.test(e.type||'')?e.value:'')||
        e.alt||e.title||e.name||'';
      if(!name.trim()&&e.querySelector){
        const icon=e.querySelector('img[alt],[aria-label]');
        if(icon)name=icon.alt||icon.getAttribute('aria-label')||'';}
      return name.trim().replace(/\s+/g,' ').slice(0,60);})
    .filter(Boolean);
  const counts=new Map();
  els.forEach(x=>counts.set(x,(counts.get(x)||0)+1));
  return head+'\nClickable: '+[...counts].slice(0,60)
    .map(([x,n])=>n>1?x+' ×'+n:x).join(' | ');})()
"""#)
    }

    static func click(_ label: String) async throws -> String {
        if label.trimmingCharacters(in: .whitespaces).isEmpty {
            return "error: browser_click needs a label"
        }
        let before = (try? await eval("location.href")) ?? ""
        // Same scored, visible-only, wait-for-change JS as shared/perf.js:
        // returns in ~50ms with verify text instead of a fixed 400ms sleep.
        let result = try await eval(#"""
(async()=>{const norm=s=>{const k=String(s??'').trim().replace(/[\uFE0F\u{1F3FB}-\u{1F3FF}]/gu,'');return {'✕':'close','✖':'close','×':'close','✗':'close','✘':'close','☰':'menu','▶':'play','⏵':'play','⏸':'pause','⏹':'stop','⏭':'next','⏮':'previous','🔍':'search','⚙':'settings','🏠':'home','⌂':'home','⬇':'download','⬆':'upload','🗑':'delete','✏':'edit','✎':'edit','⋯':'more','…':'more','⋮':'more','♥':'like','❤':'like','★':'favorite','☆':'favorite','🔒':'lock','🔓':'unlock','👁':'show','🙈':'hide','🎤':'microphone','🔊':'volume','🔇':'mute','⛶':'fullscreen','⎙':'print','↻':'refresh','⟳':'refresh','🔗':'link','📷':'camera','➕':'add','+':'add','➖':'remove','−':'remove','✓':'check','✔':'check','←':'back','→':'next','↑':'up','↓':'down','💾':'save','📋':'paste','✂':'cut','↩':'undo','↪':'redo','⌫':'backspace','⌦':'delete','⎋':'escape','↵':'enter','⭐':'favorite','🔎':'search','❌':'close','🛒':'cart','🔔':'notifications','✉':'email','📧':'email','📞':'call','📅':'calendar','⏰':'clock','💬':'messages','👤':'profile','📍':'location','🎵':'music','🔙':'back','🖨':'print','📤':'share','⏩':'forward','⏪':'rewind','🔁':'repeat','🔀':'shuffle','📁':'folder','📂':'folder','📄':'file','⚠':'warning','ℹ':'info','ⓘ':'info','👍':'like','👎':'dislike','🛑':'stop','⛔':'stop','✚':'add','＋':'add','－':'remove','🔕':'mute','📸':'camera','🎥':'video','📌':'pin','📎':'attach','🔖':'bookmark','🏡':'home','🔑':'password','🗝':'password','📥':'inbox','⏏':'eject','🔄':'refresh','♻':'recycle','✅':'check','☑':'check','➡':'next','⬅':'back','🔼':'up','🔽':'down','◀':'previous','⏯':'play','❓':'help','❗':'warning','📝':'edit','🖊':'edit','🌐':'web','🛠':'settings','🔧':'settings','👥':'people','📢':'notifications','🎧':'audio','⌨':'keyboard','🖱':'mouse','📩':'email','📨':'email','📦':'orders','🛍':'shop','💳':'payment','🏷':'tag','🎁':'rewards','💡':'tip','⏺':'record','🔴':'record','🌙':'night','🔆':'brightness','🔅':'dim','✈':'flight','🚫':'block','👆':'up','👇':'down','👈':'left','👉':'right','✋':'stop','🎙':'microphone','🖥':'display','💻':'computer','📱':'phone','☎':'call','🧭':'navigate','🛎':'notifications','⏲':'timer','🟢':'online','📊':'dashboard','📈':'chart','📉':'chart','🎬':'video','🔋':'battery','📶':'signal','🧾':'receipt','🗓':'calendar','📆':'calendar','🔌':'power','🔥':'trending','✨':'sparkles','🆕':'new','↖':'top left','↗':'top right','↘':'bottom right','↙':'bottom left','🗺':'map','🌍':'web','☀':'brightness','🔉':'volume','🔈':'volume','📹':'video','📺':'tv','🖼':'photo','🎨':'theme','📰':'news','💼':'work','💰':'money','🧮':'calculator','⏳':'wait','⌛':'wait','❎':'close','⚪':'offline','▲':'up','▼':'down','🔂':'repeat','📴':'off','🚪':'exit','🛟':'help','🏆':'rewards','🪟':'window','🎶':'music','📻':'radio','🔐':'lock','💌':'email','🗞':'news','🏦':'bank','💸':'payment','🔢':'numbers','🆗':'ok','➗':'divide','❔':'help','❕':'warning','🧺':'basket','🕒':'clock','🗂':'folder','🎫':'ticket','🎟':'ticket','🛡':'security','🧩':'extensions','🎯':'target','🆓':'free','🔝':'top','🔜':'soon','🆙':'up','🆒':'cool','🆔':'id','🅿':'parking','🆘':'sos','🆚':'versus','🏢':'office','🏫':'school','🏥':'hospital','🏨':'hotel','🏪':'store','🚗':'car','🚕':'taxi','🚌':'bus','🚆':'train','🚀':'launch','🚲':'bike','🏃':'run','🍔':'food','☕':'coffee','🎂':'birthday','🎉':'celebrate','🎮':'games','🎲':'random','🔦':'flashlight','🪙':'coin','💵':'cash','📬':'mailbox','🗳':'vote','🖌':'paint','📇':'contacts','🖇':'attach','🗃':'archive','🗄':'archive','🔨':'tools','⚖':'balance','⛓':'link','🧰':'tools','🧲':'magnet','🔬':'science','🔭':'telescope','📡':'wifi','💉':'medical','💊':'medicine','🩺':'doctor','🛗':'elevator','🪞':'mirror','🛏':'sleep','🪑':'chair','🚽':'toilet','🚿':'shower','🛁':'bath','🧹':'clean','🧼':'soap','🏧':'atm','♿':'accessibility','🚻':'restroom','🛂':'passport','🛄':'baggage','🚸':'children','🚳':'no bikes','🚭':'no smoking','📵':'no phone','🔞':'adult','↕':'up down','↔':'left right','🔃':'refresh','🔚':'end','🔛':'on','🎦':'cinema','📳':'vibrate','🟰':'equals','♾':'infinity','💱':'currency','💲':'money','⚕':'medical','🔱':'trident','📛':'badge','🔰':'beginner','⭕':'circle','©':'copyright','®':'registered','™':'trademark','🔟':'ten','🔠':'uppercase','🔡':'lowercase','🔣':'symbols','🔤':'letters','🅰':'a','🆎':'ab','🅱':'b','🆑':'clear','🆖':'ng','🅾':'o','🟠':'orange','🟡':'yellow','🔵':'blue','🟣':'purple','🟤':'brown','⚫':'black','⬛':'black','⬜':'white','🔶':'diamond','🔷':'diamond','🔺':'up','🔻':'down','💠':'diamond','🔘':'radio','⚽':'football','🏀':'basketball','🎸':'music','🧯':'extinguisher','📏':'ruler','🧪':'test','🧬':'dna','🛋':'sofa','🧴':'lotion','🪧':'sign','🚮':'trash','🚰':'water','🚹':'men','🚺':'women','🚼':'baby','🚾':'toilet','🛃':'customs','🛅':'luggage','⌚':'watch','⏱':'timer','🕰':'clock','🌡':'temperature','☂':'umbrella','🧳':'luggage','🎒':'backpack','👓':'glasses','🕶':'sunglasses','🧢':'cap','👕':'shirt','👟':'shoes','👜':'bag','🎓':'education','🏋':'gym','🧘':'yoga','🚴':'cycling','🏊':'swimming','🎾':'tennis','🏸':'badminton','🏏':'cricket','🥊':'boxing','♟':'chess','🃏':'cards','🎭':'theatre','🎼':'music','🎹':'piano','🥁':'drums','🎺':'trumpet','🎻':'violin','📽':'projector','🎞':'film','📟':'pager','📠':'fax','🕯':'candle','🪔':'lamp','💴':'money','💶':'money','💷':'money','🧻':'tissue','🪥':'toothbrush','🪒':'razor','🧽':'sponge','🧸':'teddy','🎈':'balloon','🎊':'celebrate','🥇':'gold','🏅':'medal','🎖':'medal','🎗':'ribbon','🎪':'circus','🤹':'juggle','🩰':'ballet','🧦':'socks','🧤':'gloves','🧣':'scarf','👗':'dress','👔':'tie','👠':'heels','🥾':'boots','🩴':'sandals','🎩':'hat','👑':'crown','💍':'ring','💎':'diamond','🧵':'thread','🪡':'needle','🧶':'yarn','🪢':'knot','🪜':'ladder','🧱':'brick','🪨':'rock','🪵':'wood','🛖':'hut','🏕':'camp','🏖':'beach','🏝':'island','🏜':'desert','🏔':'mountain','🌋':'volcano','🏞':'park','🌅':'sunrise','🌇':'sunset','🌃':'night','🌌':'galaxy','🌠':'star','☄':'comet','🌈':'rainbow','⛈':'storm','🌧':'rain','🌨':'snow','❄':'snow','☃':'snowman','⛄':'snowman','🌊':'wave','💧':'water'}[k]?.split(' ').map(t=>t.length<=3||/^(news|plus|yes|this|gas|bus|lens|atlas|canvas|alias|bias|chaos|iris|shoes|does|goes|toes|series|species|status|likes|loves|hates|follows|subscribes|unsubscribes|shares|saves|deletes|removes|blocks|reports|mutes|unmutes|favorites|favourites|bookmarks|followers|subscribers)$/.test(t)||/(?:ss|us|is)$/.test(t)?t:/(?:sses|xes|zes|ches|shes)$/.test(t)?t.slice(0,-2):t.endsWith('s')?t.slice(0,-1):t).join(' ')||k.toLowerCase().normalize('NFKC').normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/ß/g,'ss').replace(/æ/g,'ae').replace(/œ/g,'oe').replace(/ø/g,'o').replace(/đ/g,'d').replace(/ł/g,'l').replace(/þ/g,'th').replace(/ð/g,'d').replace(/ħ/g,'h').replace(/ŧ/g,'t').replace(/ı/g,'i').replace(/ŋ/g,'n').replace(/(\p{L})['’](\p{L})/gu,'$1$2').replace(/&/g,' and ').replace(/[^\p{L}\p{N}]+/gu,' ').trim().split(' ').map(t=>({zero:'0',one:'1',two:'2',three:'3',four:'4',five:'5',six:'6',seven:'7',eight:'8',nine:'9',ten:'10',eleven:'11',twelve:'12',thirteen:'13',fourteen:'14',fifteen:'15',sixteen:'16',seventeen:'17',eighteen:'18',nineteen:'19',twenty:'20',thirty:'30',forty:'40',fifty:'50',sixty:'60',seventy:'70',eighty:'80',ninety:'90',first:'1',second:'2',third:'3',fourth:'4',fifth:'5',sixth:'6',seventh:'7',eighth:'8',ninth:'9',tenth:'10',eleventh:'11',twelfth:'12',thirteenth:'13',fourteenth:'14',fifteenth:'15',sixteenth:'16',seventeenth:'17',eighteenth:'18',nineteenth:'19',twentieth:'20'})[t]||t.replace(/^(\d+)(?:st|nd|rd|th)$/,'$1')).filter((t,i,a)=>a.length<2||!/^(percent|rupees?|dollars?|rs|inr|usd|euros?|pounds?|yen|yuan)$/.test(t)).map(t=>t.length<=3||/^(news|plus|yes|this|gas|bus|lens|atlas|canvas|alias|bias|chaos|iris|shoes|does|goes|toes|series|species|status|virus|focus|bonus|campus|octopus|walrus|citrus|corpus|genus|opus|lotus|sinus|radius|cactus|fungus|nucleus|syllabus|stimulus|apparatus|consensus|census|diagnosis|crisis|thesis|analysis|emphasis|hypothesis|synopsis|oasis|ellipsis|metropolis|acropolis|parenthesis|likes|loves|hates|follows|subscribes|unsubscribes|shares|saves|deletes|removes|blocks|reports|mutes|unmutes|favorites|favourites|bookmarks|followers|subscribers)$/.test(t)||/(?:ss|us|is)$/.test(t)?t:/(?:sses|xes|zes|ches|shes)$/.test(t)?t.slice(0,-2):t.endsWith('s')?t.slice(0,-1):t).join(' ')};const bd=(c,i)=>!c[i]||c[i]===' '||!/^[a-z0-9]$/.test(c[i]);const wh=(c,q)=>{for(let i=c.indexOf(q);i>=0;i=c.indexOf(q,i+1))if((i===0||c[i-1]===' ')&&bd(c,i+q.length))return true;return false;};const collect=sel=>{const out=[],seen=new Set();const walk=root=>{root.querySelectorAll(sel).forEach(e=>{if(!seen.has(e)){seen.add(e);out.push(e)}});root.querySelectorAll('*').forEach(e=>{if(e.shadowRoot)walk(e.shadowRoot)})};walk(document);return out;};
  const w=norm(\#(quoted(label)));
  if(!w)return 'error: no label given for browser_click';
  const vis=e=>{const r=e.getBoundingClientRect();if(r.width<2||r.height<2)return false;
    if(e.disabled||e.getAttribute('aria-disabled')==='true')return false;
    if(e.closest('[aria-hidden="true"],[inert]'))return false;
    const s=getComputedStyle(e);
    return s.display!=='none'&&s.visibility!=='hidden'&&+s.opacity>0.05;};
  const ws=w.includes(' ')?w.split(' ').sort((a,b)=>b.length-a.length):null;
  const wFlat=w.replace(/ /g,'');
  const SYN={star:'favorite',stars:'favorite',favourite:'favorite',favourites:'favorite',favorites:'favorite',heart:'favorite',mic:'microphone',notification:'notifications',message:'messages',setting:'settings',trash:'delete',bin:'delete',gear:'settings',preferences:'settings',house:'home',plus:'add',basket:'cart',bell:'notifications',mail:'email',prev:'previous',reload:'refresh',hamburger:'menu',chat:'messages',account:'profile',user:'profile',find:'search',pencil:'edit',cross:'close',photo:'camera',directory:'folder',document:'file',printer:'print',eye:'show',options:'more',forward:'next','log in':'sign in',login:'sign in','log out':'sign out',logout:'sign out',register:'sign up','create account':'sign up',okay:'ok',confirm:'ok',done:'check',cancel:'close',remove:'delete',modify:'edit',create:'add',new:'add',purchase:'checkout',buy:'checkout',pay:'checkout',reserve:'book',continue:'next',back:'previous','try again':'retry',expand:'show more',collapse:'show less',accept:'agree',reject:'decline',allow:'yes',submit:'send',copy:'paste',homepage:'home',phone:'call',like:'favorite',erase:'delete',lookup:'search',exit:'close',launch:'open',start:'play',hold:'pause',halt:'stop',alerts:'notifications',alert:'notifications',support:'help',sound:'volume',silence:'mute',magnify:'zoom in',duplicate:'copy',revert:'undo','place order':'checkout','shopping cart':'cart','my account':'profile','main page':'home',insert:'add',change:'edit',return:'back', follow: 'subscribe', unfollow: 'unsubscribe', bag: 'cart',
  recent: 'history', overview: 'dashboard', compose: 'write',
  respond: 'reply', attachment: 'attach', import: 'upload',
  export: 'download', faq: 'help', about: 'info', information: 'info',
  config: 'settings', prefs: 'settings', app: 'application',
  pic: 'picture', image: 'photo', vid: 'video', doc: 'document',
  msg: 'messages', notif: 'notifications', fav: 'favorite',
  'wi fi': 'wifi', 'e mail': 'email', directions: 'map', maps: 'map',
  forecast: 'weather', alarm: 'timer', gps: 'location',
  wireless: 'wifi', speaker: 'audio', voice: 'microphone',
  drafts: 'draft', junk: 'spam', starred: 'favorite', tags: 'labels',
  category: 'categories', playlist: 'playlists', 'up next': 'queue',
  random: 'shuffle', loop: 'repeat', resume: 'play', skip: 'next',
  offer: 'discount', promo: 'coupon', cost: 'price', reviews: 'rating',
  comments: 'comment', flag: 'report', ban: 'block', dismiss: 'close',
  permit: 'allow', deny: 'decline', 'turn on': 'enable',
  'turn off': 'disable', yeah: 'yes', nope: 'no', 'look up': 'search',
  locate: 'search', explore: 'browse', collection: 'library',
  main: 'home', me: 'profile', billing: 'payment', delivery: 'shipping',
  purchases: 'orders', voucher: 'gift card', proceed: 'continue',
  finish: 'check', complete: 'check', apply: 'save', choose: 'select',
  pick: 'select', 'see all': 'show all', 'view all': 'show all',
  'load more': 'show more', 'read more': 'show more', less: 'show less',
  shrink: 'zoom out', get: 'install', upgrade: 'update', store: 'shop',
  stick: 'pin', bookmarks: 'saved', bookmark: 'saved', wishlist: 'saved',
  sent: 'outbox', cant: 'cannot', wont: 'will not', dont: 'do not',
  isnt: 'is not', arent: 'are not', didnt: 'did not', doesnt: 'does not',
  havent: 'have not', hasnt: 'has not', couldnt: 'could not',
  shouldnt: 'should not', wouldnt: 'would not', gonna: 'going to',
  wanna: 'want to', gotta: 'have to', kinda: 'kind of',
  sorta: 'sort of', dunno: 'do not know', gimme: 'give me',
  lemme: 'let me', outta: 'out of', dock: 'taskbar', launcher: 'dock', 'app drawer': 'apps', 'show applications': 'apps', activities: 'overview', workspace: 'desktop', reopen: 'restore', incognito: 'private', 'private window': 'incognito', 'private browsing': 'incognito', 'add ons': 'extensions', plugins: 'extensions', wallpaper: 'background', 'log off': 'sign out', restart: 'reboot', 'airplane mode': 'flight mode', 'do not disturb': 'dnd', 'dark mode': 'dark theme', 'light mode': 'light theme', 'font size': 'text size', subtitle: 'captions', subtitles: 'captions', cc: 'captions', 'night light': 'night mode', 'lock screen': 'lock', 'shut down': 'shutdown', screensaver: 'screen saver', 'screen saver': 'screensaver', 'actual size': '100', 'volume up': 'louder', 'volume down': 'quieter', unmute: 'sound on', 'fast forward': 'forward', lyrics: 'words', artist: 'singer', song: 'track', episode: 'chapter', rotate: 'turn', flip: 'mirror', crop: 'trim', resize: 'scale', opacity: 'transparency', quality: 'resolution', randomize: 'shuffle', 'address bar': 'url', 'search box': 'search', 'new tab': 'tab' };
  for(const k of Object.keys(SYN)){const fp=v=>v.split(' ').map(t=>t.length<=3||/^(news|plus|yes|this|gas|bus|lens|atlas|canvas|alias|bias|chaos|iris|shoes|does|goes|toes|series|species|status|likes|loves|hates|follows|subscribes|unsubscribes|shares|saves|deletes|removes|blocks|reports|mutes|unmutes|favorites|favourites|bookmarks|followers|subscribers)$/.test(t)||/(?:ss|us|is)$/.test(t)?t:/(?:sses|xes|zes|ches|shes)$/.test(t)?t.slice(0,-2):t.endsWith('s')?t.slice(0,-1):t).join(' ');const fk=fp(k),fv=fp(SYN[k]);if(fk!==k)delete SYN[k];SYN[fk]=fv;}
  const REV={};for(const k in SYN)(REV[SYN[k]]||=[]).push(k);
  const wSyn=SYN[w],wRev=[...(REV[w]||[]),...(wSyn?REV[wSyn]||[]:[])];
  let wMin=wFlat.length;if(wSyn)wMin=Math.min(wMin,wSyn.replace(/ /g,'').length);for(const a of wRev)wMin=Math.min(wMin,a.replace(/ /g,'').length);
  const score=c=>{if(!c)return 0;if(c===w)return 100;
    if(SYN[c]===w||wSyn===c||(SYN[c]&&SYN[c]===wSyn))return 90;
    if(c.length<wMin)return 0;
    if((c.includes(' ')||w.includes(' '))&&c.replace(/ /g,'')===wFlat)return 98;
    const p=Math.min(9,(c.length-w.length)/12);
    if(c.startsWith(w)&&bd(c,w.length))return 84-p;
    if(wh(c,w))return 72-p;
    if((wSyn&&wSyn!==w&&wh(c,wSyn))||wRev.some(a=>a!==w&&wh(c,a)))return 64-p;
    return ws&&ws.length>1&&ws.every(x=>wh(c,x))?42:0;};
  // Names: aria-label, aria-labelledby, associated <label> (checkbox/radio/
  // select have no text of their own), visible text, value, title. textContent
  // not innerText: innerText forces layout per element (~150ms on rich pages).
  // A select's textContent is every option, so it names itself by label only.
  const labText=e=>{const l=e.labels&&e.labels[0];if(!l)return '';
    const c=l.cloneNode(true);
    c.querySelectorAll('input,select,textarea,button').forEach(x=>x.remove());
    return c.textContent;};
  const names=e=>{const lab=labText(e);
    const by=(e.getAttribute('aria-labelledby')||'').split(/\s+/)
      .map(id=>{const t=id&&document.getElementById(id);return t&&t.textContent;})
      .filter(Boolean).join(' ');
    const base=[e.getAttribute('aria-label'),by,lab,
      e.tagName==='SELECT'?'':(e.textContent||'').slice(0,200),
      /^(submit|button|reset)$/.test(e.type||'')?e.value:'',
      e.placeholder,e.alt,e.title].filter(Boolean);
    if(base.join(' ').trim().length<3&&e.querySelector){
      const icon=e.querySelector('img[alt],[aria-label]');
      if(icon)base.push(icon.alt||icon.getAttribute('aria-label'));}
    return base.filter(Boolean).map(norm);};
  // Cheap prefilter before names() (shared/perf.js parity): scoring
  // every element cost ~60ms on a 4000-button page, the probe ~7ms.
  const probe=(ws?ws[0]:w).slice(0,3); // longest word probes rarest (JS)
  const probes=[probe];
  for(const k in SYN)if(k===w||SYN[k]===w)
    probes.push(k.slice(0,3),SYN[k].slice(0,3),k.replace(/ /g,'-').slice(0,3),SYN[k].replace(/ /g,'-').slice(0,3)); // "wi fi" label is "Wi-Fi" raw
  const maybe=e=>{if(e.getAttribute('aria-labelledby'))return true;
    let hay=((e.getAttribute('aria-label')||'')+' '+
      (e.labels&&e.labels[0]?e.labels[0].textContent:'')+' '+
      (e.tagName==='SELECT'?'':(e.textContent||'').slice(0,200))+' '+
      (e.value||'')+' '+(e.placeholder||'')+' '+(e.alt||'')+' '+(e.title||''))
      .toLowerCase();
    if(hay.trim().length<3&&e.querySelector){
      const icon=e.querySelector('img[alt],[aria-label]');
      if(icon)hay+=' '+((icon.alt||icon.getAttribute('aria-label')||'').toLowerCase());}
    return /[^\x00-\x7F]/.test(hay)||/[^\x00-\x7F]/.test(w)||
      probes.some(x=>hay.includes(x))||
      (w.includes('and')&&hay.includes('&'));};
  const els=collect("a,button,[role=button],[role=link],[role=tab],[role=menuitem],[role=menuitemcheckbox],[role=menuitemradio],[role=option],[role=treeitem],[role=checkbox],[role=radio],[role=switch],input[type=submit],input[type=button],input[type=reset],input[type=image],input[type=checkbox],input[type=radio],select,summary,[tabindex]:not([tabindex=\"-1\"]),[onclick]")
    // A tabindex/onclick container wrapping half the page is not a button:
    // only short-text custom controls count, semantic ones always do.
    .filter(e=>!/^(BODY|HTML)$/.test(e.tagName)&&
      (e.matches('a,button,input,select,summary,[role]')||
       (e.textContent||'').trim().length<=160))
    .filter(maybe)
    .map(e=>{let bn='',bs=0;for(const n of names(e)){const s=score(n);
        if(s>bs){bs=s;bn=n;if(s===100)break;}}
      return{e,n:bn,s:bs};})
    .filter(o=>o.s>=42)
    // Custom checkboxes hide the input and show the label: click the label,
    // it toggles the same control. Disabled still refuses (vis checks it).
    .map(o=>{const lab=o.e.labels&&o.e.labels[0];
      o.t=vis(o.e)?o.e:(lab&&!o.e.disabled&&vis(lab)?lab:null);return o;})
    .filter(o=>o.t)
    .map(o=>{const r=o.t.getBoundingClientRect();
      return{...o,v:r.bottom>0&&r.top<innerHeight&&r.right>0&&r.left<innerWidth?0:1,
        cx:r.left+r.width/2,cy:r.top+r.height/2,a:r.width*r.height};})
    .sort((a,b)=>b.s-a.s||a.v-b.v||a.a-b.a);
  if(!els.length)return 'not found: '+\#(quoted(label));
  // Two equally good, both on screen, far apart: guessing clicks the wrong
  // one half the time (header Save vs footer Save). Say so, like click_named.
  if(els[1]&&els[1].s>=els[0].s-2&&!els[0].v&&!els[1].v&&
      Math.hypot(els[1].cx-els[0].cx,els[1].cy-els[0].cy)>80)
    return 'ambiguous: two "'+els[0].n+'" controls on screen — browser_read, then click by coordinates or a more specific label';
  const h=els[0].e,href=h.href||'';
  els[0].t.scrollIntoView({block:'center'});
  const before=location.href;
  let mutated=false,lastMut=0;
  const obs=new MutationObserver(()=>{mutated=true;lastMut=Date.now();});
  if(document.body)obs.observe(document.body,{subtree:true,childList:true,attributes:true,characterData:true});
  const root=els[0].t.getRootNode&&els[0].t.getRootNode();
  if(root&&root!==document)obs.observe(root,{subtree:true,childList:true,attributes:true,characterData:true});
  const state0=/^(checkbox|radio)$/.test(h.type||'')?h.checked
    :h.getAttribute('aria-checked')??h.getAttribute('aria-pressed')??h.getAttribute('aria-selected');
  h.focus&&h.focus();els[0].t.click();
  // A toggle that flipped is verified already: waiting 400ms for a DOM
  // mutation that may never come was the whole click latency.
  const state1=/^(checkbox|radio)$/.test(h.type||'')?h.checked
    :h.getAttribute('aria-checked')??h.getAttribute('aria-pressed')??h.getAttribute('aria-selected');
  if(state0!==state1&&state1!=null){obs.disconnect();
    return 'clicked '+els[0].n+(/^(checkbox|radio)$/.test(h.type||'')
      ?' (checked='+h.checked+')':' (pressed='+state1+')')+
      '\n'+document.title+' | '+location.href+
      '\n'+(document.body?document.body.innerText.slice(0,600):'');}
  if(h.tagName==='SELECT'){obs.disconnect();
    return 'clicked '+els[0].n+' (dropdown — browser_type this field with the option name to choose)';}
  if(h.hasAttribute('download')||h.target==='_blank'||
      /\.(pdf|zip|txt|csv|docx?|xlsx?|png|jpe?g|mp[34]|exe|dmg|deb)(\?|$)/i.test(href)){
    obs.disconnect(); // early return used to leak an observer per click
    return 'clicked '+els[0].n+(h.target==='_blank'?' (new tab)':' (download)');}
  if(href&&href.split('#')[0]!==before.split('#')[0]&&!href.startsWith('javascript:')){
    obs.disconnect();
    return 'clicked '+els[0].n+' (navigating)';}
  // Wait for change + 35ms quiet; while the button is disabled / its form
  // is aria-busy (async post in flight) keep waiting so the verify text below
  // shows the result, not the spinner. Caps keep a hung page from hanging us.
  const changed=await new Promise(res=>{const t0=Date.now();
    const tick=()=>{const busy=h.disabled||h.closest('[aria-busy="true"]');
      const quietFor=Date.now()-Math.max(lastMut,t0);
      if(location.href!==before)return res(true);
      if(mutated&&!busy&&quietFor>=35)return res(true);
      if(Date.now()-t0>(busy?1500:400))return res(mutated);
      setTimeout(tick,15);};
    setTimeout(tick,15);});
  obs.disconnect();
  const did=changed;
  const pressed=h.getAttribute('aria-pressed')??h.getAttribute('aria-checked');
  const checked=/^(checkbox|radio)$/.test(h.type||'')?' (checked='+h.checked+')'
    :pressed!=null?' (pressed='+pressed+')':'';
  return 'clicked '+els[0].n+checked+
    (did||checked?'':' (no page change seen)')+'\n'+document.title+' | '+location.href+
    '\n'+(document.body?document.body.innerText.slice(0,600):'');})()
"""#)
        if result.hasPrefix("not found") || result.hasPrefix("ambiguous") {
            return result + "\nbrowser_read to see the exact labels, then click the exact text or use the keyboard (Tab/Enter)."
        }
        if result.contains("(navigating)") {
            for poll in 0..<80 {
                guard let state = try? await eval(pageStateJs) else {
                    try await Task.sleep(nanoseconds: 50_000_000); continue
                }
                if pageReady(state, before: before, poll: poll) { break }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            return result + "\n" + (try await read())
        }
        return result
    }

    static func type(_ text: String, into label: String?) async throws -> String {
        // Same scored field match + React-safe set + verify as shared/perf.js.
        try await eval(#"""
(()=>{const norm=s=>{const k=String(s??'').trim().replace(/[\uFE0F\u{1F3FB}-\u{1F3FF}]/gu,'');return {'✕':'close','✖':'close','×':'close','✗':'close','✘':'close','☰':'menu','▶':'play','⏵':'play','⏸':'pause','⏹':'stop','⏭':'next','⏮':'previous','🔍':'search','⚙':'settings','🏠':'home','⌂':'home','⬇':'download','⬆':'upload','🗑':'delete','✏':'edit','✎':'edit','⋯':'more','…':'more','⋮':'more','♥':'like','❤':'like','★':'favorite','☆':'favorite','🔒':'lock','🔓':'unlock','👁':'show','🙈':'hide','🎤':'microphone','🔊':'volume','🔇':'mute','⛶':'fullscreen','⎙':'print','↻':'refresh','⟳':'refresh','🔗':'link','📷':'camera','➕':'add','+':'add','➖':'remove','−':'remove','✓':'check','✔':'check','←':'back','→':'next','↑':'up','↓':'down','💾':'save','📋':'paste','✂':'cut','↩':'undo','↪':'redo','⌫':'backspace','⌦':'delete','⎋':'escape','↵':'enter','⭐':'favorite','🔎':'search','❌':'close','🛒':'cart','🔔':'notifications','✉':'email','📧':'email','📞':'call','📅':'calendar','⏰':'clock','💬':'messages','👤':'profile','📍':'location','🎵':'music','🔙':'back','🖨':'print','📤':'share','⏩':'forward','⏪':'rewind','🔁':'repeat','🔀':'shuffle','📁':'folder','📂':'folder','📄':'file','⚠':'warning','ℹ':'info','ⓘ':'info','👍':'like','👎':'dislike','🛑':'stop','⛔':'stop','✚':'add','＋':'add','－':'remove','🔕':'mute','📸':'camera','🎥':'video','📌':'pin','📎':'attach','🔖':'bookmark','🏡':'home','🔑':'password','🗝':'password','📥':'inbox','⏏':'eject','🔄':'refresh','♻':'recycle','✅':'check','☑':'check','➡':'next','⬅':'back','🔼':'up','🔽':'down','◀':'previous','⏯':'play','❓':'help','❗':'warning','📝':'edit','🖊':'edit','🌐':'web','🛠':'settings','🔧':'settings','👥':'people','📢':'notifications','🎧':'audio','⌨':'keyboard','🖱':'mouse','📩':'email','📨':'email','📦':'orders','🛍':'shop','💳':'payment','🏷':'tag','🎁':'rewards','💡':'tip','⏺':'record','🔴':'record','🌙':'night','🔆':'brightness','🔅':'dim','✈':'flight','🚫':'block','👆':'up','👇':'down','👈':'left','👉':'right','✋':'stop','🎙':'microphone','🖥':'display','💻':'computer','📱':'phone','☎':'call','🧭':'navigate','🛎':'notifications','⏲':'timer','🟢':'online','📊':'dashboard','📈':'chart','📉':'chart','🎬':'video','🔋':'battery','📶':'signal','🧾':'receipt','🗓':'calendar','📆':'calendar','🔌':'power','🔥':'trending','✨':'sparkles','🆕':'new','↖':'top left','↗':'top right','↘':'bottom right','↙':'bottom left','🗺':'map','🌍':'web','☀':'brightness','🔉':'volume','🔈':'volume','📹':'video','📺':'tv','🖼':'photo','🎨':'theme','📰':'news','💼':'work','💰':'money','🧮':'calculator','⏳':'wait','⌛':'wait','❎':'close','⚪':'offline','▲':'up','▼':'down','🔂':'repeat','📴':'off','🚪':'exit','🛟':'help','🏆':'rewards','🪟':'window','🎶':'music','📻':'radio','🔐':'lock','💌':'email','🗞':'news','🏦':'bank','💸':'payment','🔢':'numbers','🆗':'ok','➗':'divide','❔':'help','❕':'warning','🧺':'basket','🕒':'clock','🗂':'folder','🎫':'ticket','🎟':'ticket','🛡':'security','🧩':'extensions','🎯':'target','🆓':'free','🔝':'top','🔜':'soon','🆙':'up','🆒':'cool','🆔':'id','🅿':'parking','🆘':'sos','🆚':'versus','🏢':'office','🏫':'school','🏥':'hospital','🏨':'hotel','🏪':'store','🚗':'car','🚕':'taxi','🚌':'bus','🚆':'train','🚀':'launch','🚲':'bike','🏃':'run','🍔':'food','☕':'coffee','🎂':'birthday','🎉':'celebrate','🎮':'games','🎲':'random','🔦':'flashlight','🪙':'coin','💵':'cash','📬':'mailbox','🗳':'vote','🖌':'paint','📇':'contacts','🖇':'attach','🗃':'archive','🗄':'archive','🔨':'tools','⚖':'balance','⛓':'link','🧰':'tools','🧲':'magnet','🔬':'science','🔭':'telescope','📡':'wifi','💉':'medical','💊':'medicine','🩺':'doctor','🛗':'elevator','🪞':'mirror','🛏':'sleep','🪑':'chair','🚽':'toilet','🚿':'shower','🛁':'bath','🧹':'clean','🧼':'soap','🏧':'atm','♿':'accessibility','🚻':'restroom','🛂':'passport','🛄':'baggage','🚸':'children','🚳':'no bikes','🚭':'no smoking','📵':'no phone','🔞':'adult','↕':'up down','↔':'left right','🔃':'refresh','🔚':'end','🔛':'on','🎦':'cinema','📳':'vibrate','🟰':'equals','♾':'infinity','💱':'currency','💲':'money','⚕':'medical','🔱':'trident','📛':'badge','🔰':'beginner','⭕':'circle','©':'copyright','®':'registered','™':'trademark','🔟':'ten','🔠':'uppercase','🔡':'lowercase','🔣':'symbols','🔤':'letters','🅰':'a','🆎':'ab','🅱':'b','🆑':'clear','🆖':'ng','🅾':'o','🟠':'orange','🟡':'yellow','🔵':'blue','🟣':'purple','🟤':'brown','⚫':'black','⬛':'black','⬜':'white','🔶':'diamond','🔷':'diamond','🔺':'up','🔻':'down','💠':'diamond','🔘':'radio','⚽':'football','🏀':'basketball','🎸':'music','🧯':'extinguisher','📏':'ruler','🧪':'test','🧬':'dna','🛋':'sofa','🧴':'lotion','🪧':'sign','🚮':'trash','🚰':'water','🚹':'men','🚺':'women','🚼':'baby','🚾':'toilet','🛃':'customs','🛅':'luggage','⌚':'watch','⏱':'timer','🕰':'clock','🌡':'temperature','☂':'umbrella','🧳':'luggage','🎒':'backpack','👓':'glasses','🕶':'sunglasses','🧢':'cap','👕':'shirt','👟':'shoes','👜':'bag','🎓':'education','🏋':'gym','🧘':'yoga','🚴':'cycling','🏊':'swimming','🎾':'tennis','🏸':'badminton','🏏':'cricket','🥊':'boxing','♟':'chess','🃏':'cards','🎭':'theatre','🎼':'music','🎹':'piano','🥁':'drums','🎺':'trumpet','🎻':'violin','📽':'projector','🎞':'film','📟':'pager','📠':'fax','🕯':'candle','🪔':'lamp','💴':'money','💶':'money','💷':'money','🧻':'tissue','🪥':'toothbrush','🪒':'razor','🧽':'sponge','🧸':'teddy','🎈':'balloon','🎊':'celebrate','🥇':'gold','🏅':'medal','🎖':'medal','🎗':'ribbon','🎪':'circus','🤹':'juggle','🩰':'ballet','🧦':'socks','🧤':'gloves','🧣':'scarf','👗':'dress','👔':'tie','👠':'heels','🥾':'boots','🩴':'sandals','🎩':'hat','👑':'crown','💍':'ring','💎':'diamond','🧵':'thread','🪡':'needle','🧶':'yarn','🪢':'knot','🪜':'ladder','🧱':'brick','🪨':'rock','🪵':'wood','🛖':'hut','🏕':'camp','🏖':'beach','🏝':'island','🏜':'desert','🏔':'mountain','🌋':'volcano','🏞':'park','🌅':'sunrise','🌇':'sunset','🌃':'night','🌌':'galaxy','🌠':'star','☄':'comet','🌈':'rainbow','⛈':'storm','🌧':'rain','🌨':'snow','❄':'snow','☃':'snowman','⛄':'snowman','🌊':'wave','💧':'water'}[k]?.split(' ').map(t=>t.length<=3||/^(news|plus|yes|this|gas|bus|lens|atlas|canvas|alias|bias|chaos|iris|shoes|does|goes|toes|series|species|status|likes|loves|hates|follows|subscribes|unsubscribes|shares|saves|deletes|removes|blocks|reports|mutes|unmutes|favorites|favourites|bookmarks|followers|subscribers)$/.test(t)||/(?:ss|us|is)$/.test(t)?t:/(?:sses|xes|zes|ches|shes)$/.test(t)?t.slice(0,-2):t.endsWith('s')?t.slice(0,-1):t).join(' ')||k.toLowerCase().normalize('NFKC').normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/ß/g,'ss').replace(/æ/g,'ae').replace(/œ/g,'oe').replace(/ø/g,'o').replace(/đ/g,'d').replace(/ł/g,'l').replace(/þ/g,'th').replace(/ð/g,'d').replace(/ħ/g,'h').replace(/ŧ/g,'t').replace(/ı/g,'i').replace(/ŋ/g,'n').replace(/(\p{L})['’](\p{L})/gu,'$1$2').replace(/&/g,' and ').replace(/[^\p{L}\p{N}]+/gu,' ').trim().split(' ').map(t=>({zero:'0',one:'1',two:'2',three:'3',four:'4',five:'5',six:'6',seven:'7',eight:'8',nine:'9',ten:'10',eleven:'11',twelve:'12',thirteen:'13',fourteen:'14',fifteen:'15',sixteen:'16',seventeen:'17',eighteen:'18',nineteen:'19',twenty:'20',thirty:'30',forty:'40',fifty:'50',sixty:'60',seventy:'70',eighty:'80',ninety:'90',first:'1',second:'2',third:'3',fourth:'4',fifth:'5',sixth:'6',seventh:'7',eighth:'8',ninth:'9',tenth:'10',eleventh:'11',twelfth:'12',thirteenth:'13',fourteenth:'14',fifteenth:'15',sixteenth:'16',seventeenth:'17',eighteenth:'18',nineteenth:'19',twentieth:'20'})[t]||t.replace(/^(\d+)(?:st|nd|rd|th)$/,'$1')).filter((t,i,a)=>a.length<2||!/^(percent|rupees?|dollars?|rs|inr|usd|euros?|pounds?|yen|yuan)$/.test(t)).map(t=>t.length<=3||/^(news|plus|yes|this|gas|bus|lens|atlas|canvas|alias|bias|chaos|iris|shoes|does|goes|toes|series|species|status|virus|focus|bonus|campus|octopus|walrus|citrus|corpus|genus|opus|lotus|sinus|radius|cactus|fungus|nucleus|syllabus|stimulus|apparatus|consensus|census|diagnosis|crisis|thesis|analysis|emphasis|hypothesis|synopsis|oasis|ellipsis|metropolis|acropolis|parenthesis|likes|loves|hates|follows|subscribes|unsubscribes|shares|saves|deletes|removes|blocks|reports|mutes|unmutes|favorites|favourites|bookmarks|followers|subscribers)$/.test(t)||/(?:ss|us|is)$/.test(t)?t:/(?:sses|xes|zes|ches|shes)$/.test(t)?t.slice(0,-2):t.endsWith('s')?t.slice(0,-1):t).join(' ')};const bd=(c,i)=>!c[i]||c[i]===' '||!/^[a-z0-9]$/.test(c[i]);const wh=(c,q)=>{for(let i=c.indexOf(q);i>=0;i=c.indexOf(q,i+1))if((i===0||c[i-1]===' ')&&bd(c,i+q.length))return true;return false;};const collect=sel=>{const out=[],seen=new Set();const walk=root=>{root.querySelectorAll(sel).forEach(e=>{if(!seen.has(e)){seen.add(e);out.push(e)}});root.querySelectorAll('*').forEach(e=>{if(e.shadowRoot)walk(e.shadowRoot)})};walk(document);return out;};
  const w=norm(\#(quoted(label ?? "")));
  const text=\#(quoted(text));
  const editable=e=>e&&(/^(INPUT|TEXTAREA)$/.test(e.tagName)&&!/^(checkbox|radio|file|submit|button|hidden|image|reset)$/.test(e.type||'')
    ||e.isContentEditable)&&!e.disabled&&!e.readOnly;
  const vis=e=>{const r=e.getBoundingClientRect();const s=getComputedStyle(e);
    return r.width>1&&r.height>1&&s.display!=='none'&&s.visibility!=='hidden';};
  let f=null;
  if(w){const lab=e=>{const l=(()=>{const el=e.labels&&e.labels[0];
        if(!el)return '';const c=el.cloneNode(true);
        c.querySelectorAll('input,select,textarea,button').forEach(x=>x.remove());
        return c.textContent;})();
      const by=(e.getAttribute('aria-labelledby')||'').split(/\s+/)
        .map(id=>{const t=id&&document.getElementById(id);return t&&t.textContent;})
        .filter(Boolean).join(' ');
      // Weak names: autocomplete/type must not tie an exact label
      // (type=email made "Email" vs "Email address" ambiguous again).
      const kind=/^(email|tel|url|search|number|date|time)$/.test(e.type||'')?e.type:'';
      return {names:[e.getAttribute('aria-label'),by,l,e.placeholder,e.name,e.id]
        .filter(Boolean).map(norm),
        weak:[e.getAttribute('autocomplete'),kind].filter(Boolean).map(norm)};};
    // Word bands only: mid-word contains typed into "username" for "name".
    // Each name scored alone, like browser_click: joining them made an
    // exact "Email" field tie with "Email address" and refuse both.
    const scored=collect('input,textarea,select,[contenteditable],[role=textbox],[role=searchbox],[role=combobox]')
      .filter(e=>editable(e)||e.type==='password'||(e.tagName==='SELECT'&&!e.disabled))
      .map(e=>{const L=lab(e);
        const score=n=>n===w?100:n.startsWith(w)&&bd(n,w.length)
          ?84-Math.min(9,(n.length-w.length)/12):wh(n,w)?72:0;
        const s=Math.max(0,...L.names.map(score),
          ...L.weak.map(n=>Math.min(72,score(n))));
        return{e,s};}).filter(o=>o.s>=72&&vis(o.e)).sort((a,b)=>b.s-a.s);
    // Two equally-good fields (billing vs shipping Email): typing into a
    // guessed one is worse than saying so, like ambiguous browser_click.
    if(scored[1]&&scored[1].s>=scored[0].s-2){
      const r1=scored[0].e.getBoundingClientRect(),r2=scored[1].e.getBoundingClientRect();
      if(Math.hypot(r1.left-r2.left,r1.top-r2.top)>80)
        return 'ambiguous: two fields match "'+w+'" — click the right one first, then browser_type with no field';}
    f=scored.length?scored[0].e:null;
    if(f&&f.type==='password')
      return 'error: that is a password field — ask the user to type it themselves';
    if(!f)return 'not found: field '+\#(quoted(label ?? ""));}
  else f=document.activeElement&&document.activeElement.type==='password'
    ?document.activeElement
    :editable(document.activeElement)||document.activeElement?.tagName==='SELECT'
    ?document.activeElement:null;
  if(f&&f.type==='password')
    return 'error: that is a password field — ask the user to type it themselves';
  if(!f)return 'no field found — click the field first';
  f.focus();f.scrollIntoView({block:'center'});
  if(f.tagName==='SELECT'){
    const opts=[...f.options].filter(o=>!o.disabled);
    const t=norm(text);
    const scored=opts.map(o=>{const n=norm(o.text),v=norm(o.value);
      const s=n===t||v===t?100:t&&n.startsWith(t)&&bd(n,t.length)?84:t&&wh(n,t)?72:0;
      return{o,s};}).filter(x=>x.s>=72).sort((a,b)=>b.s-a.s);
    if(!scored.length)
      return 'error: no option "'+text+'" — options: '+
        opts.slice(0,20).map(o=>o.text.trim()).join(' | ');
    if(scored[1]&&scored[1].s>=scored[0].s-2)
      return 'ambiguous: options "'+scored[0].o.text.trim()+'" and "'+
        scored[1].o.text.trim()+'" both match — use the exact option name';
    f.value=scored[0].o.value;
    f.dispatchEvent(new Event('input',{bubbles:true}));
    f.dispatchEvent(new Event('change',{bubbles:true}));
    const got=f.options[f.selectedIndex];
    return got&&got.value===scored[0].o.value
      ?'selected: '+got.text.trim()
      :'error: dropdown did not take "'+text+'"';}
  // Programmatic set bypasses maxlength (real typing stops there): mimic
  // typing and say partial, or the form later rejects text we claimed typed.
  const capped=f.maxLength>0&&text.length>f.maxLength
    ?text.slice(0,f.maxLength):text;
  const set=v=>{const proto=f.tagName==='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto,'value').set.call(f,v);
    f.dispatchEvent(new Event('input',{bubbles:true}));
    f.dispatchEvent(new Event('change',{bubbles:true}));};
  if(f.isContentEditable){f.focus();document.execCommand('selectAll');
    document.execCommand('insertText',false,text);
    // Shadow-DOM editors: execCommand acts on the host document selection.
    if(String(f.innerText??'').trim()!==text.trim()){
      f.textContent=text;
      f.dispatchEvent(new Event('input',{bubbles:true}));}}
  else set(capped);
  let got=String(f.value??f.innerText??'');
  if((got!==capped||f.type==='email'||f.type==='url')&&f.tagName==='INPUT'){
    // "24 Dec 2026" / "2:30 pm" / "1,000": convert what is unambiguous,
    // refuse the rest with the format instead of a vague mismatch.
    // 24/12/2026 is dd/mm in most of the world; only when unambiguous.
    // "tomorrow" / "today" is how people say a date out loud.
    const rel=text.trim().toLowerCase();
    // "next monday" / "in 3 days" / "day after tomorrow" (JS parity).
    const relDate=rel.replace(/\s+\d{1,2}[:.]\d{2}\s*(am|pm)?$/,'');
    const relM=relDate.match(/^(?:in (\d{1,3}) days?|(\d{1,3}) days? ago)$/);
    const relW=relDate.match(/^(?:in (\d{1,2}) weeks?|(\d{1,2}) weeks? ago)$/);
    const relExtra=relDate==='next week'?7:relDate==='last week'?-7
      :relDate==='next month'?30:relDate==='last month'?-30
      :relW?(relW[1]!=null?+relW[1]*7:-+relW[2]*7):null;
    const relDay=relDate.match(/^(?:next |this |on )?(sun|sunday|mon|monday|tue|tues|tuesday|wed|wednesday|thu|thur|thurs|thursday|fri|friday|sat|saturday)$/);
    const relD={today:0,tomorrow:1,yesterday:-1,'day after tomorrow':2}[relDate]
      ??(relM?(relM[1]!=null?+relM[1]:-+relM[2]):relExtra);
    const relIso=relD!=null||relDay?(()=>{const t2=new Date();
      if(relDay){const want={sun:0,sunday:0,mon:1,monday:1,tue:2,tues:2,
          tuesday:2,wed:3,wednesday:3,thu:4,thur:4,thurs:4,thursday:4,
          fri:5,friday:5,sat:6,saturday:6}[relDay[1]];
        t2.setDate(t2.getDate()+((want-t2.getDay()+7)%7||7));}
      else t2.setDate(t2.getDate()+relD);
      return t2.getFullYear()+'-'+String(t2.getMonth()+1).padStart(2,'0')+
        '-'+String(t2.getDate()).padStart(2,'0');})():null;
    const dm=text.match(/^(\d{1,2})[/-](\d{1,2})[/-](\d{4}|\d{2})$/);
    const dmy=dm&&+dm[1]>12&&+dm[2]>=1&&+dm[2]<=12
      ?(dm[3].length===2?'20'+dm[3]:dm[3])+'-'+dm[2].padStart(2,'0')+'-'+dm[1].padStart(2,'0'):null;
    const d=/[a-z]/i.test(text)?new Date(text.replace(/(\d)(st|nd|rd|th)\b/gi,'$1')):null;
    const iso=d&&!isNaN(d)?d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')+
      '-'+String(d.getDate()).padStart(2,'0'):null;
    const tm=text.match(/^(1[0-2]|0?[1-9])(?:[:.]([0-5]\d))?\s*(am|pm)$/i);
    // "half past 2" / "quarter to 3" / "2 o'clock" (JS parity).
    const spokenT=(()=>{const s=rel.replace(/\s+/g,' ');
      const HW={one:1,two:2,three:3,four:4,five:5,six:6,seven:7,eight:8,nine:9,ten:10,eleven:11,twelve:12};
      let m=s.match(/^(half|quarter) (past|to) (1[0-2]|0?[1-9]|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)(\s*(am|pm))?$/);
      if(m){let h=(HW[m[3]]||+m[3])%12+(m[5]==='pm'?12:0);
        const mins=m[1]==='half'?30:15;
        const total=m[2]==='past'?h*60+mins:h*60-mins;
        const t=((total%1440)+1440)%1440;
        return String(Math.floor(t/60)).padStart(2,'0')+':'+
          String(t%60).padStart(2,'0');}
      m=s.match(/^(1[0-2]|0?[1-9]|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve) o'?clock(\s*(am|pm))?$/);
      if(m)return String(((HW[m[1]]||+m[1])%12)+(m[3]==='pm'?12:0)).padStart(2,'0')+':00';
      return null;})();
    const t24=text.match(/^([01]?\d|2[0-3])[:.]([0-5]\d)(?::[0-5]\d)?$/);
    const ym=text.match(/^(\d{4})[/-](\d{1,2})[/-](\d{1,2})$/);
    const ymd=ym&&+ym[2]>=1&&+ym[2]<=12&&+ym[3]>=1&&+ym[3]<=31
      ?ym[1]+'-'+ym[2].padStart(2,'0')+'-'+ym[3].padStart(2,'0'):null;
    // "20261224" basic ISO is how dates arrive from other systems.
    const basic=text.match(/^(\d{4})(\d{2})(\d{2})$/);
    const basicIso=basic&&+basic[2]>=1&&+basic[2]<=12&&+basic[3]>=1&&+basic[3]<=31
      ?basic[1]+'-'+basic[2]+'-'+basic[3]:null;
    const my=text.match(/^(0?[1-9]|1[0-2])[/-](\d{4})$/);
    // datetime-local: "24/12/2026 2:30 pm" / "24 Dec 2026 14:30" —
    // only when day/month order is unambiguous, like date above.
    const dt=text.match(/^(\d{1,2})[/-](\d{1,2})[/-](\d{4})[ T]+(\d{1,2}):([0-5]\d)\s*(am|pm)?$/i);
    const dtDate=dt?(+dt[1]>12&&+dt[2]<=12?dt[3]+'-'+dt[2].padStart(2,'0')+'-'+dt[1].padStart(2,'0')
      :+dt[2]>12&&+dt[1]<=12?dt[3]+'-'+dt[1].padStart(2,'0')+'-'+dt[2].padStart(2,'0'):null):null;
    const dtTime=dt?(dt[6]?String((+dt[4]%12)+(dt[6].toLowerCase()==='pm'?12:0)).padStart(2,'0')
      :dt[4].padStart(2,'0'))+':'+dt[5]:null;
    const dtRel=relIso&&text.match(/(\d{1,2})[:.]([0-5]\d)\s*(am|pm)?\s*$/i);
    const dtIso=dtRel?relIso+'T'+String(dtRel[3]?(+dtRel[1]%12)+
        (dtRel[3].toLowerCase()==='pm'?12:0):+dtRel[1]).padStart(2,'0')+
        ':'+dtRel[2]
      :dtDate&&dtTime?dtDate+'T'+dtTime
      :iso&&d&&/\d{1,2}:\d{2}/.test(text)?iso+'T'+String(d.getHours()).padStart(2,'0')+
        ':'+String(d.getMinutes()).padStart(2,'0'):null;
    const COLORS={red:'#ff0000',green:'#008000',blue:'#0000ff',black:'#000000',
      white:'#ffffff',yellow:'#ffff00',orange:'#ffa500',purple:'#800080',
      pink:'#ffc0cb',brown:'#a52a2a',gray:'#808080',grey:'#808080',
      cyan:'#00ffff',magenta:'#ff00ff',lime:'#00ff00',navy:'#000080',
      teal:'#008080',maroon:'#800000',olive:'#808000',silver:'#c0c0c0',gold:'#ffd700',
      darkblue:'#00008b',lightblue:'#add8e6',darkgreen:'#006400',
      lightgreen:'#90ee90',darkred:'#8b0000',hotpink:'#ff69b4',
      skyblue:'#87ceeb',crimson:'#dc143c',coral:'#ff7f50',
      salmon:'#fa8072',khaki:'#f0e68c',beige:'#f5f5dc',ivory:'#fffff0',
      lavender:'#e6e6fa',violet:'#ee82ee',indigo:'#4b0082',
      turquoise:'#40e0d0',aqua:'#00ffff',fuchsia:'#ff00ff',
      limegreen:'#32cd32',slategray:'#708090',royalblue:'#4169e1',
      forestgreen:'#228b22',chocolate:'#d2691e',tomato:'#ff6347',
      orchid:'#da70d6',plum:'#dda0dd',sienna:'#a0522d',tan:'#d2b48c'};
    const rgb=text.match(/^rgb\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*\)$/i);
    const hex=text.match(/^#?([0-9a-f]{3}|[0-9a-f]{6})$/i);
    const color=COLORS[text.trim().toLowerCase().replace(/\s+/g,'')]
      ||(rgb?'#'+rgb.slice(1).map(v=>Math.min(255,+v).toString(16).padStart(2,'0')).join('')
      :hex?'#'+(hex[1].length===3?hex[1].split('').map(c=>c+c).join(''):hex[1]).toLowerCase():null);
    const wk=text.match(/^week\s*(\d{1,2})(?:\s*of)?\s*(\d{4})$/i)
      ||text.match(/^(\d{4})\s*week\s*(\d{1,2})$/i);
    const wkY=wk?(wk[1].length===4?wk[1]:wk[2]):null;
    const wkN=wk?(wk[1].length===4?wk[2]:wk[1]):null;
    const isoWeek=(ds)=>{const t2=new Date(ds+'T12:00:00');
      const day=(t2.getDay()+6)%7;t2.setDate(t2.getDate()-day+3);
      const y=t2.getFullYear();const first=new Date(y,0,4);
      const fd=(first.getDay()+6)%7;first.setDate(first.getDate()-fd+3);
      const w=1+Math.round((t2-first)/(7*864e5));
      return y+'-W'+String(w).padStart(2,'0');};
    const week=wk&&+wkN>=1&&+wkN<=53?wkY+'-W'+String(+wkN).padStart(2,'0')
      :(relIso||dmy||ymd||basicIso||iso)?isoWeek(relIso||dmy||ymd||basicIso||iso):null;
    const num=(()=>{let s=text.trim();
      // "1.5 lakh" / "50k" / "2 million": the amount people say out loud.
      const mag=s.match(/^[₹$€£]?\s*([+-]?[\d,]*\.?\d+)\s*(lakhs?|crores?|k|thousand|million|billion)(\s*(rupees?|rs\.?|inr))?$/i);
      const fr=s.match(/^([+-]?\d+)\/(\d+)$/);
      if(fr&&+fr[2])return String(Math.round(+fr[1]/+fr[2]*1e6)/1e6);
      // "fifty" / "two thousand" / "five hundred": said, not typed.
      const wn=(()=>{const W={zero:0,one:1,two:2,three:3,four:4,five:5,six:6,seven:7,eight:8,nine:9,ten:10,eleven:11,twelve:12,thirteen:13,fourteen:14,fifteen:15,sixteen:16,seventeen:17,eighteen:18,nineteen:19,twenty:20,thirty:30,forty:40,fifty:50,sixty:60,seventy:70,eighty:80,ninety:90};
        let toks=s.toLowerCase().replace(/-/g,' ').split(/\s+/).filter(x=>x&&x!=='and');
        let sign=1;
        if(toks[0]==='minus'||toks[0]==='negative'){sign=-1;toks=toks.slice(1);}
        toks=toks.filter(x=>!/^(percent|rupees?|dollars?|rs|inr|usd|euros?|pounds?)$/.test(x));
        const dot=toks.indexOf('point');
        const fracToks=dot>=0?toks.slice(dot+1):[];
        if(dot>=0)toks=toks.slice(0,dot);
        if((toks[0]==='a'||toks[0]==='an')&&toks.length>1)toks[0]='one';
        if(!toks.length||!toks.every(x=>W[x]!=null||/^(hundred|thousand|lakh|crore|million|billion)$/.test(x)))return null;
        let total=0,cur=0;
        for(const x of toks){if(W[x]!=null)cur+=W[x];
          else if(x==='hundred')cur=(cur||1)*100;
          else{total+=(cur||1)*{thousand:1e3,lakh:1e5,million:1e6,crore:1e7,billion:1e9}[x];cur=0;}}
        let out=total+cur;
        if(fracToks.length){if(!fracToks.every(x=>W[x]!=null&&W[x]<10))return null;
          out+=+('0.'+fracToks.map(x=>W[x]).join(''));}
        return String(sign*out);})();
      if(wn!=null)return wn;
      if(mag){const mult={lakh:1e5,lakhs:1e5,crore:1e7,crores:1e7,k:1e3,
          thousand:1e3,million:1e6,billion:1e9}[mag[2].toLowerCase()];
        return String(Math.round(parseFloat(mag[1].replace(/,/g,''))*mult*100)/100);}
      s=s
        .replace(/\s*(percent|%)$/i,'')
        .replace(/\s*(rupees?|rs\.?|inr)$/i,'').replace(/\/-$/,'');
      const neg=/^\(.*\)$/.test(s);
      s=s.replace(/[₹$€£¥,\s()]/g,'');
      return neg&&s&&!s.startsWith('-')?'-'+s:s;})();
    const urlConv=(()=>{const s=text.trim()
      .replace(/\s+dot\s+/gi,'.').replace(/\s+slash\s+/gi,'/')
      .replace(/\s+/g,'');
      if(/^https?:\/\//i.test(s))return s;
      if(/^localhost([:\/?#]|$)/i.test(s))return 'http://'+s;
      return /^[^\s]+\.[^\s]+$/.test(s)?'https://'+s:null;})();
    const conv=f.type==='date'?(relIso||dmy||ymd||basicIso||iso)
      :f.type==='month'?((ymd||basicIso)?(ymd||basicIso).slice(0,7):my?my[2]+'-'+my[1].padStart(2,'0')
        :(relIso||iso)?(relIso||iso).slice(0,7):null)
      :f.type==='week'?week
      // "john at gmail dot com" is how an address is said out loud.
      :f.type==='email'?text.trim().replace(/[\[(]\s*at\s*[\])]/gi,'@')
          .replace(/[\[(]\s*dot\s*[\])]/gi,'.').replace(/\s+at\s+/gi,'@')
          .replace(/\s+dot\s+/gi,'.').replace(/\s+underscore\s+/gi,'_')
          .replace(/\s+hyphen\s+/gi,'-').replace(/\s+/g,'')
      :f.type==='url'?urlConv
      :f.type==='datetime-local'?dtIso
      :f.type==='time'?(rel==='noon'?'12:00':rel==='midnight'?'00:00'
        :spokenT?spokenT
        :tm?String((+tm[1]%12)+(tm[3].toLowerCase()==='pm'?12:0))
          .padStart(2,'0')+':'+(tm[2]||'00')
        :t24?t24[1].padStart(2,'0')+':'+t24[2]:null)
      :f.type==='color'?color
      // "₹1,00,000" / "$500" / "50%": the amount, not the decoration.
      :f.type==='number'||f.type==='range'?num:null;
    if(conv){set(conv);got=String(f.value??'');
      if(got===conv)return 'typed: '+got.slice(0,120);}}
  if(got===capped&&capped!==text)
    return 'partial: field holds first '+capped.length+
      ' chars (maxlength '+f.maxLength+'), the rest was not typed';
  const hint={date:'YYYY-MM-DD',time:'HH:MM (24h)',month:'YYYY-MM',
    week:'YYYY-Www','datetime-local':'YYYY-MM-DDTHH:MM',number:'a number',
    color:'#rrggbb'}[f.type];
  return (got===text||(f.isContentEditable&&got.trim()===text.trim()))?'typed: '+got.trim().slice(0,120)
    :'error: field now holds "'+got.slice(0,80)+'", not the text sent'+
      (hint?' — this '+f.type+' field needs '+hint:'');})()
"""#)
    }

    private static func quoted(_ s: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [s])
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }
}
