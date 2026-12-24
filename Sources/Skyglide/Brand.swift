import AppKit
import SwiftUI

/// The pieces that make Skyglide look like one product: its cursor, its colors, its glass.
enum Brand {
    /// Native system colours, light and dark, like a first-party Mac app.
    /// Sky blue lives in the icon and pointer only; chrome stays neutral.
    static let ink = Color.primary
    static let secondary = Color.secondary
    static let accent = Color.accentColor
    static let sky = Color(red: 0.30, green: 0.76, blue: 1.0)
    static let deep = Color.accentColor
    static let card = Color(nsColor: .controlBackgroundColor)
    static let line = Color(nsColor: .separatorColor)
    static let mint = Color.accentColor
    static let teal = Color.accentColor
    static let gradient = LinearGradient(colors: [accent, accent], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// The Skyglide pointer. Same shape on screen, in the menu bar and in the app icon.
struct PointerShape: Shape {
    func path(in rect: CGRect) -> Path {
        // NaN/negative rect: negative arc radii, invisible pointer.
        guard rect.width.isFinite, rect.height.isFinite,
              rect.width > 0, rect.height > 0,
              rect.minX.isFinite, rect.minY.isFinite else { return Path() }
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        // tip, right wing, notch, bottom wing
        let points = [p(0, 0), p(1, 0.30), p(0.58, 0.58), p(0.30, 1)]
        let radii: [CGFloat] = [0.16, 0.14, 0.10, 0.14].map { $0 * min(rect.width, rect.height) }
        var path = Path()
        path.move(to: CGPoint(x: (points[3].x + points[0].x) / 2, y: (points[3].y + points[0].y) / 2))
        for i in 0..<4 { path.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % 4], radius: radii[i]) }
        path.closeSubpath()
        return path
    }
}
