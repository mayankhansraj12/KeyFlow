import SwiftUI

/// The only page container in the main window: a scrolling, centred column of
/// sections under the page title.
struct SettingsPage<Content: View>: View {
    private let title: String
    private let intro: String?
    private let maxWidth: CGFloat
    private let content: Content

    init(
        _ title: String,
        intro: String? = nil,
        maxWidth: CGFloat = KFLayout.pageMaxWidth,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.intro = intro
        self.maxWidth = maxWidth
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KFLayout.sectionSpacing) {
                if let intro {
                    Text(intro)
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
            }
            .frame(maxWidth: maxWidth, alignment: .leading)
            .padding(.horizontal, KFLayout.pagePaddingH)
            .padding(.top, KFLayout.pagePaddingTop)
            .padding(.bottom, KFLayout.pagePaddingBottom)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(title)
    }
}
