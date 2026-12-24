import Foundation

/// Exact web control through Chrome DevTools Protocol: read and click page elements by
/// structure, not pixels. Uses a dedicated Chrome profile so the debug port always opens.
enum Browser {
    private static let port = 9222

    // /json/list was fetched on every eval; cache the page socket 4s.
    private static var cachedWS: (url: String, at: Date)?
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

    private static func socketURL() async throws -> URL {
        if let cached = cachedWS, Date().timeIntervalSince(cached.at) < 4,
           let url = URL(string: cached.url) {
            return url
        }
        for attempt in 0..<40 {
            if let page = await targets()?.first(where: { ($0["type"] as? String) == "page" }),
               let ws = page["webSocketDebuggerUrl"] as? String, let url = URL(string: ws) {
                cachedWS = (ws, Date())
                return url
            }
            if attempt == 0 { launch() }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw ActionError("Chrome did not open. Is Google Chrome installed?")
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
                if sent { task = nil; Browser.cachedWS = nil; throw ActionError("Browser connection lost") }
                task?.cancel(with: .goingAway, reason: nil)
                task = nil
                Browser.cachedWS = nil
                return try await roundTrip(js)
            }
        }

        private func roundTrip(_ js: String) async throws -> String {
            if task == nil {
                let t = URLSession.shared.webSocketTask(with: try await Browser.socketURL())
                t.resume()
                task = t
            }
            nextId += 1
            let id = nextId
            let request: [String: Any] = ["id": id, "method": "Runtime.evaluate",
                "params": ["expression": js, "returnByValue": true, "awaitPromise": true]]
            let data = try JSONSerialization.data(withJSONObject: request)
            sent = true
            try await task!.send(.string(String(decoding: data, as: UTF8.self)))
            for _ in 0..<50 {
                let message = try await task!.receive()
                guard case .string(let text) = message,
                      let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                      (json["id"] as? Int) == id else { continue }
                let result = (json["result"] as? [String: Any])?["result"] as? [String: Any]
                if let value = result?["value"] as? String { return value }
                if let desc = result?["description"] as? String { throw ActionError(desc) }
                return "done"
            }
            throw ActionError("Browser did not answer")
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
        let before = (try? await eval("location.href")) ?? ""
        _ = try await eval("location.href = \(quoted(full)); 'opening'")
        // Wait for the URL to actually change: polling readyState alone saw
        // the previous page 'complete' and returned it (Linux/Windows race).
        for _ in 0..<80 {
            try await Task.sleep(nanoseconds: 50_000_000)
            guard let state = try? await eval(
                "location.href + '|' + document.readyState + '|' + (document.body ? document.body.innerText.length : 0)")
            else { continue }
            let parts = state.split(separator: "|")
            if parts.count == 3, String(parts[0]) != before,
               parts[1] != "loading", (Int(parts[2]) ?? 0) > 0 { break }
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
        if label.trimmingCharacters(in: .whitespaces).isEmpty {
            return "error: browser_click needs a label"
        }
        let before = (try? await eval("location.href")) ?? ""
        // Same scored, visible-only, wait-for-change JS as shared/perf.js:
        // returns in ~50ms with verify text instead of a fixed 400ms sleep.
        let result = try await eval(#"""
        (async()=>{const norm=s=>String(s??'').toLowerCase().replace(/[^a-z0-9]+/g,' ').trim();
  const w=norm(\#(quoted(label)));
  if(!w)return 'error: no label given for browser_click';
  const vis=e=>{const r=e.getBoundingClientRect();if(r.width<2||r.height<2)return false;
    if(e.disabled||e.getAttribute('aria-disabled')==='true')return false;
    if(e.closest('[aria-hidden="true"]'))return false;
    const s=getComputedStyle(e);
    return s.display!=='none'&&s.visibility!=='hidden'&&+s.opacity>0.05;};
  const name=e=>norm(e.getAttribute('aria-label')||e.innerText||e.value||e.title||'');
  const score=c=>{if(!c)return 0;if(c===w)return 100;
    if(c.replace(/ /g,'')===w.replace(/ /g,''))return 98;
    const p=Math.min(9,(c.length-w.length)/12);
    if(c.startsWith(w))return 84-p;
    if((' '+c).includes(' '+w))return 72-p;
    const ws=w.split(' ');return ws.length>1&&ws.every(x=>(' '+c).includes(' '+x))?42:0;};
  const els=[...document.querySelectorAll('a,button,[role=button],[role=link],[role=tab],[role=menuitem],input[type=submit],input[type=button],summary')]
    .filter(vis).map(e=>({e,n:name(e),s:0})).map(o=>(o.s=score(o.n),o))
    .filter(o=>o.s>=42)
    .sort((a,b)=>{if(b.s!==a.s)return b.s-a.s;
      const inView=e=>{const r=e.getBoundingClientRect();
        return r.bottom>0&&r.top<innerHeight&&r.right>0&&r.left<innerWidth?0:1;};
      return inView(a.e)-inView(b.e)||
        (a.e.getBoundingClientRect().width*a.e.getBoundingClientRect().height)
        -(b.e.getBoundingClientRect().width*b.e.getBoundingClientRect().height);});
  if(!els.length)return 'not found: '+\#(quoted(label));
  const h=els[0].e,href=h.href||'';
  h.scrollIntoView({block:'center'});
  const before=location.href;
  let mutated=false,lastMut=0;
  const obs=new MutationObserver(()=>{mutated=true;lastMut=Date.now();});
  obs.observe(document.body,{subtree:true,childList:true,attributes:true,characterData:true});
  h.focus&&h.focus();h.click();
  if(h.hasAttribute('download')||h.target==='_blank'||
      /\.(pdf|zip|txt|csv|docx?|xlsx?|png|jpe?g|mp[34]|exe|dmg|deb)(\?|$)/i.test(href))
    return 'clicked '+els[0].n+(h.target==='_blank'?' (new tab)':' (download)');
  if(href&&href.split('#')[0]!==before.split('#')[0]&&!href.startsWith('javascript:'))
    return 'clicked '+els[0].n+' (navigating)';
  // Wait for change + 35ms quiet; while the button is disabled / page is
  // aria-busy (async post in flight) keep waiting so the verify text below
  // shows the result, not the spinner. Caps keep a hung page from hanging us.
  const changed=await new Promise(res=>{const t0=Date.now();
    const tick=()=>{const busy=h.disabled||document.querySelector('[aria-busy="true"]');
      const quietFor=Date.now()-Math.max(lastMut,t0);
      if(location.href!==before)return res(true);
      if(mutated&&!busy&&quietFor>=35)return res(true);
      if(Date.now()-t0>(busy?1500:400))return res(mutated);
      setTimeout(tick,15);};
    setTimeout(tick,15);});
  obs.disconnect();
  const did=changed;
  const pressed=h.getAttribute('aria-pressed')??h.getAttribute('aria-checked');
  return 'clicked '+els[0].n+(pressed!=null?' (pressed='+pressed+')':'')+
    (did?'':' (no page change seen)')+'\n'+document.title+' | '+location.href+
    '\n'+document.body.innerText.slice(0,600);})()
"""#)
        if result.hasPrefix("not found") {
            return result + "\nbrowser_read to see the exact labels, then click the exact text or use the keyboard (Tab/Enter)."
        }
        if result.contains("(navigating)") {
            for _ in 0..<80 {
                try await Task.sleep(nanoseconds: 50_000_000)
                guard let state = try? await eval("location.href + '|' + document.readyState")
                else { continue }
                let parts = state.split(separator: "|")
                if parts.count == 2, String(parts[0]) != before, parts[1] != "loading" { break }
            }
            return result + "\n" + (try await read())
        }
        return result
    }

    static func type(_ text: String, into label: String?) async throws -> String {
        // Same scored field match + React-safe set + verify as shared/perf.js.
        try await eval(#"""
        (()=>{const norm=s=>String(s??'').toLowerCase().replace(/[^a-z0-9]+/g,' ').trim();
  const w=norm(\#(quoted(label ?? "")));
  const text=\#(quoted(text));
  const editable=e=>e&&(/^(INPUT|TEXTAREA)$/.test(e.tagName)&&!/^(checkbox|radio|file|submit|button|hidden)$/.test(e.type||'')
    ||e.isContentEditable)&&!e.disabled&&!e.readOnly;
  const vis=e=>{const r=e.getBoundingClientRect();const s=getComputedStyle(e);
    return r.width>1&&r.height>1&&s.display!=='none'&&s.visibility!=='hidden';};
  let f=null;
  if(w){const lab=e=>{const l=e.id&&document.querySelector('label[for="'+CSS.escape(e.id)+'"]');
      return norm([e.getAttribute('aria-label'),l&&l.innerText,e.placeholder,e.name,e.id,e.type].filter(Boolean).join(' '));};
    const scored=[...document.querySelectorAll('input,textarea,[contenteditable]')]
      .filter(e=>editable(e)&&vis(e)).map(e=>{const n=lab(e);
        const s=n===w?100:n.startsWith(w)?84:(' '+n).includes(' '+w)?72:n.includes(w)?56:0;
        return{e,s};}).filter(o=>o.s>=56).sort((a,b)=>b.s-a.s);
    f=scored.length?scored[0].e:null;
    if(!f)return 'not found: field '+\#(quoted(label ?? ""));}
  else f=editable(document.activeElement)?document.activeElement:null;
  if(!f)return 'no field found — click the field first';
  f.focus();f.scrollIntoView({block:'center'});
  if(f.isContentEditable){document.execCommand('selectAll');
    document.execCommand('insertText',false,text);}
  else{const proto=f.tagName==='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto,'value').set.call(f,text);
    f.dispatchEvent(new Event('input',{bubbles:true}));
    f.dispatchEvent(new Event('change',{bubbles:true}));}
  const got=String(f.value??f.innerText??'');
  return got===text?'typed: '+got.slice(0,120)
    :'error: field now holds "'+got.slice(0,80)+'", not the text sent';})()
"""#)
    }

    private static func quoted(_ s: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [s])
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }
}
