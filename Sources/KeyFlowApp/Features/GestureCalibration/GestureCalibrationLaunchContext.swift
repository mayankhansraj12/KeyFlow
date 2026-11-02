import Combine
import Foundation

@MainActor
final class GestureCalibrationLaunchContext: ObservableObject {
    @Published var selection: GestureCalibrationMode = .quick
    @Published private(set) var requestedMode: GestureCalibrationMode = .quick
    @Published private(set) var requestID = UUID()

    func prepareLaunch() {
        requestedMode = selection
        requestID = UUID()
    }
}
