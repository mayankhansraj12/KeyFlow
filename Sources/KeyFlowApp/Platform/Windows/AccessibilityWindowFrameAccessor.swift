import ApplicationServices
import Foundation
import KeyFlowCore

/// Moves windows through Accessibility. Every call uses a short messaging
/// timeout so a hung app costs at most a fraction of a second.
struct AccessibilityWindowFrameAccessor: WindowFrameAccessing {
    private static let enhancedUserInterface = "AXEnhancedUserInterface"
    private static let fullScreen = "AXFullScreen"

    func focusedWindow(processIdentifier: pid_t) throws -> FocusedWindow {
        let application = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(application, AccessibilitySnapshotReader.messagingTimeout)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &value) == .success,
            let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { throw WindowLayoutError.noFocusedWindow }
        let window = unsafeDowncast(value, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(window, AccessibilitySnapshotReader.messagingTimeout)
        guard let position = point(window), let size = size(window) else { throw WindowLayoutError.noFocusedWindow }
        var settable: DarwinBoolean = false
        let canResize =
            AXUIElementIsAttributeSettable(window, kAXSizeAttribute as CFString, &settable) == .success
            && settable.boolValue
        return FocusedWindow(
            identity: Int(bitPattern: UInt(CFHash(window))),
            frame: LayoutRect(x: position.x, y: position.y, width: size.width, height: size.height),
            isFullScreen: bool(window, Self.fullScreen as CFString) ?? false,
            isResizable: canResize,
            handle: window
        )
    }

    func setFrame(_ frame: LayoutRect, of focused: FocusedWindow) throws -> LayoutRect {
        guard let handle = focused.handle, CFGetTypeID(handle) == AXUIElementGetTypeID() else {
            throw WindowLayoutError.noFocusedWindow
        }
        let window = unsafeDowncast(handle, to: AXUIElement.self)
        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, AccessibilitySnapshotReader.messagingTimeout)
        // Some apps animate every frame change while this is on; turn it off
        // for the move and always put it back.
        let enhanced = bool(application, Self.enhancedUserInterface as CFString) ?? false
        if enhanced { AXUIElementSetAttributeValue(application, Self.enhancedUserInterface as CFString, kCFBooleanFalse) }
        defer {
            if enhanced { AXUIElementSetAttributeValue(application, Self.enhancedUserInterface as CFString, kCFBooleanTrue) }
        }
        // Size, position, size: shrinking first lets the move succeed near a
        // screen edge, and the second size applies once the window has moved.
        let sizeResult = setSize(window, width: frame.width, height: frame.height)
        let positionResult = setPoint(window, x: frame.x, y: frame.y)
        _ = setSize(window, width: frame.width, height: frame.height)
        guard sizeResult == .success || positionResult == .success else { throw WindowLayoutError.failed }
        guard let position = point(window), let size = size(window) else { return frame }
        return LayoutRect(x: position.x, y: position.y, width: size.width, height: size.height)
    }

    private func point(_ element: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &value) == .success,
            let value, CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cgPoint, &point) ? point : nil
    }

    private func size(_ element: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value) == .success,
            let value, CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cgSize, &size) ? size : nil
    }

    private func bool(_ element: AXUIElement, _ attribute: CFString) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
            let number = value as? NSNumber
        else { return nil }
        return number.boolValue
    }

    private func setPoint(_ element: AXUIElement, x: Double, y: Double) -> AXError {
        var point = CGPoint(x: x, y: y)
        guard let value = AXValueCreate(.cgPoint, &point) else { return .failure }
        return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
    }

    private func setSize(_ element: AXUIElement, width: Double, height: Double) -> AXError {
        var size = CGSize(width: width, height: height)
        guard let value = AXValueCreate(.cgSize, &size) else { return .failure }
        return AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
    }
}
