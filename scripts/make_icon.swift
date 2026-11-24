// Draws Disco's app icon — a bold line-art mirror ball swinging on a night-club gradient —
// and writes an .iconset (plus an .icns if a second path is given).
//   swiftc scripts/make_icon.swift -o icon-maker && ./icon-maker AppIcon.iconset AppIcon.icns
import AppKit
import CoreGraphics

let size = 1024
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("no context") }
NSGraphicsContext.current = context
let cg = context.cgContext
let space = CGColorSpaceCreateDeviceRGB()

func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
}
func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}
func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }

// Palette — same as the app's theme.
let ink = hex(0xFFF8FF)      // line work
let pink = hex(0xFF5FD2)
let cyan = hex(0x3FD3FF)
let yellow = hex(0xFFD84D)
let violet = hex(0x9B6BFF)
let lilac = hex(0xC9B6FF)

// MARK: - Background squircle

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: hex(0x000000, 0.45))
cg.addPath(tilePath)
cg.setFillColor(hex(0x1A0D33))
cg.fillPath()
cg.restoreGState()

cg.saveGState()
cg.addPath(tilePath)
cg.clip()
cg.setFillColor(hex(0x3B1772)) // solid background
cg.fill(tile)

// MARK: - Geometry: the ball hangs straight down from the top edge.

let anchor = CGPoint(x: 512, y: 960)
let swing: CGFloat = 0                  // radians (positive tilts the ball right)
let hang: CGFloat = 505                 // anchor → ball centre
let r: CGFloat = 248                    // ball radius
let ballCenter = CGPoint(x: anchor.x + hang * sin(swing), y: anchor.y - hang * cos(swing))

/// Runs `draw` in the ball's frame: origin at the ball centre (tilted by `swing`, if any).
func inBallFrame(_ draw: () -> Void) {
    cg.saveGState()
    cg.translateBy(x: anchor.x, y: anchor.y)
    cg.rotate(by: swing)
    cg.translateBy(x: 0, y: -hang)
    draw()
    cg.restoreGState()
}

// MARK: - Line-art helpers

func strokeStyle(_ width: CGFloat, _ color: CGColor = ink) {
    cg.setLineWidth(width)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.setStrokeColor(color)
}

/// Four-point sparkle with pinched, curved sides.
func starPath(_ c: CGPoint, _ s: CGFloat, pinch: CGFloat = 0.16) -> CGPath {
    let k = s * pinch
    let p = CGMutablePath()
    p.move(to: c + CGPoint(x: 0, y: s))
    p.addQuadCurve(to: c + CGPoint(x: s, y: 0), control: c + CGPoint(x: k, y: k))
    p.addQuadCurve(to: c + CGPoint(x: 0, y: -s), control: c + CGPoint(x: k, y: -k))
    p.addQuadCurve(to: c + CGPoint(x: -s, y: 0), control: c + CGPoint(x: -k, y: -k))
    p.addQuadCurve(to: c + CGPoint(x: 0, y: s), control: c + CGPoint(x: -k, y: k))
    p.closeSubpath()
    return p
}

func sparkle(_ c: CGPoint, _ s: CGFloat, fill: CGColor, line: CGFloat) {
    cg.saveGState()
    cg.setShadow(offset: .zero, blur: s * 0.2, color: fill.copy(alpha: 0.45))
    cg.addPath(starPath(c, s))
    cg.setFillColor(fill)
    cg.fillPath()
    cg.restoreGState()
    cg.addPath(starPath(c, s))
    strokeStyle(line)
    cg.strokePath()
    cg.addPath(starPath(c, s * 0.34, pinch: 0.2))
    cg.setFillColor(ink)
    cg.fillPath()
}

// MARK: - String and cap

inBallFrame {
    cg.move(to: CGPoint(x: 0, y: r + 40))
    cg.addLine(to: CGPoint(x: 0, y: hang + 60))
    strokeStyle(14)
    cg.strokePath()

    let cap = CGRect(x: -50, y: r - 40, width: 100, height: 84)
    let capPath = CGPath(roundedRect: cap, cornerWidth: 22, cornerHeight: 22, transform: nil)
    cg.saveGState()
    cg.addPath(capPath)
    cg.clip()
    cg.drawLinearGradient(gradient([pink, violet], [0, 1]),
                          start: CGPoint(x: cap.minX, y: cap.maxY), end: CGPoint(x: cap.maxX, y: cap.minY), options: [])
    cg.restoreGState()
    cg.addPath(capPath)
    strokeStyle(16)
    cg.strokePath()
}

// MARK: - The ball

/// Columns are bounded by "meridians" x = k·√(r²−y²); rows by horizontal "parallels".
let meridians: [CGFloat] = [-1, -0.76, -0.4, 0, 0.4, 0.76, 1]
let parallels: [CGFloat] = [-1, -0.78, -0.4, 0, 0.4, 0.78, 1].map { $0 * r }

func cell(_ k0: CGFloat, _ k1: CGFloat, _ y0: CGFloat, _ y1: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let steps = 32
    for s in 0...steps {
        let y = y0 + (y1 - y0) * CGFloat(s) / CGFloat(steps)
        let p = CGPoint(x: k0 * sqrt(max(0, r * r - y * y)), y: y)
        if s == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    for s in stride(from: steps, through: 0, by: -1) {
        let y = y0 + (y1 - y0) * CGFloat(s) / CGFloat(steps)
        path.addLine(to: CGPoint(x: k1 * sqrt(max(0, r * r - y * y)), y: y))
    }
    path.closeSubpath()
    return path
}

// Hand-picked "mirror" tiles: rows top → bottom, columns left → right.
// p = pink, c = cyan, y = yellow, v = violet, w = white shine, . = ball colour
let pattern = [
    ". c . p . y",
    "c . y . c .",
    "p c . v . p",
    ". y p . c .",
    "c . . y . v",
    ". p . c p .",
]
let tileColors: [Character: CGColor] = ["p": pink, "c": cyan, "y": yellow, "v": violet, "w": hex(0xFFFFFF, 0.92)]

inBallFrame {
    let circle = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -18), blur: 28, color: hex(0x06020F, 0.45))
    cg.addEllipse(in: circle)
    cg.setFillColor(hex(0x3A1A80))
    cg.fillPath()
    cg.restoreGState()

    cg.saveGState()
    cg.addEllipse(in: circle)
    cg.clip()
    // Base sphere: lit from the upper left.
    cg.drawRadialGradient(gradient([hex(0x8A62FF), hex(0x5428B8), hex(0x2A1060)], [0, 0.55, 1]),
                          startCenter: CGPoint(x: -0.4 * r, y: 0.45 * r), startRadius: 0,
                          endCenter: .zero, endRadius: r * 1.05, options: [.drawsAfterEndLocation])
    // Coloured mirror tiles.
    for (row, line) in pattern.enumerated() {
        let y1 = parallels[parallels.count - 1 - row]
        let y0 = parallels[parallels.count - 2 - row]
        for (column, symbol) in line.split(separator: " ").enumerated() {
            guard let color = tileColors[Character(String(symbol))] else { continue }
            cg.addPath(cell(meridians[column], meridians[column + 1], y0, y1))
            cg.setFillColor(color)
            cg.fillPath()
        }
    }
    // Round it out: darker rim, soft gloss.
    cg.drawRadialGradient(gradient([hex(0x000000, 0), hex(0x000000, 0), hex(0x12052E, 0.55)], [0, 0.55, 1]),
                          startCenter: CGPoint(x: -0.3 * r, y: 0.35 * r), startRadius: 0,
                          endCenter: .zero, endRadius: r, options: [])
    cg.drawRadialGradient(gradient([hex(0xFFFFFF, 0.22), hex(0xFFFFFF, 0)], [0, 1]),
                          startCenter: CGPoint(x: -0.42 * r, y: 0.5 * r), startRadius: 0,
                          endCenter: CGPoint(x: -0.42 * r, y: 0.5 * r), endRadius: r * 0.55, options: [])

    // Grid lines.
    strokeStyle(16)
    cg.move(to: CGPoint(x: 0, y: -r))
    cg.addLine(to: CGPoint(x: 0, y: r))
    for k in meridians where k > 0 && k < 1 {
        cg.addEllipse(in: CGRect(x: -k * r, y: -r, width: 2 * k * r, height: 2 * r))
    }
    for y in parallels.dropFirst().dropLast() {
        let half = sqrt(r * r - y * y)
        cg.move(to: CGPoint(x: -half, y: y))
        cg.addLine(to: CGPoint(x: half, y: y))
    }
    cg.strokePath()
    cg.restoreGState()

    // Outline.
    cg.addEllipse(in: circle)
    strokeStyle(22)
    cg.strokePath()

    // Shine: a glint sparkle and a dot on the upper-left of the ball.
    func polar(_ turns: CGFloat, _ distance: CGFloat) -> CGPoint {
        CGPoint(x: cos(turns * .pi) * distance, y: sin(turns * .pi) * distance)
    }
    let glint = polar(0.70, r * 0.6)
    let dot = polar(0.86, r * 0.64)
    cg.saveGState()
    cg.setShadow(offset: .zero, blur: 10, color: hex(0xFFFFFF, 0.6))
    cg.addPath(starPath(glint, 54, pinch: 0.14))
    cg.addEllipse(in: CGRect(x: dot.x - 14, y: dot.y - 14, width: 28, height: 28))
    cg.setFillColor(hex(0xFFFFFF))
    cg.fillPath()
    cg.restoreGState()
}

// MARK: - Sparkles, plus and confetti
// Arranged as a loose ring around the ball, one accent per side, heaviest at the top-left
// and balanced along the diagonal (y grows upward here).

sparkle(CGPoint(x: 262, y: 752), 56, fill: yellow, line: 12)   // top-left, the largest
sparkle(CGPoint(x: 822, y: 632), 40, fill: cyan, line: 10)     // right, a little lower

// Plus sign, bottom-left.
let plus = CGPoint(x: 214, y: 262)
cg.move(to: plus + CGPoint(x: -22, y: 0)); cg.addLine(to: plus + CGPoint(x: 22, y: 0))
cg.move(to: plus + CGPoint(x: 0, y: -22)); cg.addLine(to: plus + CGPoint(x: 0, y: 22))
strokeStyle(14, pink)
cg.strokePath()

// A few confetti dots filling the remaining gaps.
let dots: [(CGPoint, CGFloat, CGColor)] = [
    (CGPoint(x: 716, y: 832), 9, pink),     // top-right, beside the string
    (CGPoint(x: 176, y: 508), 8, cyan),     // left
    (CGPoint(x: 830, y: 296), 9, yellow),   // bottom-right, staggered above the plus
]
for (center, radius, color) in dots {
    cg.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    cg.setFillColor(color)
    cg.fillPath()
}
cg.restoreGState()

// Subtle inner border for definition.
cg.addPath(tilePath)
cg.setStrokeColor(hex(0xFFFFFF, 0.10))
cg.setLineWidth(3)
cg.strokePath()

NSGraphicsContext.current = nil

// MARK: - Write every size an .iconset needs
// Usage: icon-maker <output.iconset folder> [output.icns]
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
guard let master = rep.cgImage else { fatalError("no image") }

func writePNG(_ pixels: Int, _ name: String) throws {
    guard let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError("ctx") }
    ctx.interpolationQuality = .high
    ctx.draw(master, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    guard let image = ctx.makeImage(),
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { fatalError("png") }
    try data.write(to: output.appendingPathComponent(name))
}

for points in [16, 32, 128, 256, 512] {
    try writePNG(points, "icon_\(points)x\(points).png")
    try writePNG(points * 2, "icon_\(points)x\(points)@2x.png")
}

// MARK: - Assemble the .icns directly (PNG-based entries)
if CommandLine.arguments.count > 2 {
    let entries: [(type: String, file: String)] = [
        ("icp4", "icon_16x16.png"), ("ic11", "icon_16x16@2x.png"),
        ("icp5", "icon_32x32.png"), ("ic12", "icon_32x32@2x.png"),
        ("ic07", "icon_128x128.png"), ("ic13", "icon_128x128@2x.png"),
        ("ic08", "icon_256x256.png"), ("ic14", "icon_256x256@2x.png"),
        ("ic09", "icon_512x512.png"), ("ic10", "icon_512x512@2x.png"),
    ]
    func bigEndian(_ value: UInt32) -> Data { withUnsafeBytes(of: value.bigEndian) { Data($0) } }
    var body = Data()
    for entry in entries {
        let png = try Data(contentsOf: output.appendingPathComponent(entry.file))
        body += Data(entry.type.utf8) + bigEndian(UInt32(png.count + 8)) + png
    }
    let icns = Data("icns".utf8) + bigEndian(UInt32(body.count + 8)) + body
    try icns.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
