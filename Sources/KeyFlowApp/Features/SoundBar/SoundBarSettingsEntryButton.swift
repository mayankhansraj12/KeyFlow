import SwiftUI

struct SoundBarSettingsEntryButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Configure Sound Bar…") {
            openWindow(id: "sound-bar-settings")
        }
    }
}
