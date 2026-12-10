import Combine
import Foundation

/// Lets main-window pages open Gesture Studio at a section, optionally with a
/// saved gesture selected.
@MainActor
final class GestureStudioLaunchContext: ObservableObject {
    @Published private(set) var requestedSection: GestureStudioSection?
    @Published private(set) var requestedGestureID: UUID?
    @Published private(set) var requestID = UUID()

    func request(_ section: GestureStudioSection, gestureID: UUID? = nil) {
        requestedSection = section
        requestedGestureID = gestureID
        requestID = UUID()
    }
}
