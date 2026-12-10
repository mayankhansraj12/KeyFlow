import SwiftUI

/// Spacing scale for every KeyFlow surface, in points.
enum KFSpacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32
}

/// Corner radii, from the smallest chip to preview stages.
enum KFRadius {
    static let chip: CGFloat = 5
    static let control: CGFloat = 6
    static let tile: CGFloat = 8
    static let card: CGFloat = 10
    static let stage: CGFloat = 14
}

/// Page, row, and window dimensions shared by the main window and its pages.
enum KFLayout {
    static let pageMaxWidth: CGFloat = 720
    static let studioPageMaxWidth: CGFloat = 920
    static let pagePaddingH: CGFloat = 24
    static let pagePaddingTop: CGFloat = 20
    static let pagePaddingBottom: CGFloat = 28
    static let sectionSpacing: CGFloat = 20
    static let sectionHeaderGap: CGFloat = 8

    static let rowPaddingH: CGFloat = 12
    static let rowPaddingV: CGFloat = 9
    static let rowMinHeight: CGFloat = 40
    static let rowIconWidth: CGFloat = 24
    static let sliderWidth: CGFloat = 180
    static let valueWidth: CGFloat = 48
    static let menuControlWidth: CGFloat = 210
    static let segmentedMaxWidth: CGFloat = 240

    static let sidebarMin: CGFloat = 190
    static let sidebarIdeal: CGFloat = 215
    static let sidebarMax: CGFloat = 260
    static let studioPanelWidth: CGFloat = 280
    static let libraryListWidth: CGFloat = 260
}

/// The single animation curve. Callers skip it when Reduce Motion is on.
enum KFMotion {
    static let standard = Animation.easeInOut(duration: 0.18)

    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : standard
    }
}
