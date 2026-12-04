import Foundation

/// A kind of balance problem the meter can detect. Each one is about one band.
///
/// This only says *which band* is too loud. `MixProblem` adds the exact
/// frequency and what to do about it.
public enum MixWarning: CaseIterable, Sendable, Equatable {
    case tooMuchLowEnd
    case muddy
    case harsh

    /// The band this warning is about.
    public var band: MixBand {
        switch self {
        case .tooMuchLowEnd: return .lowEnd
        case .muddy: return .lowMid
        case .harsh: return .presence
        }
    }
}

/// How far above the mids a band may sit before it is flagged, in dB per octave.
///
/// The defaults are the "Full band" preset. A `MixPreset` or a saved
/// `MixReference` supplies other values.
///
/// These defaults are starting guesses, not measured values. Music normally
/// has more energy in the lows than in the mids, and less in the highs, which
/// is why the allowances differ. They need tuning against recordings of real
/// services in the real room.
public struct WarningThresholds: Sendable, Equatable {
    public var lowEndAboveMid: Float = 12
    public var lowMidAboveMid: Float = 6
    public var presenceAboveMid: Float = 2

    /// Below this overall level (dBFS) the room counts as quiet and no
    /// warnings are given, because the balance of background noise means nothing.
    /// A quiet office measured about −47 dBFS on a Mac's microphone, and room
    /// hum alone set off every warning, so this sits a little above that.
    public var quietBelow: Float = -40

    public init() {}

    public init(lowEndAboveMid: Float, lowMidAboveMid: Float, presenceAboveMid: Float) {
        self.lowEndAboveMid = lowEndAboveMid
        self.lowMidAboveMid = lowMidAboveMid
        self.presenceAboveMid = presenceAboveMid
    }

    func allowance(for warning: MixWarning) -> Float {
        switch warning {
        case .tooMuchLowEnd: return lowEndAboveMid
        case .muddy: return lowMidAboveMid
        case .harsh: return presenceAboveMid
        }
    }
}

/// The meter's verdict on one set of band levels.
public struct MixAssessment: Sendable, Equatable {
    /// True when there is not enough sound to judge.
    public var isTooQuiet: Bool
    public var warnings: [MixWarning]

    public init(levels: BandLevels, thresholds: WarningThresholds = WarningThresholds()) {
        guard levels.totalDecibels >= thresholds.quietBelow else {
            self.isTooQuiet = true
            self.warnings = []
            return
        }

        self.isTooQuiet = false
        self.warnings = MixWarning.allCases.filter { warning in
            levels.decibelsAboveMid(warning.band) > thresholds.allowance(for: warning)
        }
    }
}
