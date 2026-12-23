import AppKit
import SwiftUI

/// The pieces that make Skyglide look like one product: its cursor, its colors, its glass.
enum Brand {
    static let ink = Color(red: 0.02, green: 0.08, blue: 0.35)
    static let sky = Color(red: 0.30, green: 0.76, blue: 1.0)
    static let deep = Color(red: 0.05, green: 0.42, blue: 0.95)
    static let panel = LinearGradient(colors: [Color(red: 0.45, green: 0.83, blue: 1.0).opacity(0.55), Color(red: 0.16, green: 0.62, blue: 1.0).opacity(0.55)], startPoint: .top, endPoint: .bottom)
    static let card = Color(red: 0.93, green: 0.96, blue: 1.0)
    static let line = Color(red: 0.80, green: 0.88, blue: 0.98)
    static let mint = Color(red: 0.30, green: 0.76, blue: 1.0)
    static let teal = Color(red: 0.02, green: 0.25, blue: 0.78)
    static let gradient = LinearGradient(colors: [mint, teal], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// The Skyglide pointer. Same shape on screen, in the menu bar and in the app icon.
struct PointerShape: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        // tip, right wing, notch, bottom wing
        let points = [p(0, 0), p(1, 0.30), p(0.58, 0.58), p(0.30, 1)]
        let radii: [CGFloat] = [0.06, 0.05, 0.04, 0.05].map { $0 * min(rect.width, rect.height) }
        var path = Path()
        path.move(to: CGPoint(x: (points[3].x + points[0].x) / 2, y: (points[3].y + points[0].y) / 2))
        for i in 0..<4 { path.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % 4], radius: radii[i]) }
        path.closeSubpath()
        return path
    }
}
