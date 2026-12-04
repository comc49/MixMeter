import Foundation
import MixAnalysis
import Observation

/// The state behind the meter screen. Views read it; it owns the microphone.
@MainActor
@Observable
public final class MeterModel {
    public enum Status: Equatable {
        case stopped
        case running
        /// The user said no to microphone access.
        case permissionDenied
        case failed(String)
    }

    public private(set) var status: Status = .stopped

    /// Latest spectrum bars, or nil before the first frame.
    public private(set) var bars: SpectrumBars?

    /// Band levels averaged over the last few seconds.
    public private(set) var levels: BandLevels?

    /// The verdict on the averaged levels.
    public private(set) var assessment: MixAssessment?

    /// Each warning with its exact frequency and a fix.
    public private(set) var problems: [MixProblem] = []

    /// The last few seconds of bars, for the 3D waterfall.
    public private(set) var history = SpectrumHistory()

    /// The microphones that can be chosen: the phone's own and any plugged in.
    public private(set) var inputs: [MicrophoneInput] = []

    /// The microphone in use, or to be used at the next start.
    public private(set) var selectedInputID: String?

    /// Mixes the user saved to compare later ones with. Kept between launches.
    public private(set) var references: [MixReference] = []

    /// What the mix is judged against, as an id: a preset's raw value or a
    /// reference's UUID. Kept between launches.
    public private(set) var targetID: String = MixPreset.fullBand.rawValue

    /// What the mix is judged against.
    public var target: MixTarget {
        if let reference = references.first(where: { $0.id.uuidString == targetID }) {
            return .reference(reference)
        }
        return .preset(MixPreset(rawValue: targetID) ?? .fullBand)
    }

    /// True when there is a mix loud enough to be worth saving.
    public var canSaveReference: Bool {
        status == .running && assessment?.isTooQuiet == false
    }

    private static let referencesKey = "references"
    private static let targetKey = "targetID"

    /// The balance captured when "Save current mix as reference" was tapped.
    private var heldLevels: BandLevels?

    private let capture = AudioCapture()
    private var smoother = SpectrumSmoother()
    private var listening: Task<Void, Never>?

    public init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.referencesKey),
           let saved = try? JSONDecoder().decode([MixReference].self, from: data) {
            references = saved
        }
        if let savedTarget = defaults.string(forKey: Self.targetKey) {
            targetID = savedTarget
        }
    }

    /// Chooses what the mix is judged against.
    public func selectTarget(_ id: String) {
        targetID = id
        UserDefaults.standard.set(id, forKey: Self.targetKey)
    }

    /// Remembers the balance as it is right now, while the user types a name.
    /// Without this the reference would be whatever is playing when they tap
    /// Save, which could be a quiet gap between songs.
    public func holdMixForReference() {
        heldLevels = canSaveReference ? levels : nil
    }

    /// Saves the held balance as a reference and switches to it.
    public func saveReference(named name: String) {
        guard let heldLevels else { return }
        self.heldLevels = nil
        let reference = MixReference(name: name, levels: heldLevels)
        references.append(reference)
        storeReferences()
        selectTarget(reference.id.uuidString)
    }

    /// Deletes the reference in use and goes back to the full band preset.
    public func deleteSelectedReference() {
        guard case .reference(let reference) = target else { return }
        references.removeAll { $0.id == reference.id }
        storeReferences()
        selectTarget(MixPreset.fullBand.rawValue)
    }

    private func storeReferences() {
        if let data = try? JSONEncoder().encode(references) {
            UserDefaults.standard.set(data, forKey: Self.referencesKey)
        }
    }

    /// Keeps the microphone list up to date. Runs until the calling task is cancelled.
    public func watchInputs() async {
        refreshInputs()
        for await _ in capture.inputChanges() {
            refreshInputs()
        }
    }

    /// Switches microphone. If the meter is running it restarts on the new one.
    public func selectInput(_ id: String?) {
        guard id != selectedInputID else { return }
        selectedInputID = id
        capture.preferredInputID = id

        guard status == .running else { return }
        // Stopping clears the chart and the averages, which is wanted: levels
        // from two different microphones cannot be compared.
        stop()
        Task { await start() }
    }

    private func refreshInputs() {
        let previous = inputs
        inputs = capture.availableInputs()

        if !previous.isEmpty, let pluggedIn = inputs.first(where: { !previous.contains($0) }) {
            // A microphone was just plugged in. Switch to it, as iOS itself does.
            selectInput(pluggedIn.id)
        } else if !inputs.contains(where: { $0.id == selectedInputID }) {
            // Nothing chosen yet, or the chosen microphone was unplugged.
            // Fall back to the one iOS is using, or the first in the list.
            let current = capture.currentInputID()
            let fallback = inputs.first { $0.id == current } ?? inputs.first
            selectInput(fallback?.id)
        }
    }

    public func start() async {
        guard status != .running else { return }

        guard await AudioCapture.requestPermission() else {
            status = .permissionDenied
            return
        }

        let frames: AsyncStream<MeterFrame>
        do {
            frames = try capture.start()
        } catch {
            status = .failed(error.localizedDescription)
            return
        }

        status = .running
        listening = Task { [weak self] in
            for await frame in frames {
                self?.show(frame)
            }
        }
    }

    public func stop() {
        guard status == .running else { return }
        capture.stop()
        listening?.cancel()
        listening = nil
        smoother.reset()
        bars = nil
        levels = nil
        assessment = nil
        problems = []
        history.reset()
        status = .stopped
    }

    private func show(_ frame: MeterFrame) {
        // One last frame can still be waiting in the stream when Stop is
        // tapped. Ignore it, or it would redraw the screen stop() just cleared.
        guard status == .running else { return }

        // The bars follow the sound directly so the display feels live.
        bars = frame.bars
        history.add(frame.bars)

        // Everything else uses the slow average, so one loud note does not
        // raise a problem and the advice does not flicker.
        let averagePower = smoother.add(frame.power, duration: frame.duration)
        let averageLevels = BandLevels(power: averagePower, binWidth: frame.binWidth)
        let target = self.target
        let verdict = MixAssessment(levels: averageLevels, thresholds: target.thresholds)

        levels = averageLevels
        assessment = verdict
        problems = verdict.warnings.map { warning in
            MixProblem(
                warning: warning,
                levels: averageLevels,
                power: averagePower,
                binWidth: frame.binWidth,
                thresholds: target.thresholds,
                isSpeech: target.isSpeech
            )
        }
    }
}
