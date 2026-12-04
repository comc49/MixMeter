import Foundation

/// A built-in idea of what the balance should be, for when no reference
/// has been saved.
///
/// The numbers behind each preset are starting guesses, like the original
/// thresholds. A saved `MixReference` is measured in the real room and is
/// the better choice once there is one.
public enum MixPreset: String, CaseIterable, Sendable {
    /// Drums, bass and a subwoofer: plenty of low end is expected.
    case fullBand
    /// Acoustic guitar, piano and voices: no kick or sub, so less low end is expected.
    case acousticSet
    /// One person talking: almost no low end, and little in the upper mids.
    case speech

    public var name: String {
        switch self {
        case .fullBand: return "Full band"
        case .acousticSet: return "Acoustic set"
        case .speech: return "Speech"
        }
    }

    /// How far above the mids each band may sit before it is flagged.
    public var thresholds: WarningThresholds {
        switch self {
        case .fullBand:
            return WarningThresholds(lowEndAboveMid: 12, lowMidAboveMid: 6, presenceAboveMid: 2)
        case .acousticSet:
            return WarningThresholds(lowEndAboveMid: 6, lowMidAboveMid: 6, presenceAboveMid: 2)
        case .speech:
            // A voice is strongest in the low mids, so they get more room.
            // Anything in the low end is rumble or handling noise.
            return WarningThresholds(lowEndAboveMid: 0, lowMidAboveMid: 8, presenceAboveMid: 0)
        }
    }
}

/// The balance of a mix the user liked, saved so later mixes can be compared
/// with it. It can come from the band itself or from a recording played
/// through the PA.
///
/// Only the balance is kept (each band compared with the mids), not the
/// overall loudness, so a quieter or louder mix with the same balance matches.
public struct MixReference: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String

    /// How far above the mids each band sat when the reference was saved, in dB.
    public var lowEndAboveMid: Float
    public var lowMidAboveMid: Float
    public var presenceAboveMid: Float

    /// How far a band may rise above the reference before it is flagged, in
    /// dB. A mix never repeats exactly, so some room is needed. A starting guess.
    public static let tolerance: Float = 3

    public init(id: UUID = UUID(), name: String, levels: BandLevels) {
        self.id = id
        self.name = name
        self.lowEndAboveMid = levels.decibelsAboveMid(.lowEnd)
        self.lowMidAboveMid = levels.decibelsAboveMid(.lowMid)
        self.presenceAboveMid = levels.decibelsAboveMid(.presence)
    }

    /// A band is flagged once it is more than `tolerance` above where it sat
    /// in the reference.
    public var thresholds: WarningThresholds {
        WarningThresholds(
            lowEndAboveMid: lowEndAboveMid + Self.tolerance,
            lowMidAboveMid: lowMidAboveMid + Self.tolerance,
            presenceAboveMid: presenceAboveMid + Self.tolerance
        )
    }
}

/// What the live mix is judged against: a preset or a saved reference.
public enum MixTarget: Equatable, Sendable {
    case preset(MixPreset)
    case reference(MixReference)

    public var name: String {
        switch self {
        case .preset(let preset): return preset.name
        case .reference(let reference): return reference.name
        }
    }

    public var thresholds: WarningThresholds {
        switch self {
        case .preset(let preset): return preset.thresholds
        case .reference(let reference): return reference.thresholds
        }
    }

    /// True for the speech preset, where advice about bass, kick and guitars
    /// would make no sense.
    public var isSpeech: Bool {
        self == .preset(.speech)
    }
}
