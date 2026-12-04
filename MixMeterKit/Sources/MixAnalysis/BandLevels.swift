import Foundation

/// The frequency ranges the meter reports on. Each one maps to something a
/// sound tech can hear and act on.
public enum MixBand: CaseIterable, Sendable {
    /// Kick drum and bass fundamentals. Too much sounds boomy.
    case lowEnd
    /// Where keys, guitars and vocals pile up. Too much sounds muddy.
    case lowMid
    /// The body of most instruments. Used as the reference the others are compared with.
    case mid
    /// Vocal clarity and guitar bite. Too much sounds harsh.
    case presence
    /// Cymbals and breath. Reported, but no warning uses it yet.
    case air

    /// Lower and upper edge of the band in Hz.
    public var range: ClosedRange<Double> {
        switch self {
        case .lowEnd: return 40...120
        case .lowMid: return 200...500
        case .mid: return 500...2_000
        case .presence: return 2_000...5_000
        case .air: return 5_000...12_000
        }
    }

    public var name: String {
        switch self {
        case .lowEnd: return "Low end"
        case .lowMid: return "Low mids"
        case .mid: return "Mids"
        case .presence: return "Presence"
        case .air: return "Air"
        }
    }

    /// How many octaves wide the band is. 500 to 2,000 Hz is two doublings, so 2 octaves.
    var octaves: Double {
        log2(range.upperBound / range.lowerBound)
    }
}

/// How loud each band is at one moment.
public struct BandLevels: Sendable, Equatable {
    /// Quietest level reported, so silence shows as −120 dB and not minus infinity.
    public static let floorDecibels: Float = -120

    /// Power per octave for each band (linear, not dB).
    ///
    /// Bands have different widths, and a wider band collects more energy just
    /// by being wider. Dividing by the width in octaves makes the bands fair
    /// to compare with each other.
    public var powerPerOctave: [MixBand: Float]

    /// Power of everything between the lowest and highest band edge (linear).
    public var totalPower: Float

    public init(powerPerOctave: [MixBand: Float], totalPower: Float) {
        self.powerPerOctave = powerPerOctave
        self.totalPower = totalPower
    }

    /// Measures the bands from a power spectrum made by `SpectrumAnalyzer`.
    ///
    /// - Parameters:
    ///   - power: power per frequency bin.
    ///   - binWidth: width of one bin in Hz.
    public init(power: [Float], binWidth: Double) {
        var powerPerOctave: [MixBand: Float] = [:]
        for band in MixBand.allCases {
            let bandPower = Self.sum(power, binWidth: binWidth, range: band.range)
            powerPerOctave[band] = bandPower / Float(band.octaves)
        }
        self.powerPerOctave = powerPerOctave
        self.totalPower = Self.sum(power, binWidth: binWidth, range: 40...12_000)
    }

    /// Level of one band in dB per octave, relative to full scale.
    public func decibels(_ band: MixBand) -> Float {
        Self.decibels(fromPower: powerPerOctave[band] ?? 0)
    }

    /// Overall level in dBFS. This is relative to the loudest sound the
    /// microphone can record, not a real-world dB SPL reading.
    public var totalDecibels: Float {
        Self.decibels(fromPower: totalPower)
    }

    /// How many dB a band sits above (positive) or below (negative) the mids.
    public func decibelsAboveMid(_ band: MixBand) -> Float {
        decibels(band) - decibels(.mid)
    }

    static func decibels(fromPower power: Float) -> Float {
        guard power > 0 else { return floorDecibels }
        return max(10 * log10(power), floorDecibels)
    }

    /// The bins whose centre frequency is inside `range`, or nil if there are none.
    static func bins(in range: ClosedRange<Double>, binWidth: Double, binCount: Int) -> ClosedRange<Int>? {
        let firstBin = max(Int((range.lowerBound / binWidth).rounded(.up)), 0)
        let lastBin = min(Int((range.upperBound / binWidth).rounded(.down)), binCount - 1)
        guard firstBin <= lastBin else { return nil }
        return firstBin...lastBin
    }

    /// Adds up the power of every bin whose centre frequency is inside `range`.
    private static func sum(_ power: [Float], binWidth: Double, range: ClosedRange<Double>) -> Float {
        guard let bins = bins(in: range, binWidth: binWidth, binCount: power.count) else { return 0 }

        var total: Float = 0
        for bin in bins {
            total += power[bin]
        }
        return total / SpectrumAnalyzer.hannPowerSpread
    }
}
