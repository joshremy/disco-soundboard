import AppKit

/// DAW-style pointers for the waveform editor: a bracket with a left-right arrow for the
/// trim lines, and a small fade ramp for the fade handles. IN and fade-in point right;
/// OUT and fade-out are mirror images. Drawn in white with a dark outline so they show
/// up on both the red waveform and the dark background.
enum EditCursors {
    static let trimIn = trim(mirrored: false)
    static let trimOut = trim(mirrored: true)
    static let fadeIn = fade(mirrored: false)
    static let fadeOut = fade(mirrored: true)

    private static let size = NSSize(width: 24, height: 24)

    /// `[` with a small ↔ beside it. The hot spot sits on the bracket's vertical bar,
    /// so the bar lines up with the yellow line being dragged.
    private static func trim(mirrored: Bool) -> NSCursor {
        cursor(hotSpot: NSPoint(x: 8, y: 12), mirrored: mirrored) {
            let path = NSBezierPath()
            // Bracket.
            path.move(to: NSPoint(x: 11, y: 4))
            path.line(to: NSPoint(x: 8, y: 4))
            path.line(to: NSPoint(x: 8, y: 20))
            path.line(to: NSPoint(x: 11, y: 20))
            // Double-headed arrow.
            path.move(to: NSPoint(x: 12, y: 12))
            path.line(to: NSPoint(x: 22, y: 12))
            path.move(to: NSPoint(x: 15, y: 9))
            path.line(to: NSPoint(x: 12, y: 12))
            path.line(to: NSPoint(x: 15, y: 15))
            path.move(to: NSPoint(x: 19, y: 9))
            path.line(to: NSPoint(x: 22, y: 12))
            path.line(to: NSPoint(x: 19, y: 15))
            return path
        }
    }

    /// A ramp: a curve rising from the bottom-left to the top-right (matching the
    /// editor's slow-start fade), closed off by a baseline and a right-hand edge.
    private static func fade(mirrored: Bool) -> NSCursor {
        cursor(hotSpot: NSPoint(x: 12, y: 12), mirrored: mirrored) {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 3, y: 20))
            path.curve(to: NSPoint(x: 21, y: 4),
                       controlPoint1: NSPoint(x: 13, y: 20),
                       controlPoint2: NSPoint(x: 18, y: 12))
            path.line(to: NSPoint(x: 21, y: 20))
            path.close()
            return path
        }
    }

    private static func cursor(hotSpot: NSPoint, mirrored: Bool,
                               _ build: @escaping () -> NSBezierPath) -> NSCursor {
        let width = size.width
        // flipped: true → y runs downwards, like the cursor's hot spot.
        let image = NSImage(size: size, flipped: true) { _ in
            let path = build()
            if mirrored {
                path.transform(using: AffineTransform(m11: -1, m12: 0, m21: 0, m22: 1,
                                                      tX: width, tY: 0))
            }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSColor.black.withAlphaComponent(0.85).setStroke()
            path.lineWidth = 4
            path.stroke()
            NSColor.white.setStroke()
            path.lineWidth = 1.75
            path.stroke()
            return true
        }
        let spot = mirrored ? NSPoint(x: width - hotSpot.x, y: hotSpot.y) : hotSpot
        return NSCursor(image: image, hotSpot: spot)
    }
}
