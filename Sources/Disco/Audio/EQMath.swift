import Foundation

/// Filter maths for the parametric EQ: the response curve the editor draws (standard
/// "Audio EQ Cookbook" biquads, which is close to what Apple's EQ unit does) and the
/// Q → bandwidth conversion the engine needs.
enum EQMath {
    /// Sample rate used for drawing. The curve hardly changes between 44.1 and 96 kHz.
    private static let sampleRate = 48_000.0

    /// A bell's width as Apple's EQ wants it: bandwidth in octaves.
    static func octaves(q: Double) -> Double {
        let q = min(EQBand.qRange.upperBound, max(EQBand.qRange.lowerBound, q))
        return min(5, max(0.05, 2 / log(2) * asinh(1 / (2 * q))))
    }

    /// Gain in dB that `band` applies at `frequency` (0 when the band is off).
    static func response(of band: EQBand, at frequency: Double) -> Double {
        guard band.isActive else { return 0 }
        let (b, a) = coefficients(band)
        let w = 2 * Double.pi * frequency / sampleRate
        let numRe = b.0 + b.1 * cos(w) + b.2 * cos(2 * w)
        let numIm = -(b.1 * sin(w) + b.2 * sin(2 * w))
        let denRe = a.0 + a.1 * cos(w) + a.2 * cos(2 * w)
        let denIm = -(a.1 * sin(w) + a.2 * sin(2 * w))
        let num = numRe * numRe + numIm * numIm
        let den = max(1e-20, denRe * denRe + denIm * denIm)
        return 10 * log10(max(1e-20, num / den))
    }

    /// Sum of every band's gain at `frequency`.
    static func response(of bands: [EQBand], at frequency: Double) -> Double {
        bands.reduce(0) { $0 + response(of: $1, at: frequency) }
    }

    private static func coefficients(_ band: EQBand) -> ((Double, Double, Double), (Double, Double, Double)) {
        let f0 = min(sampleRate * 0.45, max(10, band.frequency))
        let w0 = 2 * Double.pi * f0 / sampleRate
        let cosW = cos(w0)
        let sinW = sin(w0)
        let gain = min(EQBand.gainRange.upperBound, max(EQBand.gainRange.lowerBound, band.gain))
        let A = pow(10, gain / 40)
        switch band.kind {
        case .bell:
            let alpha = sinW / (2 * min(EQBand.qRange.upperBound, max(EQBand.qRange.lowerBound, band.q)))
            return ((1 + alpha * A, -2 * cosW, 1 - alpha * A),
                    (1 + alpha / A, -2 * cosW, 1 - alpha / A))
        case .lowShelf:
            let alpha = sinW / 2 * sqrt(2)
            let root = 2 * sqrt(A) * alpha
            return ((A * ((A + 1) - (A - 1) * cosW + root),
                     2 * A * ((A - 1) - (A + 1) * cosW),
                     A * ((A + 1) - (A - 1) * cosW - root)),
                    ((A + 1) + (A - 1) * cosW + root,
                     -2 * ((A - 1) + (A + 1) * cosW),
                     (A + 1) + (A - 1) * cosW - root))
        case .highShelf:
            let alpha = sinW / 2 * sqrt(2)
            let root = 2 * sqrt(A) * alpha
            return ((A * ((A + 1) + (A - 1) * cosW + root),
                     -2 * A * ((A - 1) + (A + 1) * cosW),
                     A * ((A + 1) + (A - 1) * cosW - root)),
                    ((A + 1) - (A - 1) * cosW + root,
                     2 * ((A - 1) - (A + 1) * cosW),
                     (A + 1) - (A - 1) * cosW - root))
        case .lowCut:
            let alpha = sinW / (2 * 0.7071)
            return (((1 + cosW) / 2, -(1 + cosW), (1 + cosW) / 2),
                    (1 + alpha, -2 * cosW, 1 - alpha))
        case .highCut:
            let alpha = sinW / (2 * 0.7071)
            return (((1 - cosW) / 2, 1 - cosW, (1 - cosW) / 2),
                    (1 + alpha, -2 * cosW, 1 - alpha))
        }
    }
}
