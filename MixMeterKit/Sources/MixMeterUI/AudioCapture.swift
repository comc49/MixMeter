import AVFoundation
import MixAnalysis

/// One analysed block of microphone sound, ready for the screen.
public struct MeterFrame: Sendable {
    /// Bars for the spectrum display.
    public var bars: SpectrumBars
    /// Power per frequency bin of this block only (not averaged).
    public var power: [Float]
    /// Width of one bin in Hz.
    public var binWidth: Double
    /// Seconds of sound this block adds since the previous one.
    public var duration: Double
}

public enum AudioCaptureError: Error {
    /// The microphone gave a format the analyser cannot use.
    case unsupportedFormat
}

/// A microphone the phone can listen through: its own, or one plugged in.
public struct MicrophoneInput: Identifiable, Hashable, Sendable {
    /// iOS's identifier for the input. Stays the same while it is connected.
    public let id: String
    /// The name iOS gives it, such as "iPhone Microphone" or "Headset Microphone".
    public let name: String
}

/// Reads the microphone and produces a stream of `MeterFrame`s.
public final class AudioCapture {
    private var engine = AVAudioEngine()
    private var continuation: AsyncStream<MeterFrame>.Continuation?

    /// The microphone to listen through, by `MicrophoneInput.id`.
    /// Nil leaves the choice to iOS. Takes effect at the next `start()`.
    public var preferredInputID: String?

    public init() {}

    /// The microphones available right now. Empty when not running on iOS.
    public func availableInputs() -> [MicrophoneInput] {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // iOS only lists inputs once the session is set up for recording.
        // Setting the category does not switch the microphone on.
        try? session.setCategory(.record, mode: .measurement)
        return (session.availableInputs ?? []).map { MicrophoneInput(id: $0.uid, name: $0.portName) }
        #else
        return []
        #endif
    }

    /// The microphone iOS is using at the moment, if it says.
    public func currentInputID() -> String? {
        #if os(iOS)
        return AVAudioSession.sharedInstance().currentRoute.inputs.first?.uid
        #else
        return nil
        #endif
    }

    /// Fires each time a microphone is plugged in, unplugged or switched.
    public func inputChanges() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        #if os(iOS)
        // `nonisolated(unsafe)`: the observer token is only handed back to
        // NotificationCenter, which is safe to call from any thread.
        nonisolated(unsafe) let observer = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: nil
        ) { _ in
            continuation.yield()
        }
        continuation.onTermination = { _ in
            NotificationCenter.default.removeObserver(observer)
        }
        #endif
        return stream
    }

    /// Asks the user for microphone access. Returns true if it is allowed.
    public static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    /// Starts the microphone. Frames arrive on the returned stream until `stop()` is called.
    public func start() throws -> AsyncStream<MeterFrame> {
        try configureSession()

        // A fresh engine each time. An engine remembers the format of the
        // microphone it first saw, and a different microphone can have a
        // different sample rate.
        engine = AVAudioEngine()

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, let builder = FrameBuilder(sampleRate: format.sampleRate) else {
            throw AudioCaptureError.unsupportedFormat
        }

        // Keep only the newest frame: if the screen falls behind, old frames
        // are dropped rather than queued up.
        let (stream, continuation) = AsyncStream.makeStream(
            of: MeterFrame.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        self.continuation = continuation

        // The tap hands us each block of microphone samples. It runs on an
        // audio queue, not the main thread, so the analysis does not slow the UI.
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            guard let channels = buffer.floatChannelData else { return }
            // Channel 0 only: the phone's microphone and measurement microphones are mono.
            let samples = UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength))
            if let frame = builder.add(samples) {
                continuation.yield(frame)
            }
        }

        do {
            try engine.start()
        } catch {
            stop()
            throw error
        }
        return stream
    }

    public func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        continuation?.finish()
        continuation = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private func configureSession() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // `.measurement` turns off the automatic level control and voice
        // filtering iOS applies by default. Without it the phone would
        // "correct" the very balance problems the meter is looking for.
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)

        // Switch to the chosen microphone, if it is still connected.
        if let preferredInputID,
           let port = session.availableInputs?.first(where: { $0.uid == preferredInputID }) {
            try session.setPreferredInput(port)
        }
        #endif
    }
}

/// Collects incoming samples into a sliding window and analyses it.
///
/// The microphone delivers blocks of whatever size it likes, but the analyser
/// needs exactly `sampleCount` samples. So this keeps the most recent
/// `sampleCount` samples and analyses that window each time a block arrives.
///
/// `@unchecked Sendable`: this is only ever used from the audio tap, which
/// calls it from one queue, one block at a time.
private final class FrameBuilder: @unchecked Sendable {
    private let analyzer: SpectrumAnalyzer
    private var window: [Float]
    private var samplesSeen = 0

    init?(sampleRate: Double) {
        guard let analyzer = SpectrumAnalyzer(sampleRate: sampleRate) else { return nil }
        self.analyzer = analyzer
        self.window = [Float](repeating: 0, count: analyzer.sampleCount)
    }

    /// Adds a block of samples. Returns a frame once a full window has been heard.
    func add(_ samples: UnsafeBufferPointer<Float>) -> MeterFrame? {
        guard !samples.isEmpty else { return nil }

        // Slide the window: drop the oldest samples, append the new ones.
        let newest = samples.suffix(analyzer.sampleCount)
        window.removeFirst(newest.count)
        window.append(contentsOf: newest)

        samplesSeen += samples.count
        guard samplesSeen >= analyzer.sampleCount else { return nil }

        let power = analyzer.powerSpectrum(of: window)
        return MeterFrame(
            bars: SpectrumBars(power: power, binWidth: analyzer.binWidth),
            power: power,
            binWidth: analyzer.binWidth,
            duration: Double(samples.count) / analyzer.sampleRate
        )
    }
}
