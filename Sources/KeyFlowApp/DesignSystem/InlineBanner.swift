import SwiftUI

/// The single callout for warnings and notices. `.inline` sits inside a page as
/// a tinted card; `.window` spans the top of a window above its content.
struct InlineBanner<Actions: View>: View {
    enum Style {
        case inline
        case window
    }

    @Environment(\.colorSchemeContrast) private var contrast
    private let tone: KFStatusTone
    private let title: String
    private let message: String?
    private let style: Style
    private let actions: Actions

    init(
        tone: KFStatusTone,
        title: String,
        message: String? = nil,
        style: Style = .inline,
        @ViewBuilder actions: () -> Actions
    ) {
        self.tone = tone
        self.title = title
        self.message = message
        self.style = style
        self.actions = actions()
    }

    var body: some View {
        switch style {
        case .inline:
            content
                .padding(KFSpacing.m)
                .background(
                    KFSurface.tint(tone, contrast: contrast),
                    in: RoundedRectangle(cornerRadius: KFRadius.card, style: .continuous)
                )
        case .window:
            VStack(spacing: 0) {
                content
                    .padding(.horizontal, KFLayout.pagePaddingH)
                    .padding(.vertical, KFSpacing.s + 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(KFSurface.tint(tone, contrast: contrast))
                Divider()
            }
        }
    }

    private var content: some View {
        HStack(alignment: .firstTextBaseline, spacing: KFSpacing.s + 2) {
            Image(systemName: tone.symbol)
                .foregroundStyle(tone.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                Text(title).font(.kfSectionHeader)
                if let message {
                    Text(message)
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: KFSpacing.m)
            HStack(spacing: KFSpacing.s) { actions }
        }
        .accessibilityElement(children: .contain)
    }
}

extension InlineBanner where Actions == EmptyView {
    init(tone: KFStatusTone, title: String, message: String? = nil, style: Style = .inline) {
        self.init(tone: tone, title: title, message: message, style: style) { EmptyView() }
    }
}
