import SwiftUI

struct GestureCalibrationEntryButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: KeyFlowWindowID.gestureStudio)
        } label: {
            Label("Open Gesture Studio…", systemImage: "rectangle.and.hand.point.up.left")
        }
        .help("Inspect live touch response or start guided calibration")
    }
}
