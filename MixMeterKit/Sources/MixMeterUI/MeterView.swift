import MixAnalysis
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The app's one screen: start and stop, the live spectrum, warnings and band levels.
public struct MeterView: View {
    @State private var model = MeterModel()

    /// Which chart is showing. Remembered between launches.
    @AppStorage("chartStyle") private var chartStyle = ChartStyle.flat

    /// The name being typed for a new reference, and whether its prompt is showing.
    @State private var newReferenceName = ""
    @State private var isNamingReference = false
    @State private var isConfirmingDelete = false

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    microphonePicker
                    targetSection

                    Picker("Chart", selection: $chartStyle) {
                        Text("2D").tag(ChartStyle.flat)
                        Text("3D").tag(ChartStyle.waterfall)
                        Text("Heat map").tag(ChartStyle.heatMap)
                    }
                    .pickerStyle(.segmented)

                    switch chartStyle {
                    case .flat:
                        SpectrumView(bars: model.bars, flaggedBands: flaggedBands)
                    case .waterfall:
                        WaterfallView(history: model.history, flaggedBands: flaggedBands)
                    case .heatMap:
                        HeatMapView(history: model.history, flaggedBands: flaggedBands)
                    }
                    statusSection
                    if let levels = model.levels {
                        BandLevelsView(levels: levels, flaggedBands: flaggedBands)
                    }
                }
                .padding()
            }
            .navigationTitle("Mix Meter")
            .safeAreaInset(edge: .bottom) {
                startStopButton
                    .padding()
                    .background(.bar)
            }
        }
        .onChange(of: model.status) { _, status in
            keepScreenAwake(status == .running)
        }
        .task {
            await model.watchInputs()
        }
        .alert("Save this mix as a reference", isPresented: $isNamingReference) {
            TextField("Name", text: $newReferenceName)
            Button("Save") {
                let name = newReferenceName.trimmingCharacters(in: .whitespaces)
                model.saveReference(named: name.isEmpty ? defaultReferenceName : name)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the balance of the few seconds before you tapped. Later mixes are compared with it.")
        }
        .confirmationDialog("Delete “\(model.target.name)”?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete reference", role: .destructive) {
                model.deleteSelectedReference()
            }
        }
    }

    /// What the mix is judged against, and the buttons to save or delete a reference.
    private var targetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Compare with") {
                Picker("Compare with", selection: selectedTarget) {
                    Section("Presets") {
                        ForEach(MixPreset.allCases, id: \.self) { preset in
                            Text(preset.name).tag(preset.rawValue)
                        }
                    }
                    if !model.references.isEmpty {
                        Section("Your references") {
                            ForEach(model.references) { reference in
                                Text(reference.name).tag(reference.id.uuidString)
                            }
                        }
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
            }

            HStack {
                Button("Save current mix as reference") {
                    model.holdMixForReference()
                    newReferenceName = defaultReferenceName
                    isNamingReference = true
                }
                // Only while there is a mix loud enough to be worth saving.
                .disabled(!model.canSaveReference)

                Spacer()

                if case .reference = model.target {
                    Button("Delete", role: .destructive) {
                        isConfirmingDelete = true
                    }
                }
            }
            .font(.subheadline)
        }
    }

    private var selectedTarget: Binding<String> {
        Binding(
            get: { model.targetID },
            set: { model.selectTarget($0) }
        )
    }

    /// What "fine" means depends on what the mix is being compared with.
    private var fineDetail: String {
        switch model.target {
        case .preset(let preset):
            return "No band is standing out for the \(preset.name) preset."
        case .reference(let reference):
            return "The balance is close to “\(reference.name)”."
        }
    }

    private var defaultReferenceName: String {
        "Reference \(model.references.count + 1)"
    }

    /// Chooses between the phone's microphone and any that are plugged in.
    /// Hidden where there is no list to choose from (previews, macOS).
    @ViewBuilder
    private var microphonePicker: some View {
        if !model.inputs.isEmpty {
            LabeledContent("Microphone") {
                Picker("Microphone", selection: selectedInput) {
                    ForEach(model.inputs) { input in
                        Text(input.name).tag(Optional(input.id))
                    }
                }
                .pickerStyle(.menu)
                // Keeps a long microphone name on one line.
                .fixedSize()
            }
        }
    }

    /// Reads the model's choice and sends a new one back through `selectInput`,
    /// so a change while listening restarts the microphone.
    private var selectedInput: Binding<String?> {
        Binding(
            get: { model.selectedInputID },
            set: { model.selectInput($0) }
        )
    }

    private var flaggedBands: [MixBand] {
        (model.assessment?.warnings ?? []).map(\.band)
    }

    private var startStopButton: some View {
        Button {
            if model.status == .running {
                model.stop()
            } else {
                Task { await model.start() }
            }
        } label: {
            Text(model.status == .running ? "Stop" : "Start listening")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    @ViewBuilder
    private var statusSection: some View {
        switch model.status {
        case .stopped:
            MessageRow(
                symbol: "mic",
                title: "Not listening",
                detail: "Place the phone near the sound desk and tap Start listening."
            )
        case .permissionDenied:
            MessageRow(
                symbol: "mic.slash",
                title: "Microphone access is off",
                detail: "Allow the microphone for Mix Meter in the Settings app, then try again."
            )
        case .failed(let reason):
            MessageRow(
                symbol: "exclamationmark.triangle",
                title: "Could not start the microphone",
                detail: reason
            )
        case .running:
            runningStatus
        }
    }

    @ViewBuilder
    private var runningStatus: some View {
        if let assessment = model.assessment {
            if assessment.isTooQuiet {
                MessageRow(
                    symbol: "speaker.wave.1",
                    title: "Too quiet to judge",
                    detail: "Warnings appear once the band is playing."
                )
            } else if assessment.warnings.isEmpty {
                MessageRow(
                    symbol: "checkmark.circle",
                    title: "Balance looks fine",
                    detail: fineDetail
                )
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(model.problems, id: \.warning) { problem in
                        MessageRow(
                            symbol: "exclamationmark.triangle.fill",
                            title: problem.title,
                            detail: "Fix: \(problem.fix)",
                            isWarning: true
                        )
                    }
                }
            }
        } else {
            MessageRow(symbol: "ear", title: "Listening…", detail: "Waiting for the first sound.")
        }
    }

    /// Stops the phone from locking while the meter runs, since nobody touches
    /// the screen during a set.
    private func keepScreenAwake(_ awake: Bool) {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = awake
        #endif
    }
}

/// The ways the spectrum can be shown.
private enum ChartStyle: String {
    /// Bars for this moment only.
    case flat
    /// The last few seconds as a 3D landscape.
    case waterfall
    /// The last few seconds as a flat picture, with loudness as colour.
    case heatMap
}

/// An icon, a title and a line of explanation.
private struct MessageRow: View {
    let symbol: String
    let title: String
    let detail: String
    var isWarning = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(isWarning ? Color.orange : Color.secondary)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One row per band: its name, its range, and how it compares with the mids.
private struct BandLevelsView: View {
    let levels: BandLevels
    let flaggedBands: [MixBand]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Bands compared with the mids")
                .font(.headline)

            ForEach(MixBand.allCases, id: \.self) { band in
                HStack {
                    VStack(alignment: .leading) {
                        Text(band.name)
                        Text(rangeText(band))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if flaggedBands.contains(band) {
                        // Icon and the word "High", so the flag does not rely on colour.
                        Label("High", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Text(comparisonText(band))
                        .monospacedDigit()
                        .frame(minWidth: 72, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }

            Text("Overall level \(Int(levels.totalDecibels.rounded())) dBFS. This is relative to the phone's maximum, not a dB SPL reading.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func rangeText(_ band: MixBand) -> String {
        "\(Int(band.range.lowerBound))–\(Int(band.range.upperBound)) Hz"
    }

    private func comparisonText(_ band: MixBand) -> String {
        if band == .mid {
            return "reference"
        }
        let difference = Int(levels.decibelsAboveMid(band).rounded())
        let sign = difference > 0 ? "+" : ""
        return "\(sign)\(difference) dB"
    }
}

#Preview {
    MeterView()
}
