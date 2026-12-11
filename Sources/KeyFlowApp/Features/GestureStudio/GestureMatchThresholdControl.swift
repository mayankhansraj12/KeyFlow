import SwiftUI

/// The minimum shape match score. The control is limited to 50–99%: lower
/// scores accept unrelated paths and 100% never registers real input.
struct GestureMatchThresholdControl: View {
    static let range: ClosedRange<Double> = 50...99

    @Binding var percentage: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Minimum match score")
                        .font(.callout.weight(.semibold))
                    Text("Measured after the complete path is released")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(Int(percentage.rounded()))%")
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 58, alignment: .trailing)
            }
            Slider(value: $percentage, in: Self.range, step: 1) {
                Text("Minimum match score")
            } minimumValueLabel: {
                Text("\(Int(Self.range.lowerBound))%").font(.caption2.monospacedDigit())
            } maximumValueLabel: {
                Text("\(Int(Self.range.upperBound))%").font(.caption2.monospacedDigit())
            }
            Text(
                "A completed path scoring \(Int(percentage.rounded()))% or higher registers. Lower values allow more variation; higher values require a closer match."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            if percentage < Self.range.lowerBound {
                Label(
                    "This saved setting is below the supported range and may accept noticeably different paths.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.footnote)
                .foregroundStyle(Color.orange)
            } else if percentage > Self.range.upperBound {
                Label(
                    "100% requires an effectively identical normalized path; normal hand variation may not register.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.footnote)
                .foregroundStyle(Color.orange)
            }
        }
        .accessibilityElement(children: .contain)
    }
}
