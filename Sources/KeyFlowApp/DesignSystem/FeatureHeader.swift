import SwiftUI

/// The first row of a feature section: icon, name, one-line description, and,
/// when the feature can be switched, the one regular-size switch on a page.
struct FeatureHeader: View {
    let title: String
    let detail: String
    let systemImage: String
    var isOn: Binding<Bool>?

    var body: some View {
        HStack(alignment: .center, spacing: KFSpacing.m) {
            IconTile(systemImage: systemImage, size: .large)
            VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                Text(title)
                    .font(.kfCardTitle)
                    .accessibilityAddTraits(.isHeader)
                Text(detail)
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: KFSpacing.m)
            if let isOn {
                Toggle(title, isOn: isOn)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
        }
        .padding(KFLayout.rowPaddingH)
        .accessibilityElement(children: .contain)
    }
}
