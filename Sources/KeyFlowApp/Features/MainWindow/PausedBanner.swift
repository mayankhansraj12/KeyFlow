import SwiftUI

/// Shown above every page while KeyFlow is paused.
struct PausedBanner: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if model.isPaused {
            InlineBanner(
                tone: .neutral,
                title: "KeyFlow is paused.",
                message: "Shortcuts and gestures won't run until you resume.",
                style: .window
            ) {
                Button("Resume") { model.setPaused(false) }
            }
        }
    }
}
