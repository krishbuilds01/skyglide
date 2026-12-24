import AppKit

/// Set-of-Mark grounding (Yang et al., arXiv:2310.11441): numbered badges
/// drawn on the screenshot over the controls the elements list names, so
/// the model answers with a mark number instead of guessing pixels.
/// Marks come from the Accessibility tree, not a segmentation model, so
/// there is nothing to download and a mark's centre is exact.
enum Marks {
    /// Past this the badges cover the screen they are meant to explain.
    static let cap = 40

    struct Mark: Equatable, Sendable {
        let number: Int
        let element: ScreenElement
    }

    /// Clickable controls in list order, near-duplicate centres dropped
    /// (a button and its caption would wear two badges on one spot).
    static func select(_ elements: [ScreenElement]) -> [Mark] {
        var marks: [Mark] = []
        for element in elements {
            if marks.count >= cap { break }
            if element.role == "MenuBarItem" || element.role == "StaticText" { continue }
            if !element.enabled { continue } // a badge invites a click that cannot land
            // Off-scale centre: badge clamped to the rim, click_mark
            // landed somewhere else entirely.
            if !(0...999).contains(element.x)
                || !(0...999).contains(element.y) { continue }
            if marks.contains(where: {
                abs($0.element.x - element.x) <= 6 && abs($0.element.y - element.y) <= 6
            }) { continue }
            marks.append(Mark(number: marks.count + 1, element: element))
        }
        return marks
    }
}

extension Frame {
    /// This frame with a numbered badge above each mark's centre.
    /// Fail-soft: any drawing problem returns the plain frame, because a
    /// screenshot without badges still beats no screenshot.
    func marked(_ marks: [Marks.Mark]) -> Frame {
        guard !marks.isEmpty else { return self }
        let width = image.width, height = image.height
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return self }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Badge size follows the picture (768px side today): big enough
        // for the model to read, small enough not to hide the control.
        let fontSize = max(11, CGFloat(width) / 64)
        let font = NSFont.boldSystemFont(ofSize: fontSize)
        let textAttrs: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.white,
        ]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for mark in marks {
            let label = "\(mark.number)" as NSString
            let textSize = label.size(withAttributes: textAttrs)
            let badge = CGSize(width: textSize.width + fontSize * 0.7,
                               height: textSize.height + fontSize * 0.35)
            // Element centres are 0-999 from the top-left; the context
            // origin is bottom-left. The badge sits above the centre so
            // the control itself stays visible.
            let cx = CGFloat(mark.element.x) / Screen.normalizedMax * CGFloat(width)
            let cy = CGFloat(height) - CGFloat(mark.element.y) / Screen.normalizedMax * CGFloat(height)
            // Tiny frames: width - badge - 1 went negative and the
            // badge drew off-canvas.
            let rect = CGRect(x: min(max(cx - badge.width / 2, 1), max(1, CGFloat(width) - badge.width - 1)),
                              y: min(max(cy + fontSize * 0.3, 1), max(1, CGFloat(height) - badge.height - 1)),
                              width: badge.width, height: badge.height)
            let path = NSBezierPath(roundedRect: rect, xRadius: badge.height / 2,
                                    yRadius: badge.height / 2)
            NSColor.black.withAlphaComponent(0.82).setFill()
            path.fill()
            NSColor.white.setStroke()
            path.lineWidth = max(1, fontSize / 9)
            path.stroke()
            label.draw(at: CGPoint(x: rect.midX - textSize.width / 2,
                                   y: rect.midY - textSize.height / 2),
                       withAttributes: textAttrs)
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let drawn = context.makeImage() else { return self }
        return Frame(bounds: bounds, image: drawn)
    }
}

/// What changed between two Accessibility snapshots of the same window,
/// in words: controls that appeared, vanished, moved, or changed state.
/// The full elements list still goes out; this tells the model what its
/// last action actually did without re-reading the whole list.
enum SnapshotDiff {
    struct Entry: Equatable {
        let element: ScreenElement
        /// Hashed value/selected/focused, as in ElementRef.
        let signature: String
    }

    static let cap = 12

    static func lines(old: [Entry], new: [Entry]) -> [String] {
        // Bucket by role+label: scanning every unmatched old entry
        // (and remove(at:) shifting it) per new entry made a busy
        // observe quadratic (bench/cont20-mac.js).
        var buckets: [String: [Int]] = [:]
        for (index, entry) in old.enumerated() {
            buckets[entry.element.role + "\u{1}" + entry.element.label,
                    default: []].append(index)
        }
        var used: Set<Int> = []
        var out: [String] = []
        var total = 0
        // Past the cap only the count is read; building every line
        // (label interpolation per element) to throw it away was
        // the churn-heavy observe's quiet tax (bench/cont12-mac.js).
        func emit(_ line: @autoclosure () -> String) {
            total += 1
            if out.count < cap { out.append(line()) }
        }
        for entry in new {
            // Same role and label, nearest centre: two "Delete" buttons
            // match their own selves, not each other.
            var best: Int?
            var bestDistance = Int.max
            let key = entry.element.role + "\u{1}" + entry.element.label
            for index in buckets[key] ?? [] where !used.contains(index) {
                let candidate = old[index]
                // Clamped axes: a wild centre overflowed the
                // subtraction and trapped the observe.
                func axis(_ a: Int, _ b: Int) -> Int {
                    abs(min(max(a, -2000), 2000)
                        - min(max(b, -2000), 2000))
                }
                let distance = axis(candidate.element.x, entry.element.x)
                    + axis(candidate.element.y, entry.element.y)
                if distance < bestDistance {
                    (best, bestDistance) = (index, distance)
                    // Exact match cannot be beaten; scanning the
                    // rest of a 40-deep bucket was pure cost
                    // (bench/cont27-mac.js).
                    if distance == 0 { break }
                }
            }
            guard let best else {
                emit("+ \(entry.element.line)")
                continue
            }
            used.insert(best)
            let before = old[best]
            if bestDistance > 6 {
                emit("~ \(entry.element.line) (moved from @\(before.element.x),\(before.element.y))")
            } else if !entry.signature.isEmpty && !before.signature.isEmpty
                        && entry.signature != before.signature {
                emit("~ \(entry.element.line) (state changed)")
            }
        }
        for (index, entry) in old.enumerated() where !used.contains(index) {
            emit("- \(entry.element.line)")
        }
        if total > cap {
            return out + ["…and \(total - cap) more changes"]
        }
        return out
    }
}
