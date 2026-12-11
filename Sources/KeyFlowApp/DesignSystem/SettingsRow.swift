import SwiftUI

/// One row of a settings section: an optional symbol, a title with optional
/// detail, and a trailing control. When the window is too narrow the control
/// moves below the text instead of truncating it.
struct SettingsRow<Control: View>: View {
    private let title: String
    private let detail: String?
    private let systemImage: String?
    private let control: Control

    init(
        _ title: String,
        detail: String? = nil,
        systemImage: String? = nil,
        @ViewBuilder control: () -> Control
    ) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.control = control()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: KFSpacing.m) {
                label
                Spacer(minLength: KFSpacing.m)
                control
            }
            VStack(alignment: .leading, spacing: KFSpacing.s) {
                label
                control
            }
        }
        .padding(.horizontal, KFLayout.rowPaddingH)
        .padding(.vertical, KFLayout.rowPaddingV)
        .frame(maxWidth: .infinity, minHeight: KFLayout.rowMinHeight, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline, spacing: KFSpacing.s) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
                    .frame(width: KFLayout.rowIconWidth)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                Text(title)
                    .font(.kfRowTitle)
                if let detail {
                    Text(detail)
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

extension SettingsRow where Control == EmptyView {
    init(_ title: String, detail: String? = nil, systemImage: String? = nil) {
        self.init(title, detail: detail, systemImage: systemImage) { EmptyView() }
    }
}
