import ApplicationServices
import CoreGraphics
import Foundation

/// The result of asking a catalog for its switchable windows.
enum WindowEnumeration {
    /// The catalog already held its windows (an in-memory catalog).
    case ready([SwitchableWindow])
    /// WindowServer and Accessibility are being read off the main actor.
    case pending(WindowEnumerationRequest)
}

/// One window list being read off the main actor. The catalog delivers the result on the main
/// actor at most once; cancelling drops the result and lets the background reads stop early.
@MainActor
final class WindowEnumerationRequest {
    nonisolated let cancellation = WindowEnumerationCancellation()
    private var result: [SwitchableWindow]?
    private var handler: (([SwitchableWindow]) -> Void)?

    var isCancelled: Bool { cancellation.isCancelled }

    /// Runs `handler` once the list arrives, or immediately if it already has.
    func onCompletion(_ handler: @escaping @MainActor ([SwitchableWindow]) -> Void) {
        guard !isCancelled else { return }
        if let result {
            handler(result)
        } else {
            self.handler = handler
        }
    }

    func complete(with windows: [SwitchableWindow]) {
        guard !isCancelled, result == nil else { return }
        result = windows
        let handler = handler
        self.handler = nil
        handler?(windows)
    }

    func cancel() {
        cancellation.cancel()
        handler = nil
    }
}

/// Read by the enumeration queue between Accessibility reads; set from the main actor.
final class WindowEnumerationCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }

    func cancel() {
        lock.withLock { cancelled = true }
    }
}

/// One card as read off the main actor. The application icon is looked up on the main actor
/// when the entry becomes a `SwitchableWindow`.
///
/// `@unchecked Sendable`: Accessibility elements are immutable references, and Accessibility
/// messaging is thread-safe. An entry is created once on the enumeration queue and handed to
/// the main actor without being read or written there afterwards.
struct WindowCatalogEntry: @unchecked Sendable {
    let windowID: CGWindowID
    let processID: pid_t
    let title: String
    let applicationName: String
    let bounds: CGRect
    let applicationElement: AXUIElement
    let windowElement: AXUIElement
    let isMinimized: Bool
    /// The Accessibility window could not be identified unambiguously, so activation brings
    /// the application forward without focusing any specific window.
    let activatesApplicationOnly: Bool
}

/// One WindowServer window considered for a card, in front-to-back order.
struct WindowServerSurface: Sendable {
    let windowID: CGWindowID
    let processID: pid_t
    let isOnscreen: Bool
    let bounds: CGRect
    /// Redacted (nil) without Screen Recording.
    let title: String?
    let applicationName: String
    let applicationIsHidden: Bool
}
