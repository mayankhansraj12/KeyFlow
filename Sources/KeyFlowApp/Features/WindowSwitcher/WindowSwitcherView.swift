import AppKit
import KeyFlowCore
import SwiftUI

struct WindowSwitcherView: View {
    @ObservedObject var model: WindowSwitcherModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GeometryReader { proxy in
            let metrics = WindowSwitcherLayoutMetrics(model.preferences.cardSize)
            let layout = WindowSwitcherResolvedLayout(
                itemCount: model.windows.count,
                metrics: metrics,
                availableSize: proxy.size,
                showsTitles: model.preferences.showWindowTitles
            )
            let captionHeight =
                layout.titlePlacement == .selectedCaption ? WindowSwitcherResolvedLayout.captionHeight : 0

            ZStack(alignment: .topLeading) {
                ForEach(model.windows.indices, id: \.self) { index in
                    if let center = layout.grid.center(
                        for: index,
                        cardWidth: layout.cardWidth,
                        cardHeight: layout.cardHeight,
                        spacing: layout.spacing
                    ) {
                        WindowSwitcherCardView(
                            window: model.windows[index],
                            preferences: model.preferences,
                            appearance: model.appearance,
                            width: layout.cardWidth,
                            height: layout.cardHeight
                        )
                        .equatable()
                        .position(center)
                    }
                }

                if !model.windows.isEmpty,
                    let selectionCenter = layout.grid.center(
                        for: model.selectedIndex,
                        cardWidth: layout.cardWidth,
                        cardHeight: layout.cardHeight,
                        spacing: layout.spacing
                    )
                {
                    RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                        .stroke(selectionColor, lineWidth: min(5, max(2, layout.cardWidth * 0.022)))
                        .frame(width: layout.cardWidth, height: layout.cardHeight)
                        .position(selectionCenter)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: layout.contentSize.width, height: layout.contentSize.height, alignment: .topLeading)
            .position(x: proxy.size.width / 2, y: (proxy.size.height - captionHeight) / 2)

            if layout.titlePlacement == .selectedCaption, let selectedWindow = model.selectedWindow {
                selectedCaption(for: selectedWindow)
                    .frame(width: max(1, proxy.size.width - 24), height: captionHeight)
                    .position(x: proxy.size.width / 2, y: proxy.size.height - captionHeight / 2)
            }
        }
        .background(panelBackground)
        .overlay {
            if model.appearance.showsBorder {
                RoundedRectangle(cornerRadius: model.appearance.cornerRadius, style: .continuous)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 1)
            }
        }
        .clipShape(
            RoundedRectangle(cornerRadius: model.appearance.cornerRadius, style: .continuous)
        )
        .preferredColorScheme(model.appearance.preferredColorScheme)
    }

    @ViewBuilder
    private var panelBackground: some View {
        let shape = RoundedRectangle(cornerRadius: model.appearance.cornerRadius, style: .continuous)
        ZStack {
            if model.appearance.surfaceStyle == .frosted, !reduceTransparency {
                shape.fill(.ultraThickMaterial)
                    .opacity(model.appearance.backgroundOpacity)
                shape.fill(
                    model.appearance.swiftUIBackgroundColor.opacity(
                        model.appearance.backgroundOpacity * 0.34
                    )
                )
            } else {
                shape.fill(
                    model.appearance.swiftUIBackgroundColor.opacity(
                        reduceTransparency ? 1 : model.appearance.backgroundOpacity
                    )
                )
            }
        }
    }

    private var selectionColor: Color {
        model.appearance.swiftUIAccentColor
    }

    private func selectedCaption(for window: SwitchableWindow) -> some View {
        HStack(spacing: 8) {
            if model.preferences.showApplicationIcons {
                Image(nsImage: window.applicationIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 18, height: 18)
            }
            Text(window.title)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            if window.title != window.applicationName {
                Text(window.applicationName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var cardCornerRadius: CGFloat {
        min(20, max(8, model.appearance.cornerRadius * 0.75))
    }
}

private struct WindowSwitcherCardView: View, Equatable {
    private struct RenderIdentity: Equatable, Sendable {
        let windowID: CGWindowID
        let processID: pid_t
        let title: String
        let thumbnailID: ObjectIdentifier?
        let applicationIconID: ObjectIdentifier
        let preferences: WindowSwitcherPreferences
        let appearance: OverlayAppearancePreferences
        let width: CGFloat
        let height: CGFloat
    }

    let window: SwitchableWindow
    let preferences: WindowSwitcherPreferences
    let appearance: OverlayAppearancePreferences
    let width: CGFloat
    let height: CGFloat
    private let renderIdentity: RenderIdentity

    init(
        window: SwitchableWindow,
        preferences: WindowSwitcherPreferences,
        appearance: OverlayAppearancePreferences,
        width: CGFloat,
        height: CGFloat
    ) {
        self.window = window
        self.preferences = preferences
        self.appearance = appearance
        self.width = width
        self.height = height
        renderIdentity = RenderIdentity(
            windowID: window.windowID,
            processID: window.processID,
            title: window.title,
            thumbnailID: window.thumbnail.map(ObjectIdentifier.init),
            applicationIconID: ObjectIdentifier(window.applicationIcon),
            preferences: preferences,
            appearance: appearance,
            width: width,
            height: height
        )
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.renderIdentity == rhs.renderIdentity
    }

    var body: some View {
        let showTitle = preferences.showWindowTitles && width >= WindowSwitcherResolvedLayout.minimumInlineTitleWidth
        let showIcon = preferences.showApplicationIcons && width >= 60
        let showHeader = showTitle || showIcon

        VStack(alignment: .leading, spacing: showHeader ? 7 : 0) {
            if showHeader {
                HStack(spacing: 8) {
                    if showIcon {
                        Image(nsImage: window.applicationIcon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 22, height: 22)
                    }
                    if showTitle {
                        Text(window.title)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(height: 22)
            }

            preview(for: window, width: max(1, width - 16))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .padding(8)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                .fill(appearance.swiftUIBackgroundColor.opacity(0.34))
        )
        .clipShape(RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous))
    }

    private var cardCornerRadius: CGFloat {
        min(20, max(8, appearance.cornerRadius * 0.75))
    }

    @ViewBuilder
    private func preview(for window: SwitchableWindow, width: CGFloat) -> some View {
        if let thumbnail = window.thumbnail {
            switch preferences.previewStyle {
            case .fullWindow:
                ZStack {
                    Rectangle().fill(
                        preferences.usePreviewBackdrop
                            ? Color(nsColor: .underPageBackgroundColor)
                            : Color.black.opacity(0.34)
                    )
                    Image(nsImage: thumbnail)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .padding(4)
                }
            case .edgeToEdge:
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .clipped()
            }
        } else {
            ZStack {
                Rectangle().fill(Color(nsColor: .underPageBackgroundColor))
                Image(nsImage: window.applicationIcon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: min(76, width * 0.32), height: min(76, width * 0.32))
            }
        }
    }
}

extension Color {
    init(_ accent: WindowSwitcherAccent) {
        switch accent {
        case .system: self = .accentColor
        case .blue: self = .blue
        case .indigo: self = .indigo
        case .purple: self = .purple
        case .green: self = .green
        case .orange: self = .orange
        case .pink: self = .pink
        }
    }
}
