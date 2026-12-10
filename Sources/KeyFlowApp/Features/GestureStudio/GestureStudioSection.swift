/// The areas of the Gesture Studio window.
enum GestureStudioSection: String, CaseIterable, Identifiable, Sendable {
    case liveTouch
    case library
    case creator
    case sequenceCreator
    case testLab

    var id: Self { self }

    var title: String {
        switch self {
        case .liveTouch: "Live Touch"
        case .library: "My Gestures"
        case .creator: "New Gesture"
        case .sequenceCreator: "New Sequence"
        case .testLab: "Test Lab"
        }
    }

    var icon: String {
        switch self {
        case .liveTouch: "rectangle.and.hand.point.up.left"
        case .library: "hand.draw"
        case .creator: "plus.circle"
        case .sequenceCreator: "point.3.connected.trianglepath.dotted"
        case .testLab: "testtube.2"
        }
    }
}
