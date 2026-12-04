import MixAnalysis
import SwiftUI

/// Draws the last few seconds of the spectrum as a 3D landscape.
///
/// Frequency runs left to right and loudness is height, as in the 2D chart.
/// Time runs into the screen: the newest spectrum is the front ridge, and
/// older ones move back and shrink. A ridge that stays in one place is a
/// sustained sound; a wall that builds in one area is a buildup.
///
/// This is drawn by hand with perspective, not with a 3D engine: each row is
/// one outline, and rows are painted back to front so nearer rows cover
/// farther ones.
struct WaterfallView: View {
    let history: SpectrumHistory
    /// Bands that currently have a warning. Their part of each ridge is drawn in the warning colour.
    let flaggedBands: [MixBand]

    /// How much narrower the back row is than the front row (0.4 = 40% narrower).
    private let backShrink: CGFloat = 0.4
    /// How far up the chart the back row sits, as a share of the chart height.
    private let depthRise: CGFloat = 0.55
    /// The tallest a front ridge can be, as a share of the chart height.
    private let ridgeHeight: CGFloat = 0.42

    var body: some View {
        VStack(spacing: 4) {
            Canvas { context, size in
                let rows = history.rows
                // Back to front: the oldest row is drawn first and covered by newer ones.
                for index in rows.indices.reversed() {
                    draw(rows[index], at: index, in: &context, size: size)
                }
                drawDecibelScale(in: &context, size: size)
            }
            .frame(height: ChartScale.chartHeight)
            // Always dark, in light and dark mode: the ridges need a solid
            // colour behind them to hide the rows farther back.
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            FrequencyLabels()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live frequency waterfall, newest sound at the front")
    }

    /// Ticks and levels down the right edge. They measure the front (newest)
    /// ridge only: rows farther back are drawn smaller and higher up.
    private func drawDecibelScale(in context: inout GraphicsContext, size: CGSize) {
        let baseline = size.height - 4
        for mark in ChartScale.decibelMarks {
            let y = baseline - size.height * ridgeHeight * ChartScale.heightFraction(mark)
            var tick = Path()
            tick.move(to: CGPoint(x: size.width - 5, y: y))
            tick.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(tick, with: .color(.white.opacity(0.7)), lineWidth: 1)

            // A dark patch behind each label, so the ridges under it do not
            // make it hard to read.
            let label = context.resolve(
                Text(ChartScale.label(for: mark)).font(.caption2).foregroundStyle(.white.opacity(0.85))
            )
            let labelSize = label.measure(in: size)
            let patch = CGRect(
                x: size.width - 10 - labelSize.width,
                y: y - labelSize.height / 2,
                width: labelSize.width + 4,
                height: labelSize.height
            )
            context.fill(Path(roundedRect: patch, cornerRadius: 3), with: .color(.black.opacity(0.6)))
            context.draw(label, at: CGPoint(x: size.width - 8, y: y), anchor: .trailing)
        }
    }

    private func draw(_ bars: SpectrumBars, at index: Int, in context: inout GraphicsContext, size: CGSize) {
        let barCount = bars.decibels.count
        guard barCount > 1 else { return }

        // 0 for the front (newest) row, 1 for the back (oldest) row.
        let depth = CGFloat(index) / CGFloat(max(history.capacity - 1, 1))

        // Perspective: farther rows are narrower, shorter and higher up.
        let scale = 1 - backShrink * depth
        let rowWidth = size.width * scale
        let left = (size.width - rowWidth) / 2
        let baseline = size.height - 4 - depth * depthRise * size.height

        var points: [CGPoint] = []
        points.reserveCapacity(barCount)
        for (bar, decibels) in bars.decibels.enumerated() {
            let x = left + rowWidth * (CGFloat(bar) + 0.5) / CGFloat(barCount)
            let height = size.height * ridgeHeight * scale * ChartScale.heightFraction(decibels)
            points.append(CGPoint(x: x, y: baseline - height))
        }

        // The filled shape under the ridge. Black first, to hide what is
        // behind it, then a tint that fades with distance.
        var shape = Path()
        shape.move(to: CGPoint(x: left, y: baseline))
        for point in points {
            shape.addLine(to: point)
        }
        shape.addLine(to: CGPoint(x: left + rowWidth, y: baseline))
        shape.closeSubpath()
        context.fill(shape, with: .color(.black))
        context.fill(shape, with: .color(Color.accentColor.opacity(0.05 + 0.25 * (1 - depth))))

        // The ridge line itself, fainter the farther back it is.
        let lineOpacity = 1 - 0.7 * depth
        var ridge = Path()
        ridge.addLines(points)
        context.stroke(ridge, with: .color(Color.accentColor.opacity(lineOpacity)), lineWidth: 1)

        // Draw over the parts of the ridge that belong to a flagged band.
        var flagged = Path()
        for bar in 0..<(barCount - 1) {
            let thisBar = ChartScale.isFlagged(bar: bar, barCount: barCount, flaggedBands: flaggedBands)
            let nextBar = ChartScale.isFlagged(bar: bar + 1, barCount: barCount, flaggedBands: flaggedBands)
            if thisBar && nextBar {
                flagged.move(to: points[bar])
                flagged.addLine(to: points[bar + 1])
            }
        }
        context.stroke(flagged, with: .color(Color.orange.opacity(lineOpacity)), lineWidth: 1.3)
    }
}
