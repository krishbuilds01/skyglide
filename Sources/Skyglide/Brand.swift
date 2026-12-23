import AppKit
import SwiftUI

/// The pieces that make Skyglide look like one product: its cursor, its colors, its glass.
enum Brand {
    static let ink = Color(red: 0.06, green: 0.07, blue: 0.09)
    static let mint = Color(red: 0.35, green: 0.80, blue: 1.0)
    static let teal = Color(red: 0.07, green: 0.35, blue: 0.92)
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
