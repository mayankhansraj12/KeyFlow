import SwiftUI

/// A titled card of rows. Separators are inserted between rows automatically,
/// so pages list rows without drawing dividers. Sections are never nested.
struct SettingsSection<Content: View, Accessory: View>: View {
    private let title: String?
    private let footer: String?
    private let content: Content
    private let accessory: Accessory

    init(
        _ title: String? = nil,
        footer: String? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.footer = footer
        self.content = content()
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KFLayout.sectionHeaderGap) {
            if title != nil || Accessory.self != EmptyView.self {
                HStack(alignment: .firstTextBaseline) {
                    if let title {
                        Text(title)
                            .font(.kfSectionHeader)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: KFSpacing.m)
                    accessory
                }
                .padding(.horizontal, KFSpacing.xs)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id {
                            Divider().padding(.leading, KFLayout.rowPaddingH)
                        }
                        row
                    }
                }
            }
            .kfCard()
            if let footer {
                Text(footer)
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, KFSpacing.xs)
            }
        }
    }
}

extension SettingsSection where Accessory == EmptyView {
    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, footer: footer, content: content) { EmptyView() }
    }
}
