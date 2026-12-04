import Foundation

/// Reduces a power spectrum to a small number of bars for drawing.
///
/// The spectrum has about 2,000 evenly spaced bins, but hearing works in
/// ratios: 100 to 200 Hz sounds like the same step as 1,000 to 2,000 Hz.
/// So the bars are spaced evenly in octaves, as on a graphic equaliser.
public struct SpectrumBars: Sendable, Equatable {
    public static let lowestFrequency: Double = 40
    public static let highestFrequency: Double = 16_000

    /// Level of each bar in dBFS, lowest frequency first.
    public var decibels: [Float]

    public init(decibels: [Float]) {
        self.decibels = decibels
    }

    public init(power: [Float], binWidth: Double, barCount: Int = 40) {
        var decibels: [Float] = []
        decibels.reserveCapacity(barCount)

        for bar in 0..<barCount {
            let range = Self.frequencyRange(ofBar: bar, barCount: barCount)

            // Low bars are narrower than one bin, so always include at least
            // the bin the bar falls in.
            let firstBin = min(Int(range.lowerBound / binWidth), power.count - 1)
            let lastBin = min(max(Int(range.upperBound / binWidth), firstBin), power.count - 1)

            // The loudest bin wins, so a single clear tone stays visible.
            var peak: Float = 0
            for bin in firstBin...lastBin {
                peak = max(peak, power[bin])
            }
            decibels.append(BandLevels.decibels(fromPower: peak))
        }
        self.decibels = decibels
    }

    /// The frequencies one bar covers, in Hz.
    public static func frequencyRange(ofBar bar: Int, barCount: Int) -> ClosedRange<Double> {
        let totalOctaves = log2(highestFrequency / lowestFrequency)
        let octavesPerBar = totalOctaves / Double(barCount)
        let lower = lowestFrequency * pow(2, Double(bar) * octavesPerBar)
        let upper = lowestFrequency * pow(2, Double(bar + 1) * octavesPerBar)
        return lower...upper
    }
}
