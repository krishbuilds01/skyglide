// Draws the app icon. Run through scripts/make-icon.sh.
import AppKit
import SwiftUI

struct Icon: View {
    private let tile = RoundedRectangle(cornerRadius: 186, style: .continuous)

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.09, green: 0.11, blue: 0.13), Brand.ink],
                           startPoint: .top, endPoint: .bottom)
            // The glide arc.
            Circle().trim(from: 0.55, to: 0.97)
                .stroke(Brand.mint, style: StrokeStyle(lineWidth: 34, lineCap: .round))
                .frame(width: 700, height: 700).offset(y: 190)
            Circle().trim(from: 0.57, to: 0.95)
                .stroke(Brand.teal.opacity(0.8), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .frame(width: 610, height: 610).offset(y: 190)
            // Speed lines.
            VStack(alignment: .leading, spacing: 46) {
                Capsule().fill(Brand.mint).frame(width: 150, height: 20)
                Capsule().fill(Brand.mint.opacity(0.75)).frame(width: 110, height: 20)
                Capsule().fill(Brand.mint.opacity(0.5)).frame(width: 75, height: 20)
            }
            .rotationEffect(.degrees(-14))
            .offset(x: -235, y: 215)
            PointerShape()
                .fill(LinearGradient(colors: [Brand.mint, .white], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 400, height: 400)
                .shadow(color: Brand.teal.opacity(0.8), radius: 50)
                .shadow(color: .black.opacity(0.45), radius: 22, y: 16)
                .offset(x: 60, y: -60)
        }
        .frame(width: 824, height: 824)
        .clipShape(tile)
        .overlay(tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.25), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 3))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 12)
        .frame(width: 1024, height: 1024)
    }
}

@main struct MakeIcon {
    @MainActor static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let renderer = ImageRenderer(content: Icon())
                renderer.scale = CGFloat(points * scale) / 1024
                let image = NSBitmapImageRep(cgImage: renderer.cgImage!)
                let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
                try image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
            }
        }
    }
}
