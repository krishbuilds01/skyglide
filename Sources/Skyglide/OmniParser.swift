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
    private static var lastFailure = Date.distantPast

    static func elements(in frame: Frame) async -> [ScreenElement] {
        // Don't pay a connection timeout after every action when no server runs.
        guard Date().timeIntervalSince(lastFailure) > 60,
              let jpeg = try? frame.jpeg(),
              let url = URL(string: "http://127.0.0.1:8000/parse")
        else { return [] }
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
            lastFailure = Date()
            return []
        }
        return elements(from: items)
    }

    /// Pure parse, split out for tests. A server answering garbage
    /// (negative/NaN coords, reversed bbox, newline labels, the same
    /// icon five times) used to clamp it all into clickable marks.
    static func elements(from items: [[String: Any]]) -> [ScreenElement] {
        var out: [ScreenElement] = []
        for item in items.prefix(500) {
            if out.count >= 60 { break }
            let rawLabel = (item["label"] as? String)
                ?? (item["content"] as? String) ?? ""
            // One line, capped: a newline in a label forged extra
            // element lines in the list the model reads.
            // Cap before splitting: a megabyte label was split whole
            // to keep its first 60 characters.
            let label = String(rawLabel.prefix(200)
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ").prefix(60))
            guard !label.isEmpty else { continue }
            // Real OmniParser returns bbox [x1,y1,x2,y2]; click its centre.
            var rawX = (item["x"] as? NSNumber)?.doubleValue
            var rawY = (item["y"] as? NSNumber)?.doubleValue
            if rawX == nil || rawY == nil,
               let bbox = item["bbox"] as? [NSNumber], bbox.count == 4,
               bbox[2].doubleValue >= bbox[0].doubleValue,
               bbox[3].doubleValue >= bbox[1].doubleValue {
                rawX = (bbox[0].doubleValue + bbox[2].doubleValue) / 2
                rawY = (bbox[1].doubleValue + bbox[3].doubleValue) / 2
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
            if out.contains(where: {
                $0.label == label && abs($0.x - element.x) <= 6
                    && abs($0.y - element.y) <= 6
            }) { continue }
            out.append(element)
        }
        return out
    }
}
