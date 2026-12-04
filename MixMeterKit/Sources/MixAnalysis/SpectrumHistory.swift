import Foundation

/// The last few seconds of spectrum bars, for the waterfall display.
public struct SpectrumHistory: Sendable, Equatable {
    /// How many rows are kept. The microphone delivers about 12 spectra a
    /// second, so 96 rows is roughly 8 seconds.
    public let capacity: Int

    /// The kept spectra, newest first.
    public private(set) var rows: [SpectrumBars] = []

    public init(capacity: Int = 96) {
        self.capacity = capacity
    }

    /// Adds the latest spectrum and drops the oldest once the history is full.
    public mutating func add(_ bars: SpectrumBars) {
        rows.insert(bars, at: 0)
        if rows.count > capacity {
            rows.removeLast()
        }
    }

    /// Empties the history, for example when the meter is stopped.
    public mutating func reset() {
        rows.removeAll()
    }
}
