import CoreGraphics
import Foundation

/// One event tap as the tap thread uses it. A seam, so tests can exercise the
/// thread's lifecycle without installing a real tap.
protocol InstalledEventTap: AnyObject, Sendable {
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool)
    func makeRunLoopSource() -> CFRunLoopSource?
    func invalidate()
}

/// Installs a tap that delivers the masked events to the engine, or returns nil
/// when macOS refuses.
typealias EventTapInstaller = @Sendable (CGEventMask, KeyboardEngine) -> (any InstalledEventTap)?

/// A session-level Quartz event tap that can change or swallow events. macOS
/// creates it enabled.
final class SystemEventTap: InstalledEventTap, @unchecked Sendable {
    private let port: CFMachPort

    private init(port: CFMachPort) {
        self.port = port
    }

    static let install: EventTapInstaller = { mask, engine in
        CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: keyFlowEventTapCallback,
            userInfo: Unmanaged.passUnretained(engine).toOpaque()
        ).map(SystemEventTap.init(port:))
    }

    var isEnabled: Bool { CGEvent.tapIsEnabled(tap: port) }
    func setEnabled(_ enabled: Bool) { CGEvent.tapEnable(tap: port, enable: enabled) }
    func makeRunLoopSource() -> CFRunLoopSource? { CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) }
    func invalidate() { CFMachPortInvalidate(port) }
}

private let keyFlowEventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let engine = Unmanaged<KeyboardEngine>.fromOpaque(userInfo).takeUnretainedValue()
    return engine.handle(type: type, event: event)
}

/// A tap attached to the tap thread's run loop. Used only on that thread.
struct AttachedEventTap {
    let tap: any InstalledEventTap
    private let source: CFRunLoopSource?
    private let loop: CFRunLoop

    init(_ tap: any InstalledEventTap, to loop: CFRunLoop) {
        self.tap = tap
        self.loop = loop
        source = tap.makeRunLoopSource()
        CFRunLoopAddSource(loop, source, .commonModes)
    }

    func detach() {
        tap.setEnabled(false)
        CFRunLoopRemoveSource(loop, source, .commonModes)
        tap.invalidate()
    }
}
