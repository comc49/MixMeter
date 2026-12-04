import MixAnalysis
import SwiftUI

/// Draws the last few seconds of the spectrum as a heat map (a spectrogram).
///
/// Time runs left to right with the newest sound at the right edge. Frequency
/// runs bottom to top. Loudness is colour: black for silence, through blue
/// and purple, to orange and pale yellow for the loudest.
///
/// Unlike the waterfall, nothing hides behind anything else. A sound that
/// stays at one frequency (a resonance, or feedback starting) shows as a
/// bright horizontal line.
struct HeatMapView: View {
    let history: SpectrumHistory
    /// Bands that currently have a warning. Each is marked with an orange strip on the right edge.
    let flaggedBands: [MixBand]

    private let labelled: [(frequency: Double, label: String)] = [
        (100, "100 Hz"),
        (1_000, "1 kHz"),
        (10_000, "10 kHz"),
    ]

    var body: some View {
        VStack(spacing: 4) {
            Canvas { context, size in
                drawCells(in: &context, size: size)
                drawFlaggedStrips(in: &context, size: size)
            }
            .frame(height: ChartScale.chartHeight)
            .background(.black)
            .overlay { frequencyLabels }
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack {
                Text("Older")
                Spacer()
                Text("Now")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(height: 16)

            colorKey
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live frequency heat map, newest sound at the right")
    }

    /// One coloured cell per moment and frequency bar.
    private func drawCells(in context: inout GraphicsContext, size: CGSize) {
        let cellWidth = size.width / CGFloat(history.capacity)

        for (age, bars) in history.rows.enumerated() {
            let barCount = bars.decibels.count
            guard barCount > 0 else { continue }
            let cellHeight = size.height / CGFloat(barCount)

            // Row 0 is the newest, so it goes at the right edge.
            let x = size.width - CGFloat(age + 1) * cellWidth

            for (bar, decibels) in bars.decibels.enumerated() {
                // Bar 0 is the lowest frequency, so it goes at the bottom.
                let y = size.height - CGFloat(bar + 1) * cellHeight
                // Half a point of overlap hides hairline gaps between cells.
                let cell = CGRect(x: x, y: y, width: cellWidth + 0.5, height: cellHeight + 0.5)
                let color = Self.color(for: ChartScale.heightFraction(decibels))
                context.fill(Path(cell), with: .color(color))
            }
        }
    }

    /// An orange strip down the right edge beside each flagged frequency range.
    private func drawFlaggedStrips(in context: inout GraphicsContext, size: CGSize) {
        for band in flaggedBands {
            let top = verticalPosition(of: band.range.upperBound, height: size.height)
            let bottom = verticalPosition(of: band.range.lowerBound, height: size.height)
            let strip = CGRect(x: size.width - 4, y: top, width: 4, height: bottom - top)
            context.fill(Path(strip), with: .color(.orange))
        }
    }

    /// Which colour means which level: a strip of the colours with the
    /// level under each end and at the marks between.
    private var colorKey: some View {
        VStack(spacing: 2) {
            LinearGradient(
                colors: Self.colorStops.map { Color(red: $0.red, green: $0.green, blue: $0.blue) },
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 8)
            .clipShape(RoundedRectangle(cornerRadius: 2))

            GeometryReader { geometry in
                ForEach(ChartScale.decibelMarks, id: \.self) { mark in
                    Text(ChartScale.label(for: mark))
                        .position(x: geometry.size.width * ChartScale.heightFraction(mark), y: 8)
                }
            }
            .frame(height: 16)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private var frequencyLabels: some View {
        GeometryReader { geometry in
            ForEach(labelled, id: \.frequency) { item in
                Text(item.label)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(color: .black, radius: 2)
                    .position(x: 26, y: verticalPosition(of: item.frequency, height: geometry.size.height))
            }
        }
    }

    /// Where a frequency sits down the chart: low frequencies near the bottom.
    private func verticalPosition(of frequency: Double, height: CGFloat) -> CGFloat {
        height * (1 - ChartScale.position(of: frequency))
    }

    /// The colours loudness passes through, quietest first, as red, green, blue.
    private static let colorStops: [(red: Double, green: Double, blue: Double)] = [
        (0.00, 0.00, 0.00), // black
        (0.10, 0.05, 0.35), // deep blue
        (0.55, 0.10, 0.45), // purple
        (0.95, 0.45, 0.15), // orange
        (1.00, 0.95, 0.60), // pale yellow
    ]

    /// The colour for a loudness between 0 (quietest) and 1 (loudest),
    /// blended between the two nearest stops.
    static func color(for fraction: CGFloat) -> Color {
        let clamped = Double(min(max(fraction, 0), 1))
        let scaled = clamped * Double(colorStops.count - 1)
        let lowerIndex = min(Int(scaled), colorStops.count - 2)
        let blend = scaled - Double(lowerIndex)

        let lower = colorStops[lowerIndex]
        let upper = colorStops[lowerIndex + 1]
        return Color(
            red: lower.red + (upper.red - lower.red) * blend,
            green: lower.green + (upper.green - lower.green) * blend,
            blue: lower.blue + (upper.blue - lower.blue) * blend
        )
    }
}
