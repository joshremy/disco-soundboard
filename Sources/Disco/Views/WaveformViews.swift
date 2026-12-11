import SwiftUI

/// Draws peaks as mirrored bars. `range` selects which slice of the peaks (0…1) to draw.
/// With `reversed`, the peaks are read back to front (for buttons that play backwards);
/// `range` is then measured along the reversed waveform.
struct WaveformShape: Shape {
    let peaks: [Float]
    var range: ClosedRange<Double> = 0...1
    var gain: Float = 1
    var reversed = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard !peaks.isEmpty, rect.width > 1 else { return path }
        let midY = rect.midY
        let count = Double(peaks.count)
        let lower = max(0, min(1, range.lowerBound))
        let upper = max(lower, min(1, range.upperBound))
        let step: CGFloat = 2
        var x: CGFloat = 0
        while x < rect.width {
            let a = lower + (upper - lower) * Double(x / rect.width)
            let b = lower + (upper - lower) * Double(min(rect.width, x + step) / rect.width)
            let from = Int(a * count)
            let to = max(from + 1, Int(b * count))
            var peak: Float = 0
            if from < peaks.count {
                let last = peaks.count - 1
                for i in from..<min(to, peaks.count) { peak = max(peak, peaks[reversed ? last - i : i]) }
            }
            let height = max(0.75, CGFloat(min(1, peak * gain)) * rect.height / 2)
            path.addRect(CGRect(x: rect.minX + x, y: midY - height, width: max(1, step - 0.6), height: height * 2))
            x += step
        }
        return path
    }
}

/// Small background waveform on grid pads (only the trimmed region).
struct MiniWaveform: View {
    let sound: Sound
    @Environment(DiscoController.self) private var controller

    var body: some View {
        Group {
            if let peaks = controller.waveforms.peaks(for: sound.sourceID), !peaks.isEmpty, sound.duration > 0 {
                WaveformShape(peaks: peaks,
                              range: (sound.playStart / sound.duration)...(sound.playEnd / sound.duration),
                              gain: Float(pow(10, sound.settings.gainDB / 20)),
                              reversed: sound.settings.reverse)
            } else {
                Color.clear
            }
        }
        .task(id: sound.sourceID) {
            await controller.waveforms.load(sound.sourceID, library: controller.library)
        }
    }
}

/// The editor's waveform: drag the yellow lines to trim, the round handles to fade,
/// pinch or use the slider to zoom, drag the overview to move around, click to listen.
struct WaveformEditor: View {
    /// Fine peaks across the whole file (falls back to `overviewPeaks` while loading).
    let detailPeaks: [Float]?
    /// Coarse peaks across the whole file, for the overview strip.
    let overviewPeaks: [Float]?
    let duration: Double
    @Binding var trimStart: Double
    @Binding var trimEnd: Double
    @Binding var fadeIn: Double
    @Binding var fadeOut: Double
    var gain: Float = 1
    var tint: Color = Theme.accent
    /// Draw the waveform back to front. Every time the editor deals in (trim, fades,
    /// playhead, scrub) is then measured along the reversed waveform.
    var reversed = false
    /// Absolute file time of the playhead, if the sound is playing.
    var playhead: () -> Double?
    /// Click on the waveform: play from that time.
    var onScrub: (Double) -> Void

    @State private var zoom: Double
    @State private var viewStart: Double
    @State private var pinch: (zoom: Double, anchorTime: Double)?
    @State private var activeFade: FadeEdge?
    /// The IN / OUT line being dragged, and how far from the line (in points) it was
    /// grabbed, so the line moves with the pointer instead of jumping onto it.
    @State private var trimDrag: (edge: TrimEdge, start: CGPoint, grabOffset: CGFloat)?
    /// The trim point the slider and zoom buttons keep in view once the trimmed region
    /// no longer fits: whichever was dragged last (IN to start with).
    @State private var focusEdge: TrimEdge = .start

    private enum FadeEdge { case fadeIn, fadeOut }
    private enum TrimEdge { case start, end }

    private let minimumLength = 0.01
    private let handleHit: CGFloat = 12
    /// Height of the strip at the top of the waveform where the round fade handles sit.
    private let fadeZone: CGFloat = 24

    init(detailPeaks: [Float]?, overviewPeaks: [Float]?, duration: Double,
         trimStart: Binding<Double>, trimEnd: Binding<Double>,
         fadeIn: Binding<Double>, fadeOut: Binding<Double>,
         gain: Float = 1, tint: Color = Theme.accent, reversed: Bool = false,
         playhead: @escaping () -> Double?, onScrub: @escaping (Double) -> Void,
         initialZoom: Double = 1, initialViewStart: Double = 0) {
        self.detailPeaks = detailPeaks
        self.overviewPeaks = overviewPeaks
        self.duration = duration
        _trimStart = trimStart
        _trimEnd = trimEnd
        _fadeIn = fadeIn
        _fadeOut = fadeOut
        self.gain = gain
        self.tint = tint
        self.reversed = reversed
        self.playhead = playhead
        self.onScrub = onScrub
        _zoom = State(initialValue: initialZoom)
        _viewStart = State(initialValue: initialViewStart)
    }

    var body: some View {
        VStack(spacing: 6) {
            mainWaveform.frame(height: 120)
            zoomBar
            // Navigator: only needed once zoomed in.
            if zoom > 1.001 {
                overview.frame(height: 20)
            }
        }
    }

    // MARK: Geometry

    /// Deepest zoom: 64× or a 50 ms window, whichever is wider.
    private var maxZoom: Double { max(1, min(64, duration / 0.05)) }
    private var span: Double { duration / max(1, zoom) }
    private var viewEnd: Double { viewStart + span }
    private var fadeInEnd: Double { min(trimEnd, trimStart + max(0, fadeIn)) }
    private var fadeOutStart: Double { max(trimStart, trimEnd - max(0, fadeOut)) }

    private func x(_ time: Double, _ width: CGFloat) -> CGFloat {
        guard span > 0 else { return 0 }
        return CGFloat((time - viewStart) / span) * width
    }

    private func time(_ x: CGFloat, _ width: CGFloat) -> Double {
        min(duration, max(0, viewStart + Double(x / max(1, width)) * span))
    }

    private func clampedStart(_ start: Double, span: Double) -> Double {
        min(max(0, start), max(0, duration - span))
    }

    /// Zooms while keeping `anchorTime` at the same spot (`fraction` across the view).
    private func setZoom(_ value: Double, keeping anchorTime: Double, at fraction: Double) {
        let newZoom = min(maxZoom, max(1, value))
        let newSpan = duration / newZoom
        zoom = newZoom
        viewStart = clampedStart(anchorTime - fraction * newSpan, span: newSpan)
    }

    // MARK: Main waveform

    private var mainWaveform: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = geo.size.height
            let startX = x(trimStart, width)
            let endX = x(trimEnd, width)
            let visibleStart = min(width, max(0, startX))
            let visibleEnd = min(width, max(0, endX))
            let peaks = (detailPeaks?.isEmpty == false ? detailPeaks : overviewPeaks) ?? []
            let range = duration > 0 ? (viewStart / duration)...(min(1, viewEnd / duration)) : 0...1

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.35))

                if !peaks.isEmpty {
                    WaveformShape(peaks: peaks, range: range, gain: gain, reversed: reversed)
                        .fill(Color.white.opacity(0.22))
                    WaveformShape(peaks: peaks, range: range, gain: gain, reversed: reversed)
                        .fill(tint)
                        .mask(alignment: .leading) {
                            Rectangle()
                                .frame(width: max(0, visibleEnd - visibleStart))
                                .offset(x: visibleStart)
                        }
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Dim what won't play.
                Rectangle().fill(Color.black.opacity(0.45)).frame(width: visibleStart)
                Rectangle().fill(Color.black.opacity(0.45))
                    .frame(width: max(0, width - visibleEnd))
                    .offset(x: visibleEnd)

                fadeEnvelopes(width: width, height: height)

                // Click anywhere to listen from that point.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { location in onScrub(time(location.x, width)) }

                TimelineView(.animation(minimumInterval: 1 / 60)) { _ in
                    if let now = playhead() {
                        let px = x(now, width)
                        if px >= 0 && px <= width {
                            Rectangle()
                                .fill(Color.white)
                                .frame(width: 2, height: height)
                                .shadow(color: .white.opacity(0.8), radius: 3)
                                .offset(x: px - 1)
                                .allowsHitTesting(false)
                        }
                    }
                }

                let fadeXs = [x(fadeInEnd, width), x(fadeOutStart, width)]
                trimHandle(.start, at: startX, other: endX, fades: fadeXs, width: width, height: height)
                trimHandle(.end, at: endX, other: startX, fades: fadeXs, width: width, height: height)

                fadeHandle(.fadeIn, at: fadeXs[0], width: width, height: height)
                    .zIndex(1)
                fadeHandle(.fadeOut, at: fadeXs[1], width: width, height: height)
                    .zIndex(1)
            }
            .coordinateSpace(name: "wave")
            .simultaneousGesture(pinchGesture(width: width))
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    /// Shades the faded-out part of the waveform and draws the fade curves (matching the
    /// engine's quadratic fades), mirrored above and below the centre line.
    private func fadeEnvelopes(width: CGFloat, height: CGFloat) -> some View {
        Canvas { context, size in
            let mid = size.height / 2
            let half = size.height / 2 - 3
            func draw(from start: Double, to end: Double, rising: Bool) {
                guard end - start > 0.0005 else { return }
                let steps = 48
                let points: [CGPoint] = (0...steps).map { i in
                    let f = Double(i) / Double(steps)
                    let gain = rising ? f * f : (1 - f) * (1 - f)
                    return CGPoint(x: x(start + (end - start) * f, size.width), y: mid - CGFloat(gain) * half)
                }
                let mirrored = points.map { CGPoint(x: $0.x, y: 2 * mid - $0.y) }
                var above = Path()
                above.move(to: CGPoint(x: points[0].x, y: 0))
                for point in points { above.addLine(to: point) } // addLines() would start a new subpath
                above.addLine(to: CGPoint(x: points[steps].x, y: 0))
                above.closeSubpath()
                var below = Path()
                below.move(to: CGPoint(x: points[0].x, y: size.height))
                for point in mirrored { below.addLine(to: point) }
                below.addLine(to: CGPoint(x: points[steps].x, y: size.height))
                below.closeSubpath()
                context.fill(above, with: .color(.black.opacity(0.42)))
                context.fill(below, with: .color(.black.opacity(0.42)))
                var curve = Path()
                curve.addLines(points)
                var curve2 = Path()
                curve2.addLines(mirrored)
                context.stroke(curve, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
                context.stroke(curve2, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
            }
            draw(from: trimStart, to: fadeInEnd, rising: true)
            draw(from: fadeOutStart, to: trimEnd, rising: false)
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }

    /// Yellow IN / OUT line. The label sits beside the line on the inside of the trimmed
    /// region, and the line is kept on-screen at the very edges, so nothing gets cut off.
    private func trimHandle(_ edge: TrimEdge, at x: CGFloat, other otherX: CGFloat,
                            fades fadeXs: [CGFloat], width: CGFloat, height: CGFloat) -> some View {
        let isStart = edge == .start
        let lineX = min(max(x, 1), width - 1)
        let otherLineX = min(max(otherX, 1), width - 1)
        let dragging = trimDrag?.edge == edge
        // Pin to the edge only when the point really is at the edge; hide it when it's
        // scrolled out of the zoomed view (but never while it's being dragged).
        let visible = dragging || (x >= -2 && x <= width + 2)
        // Grab area around the line. When IN and OUT are close together their grab areas
        // would overlap and OUT (drawn on top) would steal every click, so each one stops
        // at the midpoint between the two lines.
        let mid = (lineX + otherLineX) / 2
        let grabLeft = isStart ? lineX - handleHit : max(lineX - handleHit, min(lineX - 2, mid))
        let grabRight = isStart ? min(lineX + handleHit, max(lineX + 2, mid)) : lineX + handleHit
        // Leave the top strip free when a round fade handle sits near this line (as it does
        // whenever there's no fade), so grabbing the circle sets the fade, not the trim.
        let fadeNearby = fadeXs.contains { abs(min(max($0, 11), width - 11) - lineX) < handleHit + 11 }
        let topInset: CGFloat = fadeNearby ? min(fadeZone, height / 2) : 0
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Color.yellow)
                .frame(width: 2, height: height)
                .position(x: lineX, y: height / 2)
                .allowsHitTesting(false)
            Text(isStart ? "IN" : "OUT")
                .font(.system(size: 8, weight: .heavy))
                .foregroundStyle(.black)
                .padding(.horizontal, 3)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color.yellow))
                .fixedSize()
                .frame(width: 60, alignment: isStart ? .leading : .trailing)
                .position(x: isStart ? lineX + 1 + 30 : lineX - 1 - 30, y: height - 9)
                .allowsHitTesting(false)
            // The hover, tooltip and drag must be attached BEFORE .position: .position makes
            // a view as big as the whole waveform, so anything attached after it would
            // catch clicks everywhere, and OUT (drawn on top) would take IN's drags.
            Color.clear
                .frame(width: max(4, grabRight - grabLeft), height: max(4, height - topInset))
                .contentShape(Rectangle())
                .modifier(HandleCursor(enabled: visible, dragging: dragging,
                                       cursor: isStart ? EditCursors.trimIn : EditCursors.trimOut))
                .help(isStart ? "Drag to trim the start" : "Drag to trim the end")
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("wave"))
                    .onChanged { value in dragTrim(edge, value, width: width) }
                    .onEnded { _ in trimDrag = nil })
                .position(x: (grabLeft + grabRight) / 2, y: topInset + (height - topInset) / 2)
        }
        .frame(width: width, height: height)
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(visible)
    }

    private func dragTrim(_ edge: TrimEdge, _ value: DragGesture.Value, width: CGFloat) {
        let isStart = edge == .start
        if trimDrag?.edge != edge || trimDrag?.start != value.startLocation {
            // First event of this drag: remember where on the grab area it started.
            let lineX = x(isStart ? trimStart : trimEnd, width)
            trimDrag = (edge, value.startLocation, lineX - value.startLocation.x)
        }
        focusEdge = edge
        let pointerX = value.location.x + (trimDrag?.grabOffset ?? 0)
        let t = min(duration, max(0, viewStart + Double(pointerX / max(1, width)) * span))
        // Zoomed in and dragged past the edge of the view: scroll along with it, so the
        // line never disappears from under the pointer.
        if zoom > 1.001 {
            if t < viewStart {
                viewStart = clampedStart(t, span: span)
            } else if t > viewEnd {
                viewStart = clampedStart(t - span, span: span)
            }
        }
        if isStart {
            let newStart = min(max(0, t), trimEnd - minimumLength)
            if abs(newStart - trimStart) > 0.000_01 { trimStart = newStart }
        } else {
            let newEnd = max(min(duration, t), trimStart + minimumLength)
            if abs(newEnd - trimEnd) > 0.000_01 { trimEnd = newEnd }
        }
    }

    /// Round handle at the top of the waveform marking where a fade ends (in) or begins (out).
    private func fadeHandle(_ edge: FadeEdge, at x: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        let seconds = edge == .fadeIn ? max(0, fadeIn) : max(0, fadeOut)
        let dragging = activeFade == edge
        let onScreen = x >= -2 && x <= width + 2
        return ZStack {
            Circle().fill(Color.white).frame(width: 12, height: 12)
            Circle().strokeBorder(tint, lineWidth: 3).frame(width: 12, height: 12)
        }
        .frame(width: 22, height: 22)
        .contentShape(Rectangle())
        .overlay(alignment: edge == .fadeIn ? .leading : .trailing) {
            if dragging || seconds >= 0.05 {
                Text(seconds < 0.05 ? "No fade" : String(format: "%.1fs", seconds))
                    .font(.system(size: 9, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                    .fixedSize()
                    .offset(x: edge == .fadeIn ? 22 : -22)
                    .allowsHitTesting(false)
            }
        }
        // As with the trim lines, the drag, cursor and tooltip go BEFORE .position, so
        // they only cover the circle itself.
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("wave"))
            .onChanged { value in
                activeFade = edge
                focusEdge = edge == .fadeIn ? .start : .end
                let t = time(value.location.x, width)
                let length = max(0, trimEnd - trimStart)
                if edge == .fadeIn {
                    fadeIn = rounded(min(max(0, t - trimStart), max(0, length - max(0, fadeOut))))
                } else {
                    fadeOut = rounded(min(max(0, trimEnd - t), max(0, length - max(0, fadeIn))))
                }
            }
            .onEnded { _ in activeFade = nil })
        .modifier(HandleCursor(enabled: onScreen, dragging: dragging,
                                  cursor: edge == .fadeIn ? EditCursors.fadeIn : EditCursors.fadeOut))
        .help(edge == .fadeIn ? "Drag to set the fade-in" : "Drag to set the fade-out")
        // Keep the whole circle on-screen when the fade point sits at the very edge,
        // and hide it when the point is scrolled out of the zoomed view.
        .position(x: min(max(x, 11), width - 11), y: 12)
        .frame(width: width, height: height)
        .opacity(onScreen ? 1 : 0)
        .allowsHitTesting(dragging || onScreen)
    }

    private func rounded(_ seconds: Double) -> Double {
        (seconds * 100).rounded() / 100
    }

    private func pinchGesture(width: CGFloat) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let fraction = Double(value.startAnchor.x)
                if pinch == nil { pinch = (zoom, viewStart + fraction * span) }
                guard let start = pinch else { return }
                setZoom(start.zoom * Double(value.magnification), keeping: start.anchorTime, at: fraction)
            }
            .onEnded { _ in pinch = nil }
    }

    // MARK: Overview & zoom controls

    private var overview: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = geo.size.height
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.3))
                if let peaks = overviewPeaks ?? detailPeaks, !peaks.isEmpty {
                    WaveformShape(peaks: peaks, reversed: reversed).fill(Color.white.opacity(0.25))
                }
                if duration > 0 {
                    Rectangle()
                        .fill(tint.opacity(0.3))
                        .frame(width: max(1, width * CGFloat((trimEnd - trimStart) / duration)), height: height)
                        .offset(x: width * CGFloat(trimStart / duration))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.white.opacity(0.1))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5))
                        .frame(width: max(8, width / CGFloat(zoom)), height: height)
                        .offset(x: width * CGFloat(viewStart / duration))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let t = Double(value.location.x / width) * duration
                viewStart = clampedStart(t - span / 2, span: span)
            })
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .help("Drag to move around the zoomed-in waveform")
    }

    private var zoomBar: some View {
        HStack(spacing: 6) {
            Button { stepZoom(by: 0.5) } label: { Image(systemName: "minus.magnifyingglass") }
                .buttonStyle(.borderless)
                .disabled(zoom <= 1.001)
                .help("Zoom out")
            Slider(value: zoomSliderValue, in: 0...1)
                .controlSize(.mini)
                .help("Drag to zoom around the IN / OUT points (or pinch on the waveform)")
            Button { stepZoom(by: 2) } label: { Image(systemName: "plus.magnifyingglass") }
                .buttonStyle(.borderless)
                .disabled(zoom >= maxZoom - 0.001)
                .help("Zoom in")
            Text(zoom < 9.95 ? String(format: "%.1f×", zoom) : String(format: "%.0f×", zoom))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
            Button("Fit") { setZoom(1, keeping: 0, at: 0) }
                .controlSize(.small)
                .disabled(zoom <= 1.001)
                .help("Show the whole file")
        }
        .disabled(maxZoom <= 1.001)
    }

    /// Slider position 0…1 maps logarithmically to 1×…max zoom.
    private var zoomSliderValue: Binding<Double> {
        Binding(
            get: { maxZoom > 1.001 ? log(zoom) / log(maxZoom) : 0 },
            set: { position in zoomAroundTrim(to: pow(maxZoom, position)) }
        )
    }

    private func stepZoom(by factor: Double) {
        zoomAroundTrim(to: zoom * factor)
    }

    /// Zoom for the slider and buttons, focused on the trim points: the trimmed region
    /// stays centred while it fills up to half the view; zooming further keeps the IN
    /// point (a quarter of the way in) or the OUT point (three quarters) in view —
    /// whichever was dragged last. The handover is seamless, so the view never jumps.
    private func zoomAroundTrim(to value: Double) {
        let newZoom = min(maxZoom, max(1, value))
        let newSpan = duration / newZoom
        let ratio = newSpan > 0 ? (trimEnd - trimStart) / newSpan : 0
        let start: Double
        switch focusEdge {
        case .start: start = trimStart - max(0.5 - ratio / 2, 0.25) * newSpan
        case .end: start = trimEnd - min(0.5 + ratio / 2, 0.75) * newSpan
        }
        zoom = newZoom
        viewStart = clampedStart(start, span: newSpan)
    }
}

/// Shows `cursor` while the pointer is over a handle and for the whole drag, even when the
/// pointer runs ahead of the handle (e.g. when it stops at the other trim line). See
/// EditCursors for the trim and fade pointers.
/// Always pops what it pushed, so the pointer can't get stuck or flicker mid-drag.
private struct HandleCursor: ViewModifier {
    var enabled: Bool
    var dragging: Bool
    var cursor: NSCursor
    @State private var hovering = false
    @State private var pushed: NSCursor?

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                hovering = inside
                update(hovering: inside, dragging: dragging, enabled: enabled)
            }
            .onChange(of: dragging) { _, now in update(hovering: hovering, dragging: now, enabled: enabled) }
            .onChange(of: enabled) { _, now in update(hovering: hovering, dragging: dragging, enabled: now) }
            .onDisappear {
                if pushed != nil { NSCursor.pop(); pushed = nil }
            }
    }

    private func update(hovering: Bool, dragging: Bool, enabled: Bool) {
        let wanted: NSCursor? = dragging || (enabled && hovering) ? cursor : nil
        if pushed === wanted { return }
        if pushed != nil { NSCursor.pop(); pushed = nil }
        if let wanted {
            wanted.push()
            pushed = wanted
        }
    }
}
