import SwiftUI
import AppKit

/// A button's parametric EQ as a graph: drag a numbered point to change its frequency
/// (left / right) and gain (up / down); double-click a point to turn its band on or off.
/// The controls underneath fine-tune the selected band, including a bell's width (Q).
struct EQGraphView: View {
    @Binding var bands: [EQBand]
    var tint: Color = Theme.accent

    @State private var selected = 2
    @State private var dragging: Int?
    /// Frequency and gain of the band being dragged, when the drag started.
    @State private var dragStart: (frequency: Double, gain: Double)?

    /// Gain shown on the graph, top to bottom.
    private let topDB = 18.0
    private let bottomDB = -18.0
    private let handleSize: CGFloat = 18

    init(bands: Binding<[EQBand]>, tint: Color = Theme.accent) {
        _bands = bands
        self.tint = tint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            graph.frame(height: 150)
            bandPicker
            if bands.indices.contains(selected) {
                bandDetail(selected)
            }
        }
    }

    // MARK: Geometry

    private static let decades = log10(EQBand.frequencyRange.upperBound / EQBand.frequencyRange.lowerBound)

    private func x(_ frequency: Double, _ width: CGFloat) -> CGFloat {
        let f = min(EQBand.frequencyRange.upperBound, max(EQBand.frequencyRange.lowerBound, frequency))
        return CGFloat(log10(f / EQBand.frequencyRange.lowerBound) / Self.decades) * width
    }

    private func frequency(_ x: CGFloat, _ width: CGFloat) -> Double {
        let fraction = Double(min(max(0, x / max(1, width)), 1))
        return EQBand.frequencyRange.lowerBound * pow(10, fraction * Self.decades)
    }

    private func y(_ db: Double, _ height: CGFloat) -> CGFloat {
        CGFloat((topDB - db) / (topDB - bottomDB)) * height
    }

    private func gain(_ y: CGFloat, _ height: CGFloat) -> Double {
        topDB - Double(y / max(1, height)) * (topDB - bottomDB)
    }

    /// Where a band's point sits: at its gain, or (for cuts) on the -3 dB corner.
    private func point(_ band: EQBand, width: CGFloat, height: CGFloat) -> CGPoint {
        CGPoint(x: x(band.frequency, width), y: y(band.kind.hasGain ? band.gain : -3, height))
    }

    static func color(_ index: Int) -> Color {
        Color(hue: Double(index) / 7 * 0.85, saturation: 0.65, brightness: 1)
    }

    // MARK: Graph

    private var graph: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.35))
                Canvas { context, size in
                    drawGrid(context, size)
                    drawCurves(context, size)
                }
                .allowsHitTesting(false)
                ForEach(bands.indices, id: \.self) { index in
                    handle(index, width: width, height: height)
                }
            }
            .coordinateSpace(name: "eq")
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func drawGrid(_ context: GraphicsContext, _ size: CGSize) {
        let lineColor = Color.white.opacity(0.08)
        for f in [50.0, 100, 200, 500, 1_000, 2_000, 5_000, 10_000] {
            let px = x(f, size.width)
            var line = Path()
            line.move(to: CGPoint(x: px, y: 0))
            line.addLine(to: CGPoint(x: px, y: size.height))
            context.stroke(line, with: .color(lineColor), lineWidth: 1)
            if [100.0, 1_000, 10_000].contains(f) {
                let label = f >= 1_000 ? "\(Int(f / 1_000))k" : "\(Int(f))"
                context.draw(Text(label).font(.system(size: 9)).foregroundColor(Color.white.opacity(0.35)),
                             at: CGPoint(x: px + 3, y: size.height - 3), anchor: .bottomLeading)
            }
        }
        for db in [-12.0, -6, 0, 6, 12] {
            let py = y(db, size.height)
            var line = Path()
            line.move(to: CGPoint(x: 0, y: py))
            line.addLine(to: CGPoint(x: size.width, y: py))
            context.stroke(line, with: .color(Color.white.opacity(db == 0 ? 0.2 : 0.08)), lineWidth: 1)
            if db != 0 {
                context.draw(Text(String(format: "%+.0f", db)).font(.system(size: 9)).foregroundColor(Color.white.opacity(0.35)),
                             at: CGPoint(x: 3, y: py - 1), anchor: .bottomLeading)
            }
        }
    }

    private func drawCurves(_ context: GraphicsContext, _ size: CGSize) {
        let steps = 160
        let zeroY = y(0, size.height)
        func curve(_ gainAt: (Double) -> Double) -> [CGPoint] {
            (0...steps).map { i in
                let px = size.width * CGFloat(i) / CGFloat(steps)
                let db = min(topDB + 6, max(bottomDB - 6, gainAt(frequency(px, size.width))))
                return CGPoint(x: px, y: y(db, size.height))
            }
        }
        func area(_ points: [CGPoint]) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: zeroY))
            for point in points { path.addLine(to: point) }
            path.addLine(to: CGPoint(x: size.width, y: zeroY))
            path.closeSubpath()
            return path
        }

        // The selected band on its own, lightly.
        if bands.indices.contains(selected), bands[selected].isActive {
            let band = bands[selected]
            context.fill(area(curve { EQMath.response(of: band, at: $0) }),
                         with: .color(Self.color(selected).opacity(0.18)))
        }
        // The overall response.
        let total = curve { EQMath.response(of: bands, at: $0) }
        context.fill(area(total), with: .color(tint.opacity(0.22)))
        var line = Path()
        line.addLines(total)
        context.stroke(line, with: .color(.white.opacity(0.9)), lineWidth: 1.75)
    }

    // MARK: Handles

    private func handle(_ index: Int, width: CGFloat, height: CGFloat) -> some View {
        let band = bands[index]
        let color = Self.color(index)
        let isSelected = selected == index
        let at = point(band, width: width, height: height)
        let half = handleSize / 2 + 3
        return ZStack {
            Circle()
                .fill(band.enabled ? color : Color.black.opacity(0.65))
                .frame(width: handleSize, height: handleSize)
            Circle()
                .strokeBorder(band.enabled ? Color.white : color, lineWidth: isSelected ? 2.5 : 1.5)
                .frame(width: handleSize, height: handleSize)
            Text("\(index + 1)")
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(band.enabled ? Color.black : color)
        }
        .frame(width: handleSize + 6, height: handleSize + 6)
        .contentShape(Rectangle())
        // As in the waveform editor: gestures, cursor and tooltip go BEFORE .position,
        // so they only cover the point itself.
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("eq"))
            .onChanged { value in drag(index, value, width: width, height: height) }
            .onEnded { _ in
                dragging = nil
                dragStart = nil
            })
        .onTapGesture(count: 2) {
            bands[index].enabled.toggle()
            selected = index
        }
        .simultaneousGesture(TapGesture().onEnded { selected = index })
        .modifier(HandleCursor(enabled: true, dragging: dragging == index, cursor: .openHand))
        .help("\(index + 1) · \(band.kind.title): drag to adjust, double-click to turn on or off")
        .position(x: min(max(at.x, half), width - half), y: min(max(at.y, half), height - half))
        .zIndex(isSelected ? 1 : 0)
    }

    private func drag(_ index: Int, _ value: DragGesture.Value, width: CGFloat, height: CGFloat) {
        if dragging != index || dragStart == nil {
            dragging = index
            selected = index
            dragStart = (bands[index].frequency, bands[index].gain)
        }
        guard let start = dragStart else { return }
        var band = bands[index]
        band.enabled = true
        // Move relative to where the point was grabbed, so it doesn't jump.
        let newX = x(start.frequency, width) + value.translation.width
        band.frequency = roundedFrequency(frequency(newX, width))
        if band.kind.hasGain {
            let newY = y(start.gain, height) + value.translation.height
            band.gain = (min(EQBand.gainRange.upperBound, max(EQBand.gainRange.lowerBound, gain(newY, height))) * 10).rounded() / 10
        }
        bands[index] = band
    }

    private func roundedFrequency(_ hz: Double) -> Double {
        let clamped = min(EQBand.frequencyRange.upperBound, max(EQBand.frequencyRange.lowerBound, hz))
        return clamped < 1_000 ? clamped.rounded() : (clamped / 10).rounded() * 10
    }

    // MARK: Band controls

    private var bandPicker: some View {
        HStack(spacing: 4) {
            ForEach(bands.indices, id: \.self) { index in
                let band = bands[index]
                Button {
                    selected = index
                } label: {
                    Text("\(index + 1)")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(band.enabled ? Color.black : Self.color(index))
                        .frame(maxWidth: .infinity, minHeight: 18)
                        .background(RoundedRectangle(cornerRadius: 4)
                            .fill(band.enabled ? Self.color(index) : Color.white.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(Color.white.opacity(selected == index ? 0.9 : 0), lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .help(band.kind.title)
            }
        }
    }

    private func bandDetail(_ index: Int) -> some View {
        let band = bands[index]
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle(isOn: $bands[index].enabled) {
                    Text("\(index + 1) · \(band.kind.title)").font(.callout.weight(.semibold))
                }
                Spacer()
                Button("Reset Band") { bands[index] = EQBand.defaults[index] }
                    .controlSize(.small)
                    .disabled(band == EQBand.defaults[index])
            }
            EQSlider(title: "Freq", value: Binding(
                        get: { log10(bands[index].frequency) },
                        set: { value in edit(index) { $0.frequency = roundedFrequency(pow(10, value)) } }),
                     range: log10(EQBand.frequencyRange.lowerBound)...log10(EQBand.frequencyRange.upperBound),
                     display: Self.frequencyText(band.frequency),
                     reset: { edit(index) { $0.frequency = EQBand.defaults[index].frequency } })
            if band.kind.hasGain {
                EQSlider(title: "Gain", value: Binding(
                            get: { bands[index].gain },
                            set: { value in edit(index) { $0.gain = (value * 2).rounded() / 2 } }),
                         range: EQBand.gainRange,
                         display: abs(band.gain) < 0.05 ? "0 dB" : String(format: "%+.1f dB", band.gain),
                         reset: { edit(index) { $0.gain = 0 } })
            }
            if band.kind.hasQ {
                EQSlider(title: "Q", value: Binding(
                            get: { log10(bands[index].q) },
                            set: { value in edit(index) { $0.q = (pow(10, value) * 100).rounded() / 100 } }),
                         range: log10(EQBand.qRange.lowerBound)...log10(EQBand.qRange.upperBound),
                         display: String(format: "%.2f", band.q),
                         reset: { edit(index) { $0.q = 1 } })
            }
        }
    }

    /// Changes a band from its controls, turning it on (any change means you want to hear it).
    private func edit(_ index: Int, _ change: (inout EQBand) -> Void) {
        var band = bands[index]
        change(&band)
        band.enabled = true
        bands[index] = band
    }

    static func frequencyText(_ hz: Double) -> String {
        hz >= 1_000 ? String(format: hz >= 10_000 ? "%.1f kHz" : "%.2f kHz", hz / 1_000) : "\(Int(hz.rounded())) Hz"
    }
}

/// A compact slider row for the EQ: title, slider, value (double-click the value to reset).
private struct EQSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let display: String
    let reset: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 58, alignment: .leading)
            Slider(value: $value, in: range)
                .controlSize(.small)
            Text(display)
                .font(.callout.monospacedDigit())
                .frame(width: 66, alignment: .trailing)
                .onTapGesture(count: 2) { reset() }
                .help("Double-click to reset")
        }
    }
}
