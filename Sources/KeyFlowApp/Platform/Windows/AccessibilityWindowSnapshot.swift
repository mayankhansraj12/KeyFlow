import ApplicationServices
import CoreGraphics
import Foundation

/// Attributes of one Accessibility window, read once per catalog enumeration.
struct AccessibilityWindowSnapshot {
    let element: AXUIElement
    /// Exact WindowServer id from the private mapping; nil when it is unavailable.
    let windowID: CGWindowID?
    let role: String?
    let subrole: String?
    let title: String?
    let frame: CGRect?
    let isMinimized: Bool
}

struct AccessibilityApplicationSnapshot {
    let element: AXUIElement
    let windows: [AccessibilityWindowSnapshot]
}

enum AccessibilitySnapshotReader {
    /// Bounds every Accessibility message KeyFlow sends to one application or window. Without
    /// it, one unresponsive application blocks the switcher for the system default (~6 s).
    /// The timeout applies only to the element it is set on, so every element gets it.
    static let messagingTimeout: Float = 0.25

    private static let windowAttributes = [
        kAXRoleAttribute,
        kAXSubroleAttribute,
        kAXTitleAttribute,
        kAXPositionAttribute,
        kAXSizeAttribute,
        kAXMinimizedAttribute,
    ]

    /// Reads applications concurrently, so the caller waits for the slowest application
    /// (bounded by the messaging timeout) instead of the sum of all of them. Runs on the
    /// enumeration queue, never the main thread: KeyFlow's own process is read like any other,
    /// and its Accessibility server answers on the main thread.
    static func capture(
        processIDs: [pid_t],
        cancellation: WindowEnumerationCancellation,
        resolveWindowID: @escaping @Sendable (AXUIElement) -> CGWindowID?
    ) -> [pid_t: AccessibilityApplicationSnapshot] {
        let results = SnapshotResults(count: processIDs.count)
        DispatchQueue.concurrentPerform(iterations: processIDs.count) { index in
            guard !cancellation.isCancelled else { return }
            results.store(
                captureApplication(processIDs[index], cancellation: cancellation, resolveWindowID: resolveWindowID),
                at: index
            )
        }
        var snapshots: [pid_t: AccessibilityApplicationSnapshot] = [:]
        for (index, processID) in processIDs.enumerated() {
            snapshots[processID] = results.value(at: index)
        }
        return snapshots
    }

    static func captureApplication(
        _ processID: pid_t,
        cancellation: WindowEnumerationCancellation,
        resolveWindowID: (AXUIElement) -> CGWindowID?
    ) -> AccessibilityApplicationSnapshot {
        let application = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(application, messagingTimeout)
        var value: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) == .success,
            let elements = value as? [AXUIElement]
        else { return AccessibilityApplicationSnapshot(element: application, windows: []) }
        var windows: [AccessibilityWindowSnapshot] = []
        for element in elements {
            guard !cancellation.isCancelled else { break }
            AXUIElementSetMessagingTimeout(element, messagingTimeout)
            let (window, result) = snapshot(of: element, windowID: resolveWindowID(element))
            windows.append(window)
            // An application that let one read time out is unresponsive: stop instead of
            // waiting out the timeout once per remaining window.
            if result == .cannotComplete { break }
        }
        return AccessibilityApplicationSnapshot(element: application, windows: windows)
    }

    /// Reads all window attributes in one Accessibility message instead of one per attribute.
    static func snapshot(
        of element: AXUIElement,
        windowID: CGWindowID?
    ) -> (window: AccessibilityWindowSnapshot, result: AXError) {
        var values: CFArray?
        let result = AXUIElementCopyMultipleAttributeValues(
            element,
            windowAttributes as CFArray,
            AXCopyMultipleAttributeOptions(rawValue: 0),
            &values
        )
        guard
            result == .success,
            let attributes = values as? [AnyObject],
            attributes.count == windowAttributes.count
        else {
            let window = AccessibilityWindowSnapshot(
                element: element,
                windowID: windowID,
                role: nil,
                subrole: nil,
                title: nil,
                frame: nil,
                isMinimized: false
            )
            return (window, result)
        }
        let frame: CGRect? =
            if let position = point(attributes[3]), let size = size(attributes[4]) {
                CGRect(origin: position, size: size)
            } else {
                nil
            }
        let window = AccessibilityWindowSnapshot(
            element: element,
            windowID: windowID,
            role: attributes[0] as? String,
            subrole: attributes[1] as? String,
            title: attributes[2] as? String,
            frame: frame,
            isMinimized: (attributes[5] as? Bool) ?? false
        )
        return (window, result)
    }

    private static func axValue(_ value: AnyObject, type: AXValueType) -> AXValue? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = unsafeDowncast(value, to: AXValue.self)
        return AXValueGetType(axValue) == type ? axValue : nil
    }

    private static func point(_ value: AnyObject) -> CGPoint? {
        guard let axValue = axValue(value, type: .cgPoint) else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(axValue, .cgPoint, &point) ? point : nil
    }

    private static func size(_ value: AnyObject) -> CGSize? {
        guard let axValue = axValue(value, type: .cgSize) else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(axValue, .cgSize, &size) ? size : nil
    }
}

/// Collects per-application snapshots written from concurrent Accessibility reads.
private final class SnapshotResults: @unchecked Sendable {
    private let lock = NSLock()
    private var slots: [AccessibilityApplicationSnapshot?]

    init(count: Int) {
        slots = Array(repeating: nil, count: count)
    }

    func store(_ snapshot: AccessibilityApplicationSnapshot, at index: Int) {
        lock.withLock { slots[index] = snapshot }
    }

    func value(at index: Int) -> AccessibilityApplicationSnapshot? {
        lock.withLock { slots[index] }
    }
}
