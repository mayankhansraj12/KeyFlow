import SwiftUI

/// A feature summary on the Overview page; clicking it opens the feature's page.
struct OverviewFeatureCard: View {
    let card: OverviewPresentation.FeatureCard
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: KFSpacing.m) {
                IconTile(systemImage: card.section.systemImage, size: .medium, tone: card.isOn ? .info : .neutral)
                VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                    Text(card.section.title).font(.kfRowTitle.weight(.medium))
                    Text(card.summary)
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: KFSpacing.s)
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(KFSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .kfCard()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(card.section.title)")
    }
}

/// The items on the Overview page that need the user, each with one action.
struct OverviewAttentionList: View {
    let items: [OverviewPresentation.AttentionItem]
    let perform: (OverviewPresentation.Action) -> Void

    var body: some View {
        SettingsSection("Needs Attention") {
            ForEach(items) { item in
                SettingsRow(item.title, systemImage: item.tone.symbol) {
                    Button(item.actionTitle) { perform(item.action) }
                }
            }
        }
    }
}
