import Foundation

/// A warning made specific: which frequency is the loud one, how much to cut,
/// and what to try at the console.
public struct MixProblem: Sendable, Equatable {
    public let warning: MixWarning

    /// The loudest frequency inside the flagged band, in Hz, rounded to a
    /// value a sound tech would dial in (310 Hz, not 307.6 Hz).
    public let frequency: Double

    /// A starting point for the cut, in dB. It is how far the band is over
    /// its allowance, kept between 2 and 6 so the advice never asks for a cut
    /// too small to hear or large enough to hollow out the mix.
    public let suggestedCut: Int

    /// True when one frequency stands far above the rest of its band. That
    /// points at a room resonance or the start of feedback, which needs a
    /// narrow cut, and not at several instruments piling up, which needs a
    /// wide one.
    public let isNarrow: Bool

    /// True when the mix is one person talking. The fix then talks about the
    /// speaking microphone and not about band instruments.
    public let isSpeech: Bool

    /// A peak this many times stronger than the band's average counts as
    /// narrow (10 times the power is 10 dB). A starting guess, like the
    /// thresholds.
    static let narrowPeakRatio: Float = 10

    /// Works out the details of one warning.
    ///
    /// - Parameters:
    ///   - warning: a warning from `MixAssessment`.
    ///   - levels: the band levels the warning was raised on.
    ///   - power: the averaged power spectrum those levels came from.
    ///   - binWidth: width of one spectrum bin in Hz.
    ///   - thresholds: the allowances the warning was raised with.
    ///   - isSpeech: true when judging one person talking.
    public init(
        warning: MixWarning,
        levels: BandLevels,
        power: [Float],
        binWidth: Double,
        thresholds: WarningThresholds = WarningThresholds(),
        isSpeech: Bool = false
    ) {
        self.warning = warning
        self.isSpeech = isSpeech

        let excess = levels.decibelsAboveMid(warning.band) - thresholds.allowance(for: warning)
        self.suggestedCut = min(max(Int(excess.rounded(.up)), 2), 6)

        let range = warning.band.range
        guard let bins = BandLevels.bins(in: range, binWidth: binWidth, binCount: power.count) else {
            // No spectrum detail for this band: fall back to its middle.
            self.frequency = Self.rounded((range.lowerBound * range.upperBound).squareRoot())
            self.isNarrow = false
            return
        }

        // Find the loudest bin in the band, and the band's average for comparison.
        var peakBin = bins.lowerBound
        var total: Float = 0
        for bin in bins {
            total += power[bin]
            if power[bin] > power[peakBin] {
                peakBin = bin
            }
        }
        let average = total / Float(bins.count)

        self.frequency = Self.rounded(Double(peakBin) * binWidth)
        self.isNarrow = average > 0 && power[peakBin] / average > Self.narrowPeakRatio
    }

    /// What is wrong, in a few words: "Muddy around 310 Hz".
    public var title: String {
        if isNarrow {
            return "Ringing at \(frequencyText)"
        }
        switch warning {
        case .tooMuchLowEnd: return "Boomy around \(frequencyText)"
        case .muddy: return "Muddy around \(frequencyText)"
        case .harsh: return "Harsh around \(frequencyText)"
        }
    }

    /// What to try. The meter hears the whole room, so it names the usual
    /// suspects for the band; it cannot know which instrument is the cause.
    public var fix: String {
        if isNarrow {
            return "One frequency is much louder than the rest. Make a narrow EQ cut of about \(suggestedCut) dB at \(frequencyText) on the main mix. If it whistles or keeps growing, it is feedback: turn down the microphone that causes it."
        }
        if isSpeech {
            return speechFix
        }
        switch warning {
        case .tooMuchLowEnd:
            return "Lower the bass or kick about \(suggestedCut) dB, or turn the subwoofer down. Set a low cut near 100 Hz on vocals, guitars and keys so only bass and kick reach the sub."
        case .muddy:
            return "Cut about \(suggestedCut) dB at \(frequencyText) with a wide EQ band on whichever of keys, acoustic guitar or vocals sounds fullest. If you cannot tell which, make the cut on the main mix EQ."
        case .harsh:
            return "Cut about \(suggestedCut) dB at \(frequencyText) with a wide EQ band on whichever of electric guitar, cymbals or lead vocal is loudest. If you cannot tell which, make the cut on the main mix EQ."
        }
    }

    /// The fix when the mix is one person talking.
    private var speechFix: String {
        switch warning {
        case .tooMuchLowEnd:
            return "Set a low cut (high-pass filter) at about 100 Hz on the speaking microphone. A voice has nothing useful below that; what is there is rumble, popping and handling noise."
        case .muddy:
            return "Cut about \(suggestedCut) dB at \(frequencyText) with a wide EQ band on the speaking microphone. A microphone held very close also adds this; moving it back a little helps."
        case .harsh:
            return "Cut about \(suggestedCut) dB at \(frequencyText) with a wide EQ band on the speaking microphone."
        }
    }

    /// The frequency as text: "310 Hz" or "3.2 kHz".
    public var frequencyText: String {
        if frequency < 1_000 {
            return "\(Int(frequency)) Hz"
        }
        let kilohertz = frequency / 1_000
        if kilohertz == kilohertz.rounded() {
            return "\(Int(kilohertz)) kHz"
        }
        return String(format: "%.1f kHz", kilohertz)
    }

    /// Rounds to the nearest 5 Hz below 100 Hz, 10 Hz below 1 kHz, and 100 Hz above.
    static func rounded(_ frequency: Double) -> Double {
        let step: Double
        if frequency < 100 {
            step = 5
        } else if frequency < 1_000 {
            step = 10
        } else {
            step = 100
        }
        return (frequency / step).rounded() * step
    }
}
