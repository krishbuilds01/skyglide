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
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["elements"] as? [[String: Any]]
        else {
            lastFailure = Date()
            return []
        }
        return items.prefix(60).compactMap { item in
            guard let label = (item["label"] as? String) ?? (item["content"] as? String),
                  !label.isEmpty
            else { return nil }
            // Real OmniParser returns bbox [x1,y1,x2,y2]; click its centre.
            var rawX = (item["x"] as? NSNumber)?.doubleValue
            var rawY = (item["y"] as? NSNumber)?.doubleValue
            if rawX == nil || rawY == nil,
               let bbox = item["bbox"] as? [NSNumber], bbox.count == 4 {
                rawX = (bbox[0].doubleValue + bbox[2].doubleValue) / 2
                rawY = (bbox[1].doubleValue + bbox[3].doubleValue) / 2
            }
            guard let rawX, let rawY else { return nil }
            let x = rawX <= 1 ? rawX * 999 : rawX
            let y = rawY <= 1 ? rawY * 999 : rawY
            return ScreenElement(role: "Icon", label: String(label.prefix(60)),
                                 x: Int(min(999, max(0, x))), y: Int(min(999, max(0, y))))
        }
    }
}
