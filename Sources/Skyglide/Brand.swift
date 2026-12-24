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
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        // The logo cursor: a rounded play-blob, tip right, notch left.
        let points = [p(1, 0.5), p(0.12, 0.95), p(0.34, 0.5), p(0.12, 0.05)]
        let radii: [CGFloat] = [0.30, 0.22, 0.12, 0.22].map { $0 * min(rect.width, rect.height) }
        var path = Path()
        path.move(to: CGPoint(x: (points[3].x + points[0].x) / 2, y: (points[3].y + points[0].y) / 2))
        for i in 0..<4 { path.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % 4], radius: radii[i]) }
        path.closeSubpath()
        return path
    }
}
