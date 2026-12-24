import Foundation

/// Exact web control through Chrome DevTools Protocol: read and click page elements by
/// structure, not pixels. Uses a dedicated Chrome profile so the debug port always opens.
enum Browser {
    private static let port = 9222

    private static func targets() async -> [[String: Any]]? {
        let url = URL(string: "http://127.0.0.1:\(port)/json/list")!
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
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

    private static func socket() async throws -> URLSessionWebSocketTask {
        for attempt in 0..<20 {
            if let page = await targets()?.first(where: { ($0["type"] as? String) == "page" }),
               let ws = page["webSocketDebuggerUrl"] as? String, let url = URL(string: ws) {
                let task = URLSession.shared.webSocketTask(with: url)
                task.resume()
                return task
            }
            if attempt == 0 { launch() }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw ActionError("Chrome did not open. Is Google Chrome installed?")
    }

    /// Runs JS in the page, returns its string result.
    static func eval(_ js: String) async throws -> String {
        let task = try await socket()
        defer { task.cancel(with: .goingAway, reason: nil) }
        let request: [String: Any] = ["id": 1, "method": "Runtime.evaluate",
            "params": ["expression": js, "returnByValue": true, "awaitPromise": true]]
        let data = try JSONSerialization.data(withJSONObject: request)
        try await task.send(.string(String(decoding: data, as: UTF8.self)))
        for _ in 0..<50 {
            let message = try await task.receive()
            guard case .string(let text) = message,
                  let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                  (json["id"] as? Int) == 1 else { continue }
            let result = (json["result"] as? [String: Any])?["result"] as? [String: Any]
            if let value = result?["value"] as? String { return value }
            if let desc = result?["description"] as? String { throw ActionError(desc) }
            return "done"
        }
        throw ActionError("Browser did not answer")
    }

    /// Only http/https may be navigated to. A javascript: or file: URL set
    /// via location.href would run in the page or read local files, so it
    /// is refused here in code, same as Linux/Windows browser_open.
    static func webURL(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) != nil,
           trimmed.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) == nil {
            return nil
        }
        let full = trimmed.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil
            ? trimmed : "https://" + trimmed
        guard let url = URL(string: full), let host = url.host, !host.isEmpty else { return nil }
        return full
    }

    static func open(_ url: String) async throws -> String {
        guard let full = webURL(url) else {
            throw ActionError("Only http and https links can be opened")
        }
        _ = try await eval("location.href = \(quoted(full)); 'opening'")
        // Poll until the page is usable instead of a fixed 2.5s wait.
        for _ in 0..<20 {
            try await Task.sleep(nanoseconds: 200_000_000)
            if let state = try? await eval("document.readyState"),
               state == "interactive" || state == "complete" { break }
        }
        return try await read()
    }

    static func read() async throws -> String {
        try await eval("""
        (() => {
          const els = [...document.querySelectorAll('a,button,input,textarea,select,[role=button]')]
            .filter(e => e.offsetParent !== null)
            .map(e => (e.innerText || e.value || e.getAttribute('aria-label') || e.placeholder || '').trim().slice(0,60))
            .filter(Boolean).slice(0, 80);
          return document.title + ' | ' + location.href + '\\n' +
            document.body.innerText.slice(0, 3000) + '\\nClickable: ' + [...new Set(els)].join(' | ');
        })()
        """)
    }

    static func click(_ label: String) async throws -> String {
        let result = try await eval("""
        (() => {
          const want = \(quoted(label)).toLowerCase();
          const els = [...document.querySelectorAll('a,button,[role=button],input[type=submit],yt-button-shape button')];
          const name = e => (e.innerText || e.getAttribute('aria-label') || e.title || e.value || '').trim().toLowerCase();
          const hit = els.find(e => name(e) === want) || els.find(e => name(e).includes(want));
          if (!hit) return 'not found: ' + \(quoted(label));
          hit.scrollIntoView({block:'center'}); hit.click();
          return 'clicked: ' + name(hit);
        })()
        """)
        try await Task.sleep(nanoseconds: 400_000_000)
        return result
    }

    static func type(_ text: String, into label: String?) async throws -> String {
        try await eval("""
        (() => {
          const want = \(quoted(label ?? "")).toLowerCase();
          const fields = [...document.querySelectorAll('input,textarea,[contenteditable=true]')]
            .filter(e => e.offsetParent !== null);
          const name = e => (e.getAttribute('aria-label') || e.placeholder || e.name || '').toLowerCase();
          const field = want ? fields.find(e => name(e).includes(want)) : (document.activeElement?.matches('input,textarea,[contenteditable=true]') ? document.activeElement : fields[0]);
          if (!field) return 'no field found';
          field.focus();
          document.execCommand('selectAll', false, null);
          document.execCommand('insertText', false, \(quoted(text)));
          field.dispatchEvent(new Event('input', {bubbles:true}));
          return 'typed into ' + (name(field) || field.tagName);
        })()
        """)
    }

    private static func quoted(_ s: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [s])
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }
}
