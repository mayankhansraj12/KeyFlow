import SwiftUI

/// A framed stage for live previews, such as the Sound Bar or window switcher,
/// with a caption and optional accessory controls beneath.
struct PreviewStage<Content: View, Accessory: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let caption: String
    private let content: Content
    private let accessory: Accessory

    init(
        caption: String = "Preview",
        @ViewBuilder content: () -> Content,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.caption = caption
        self.content = content()
        self.accessory = accessory()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: KFRadius.stage, style: .continuous)
        VStack(alignment: .leading, spacing: KFSpacing.s) {
            Text(caption)
                .font(.kfSectionHeader)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, KFSpacing.xs)
            VStack(spacing: KFSpacing.m) {
                content
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .padding(KFSpacing.l)
                    .background(
                        reduceTransparency ? Color(nsColor: .windowBackgroundColor) : KFSurface.stage,
                        in: shape
                    )
                    .overlay(shape.strokeBorder(KFSurface.cardStroke))
                if Accessory.self != EmptyView.self {
                    HStack(spacing: KFSpacing.m) { accessory }
                }
            }
        }
    }
}

extension PreviewStage where Accessory == EmptyView {
    init(caption: String = "Preview", @ViewBuilder content: () -> Content) {
        self.init(caption: caption, content: content) { EmptyView() }
    }
}
