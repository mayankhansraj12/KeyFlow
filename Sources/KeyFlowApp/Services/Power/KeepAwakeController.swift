import Combine
import Foundation
import IOKit.pwr_mgt

/// Holds a named power assertion that keeps the Mac from sleeping while idle.
/// macOS releases it when KeyFlow quits, even if KeyFlow crashes.
@MainActor
protocol KeepAwakeControlling: AnyObject {
    var isKeepingAwake: Bool { get }
    /// Returns whether the Mac is being kept awake afterwards.
    func toggle() throws -> Bool
}

enum KeepAwakeError: LocalizedError, Equatable {
    case assertionFailed(Int32)

    var errorDescription: String? {
        switch self {
        case let .assertionFailed(status): "macOS refused to keep the Mac awake (status \(status))."
        }
    }
}

@MainActor
final class SystemKeepAwakeController: ObservableObject, KeepAwakeControlling {
    @Published private(set) var isKeepingAwake = false
    private var assertionID: IOPMAssertionID = 0

    func toggle() throws -> Bool {
        if isKeepingAwake {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            isKeepingAwake = false
            return false
        }
        var identifier: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "KeyFlow Keep Mac Awake" as CFString,
            &identifier
        )
        guard status == kIOReturnSuccess else { throw KeepAwakeError.assertionFailed(status) }
        assertionID = identifier
        isKeepingAwake = true
        return true
    }
}
