import Foundation
import KeyFlowCore

/// Identifies one switcher session. Only the driver holding the current token can update,
/// finish, or cancel the session, so one driver can never close or activate another
/// driver's session by accident.
struct WindowSwitcherSession: Hashable, Sendable {
    private let id = UUID()
}

enum WindowSwitcherError: LocalizedError, Equatable {
    case disabled

    var errorDescription: String? {
        switch self {
        case .disabled: "The window switcher is turned off."
        }
    }
}

@MainActor
protocol WindowSwitching: AnyObject {
    func setEnabled(_ enabled: Bool)
    func update(preferences: WindowSwitcherPreferences)
    func update(appearance: OverlayAppearancePreferences)
    /// Opens a session and returns its token without waiting for the window list. A new
    /// session supersedes one another driver left open; the superseded token then no longer
    /// controls the switcher.
    func begin(translationX: Double, translationY: Double) throws -> WindowSwitcherSession
    func update(_ session: WindowSwitcherSession, translationX: Double, translationY: Double)
    /// Closes the session and returns true only when it activated a window. A superseded,
    /// cancelled, or interrupted session returns false without activating anything. This form
    /// never waits: a session whose window list is still loading closes without activating.
    func finish(_ session: WindowSwitcherSession, translationX: Double, translationY: Double) throws -> Bool
    /// Like `finish(_:translationX:translationY:)`, but when the window list is still loading
    /// it waits briefly without blocking the main actor, then activates the selection the
    /// final translation reaches. `completion` runs exactly once on the main actor, before
    /// this returns when no wait is needed.
    func finish(
        _ session: WindowSwitcherSession,
        translationX: Double,
        translationY: Double,
        completion: @escaping @MainActor (Result<Bool, any Error>) -> Void
    )
    func cancel(_ session: WindowSwitcherSession)
}

extension WindowSwitching {
    func update(appearance _: OverlayAppearancePreferences) {}

    func finish(
        _ session: WindowSwitcherSession,
        translationX: Double,
        translationY: Double,
        completion: @escaping @MainActor (Result<Bool, any Error>) -> Void
    ) {
        completion(Result { try finish(session, translationX: translationX, translationY: translationY) })
    }
}

@MainActor
protocol WindowSwitcherPresenting: AnyObject {
    func show(windowCount: Int, cardSize: WindowSwitcherCardSize)
    func hide()
}

/// Where an open switcher session stands.
enum WindowSwitcherSessionPhase {
    /// Waiting for the catalog; the panel is not shown yet.
    case listing(WindowSwitcherPendingListing)
    /// The model holds the cards. The panel is shown unless the gesture ended while listing.
    case presented
    /// The catalog found no windows; finishing reports `WindowCatalogError.noWindows`.
    case empty
}

/// A session whose window list is still loading. Navigation is relative to the gesture
/// origin, so the origin and the latest translation are enough to restore the selection.
struct WindowSwitcherPendingListing {
    let request: WindowEnumerationRequest
    let originX: Double
    let originY: Double
    var latestX: Double
    var latestY: Double
    /// Set once the gesture ended while the list was loading.
    var finish: (@MainActor (Result<Bool, any Error>) -> Void)?

    init(request: WindowEnumerationRequest, originX: Double, originY: Double) {
        self.request = request
        self.originX = originX
        self.originY = originY
        latestX = originX
        latestY = originY
    }
}
