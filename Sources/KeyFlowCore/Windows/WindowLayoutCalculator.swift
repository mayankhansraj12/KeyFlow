import Foundation

/// Pure geometry for window layouts. Frames are whole points, and gaps are
/// equal between windows and at screen edges.
public enum WindowLayoutCalculator {
    /// Size fractions a repeated half cycles through.
    public static let cycleFractions: [Double] = [0.5, 2.0 / 3, 1.0 / 3]

    /// The frame for `layout` on the screen whose visible area is `visible`.
    /// `step` selects a size for repeated halves; `current` is the window's
    /// frame, needed by Center. Restore and display moves return nil.
    public static func frame(
        for layout: WindowLayout,
        visible: LayoutRect,
        gap: Double = 0,
        step: Int = 0,
        current: LayoutRect? = nil
    ) -> LayoutRect? {
        if layout == .center {
            guard let current else { return nil }
            let width = min(current.width, visible.width - 2 * gap)
            let height = min(current.height, visible.height - 2 * gap)
            return rounded(
                LayoutRect(
                    x: visible.x + (visible.width - width) / 2,
                    y: visible.y + (visible.height - height) / 2,
                    width: width,
                    height: height
                ))
        }
        guard var region = layout.region else { return nil }
        if layout.cyclesSize {
            let fraction = cycleFractions[((step % cycleFractions.count) + cycleFractions.count) % cycleFractions.count]
            switch layout {
            case .leftHalf: region = (0, 0, fraction, 1)
            case .rightHalf: region = (1 - fraction, 0, fraction, 1)
            case .topHalf: region = (0, 0, 1, fraction)
            case .bottomHalf: region = (0, 1 - fraction, 1, fraction)
            default: break
            }
        }
        return place(region, in: visible, gap: gap)
    }

    /// The window's frame moved to `target`, keeping its position and size
    /// relative to its current screen and staying inside the target.
    public static func move(_ window: LayoutRect, from source: LayoutRect, to target: LayoutRect) -> LayoutRect {
        let scaleX = target.width / max(source.width, 1)
        let scaleY = target.height / max(source.height, 1)
        let width = min(window.width * scaleX, target.width)
        let height = min(window.height * scaleY, target.height)
        let x = target.x + (window.x - source.x) * scaleX
        let y = target.y + (window.y - source.y) * scaleY
        return rounded(
            LayoutRect(
                x: min(max(x, target.x), target.x + target.width - width),
                y: min(max(y, target.y), target.y + target.height - height),
                width: width,
                height: height
            ))
    }

    /// The screen containing the window's centre, or the one it overlaps most.
    public static func screenIndex(for window: LayoutRect, in screens: [LayoutRect]) -> Int? {
        if let index = screens.firstIndex(where: { $0.contains(x: window.midX, y: window.midY) }) {
            return index
        }
        let overlaps = screens.map { overlap(window, $0) }
        guard let best = overlaps.indices.max(by: { overlaps[$0] < overlaps[$1] }), overlaps[best] > 0 else {
            return screens.isEmpty ? nil : 0
        }
        return best
    }

    /// Screens ordered left to right, then top to bottom, for Next and Previous Display.
    public static func displayOrder(_ screens: [LayoutRect]) -> [Int] {
        screens.indices.sorted {
            let lhs = screens[$0]
            let rhs = screens[$1]
            return lhs.x == rhs.x ? lhs.y < rhs.y : lhs.x < rhs.x
        }
    }

    private static func place(
        _ region: (x: Double, y: Double, width: Double, height: Double),
        in visible: LayoutRect,
        gap: Double
    ) -> LayoutRect {
        let inner = LayoutRect(
            x: visible.x + gap, y: visible.y + gap, width: visible.width - 2 * gap, height: visible.height - 2 * gap)
        var left = inner.x + inner.width * region.x
        var right = inner.x + inner.width * (region.x + region.width)
        var top = inner.y + inner.height * region.y
        var bottom = inner.y + inner.height * (region.y + region.height)
        let epsilon = 0.000_001
        if region.x > epsilon { left += gap / 2 }
        if region.x + region.width < 1 - epsilon { right -= gap / 2 }
        if region.y > epsilon { top += gap / 2 }
        if region.y + region.height < 1 - epsilon { bottom -= gap / 2 }
        return rounded(LayoutRect(x: left, y: top, width: right - left, height: bottom - top))
    }

    /// Rounds edges, not sizes, so neighbouring windows share an exact edge.
    private static func rounded(_ rect: LayoutRect) -> LayoutRect {
        let left = rect.x.rounded()
        let top = rect.y.rounded()
        let right = (rect.x + rect.width).rounded()
        let bottom = (rect.y + rect.height).rounded()
        return LayoutRect(x: left, y: top, width: max(right - left, 1), height: max(bottom - top, 1))
    }

    private static func overlap(_ lhs: LayoutRect, _ rhs: LayoutRect) -> Double {
        let width = min(lhs.x + lhs.width, rhs.x + rhs.width) - max(lhs.x, rhs.x)
        let height = min(lhs.y + lhs.height, rhs.y + rhs.height) - max(lhs.y, rhs.y)
        return max(width, 0) * max(height, 0)
    }
}

/// Decides the size step when a layout is repeated: the same layout on the
/// same window within two seconds advances, anything else starts over.
public struct WindowLayoutCycle: Sendable {
    public static let window: Double = 2

    private var last: (layout: WindowLayout, windowID: Int, time: Double, step: Int)?

    public init() {}

    public mutating func step(for layout: WindowLayout, windowID: Int, at time: Double) -> Int {
        if let last, last.layout == layout, last.windowID == windowID, time - last.time <= Self.window,
            time >= last.time
        {
            let next = last.step + 1
            self.last = (layout, windowID, time, next)
            return next
        }
        last = (layout, windowID, time, 0)
        return 0
    }

    public mutating func reset() {
        last = nil
    }
}
