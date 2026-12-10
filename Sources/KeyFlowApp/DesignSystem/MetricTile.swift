import SwiftUI

/// A measured value with its label, read as one element by VoiceOver.
struct MetricTile: View {
    let value: String
    let label: String
    var systemImage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: KFSpacing.xs) {
            HStack(spacing: KFSpacing.xs) {
                if let systemImage {
                    Image(systemName: systemImage).foregroundStyle(.secondary)
                }
                Text(label).font(.kfRowDetail).foregroundStyle(.secondary)
            }
            Text(value).font(.kfMetric)
        }
        .padding(KFSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kfCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value)")
    }
}
