import Foundation
import Testing
@testable import MixAnalysis

private let sampleRate: Double = 48_000
private let sampleCount = 4096
private let binWidth = sampleRate / Double(sampleCount) // 11.72 Hz

/// Makes a test signal by adding sine waves together.
private func tones(_ parts: [(frequency: Double, amplitude: Float)]) -> [Float] {
    (0..<sampleCount).map { index in
        let time = Double(index) / sampleRate
        var sample: Float = 0
        for part in parts {
            sample += part.amplitude * Float(sin(2 * Double.pi * part.frequency * time))
        }
        return sample
    }
}

private func spectrum(of samples: [Float]) throws -> [Float] {
    let analyzer = try #require(SpectrumAnalyzer(sampleCount: sampleCount, sampleRate: sampleRate))
    return analyzer.powerSpectrum(of: samples)
}

private func levels(of samples: [Float]) throws -> BandLevels {
    BandLevels(power: try spectrum(of: samples), binWidth: binWidth)
}

/// Band levels with chosen dB values, for testing the rules directly.
private func levels(lowEnd: Float, lowMid: Float, mid: Float, presence: Float, total: Float = -20) -> BandLevels {
    func power(_ decibels: Float) -> Float { pow(10, decibels / 10) }
    return BandLevels(
        powerPerOctave: [
            .lowEnd: power(lowEnd),
            .lowMid: power(lowMid),
            .mid: power(mid),
            .presence: power(presence),
            .air: power(-60),
        ],
        totalPower: power(total)
    )
}

@Suite struct SpectrumAnalyzerTests {
    @Test func fullScaleSineMeasuresZeroDecibels() throws {
        let measured = try levels(of: tones([(1_000, 1.0)]))
        #expect(abs(measured.totalDecibels - 0) < 0.3)
    }

    @Test func halfAmplitudeSineMeasuresSixDecibelsLower() throws {
        let measured = try levels(of: tones([(1_000, 0.5)]))
        #expect(abs(measured.totalDecibels - -6.02) < 0.3)
    }

    @Test func toneLandsInTheRightBand() throws {
        let measured = try levels(of: tones([(300, 0.5)]))
        #expect(measured.decibels(.lowMid) > -12)
        #expect(measured.decibels(.lowEnd) < -60)
        #expect(measured.decibels(.mid) < -60)
        #expect(measured.decibels(.presence) < -60)
    }

    @Test func silenceReportsTheFloor() throws {
        let measured = try levels(of: [Float](repeating: 0, count: sampleCount))
        #expect(measured.totalDecibels == BandLevels.floorDecibels)
    }

    @Test func rejectsUnsupportedSize() {
        #expect(SpectrumAnalyzer(sampleCount: 4097, sampleRate: sampleRate) == nil)
    }
}

@Suite struct MixAssessmentTests {
    @Test func balancedMixHasNoWarnings() {
        let assessment = MixAssessment(levels: levels(lowEnd: -24, lowMid: -28, mid: -30, presence: -36))
        #expect(assessment.isTooQuiet == false)
        #expect(assessment.warnings.isEmpty)
    }

    @Test func flagsMud() {
        let assessment = MixAssessment(levels: levels(lowEnd: -24, lowMid: -22, mid: -30, presence: -36))
        #expect(assessment.warnings == [.muddy])
    }

    @Test func flagsHarshness() {
        let assessment = MixAssessment(levels: levels(lowEnd: -24, lowMid: -28, mid: -30, presence: -26))
        #expect(assessment.warnings == [.harsh])
    }

    @Test func flagsTooMuchLowEnd() {
        let assessment = MixAssessment(levels: levels(lowEnd: -15, lowMid: -28, mid: -30, presence: -36))
        #expect(assessment.warnings == [.tooMuchLowEnd])
    }

    @Test func bandExactlyAtTheAllowanceIsNotFlagged() {
        let assessment = MixAssessment(levels: levels(lowEnd: -24, lowMid: -24, mid: -30, presence: -36))
        #expect(assessment.warnings.isEmpty)
    }

    @Test func quietRoomGivesNoWarnings() {
        // The balance is badly off, but it is too quiet to mean anything.
        let assessment = MixAssessment(levels: levels(lowEnd: -70, lowMid: -70, mid: -100, presence: -70, total: -45))
        #expect(assessment.isTooQuiet)
        #expect(assessment.warnings.isEmpty)
    }

    @Test func realSignalWithStrongLowMidsIsMuddy() throws {
        // A loud 300 Hz tone over a quieter 1 kHz tone, measured end to end.
        let measured = try levels(of: tones([(300, 0.5), (1_000, 0.1)]))
        #expect(MixAssessment(levels: measured).warnings == [.muddy])
    }
}

@Suite struct MixProblemTests {
    /// A spectrum where the low mids are broadly loud, with a gentle peak at
    /// bin 26 (305 Hz), over quieter mids.
    private func broadLowMidSpectrum() -> [Float] {
        var power = [Float](repeating: 0, count: sampleCount / 2)
        for bin in power.indices {
            let frequency = Double(bin) * binWidth
            if (200...500).contains(frequency) {
                power[bin] = 1e-3
            } else if frequency > 500, frequency <= 2_000 {
                power[bin] = 1e-5
            }
        }
        power[26] = 3e-3
        return power
    }

    @Test func broadBuildupNamesTheLoudestFrequencyAndAWideCut() {
        let power = broadLowMidSpectrum()
        let measured = BandLevels(power: power, binWidth: binWidth)
        let problem = MixProblem(warning: .muddy, levels: measured, power: power, binWidth: binWidth)

        #expect(problem.frequency == 300)
        #expect(problem.isNarrow == false)
        #expect(problem.title == "Muddy around 300 Hz")
        #expect(problem.fix.contains("at 300 Hz with a wide EQ band"))
    }

    @Test func singleToneCountsAsRinging() throws {
        // A pure tone is the extreme case of one frequency standing out.
        let power = try spectrum(of: tones([(300, 0.5), (1_000, 0.1)]))
        let measured = BandLevels(power: power, binWidth: binWidth)
        let problem = MixProblem(warning: .muddy, levels: measured, power: power, binWidth: binWidth)

        #expect(problem.frequency == 300)
        #expect(problem.isNarrow)
        #expect(problem.title == "Ringing at 300 Hz")
        #expect(problem.fix.contains("narrow EQ cut"))
    }

    @Test func suggestedCutIsHowFarOverTheAllowance() {
        // Low mids are 9.5 dB above the mids; the allowance is 6, so 3.5 over, rounded up.
        let measured = levels(lowEnd: -24, lowMid: -20.5, mid: -30, presence: -36)
        let problem = MixProblem(warning: .muddy, levels: measured, power: [], binWidth: binWidth)
        #expect(problem.suggestedCut == 4)
        #expect(problem.fix.contains("about 4 dB"))
    }

    @Test func suggestedCutIsNeverBelowTwo() {
        let measured = levels(lowEnd: -24, lowMid: -23.7, mid: -30, presence: -36) // 0.3 dB over
        let problem = MixProblem(warning: .muddy, levels: measured, power: [], binWidth: binWidth)
        #expect(problem.suggestedCut == 2)
    }

    @Test func suggestedCutIsNeverAboveSix() {
        let measured = levels(lowEnd: -24, lowMid: -5, mid: -30, presence: -36) // 19 dB over
        let problem = MixProblem(warning: .muddy, levels: measured, power: [], binWidth: binWidth)
        #expect(problem.suggestedCut == 6)
    }

    @Test func withoutSpectrumDetailItFallsBackToTheMiddleOfTheBand() {
        let measured = levels(lowEnd: -24, lowMid: -20, mid: -30, presence: -36)
        let problem = MixProblem(warning: .muddy, levels: measured, power: [], binWidth: binWidth)
        #expect(problem.frequency == 320) // between 200 and 500 Hz on a musical scale
        #expect(problem.isNarrow == false)
    }

    @Test func eachWarningHasItsOwnWording() {
        let measured = levels(lowEnd: -10, lowMid: -20, mid: -30, presence: -20)
        let boomy = MixProblem(warning: .tooMuchLowEnd, levels: measured, power: [], binWidth: binWidth)
        let harsh = MixProblem(warning: .harsh, levels: measured, power: [], binWidth: binWidth)

        #expect(boomy.title == "Boomy around 70 Hz")
        #expect(boomy.fix.contains("bass or kick"))
        #expect(harsh.title == "Harsh around 3.2 kHz")
        #expect(harsh.fix.contains("at 3.2 kHz"))
    }

    @Test func frequenciesAreRoundedToValuesYouCanDial() {
        #expect(MixProblem.rounded(62.3) == 60)
        #expect(MixProblem.rounded(307.6) == 310)
        #expect(MixProblem.rounded(3_164) == 3_200)
    }
}

@Suite struct MixTargetTests {
    @Test func fullBandPresetMatchesTheDefaults() {
        #expect(MixPreset.fullBand.thresholds == WarningThresholds())
    }

    @Test func speechFlagsLowEndThatAFullBandAllows() {
        // Low end 8 dB above the mids: fine with a kick and bass, rumble under a voice.
        let measured = levels(lowEnd: -22, lowMid: -28, mid: -30, presence: -40)
        #expect(MixAssessment(levels: measured, thresholds: MixPreset.fullBand.thresholds).warnings.isEmpty)
        #expect(MixAssessment(levels: measured, thresholds: MixPreset.speech.thresholds).warnings == [.tooMuchLowEnd])
    }

    @Test func acousticSetAllowsLessLowEndThanAFullBand() {
        let measured = levels(lowEnd: -22, lowMid: -28, mid: -30, presence: -40)
        #expect(MixAssessment(levels: measured, thresholds: MixPreset.acousticSet.thresholds).warnings == [.tooMuchLowEnd])
    }

    @Test func mixThatMatchesItsReferenceHasNoWarnings() {
        // A balance every preset would flag, but it is what the user saved.
        let liked = levels(lowEnd: -10, lowMid: -18, mid: -30, presence: -24)
        let reference = MixReference(name: "Sunday band", levels: liked)
        #expect(MixAssessment(levels: liked, thresholds: reference.thresholds).warnings.isEmpty)
    }

    @Test func referenceIgnoresOverallLoudness() {
        let liked = levels(lowEnd: -10, lowMid: -18, mid: -30, presence: -24)
        let reference = MixReference(name: "Sunday band", levels: liked)
        let sameBalanceQuieter = levels(lowEnd: -20, lowMid: -28, mid: -40, presence: -34)
        #expect(MixAssessment(levels: sameBalanceQuieter, thresholds: reference.thresholds).warnings.isEmpty)
    }

    @Test func driftWithinTheToleranceIsNotFlagged() {
        let reference = MixReference(name: "r", levels: levels(lowEnd: -24, lowMid: -28, mid: -30, presence: -36))
        let twoUp = levels(lowEnd: -24, lowMid: -26, mid: -30, presence: -36) // low mids 2 dB up
        #expect(MixAssessment(levels: twoUp, thresholds: reference.thresholds).warnings.isEmpty)
    }

    @Test func driftPastTheToleranceIsFlaggedWithTheExcessAsTheCut() {
        let reference = MixReference(name: "r", levels: levels(lowEnd: -24, lowMid: -28, mid: -30, presence: -36))
        let eightUp = levels(lowEnd: -24, lowMid: -20, mid: -30, presence: -36) // low mids 8 dB up
        #expect(MixAssessment(levels: eightUp, thresholds: reference.thresholds).warnings == [.muddy])

        let problem = MixProblem(
            warning: .muddy, levels: eightUp, power: [], binWidth: binWidth, thresholds: reference.thresholds
        )
        #expect(problem.suggestedCut == 5) // 8 up, less the 3 dB tolerance
    }

    @Test func referenceSurvivesSavingAndLoading() throws {
        let reference = MixReference(name: "Hymns", levels: levels(lowEnd: -24, lowMid: -28, mid: -30, presence: -36))
        let data = try JSONEncoder().encode([reference])
        #expect(try JSONDecoder().decode([MixReference].self, from: data) == [reference])
    }

    @Test func speechAdviceTalksAboutTheMicrophoneNotTheBand() {
        let measured = levels(lowEnd: -10, lowMid: -20, mid: -30, presence: -20)
        let target = MixTarget.preset(.speech)
        let problem = MixProblem(
            warning: .tooMuchLowEnd, levels: measured, power: [], binWidth: binWidth,
            thresholds: target.thresholds, isSpeech: target.isSpeech
        )
        #expect(problem.fix.contains("speaking microphone"))
        #expect(problem.fix.contains("kick") == false)
    }
}

@Suite struct SpectrumSmootherTests {
    @Test func firstSpectrumIsUsedAsIs() {
        var smoother = SpectrumSmoother()
        #expect(smoother.add([1, 2, 3], duration: 0.1) == [1, 2, 3])
    }

    @Test func oneLoudBlockBarelyMovesTheAverage() {
        var smoother = SpectrumSmoother(timeConstant: 3)
        _ = smoother.add([1], duration: 0.1)
        let afterHit = smoother.add([10], duration: 0.1)

        // The block had ten times the power. It gets about 3% of the weight,
        // so the average rises by about a third (roughly 1 dB).
        #expect(afterHit[0] > 1.2)
        #expect(afterHit[0] < 1.4)
    }

    @Test func sustainedChangeIsFollowed() {
        var smoother = SpectrumSmoother(timeConstant: 3)
        _ = smoother.add([1], duration: 0.1)

        var latest: [Float] = []
        for _ in 0..<300 { // 30 seconds
            latest = smoother.add([10], duration: 0.1)
        }
        #expect(abs(latest[0] - 10) < 0.01)
    }

    @Test func startsAgainWhenTheSpectrumChangesSize() {
        var smoother = SpectrumSmoother()
        _ = smoother.add([1, 1], duration: 0.1)
        #expect(smoother.add([5, 5, 5], duration: 0.1) == [5, 5, 5])
    }

    @Test func resetForgetsTheAverage() {
        var smoother = SpectrumSmoother()
        _ = smoother.add([1], duration: 0.1)
        smoother.reset()
        #expect(smoother.power == nil)
    }
}

@Suite struct SpectrumHistoryTests {
    private func bars(_ value: Float) -> SpectrumBars {
        SpectrumBars(decibels: [value])
    }

    @Test func newestRowComesFirst() {
        var history = SpectrumHistory(capacity: 3)
        history.add(bars(1))
        history.add(bars(2))
        #expect(history.rows == [bars(2), bars(1)])
    }

    @Test func oldestRowIsDroppedWhenFull() {
        var history = SpectrumHistory(capacity: 3)
        for value in 1...5 {
            history.add(bars(Float(value)))
        }
        #expect(history.rows == [bars(5), bars(4), bars(3)])
    }

    @Test func resetEmptiesIt() {
        var history = SpectrumHistory(capacity: 3)
        history.add(bars(1))
        history.reset()
        #expect(history.rows.isEmpty)
    }
}

@Suite struct SpectrumBarsTests {
    @Test func toneShowsUpInTheBarThatCoversIt() throws {
        let power = try spectrum(of: tones([(1_000, 0.5)]))
        let bars = SpectrumBars(power: power, binWidth: binWidth, barCount: 40)

        let loudestBar = try #require(bars.decibels.indices.max { bars.decibels[$0] < bars.decibels[$1] })
        let range = SpectrumBars.frequencyRange(ofBar: loudestBar, barCount: 40)
        #expect(range.contains(1_000))
    }

    @Test func barsCoverTheWholeRange() {
        let first = SpectrumBars.frequencyRange(ofBar: 0, barCount: 40)
        let last = SpectrumBars.frequencyRange(ofBar: 39, barCount: 40)
        #expect(abs(first.lowerBound - 40) < 0.001)
        #expect(abs(last.upperBound - 16_000) < 0.01)
    }

    @Test func everyBarGetsAValue() throws {
        let power = try spectrum(of: tones([(1_000, 0.5)]))
        let bars = SpectrumBars(power: power, binWidth: binWidth, barCount: 40)
        #expect(bars.decibels.count == 40)
    }
}
