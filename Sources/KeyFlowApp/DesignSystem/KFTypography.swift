import SwiftUI

/// Typography roles. Text never uses a fixed point size, so it follows the
/// system text size.
extension Font {
    /// Overview hero, empty states, and Studio page titles.
    static let kfHero = Font.title2.weight(.semibold)
    /// Feature header titles in hero cards.
    static let kfCardTitle = Font.title3.weight(.semibold)
    /// Section headers and card titles.
    static let kfSectionHeader = Font.headline
    /// Row labels.
    static let kfRowTitle = Font.body
    /// Row descriptions, section footers, and page introductions.
    static let kfRowDetail = Font.subheadline
    /// Status badges only.
    static let kfBadge = Font.caption.weight(.medium)
    /// Numeric read-outs beside sliders and in rows.
    static let kfValue = Font.body.monospacedDigit()
    /// Metric tiles.
    static let kfMetric = Font.title3.weight(.semibold).monospacedDigit()
    /// Keyboard-shortcut chips.
    static let kfKey = Font.system(.callout, design: .rounded).weight(.medium)
}
