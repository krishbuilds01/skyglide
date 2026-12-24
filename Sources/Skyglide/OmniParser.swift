import Foundation

/// Optional local OmniParser (Microsoft's free screen parser) for icon
/// grounding: it finds clickable icons accessibility cannot name, like a
/// video Like button. Nothing is bundled or downloaded by Skyglide; if the
/// user runs an OmniParser server on this Mac, Skyglide uses it
/// automatically, and silently skips it when it is not there.
///
/// Expected local API (see README): POST http://127.0.0.1:8000/parse
/// {"image": "<base64 jpeg>"} ->
/// {"elements": [{"label": "Like", "x": 0.21, "y": 0.83}, ...]}
/// with x/y normalized 0...1. Pixel coordinates are also accepted.
enum OmniParser {
    // Monotonic: a wall-clock failure stamp in the future (clock
    // set back) disabled icon grounding until it caught up.
    private static var lastFailure = -Double.infinity
    private static var inFlight = false

    static func elements(in frame: Frame) async -> [ScreenElement] {
        // Don't pay a connection timeout after every action when no
        // server runs, and never stack duplicate parses.
        guard !inFlight,
              ProcessInfo.processInfo.systemUptime - lastFailure > 60,
              let jpeg = try? frame.jpeg(),
              let url = URL(string: "http://127.0.0.1:8000/parse")
        else { return [] }
        inFlight = true
        defer { inFlight = false }
        var request = URLRequest(url: url, timeoutInterval: 0.6)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(
            withJSONObject: ["image": jpeg.base64EncodedString()])
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              data.count <= 2_000_000,
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["elements"] as? [[String: Any]]
        else {
            lastFailure = ProcessInfo.processInfo.systemUptime
            return []
        }
        lastFailure = -Double.infinity
        return elements(from: items)
    }

    /// Pure parse, split out for tests. A server answering garbage
    /// (negative/NaN coords, reversed bbox, newline labels, the same
    /// icon five times) used to clamp it all into clickable marks.
    static func elements(from items: [[String: Any]]) -> [ScreenElement] {
        var out: [ScreenElement] = []
        // Lowercased once per kept element: the dedupe below
        // re-lowercased every kept label for every candidate.
        var outLower: [String] = []
        for item in items.prefix(500) {
            if out.count >= 60 { break }
            let rawLabel = (item["label"] as? String)
                ?? (item["content"] as? String)
                ?? (item["text"] as? String)
                ?? (item["name"] as? String) ?? ""
            // One line, capped: a newline in a label forged extra
            // element lines in the list the model reads.
            // Cap before splitting: a megabyte label was split whole
            // to keep its first 60 characters.
            let label = String(rawLabel.prefix(200)
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ").prefix(60))
            guard !label.isEmpty else { continue }
            // Real OmniParser returns bbox [x1,y1,x2,y2]; click its centre.
            // JSON true bridges to NSNumber 1: a boolean coord
            // clicked the corner as if it were 999,999.
            func number(_ value: Any?) -> Double? {
                guard let number = value as? NSNumber,
                      CFGetTypeID(number) != CFBooleanGetTypeID()
                else { return nil }
                return number.doubleValue
            }
            var rawX = number(item["x"])
            var rawY = number(item["y"])
            if rawX == nil || rawY == nil {
                // Both coords from one source: x from the item mixed
                // with the bbox centre's y clicked a point neither
                // source named.
                if let bbox = item["bbox"] as? [Any], bbox.count == 4,
                   let x1 = number(bbox[0]), let y1 = number(bbox[1]),
                   let x2 = number(bbox[2]), let y2 = number(bbox[3]),
                   x2 >= x1, y2 >= y1 {
                    rawX = (x1 + x2) / 2
                    rawY = (y1 + y2) / 2
                } else {
                    rawX = nil
                    rawY = nil
                }
            }
            guard let rawX, let rawY,
                  rawX.isFinite, rawY.isFinite,
                  rawX >= 0, rawY >= 0 else { continue }
            let x = rawX <= 1 ? rawX * 999 : rawX
            let y = rawY <= 1 ? rawY * 999 : rawY
            // Past the frame is a wrong click, not an edge click:
            // pixel coords from a bigger picture clamped to the rim.
            guard x <= 999, y <= 999 else { continue }
            let element = ScreenElement(role: "Icon", label: label,
                                        x: Int(x.rounded()),
                                        y: Int(y.rounded()))
            let lower = label.lowercased()
            if out.indices.contains(where: {
                // "Like" and "like" on one spot are one icon.
                outLower[$0] == lower
                    && abs(out[$0].x - element.x) <= 6
                    && abs(out[$0].y - element.y) <= 6
            }) { continue }
            out.append(element)
            outLower.append(lower)
        }
        return out
    }
}
