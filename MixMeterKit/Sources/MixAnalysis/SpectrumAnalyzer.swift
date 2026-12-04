import Accelerate

/// Turns a block of audio samples into a power spectrum: how much energy the
/// sound has at each frequency.
///
/// This is a class because it owns a reusable Fourier transform setup, which
/// is expensive to create and should be built once.
public final class SpectrumAnalyzer {
    /// Number of samples analysed at a time. 4096 samples at 48 kHz is about
    /// 85 ms of sound and gives one frequency bin every 11.7 Hz, which is fine
    /// enough to tell 200 Hz from 250 Hz.
    public let sampleCount: Int

    /// Samples per second of the incoming audio (usually 48,000 on an iPhone).
    public let sampleRate: Double

    /// The spectrum only goes up to half the sample rate, so there are half as
    /// many useful bins as samples.
    public var binCount: Int { sampleCount / 2 }

    /// Width of one frequency bin in Hz.
    public var binWidth: Double { sampleRate / Double(sampleCount) }

    private let transform: vDSP.DiscreteFourierTransform<Float>
    private let window: [Float]
    private let windowSum: Float

    /// A sine wave analysed through a Hann window spreads over three bins
    /// whose powers add up to 1.5 times the true power. Dividing by this
    /// makes a sum over bins equal the real power of the tone.
    static let hannPowerSpread: Float = 1.5

    public init?(sampleCount: Int = 4096, sampleRate: Double) {
        // vDSP only supports certain sizes (powers of two are always fine) and
        // throws for the rest, which becomes a nil analyser here.
        guard let transform = try? vDSP.DiscreteFourierTransform(
            count: sampleCount,
            direction: .forward,
            transformType: .complexComplex,
            ofType: Float.self
        ) else {
            return nil
        }
        self.sampleCount = sampleCount
        self.sampleRate = sampleRate
        self.transform = transform
        // The Hann window fades the block in and out, so the block's hard
        // edges do not show up as false frequencies.
        self.window = vDSP.window(
            ofType: Float.self,
            usingSequence: .hanningDenormalized,
            count: sampleCount,
            isHalfWindow: false
        )
        self.windowSum = vDSP.sum(window)
    }

    /// Centre frequency of a bin, in Hz.
    public func frequency(ofBin bin: Int) -> Double {
        Double(bin) * binWidth
    }

    /// Returns the power in each frequency bin.
    ///
    /// Scale: a full-scale sine wave (peaks at ±1.0) has a total power of 1.0
    /// when its bins are summed and divided by `hannPowerSpread`. So
    /// `10 * log10(power)` is in dBFS, where 0 dB is the loudest possible tone.
    ///
    /// - Parameter samples: exactly `sampleCount` samples in the range −1...1.
    public func powerSpectrum(of samples: [Float]) -> [Float] {
        precondition(samples.count == sampleCount, "Expected \(sampleCount) samples")

        let windowed = vDSP.multiply(samples, window)
        let zeros = [Float](repeating: 0, count: sampleCount)
        var real = [Float](repeating: 0, count: sampleCount)
        var imaginary = [Float](repeating: 0, count: sampleCount)

        // Audio is a real signal, so the imaginary input is all zeros.
        transform.transform(
            inputReal: windowed,
            inputImaginary: zeros,
            outputReal: &real,
            outputImaginary: &imaginary
        )

        // A sine of amplitude A shows up with magnitude A * windowSum / 2,
        // so multiplying by 2 / windowSum recovers A. Power is A squared.
        let amplitudeScale = 2 / windowSum
        var power = [Float](repeating: 0, count: binCount)
        for bin in 0..<binCount {
            let magnitudeSquared = real[bin] * real[bin] + imaginary[bin] * imaginary[bin]
            power[bin] = magnitudeSquared * amplitudeScale * amplitudeScale
        }
        return power
    }
}
