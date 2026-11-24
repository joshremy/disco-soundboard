import AppKit
import CoreText

/// Draws a button's icon (emoji or Material Symbol) as a square, transparent PNG — for the
/// Companion module, so Stream Deck keys can show the same icons as Disco's pads.
@MainActor
enum IconImage {
    /// Where the icon sits in the square image.
    enum Layout: String {
        /// Centred, filling most of the square.
        case fill
        /// In the top half, leaving the bottom free for a name — the image is meant to cover a
        /// whole Stream Deck key (Companion stretches images to fit the key).
        case top
    }

    private static var cache: [String: Data] = [:]

    static func png(for icon: ButtonIcon, size: Int, color: (red: Double, green: Double, blue: Double) = (1, 1, 1),
                    layout: Layout = .fill) -> Data? {
        let size = min(512, max(8, size))
        let key = "\(icon)|\(size)|\(color.red),\(color.green),\(color.blue)|\(layout.rawValue)"
        if let cached = cache[key] { return cached }

        let text: String
        let font: CTFont
        switch icon {
        case .emoji(let emoji):
            text = emoji
            font = CTFontCreateUIFontForLanguage(.system, CGFloat(size), nil) ?? CTFontCreateWithName("Helvetica" as CFString, CGFloat(size), nil)
        case .material(let name):
            guard MaterialIcons.isAvailable, let glyph = MaterialIcons.glyph(name) else { return nil }
            text = glyph
            font = materialFont(size: CGFloat(size))
        }

        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let ink = CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)

        // The box the icon fills: most of the square, or a smaller box near the top.
        // (Core Graphics puts y = 0 at the bottom.)
        let side = Double(size)
        let box: CGRect
        switch layout {
        case .fill:
            box = CGRect(x: side * 0.07, y: side * 0.07, width: side * 0.86, height: side * 0.86)
        case .top:
            // Top 41% of the key: a 36% icon below a 5% margin, so ~3 short lines fit underneath.
            let boxSide = side * 0.36
            box = CGRect(x: (side - boxSide) / 2, y: side - side * 0.05 - boxSide, width: boxSide, height: boxSide)
        }

        // Lay the icon out once to measure it, then scale it to fill the box.
        var line = makeLine(text, font: font, color: ink)
        var bounds = inkBounds(line, context: context)
        if bounds.width > 0, bounds.height > 0 {
            let scale = min(box.width / bounds.width, box.height / bounds.height)
            let resized = CTFontCreateCopyWithAttributes(font, CTFontGetSize(font) * scale, nil, nil)
            line = makeLine(text, font: resized, color: ink)
            bounds = inkBounds(line, context: context)
        }
        context.textPosition = CGPoint(x: box.midX - bounds.width / 2 - bounds.minX,
                                       y: box.midY - bounds.height / 2 - bounds.minY)
        CTLineDraw(line, context)

        guard let image = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return nil }
        cache[key] = data
        return data
    }

    private static func materialFont(size: CGFloat) -> CTFont {
        let base = CTFontDescriptorCreateWithNameAndSize(MaterialIcons.postScriptName as CFString, size)
        let fillAxis = NSNumber(value: 0x46494C4C as UInt32)   // 'FILL' = filled icons
        return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithVariation(base, fillAxis, 1), size, nil)
    }

    private static func makeLine(_ text: String, font: CTFont, color: CGColor) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    /// The drawn area of a line: glyph outlines for Material icons; for emoji (bitmap glyphs,
    /// which have no outline) the image bounds, then the typographic box as a last resort.
    private static func inkBounds(_ line: CTLine, context: CGContext) -> CGRect {
        let path = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        if path.width > 0.5, path.height > 0.5 { return path }
        let image = CTLineGetImageBounds(line, context)
        if image.width > 0.5, image.height > 0.5 { return image }
        return CTLineGetBoundsWithOptions(line, [])
    }
}
