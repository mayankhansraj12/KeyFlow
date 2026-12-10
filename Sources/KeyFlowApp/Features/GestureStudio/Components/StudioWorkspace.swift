import SwiftUI

/// A canvas beside a fixed-width panel, stacking vertically when the window is
/// too narrow for both.
struct StudioWorkspace<Canvas: View, Panel: View>: View {
    private let canvas: Canvas
    private let panel: Panel

    init(@ViewBuilder canvas: () -> Canvas, @ViewBuilder panel: () -> Panel) {
        self.canvas = canvas()
        self.panel = panel()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: KFSpacing.l) {
                canvas.frame(minWidth: 360, maxWidth: .infinity)
                panel.frame(width: KFLayout.studioPanelWidth)
            }
            VStack(alignment: .leading, spacing: KFSpacing.l) {
                canvas
                panel
            }
        }
    }
}
