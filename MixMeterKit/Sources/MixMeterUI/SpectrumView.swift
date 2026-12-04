import MixAnalysis
import SwiftUI

/// Draws the live spectrum as vertical bars, low frequencies on the left.
struct SpectrumView: View {
    /// Nil while the meter is stopped.
    let bars: SpectrumBars?
    /// Bands that currently have a warning. Their bars are drawn in the warning colour.
    let flaggedBands: [MixBand]

    var body: some View {
        VStack(spacing: 4) {
            Canvas { context, size in
                drawDecibelLines(in: &context, size: size)
                if let bars {
                    drawBars(bars, in: &context, size: size)
                }
                drawDecibelLabels(in: &context, size: size)
            }
            .frame(height: ChartScale.chartHeight)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))

            FrequencyLabels()
        }
        // The bars are decoration for VoiceOver users; the band rows below
        // give the same information as text.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live frequency spectrum")
    }

    private func drawBars(_ bars: SpectrumBars, in context: inout GraphicsContext, size: CGSize) {
        let barCount = bars.decibels.count
        let slotWidth = size.width / CGFloat(barCount)

        for (index, decibels) in bars.decibels.enumerated() {
            let height = size.height * ChartScale.heightFraction(decibels)
            let bar = CGRect(
                x: CGFloat(index) * slotWidth + 1,
                y: size.height - height,
                width: max(slotWidth - 2, 1),
                height: height
            )
            let flagged = ChartScale.isFlagged(bar: index, barCount: barCount, flaggedBands: flaggedBands)
            let color = flagged ? Color.orange : Color.accentColor
            context.fill(Path(roundedRect: bar, cornerRadius: 1), with: .color(color))
        }
    }

    /// A faint line across the chart at each marked level, behind the bars.
    private func drawDecibelLines(in context: inout GraphicsContext, size: CGSize) {
        for mark in ChartScale.decibelMarks {
            let y = size.height * (1 - ChartScale.heightFraction(mark))
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y))
            line.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(line, with: .color(.secondary.opacity(0.35)), lineWidth: 0.5)
        }
    }

    /// The level each line stands for. On the right, where the bars are
    /// usually shortest, so the labels are rarely covered.
    private func drawDecibelLabels(in context: inout GraphicsContext, size: CGSize) {
        for mark in ChartScale.decibelMarks {
            let y = size.height * (1 - ChartScale.heightFraction(mark))
            let label = Text(ChartScale.label(for: mark)).font(.caption2).foregroundStyle(.secondary)
            context.draw(label, at: CGPoint(x: size.width - 4, y: y - 1), anchor: .bottomTrailing)
        }
    }
}

/// What the 2D and 3D charts share, so both read the same way.
enum ChartScale {
    static let chartHeight: CGFloat = 200

    /// The dB range the charts show, bottom to top.
    static let quietest: Float = -90
    static let loudest: Float = 0

    /// The levels the charts label, in dBFS.
    static let decibelMarks: [Float] = [-20, -40, -60, -80]

    /// "−20 dB" for -20. Uses a real minus sign, not a hyphen.
    static func label(for decibels: Float) -> String {
        decibels < 0 ? "−\(Int(-decibels)) dB" : "\(Int(decibels)) dB"
    }

    /// 0 for the quietest level a chart shows, 1 for the loudest.
    static func heightFraction(_ decibels: Float) -> CGFloat {
        let fraction = (decibels - quietest) / (loudest - quietest)
        return CGFloat(min(max(fraction, 0), 1))
    }

    /// Where a frequency sits across a chart, 0 (left) to 1 (right).
    static func position(of frequency: Double) -> CGFloat {
        let totalOctaves = log2(SpectrumBars.highestFrequency / SpectrumBars.lowestFrequency)
        return CGFloat(log2(frequency / SpectrumBars.lowestFrequency) / totalOctaves)
    }

    /// True if the bar covers frequencies of a band that has a warning.
    static func isFlagged(bar: Int, barCount: Int, flaggedBands: [MixBand]) -> Bool {
        let barRange = SpectrumBars.frequencyRange(ofBar: bar, barCount: barCount)
        return flaggedBands.contains { band in
            band.range.overlaps(barRange)
        }
    }
}

/// The "100 Hz, 1 kHz, 10 kHz" labels under a chart.
struct FrequencyLabels: View {
    private let labelled: [(frequency: Double, label: String)] = [
        (100, "100 Hz"),
        (1_000, "1 kHz"),
        (10_000, "10 kHz"),
    ]

    var body: some View {
        GeometryReader { geometry in
            ForEach(labelled, id: \.frequency) { item in
                Text(item.label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .position(x: geometry.size.width * ChartScale.position(of: item.frequency), y: 8)
            }
        }
        .frame(height: 16)
    }
}
