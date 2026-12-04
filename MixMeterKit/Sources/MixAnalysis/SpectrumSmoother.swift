import Foundation

/// Averages the power spectrum over a few seconds.
///
/// A single 85 ms block of music swings wildly: one kick drum hit would flash
/// a "boomy" warning. Problems should describe the mix, not one note, so they
/// are judged on this slower average. Averaging the whole spectrum (and not
/// only the band totals) also keeps the detail needed to say *which*
/// frequency inside a band is the loud one.
public struct SpectrumSmoother: Sendable {
    /// Roughly how many seconds of sound the average covers.
    public var timeConstant: Double

    /// The current average power per bin, or nil before the first block arrives.
    public private(set) var power: [Float]?

    public init(timeConstant: Double = 3) {
        self.timeConstant = timeConstant
    }

    /// Mixes a new spectrum into the average and returns the result.
    ///
    /// - Parameters:
    ///   - new: the power spectrum of the latest block.
    ///   - duration: how many seconds have passed since the previous block.
    public mutating func add(_ new: [Float], duration: Double) -> [Float] {
        // Start again if this is the first block, or the spectrum changed
        // size (for example a different microphone with another sample rate).
        guard var average = power, average.count == new.count else {
            power = new
            return new
        }

        // Standard exponential moving average. `weight` is the share the new
        // block gets: small for short blocks, so the average moves slowly.
        let weight = Float(1 - exp(-duration / timeConstant))
        for bin in average.indices {
            average[bin] += (new[bin] - average[bin]) * weight
        }

        power = average
        return average
    }

    /// Forgets the average, for example when the meter is stopped.
    public mutating func reset() {
        power = nil
    }
}
