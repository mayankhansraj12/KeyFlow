import SwiftUI

/// A Gesture Studio page: title, one-line purpose, an optional status on the
/// trailing side, and scrolling content in a wider column than settings pages.
struct StudioPage<Status: View, Content: View>: View {
    private let title: String
    private let subtitle: String
    private let status: Status
    private let content: Content

    init(
        _ title: String,
        subtitle: String,
        @ViewBuilder status: () -> Status,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.status = status()
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KFLayout.sectionSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: KFSpacing.l) {
                    VStack(alignment: .leading, spacing: KFSpacing.xs) {
                        Text(title).font(.kfHero).accessibilityAddTraits(.isHeader)
                        Text(subtitle)
                            .font(.kfRowDetail)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: KFSpacing.m)
                    status
                }
                content
            }
            .frame(maxWidth: KFLayout.studioPageMaxWidth, alignment: .leading)
            .padding(.horizontal, KFLayout.pagePaddingH)
            .padding(.top, KFLayout.pagePaddingTop)
            .padding(.bottom, KFLayout.pagePaddingBottom)
            .frame(maxWidth: .infinity)
        }
        .navigationSubtitle(title)
    }
}

extension StudioPage where Status == EmptyView {
    init(_ title: String, subtitle: String, @ViewBuilder content: () -> Content) {
        self.init(title, subtitle: subtitle, status: { EmptyView() }, content: content)
    }
}
