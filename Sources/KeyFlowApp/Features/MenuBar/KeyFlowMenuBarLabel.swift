import SwiftUI

/// The menu-bar icon: the chosen style, or a pause symbol while KeyFlow is
/// paused or recording a shortcut.
struct KeyFlowMenuBarLabel: View {
    @ObservedObject var model: AppModel

    private var isPaused: Bool { model.isPaused || model.isRecording }

    var body: some View {
        Image(
            systemName: isPaused
                ? RuntimeStatusPresentation.pausedMenuBarSymbol
                : model.applicationPreferences.menuBarIconStyle.systemSymbolName
        )
        .symbolRenderingMode(.monochrome)
        .accessibilityLabel(isPaused ? "KeyFlow — Paused" : "KeyFlow")
    }
}
