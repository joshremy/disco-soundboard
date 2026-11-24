import AppKit

/// Disco's icon as a full-bleed square PNG, for iPad / iPhone "Add to Home Screen" (iOS
/// rounds the corners itself) and browser tabs. Rendered once per size from the app icon.
@MainActor
enum TouchIcon {
    private static var cache: [Int: Data] = [:]
    /// The icon's background colour, used behind the artwork so corners are never black.
    private static let background = NSColor(red: 0x3B / 255.0, green: 0x17 / 255.0, blue: 0x72 / 255.0, alpha: 1)

    static func png(size: Int) -> Data? {
        if let cached = cache[size] { return cached }
        guard size > 0, size <= 1024, let image = sourceImage(),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        background.setFill()
        NSRect(x: 0, y: 0, width: size, height: size).fill()
        // The Mac icon is a 1024 canvas with its rounded tile at 100…924 (plus a shadow and a
        // thin edge line). Scale a hair inside the tile up to fill the square.
        let inset: CGFloat = 104
        let scale = CGFloat(size) / (1024 - inset * 2)
        image.draw(in: NSRect(x: -inset * scale, y: -inset * scale, width: 1024 * scale, height: 1024 * scale),
                   from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let data = rep.representation(using: .png, properties: [:])
        cache[size] = data
        return data
    }

    private static func sourceImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let image = NSImage(contentsOf: url) {
            return image
        }
        // Tests and harnesses run outside the app bundle: use the PNG in Resources.
        let png = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/AppIcon.png")
        return NSImage(contentsOf: png)
    }
}
