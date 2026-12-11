import CoreGraphics
import Foundation
import KeyFlowCore

struct WindowSwitcherLayoutMetrics {
    let maximumCardWidth: CGFloat
    let maximumCardHeight: CGFloat
    let minimumPanelWidth: CGFloat
    let outerPadding: CGFloat
    let spacing: CGFloat

    init(_ size: WindowSwitcherCardSize) {
        switch size {
        case .compact:
            maximumCardWidth = 190
            maximumCardHeight = 150
            minimumPanelWidth = 210
            outerPadding = 10
            spacing = 6
        case .balanced:
            maximumCardWidth = 240
            maximumCardHeight = 186
            minimumPanelWidth = 264
            outerPadding = 12
            spacing = 8
        case .large:
            maximumCardWidth = 290
            maximumCardHeight = 218
            minimumPanelWidth = 318
            outerPadding = 14
            spacing = 10
        }
    }

    func preferredPanelSize(for grid: WindowSwitcherGridLayout) -> CGSize {
        let content = grid.contentSize(
            cardWidth: maximumCardWidth,
            cardHeight: maximumCardHeight,
            spacing: spacing
        )
        return CGSize(
            width: max(minimumPanelWidth, content.width + outerPadding * 2),
            height: content.height + outerPadding * 2
        )
    }
}

enum WindowSwitcherTitlePlacement: Equatable {
    case hidden
    case inCards
    /// Cards are too narrow for a readable title, so the selected window's title is shown
    /// in a caption below the grid instead of disappearing.
    case selectedCaption
}

struct WindowSwitcherResolvedLayout {
    static let minimumInlineTitleWidth: CGFloat = 120
    static let captionHeight: CGFloat = 30

    let grid: WindowSwitcherGridLayout
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let spacing: CGFloat
    let contentSize: CGSize
    let scale: CGFloat
    let titlePlacement: WindowSwitcherTitlePlacement

    init(
        itemCount: Int,
        metrics: WindowSwitcherLayoutMetrics,
        availableSize: CGSize,
        showsTitles: Bool = false
    ) {
        let inline = Self(itemCount: itemCount, metrics: metrics, availableSize: availableSize, placement: .inCards)
        guard showsTitles else {
            self = Self(itemCount: itemCount, metrics: metrics, availableSize: availableSize, placement: .hidden)
            return
        }
        guard inline.cardWidth < Self.minimumInlineTitleWidth else {
            self = inline
            return
        }
        let gridSize = CGSize(
            width: availableSize.width,
            height: max(1, availableSize.height - Self.captionHeight)
        )
        self = Self(itemCount: itemCount, metrics: metrics, availableSize: gridSize, placement: .selectedCaption)
    }

    private init(
        itemCount: Int,
        metrics: WindowSwitcherLayoutMetrics,
        availableSize: CGSize,
        placement: WindowSwitcherTitlePlacement
    ) {
        let grid = WindowSwitcherGridLayout(itemCount: itemCount)
        let preferredContent = grid.contentSize(
            cardWidth: metrics.maximumCardWidth,
            cardHeight: metrics.maximumCardHeight,
            spacing: metrics.spacing
        )
        let availableContentWidth = max(1, availableSize.width - metrics.outerPadding * 2)
        let availableContentHeight = max(1, availableSize.height - metrics.outerPadding * 2)
        let widthScale = availableContentWidth / max(1, preferredContent.width)
        let heightScale = availableContentHeight / max(1, preferredContent.height)
        let scale = min(1, widthScale, heightScale)
        let cardWidth = max(1, metrics.maximumCardWidth * scale)
        let cardHeight = max(1, metrics.maximumCardHeight * scale)
        let spacing = max(1, metrics.spacing * scale)

        self.grid = grid
        self.cardWidth = cardWidth
        self.cardHeight = cardHeight
        self.spacing = spacing
        self.contentSize = grid.contentSize(
            cardWidth: cardWidth,
            cardHeight: cardHeight,
            spacing: spacing
        )
        self.scale = scale
        titlePlacement = placement
    }
}

enum WindowPreviewGeometry {
    static func imageSize(
        sourceSize: CGSize,
        containerSize: CGSize,
        style: WindowSwitcherPreviewStyle
    ) -> CGSize {
        guard
            sourceSize.width > 0,
            sourceSize.height > 0,
            containerSize.width > 0,
            containerSize.height > 0
        else { return .zero }

        let horizontalScale = containerSize.width / sourceSize.width
        let verticalScale = containerSize.height / sourceSize.height
        let scale: CGFloat
        switch style {
        case .fullWindow:
            scale = min(horizontalScale, verticalScale)
        case .edgeToEdge:
            scale = max(horizontalScale, verticalScale)
        }
        return CGSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
    }
}

struct WindowSwitcherGridPosition: Equatable {
    let row: Int
    let column: Int
}

struct WindowSwitcherGridLayout: Equatable {
    static let maximumColumns = 5

    let itemCount: Int
    let maximumColumns: Int

    init(itemCount: Int, maximumColumns: Int = Self.maximumColumns) {
        self.itemCount = max(0, itemCount)
        self.maximumColumns = max(1, maximumColumns)
    }

    var columnCount: Int {
        max(1, min(itemCount, maximumColumns))
    }

    var rowCount: Int {
        max(1, Int(ceil(Double(itemCount) / Double(columnCount))))
    }

    var preferredInitialIndex: Int {
        guard itemCount > 0 else { return 0 }
        let row = (rowCount - 1) / 2
        let column = max(0, (itemCount(inRow: row) - 1) / 2)
        return min(itemCount - 1, row * columnCount + column)
    }

    func itemCount(inRow row: Int) -> Int {
        guard row >= 0, row < rowCount, itemCount > 0 else { return 0 }
        return min(columnCount, itemCount - row * columnCount)
    }

    func position(for index: Int) -> WindowSwitcherGridPosition? {
        guard index >= 0, index < itemCount else { return nil }
        return WindowSwitcherGridPosition(
            row: index / columnCount,
            column: index % columnCount
        )
    }

    func contentSize(cardWidth: CGFloat, cardHeight: CGFloat, spacing: CGFloat) -> CGSize {
        CGSize(
            width: CGFloat(columnCount) * cardWidth + CGFloat(columnCount - 1) * spacing,
            height: CGFloat(rowCount) * cardHeight + CGFloat(rowCount - 1) * spacing
        )
    }

    func center(
        for index: Int,
        cardWidth: CGFloat,
        cardHeight: CGFloat,
        spacing: CGFloat
    ) -> CGPoint? {
        guard let position = position(for: index) else { return nil }
        let fullWidth = contentSize(cardWidth: cardWidth, cardHeight: cardHeight, spacing: spacing).width
        let rowItems = itemCount(inRow: position.row)
        let rowWidth = CGFloat(rowItems) * cardWidth + CGFloat(max(rowItems - 1, 0)) * spacing
        let rowOriginX = (fullWidth - rowWidth) / 2

        return CGPoint(
            x: rowOriginX + cardWidth / 2 + CGFloat(position.column) * (cardWidth + spacing),
            y: cardHeight / 2 + CGFloat(position.row) * (cardHeight + spacing)
        )
    }
}
