import AppKit
import IOKit

enum SystemInputLifecycleEvent: Equatable, Sendable {
    /// System sleep, or the login session became inactive (fast user switching).
    case willSleep
    /// System or display wake, or the login session became active again.
    case didWake
    /// A multitouch device was attached or removed.
    case trackpadChanged
    /// KeyFlow became the active application.
    case applicationActivated
}

@MainActor
protocol SystemInputLifecycleObserving: AnyObject {
    var onEvent: ((SystemInputLifecycleEvent) -> Void)? { get set }
    func start()
    func stop()
}

/// Reports the system events after which input sources must be suspended or
/// recreated. Delivery is on the main thread; no device or user data is observed.
@MainActor
final class SystemInputLifecycleObserver: SystemInputLifecycleObserving {
    var onEvent: ((SystemInputLifecycleEvent) -> Void)?
    private let workspaceCenter: NotificationCenter
    private let applicationCenter: NotificationCenter
    private let observesTrackpads: Bool
    private var registrations: SystemNotificationRegistrations?

    init(
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        applicationCenter: NotificationCenter = .default,
        observesTrackpads: Bool = true
    ) {
        self.workspaceCenter = workspaceCenter
        self.applicationCenter = applicationCenter
        self.observesTrackpads = observesTrackpads
    }

    func start() {
        guard registrations == nil else { return }
        let registrations = SystemNotificationRegistrations()
        let events: [(NotificationCenter, Notification.Name, SystemInputLifecycleEvent)] = [
            (workspaceCenter, NSWorkspace.willSleepNotification, .willSleep),
            (workspaceCenter, NSWorkspace.sessionDidResignActiveNotification, .willSleep),
            (workspaceCenter, NSWorkspace.didWakeNotification, .didWake),
            (workspaceCenter, NSWorkspace.screensDidWakeNotification, .didWake),
            (workspaceCenter, NSWorkspace.sessionDidBecomeActiveNotification, .didWake),
            (applicationCenter, NSApplication.didBecomeActiveNotification, .applicationActivated),
        ]
        for (center, name, event) in events {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onEvent?(event) }
            }
            registrations.observe(token, in: center)
        }
        if observesTrackpads {
            registrations.observeMultitouchDevices { [weak self] in
                MainActor.assumeIsolated { self?.onEvent?(.trackpadChanged) }
            }
        }
        self.registrations = registrations
    }

    func stop() {
        registrations?.invalidate()
        registrations = nil
    }
}

/// Owns notification-center and IOKit registrations so they are released even when
/// the observer is dropped without `stop()`.
private final class SystemNotificationRegistrations: @unchecked Sendable {
    private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    private var notificationPort: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var deviceSink: Unmanaged<MultitouchDeviceSink>?

    func observe(_ token: any NSObjectProtocol, in center: NotificationCenter) {
        observers.append((center, token))
    }

    /// Matches the IOKit class MultitouchSupport opens, built-in or Bluetooth/USB.
    func observeMultitouchDevices(_ handler: @escaping @Sendable () -> Void) {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notificationPort = port
        IONotificationPortSetDispatchQueue(port, .main)
        let sink = Unmanaged.passRetained(MultitouchDeviceSink(handler: handler))
        deviceSink = sink
        for notificationType in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port,
                notificationType,
                IOServiceMatching("AppleMultitouchDevice"),
                multitouchDeviceCallback,
                sink.toOpaque(),
                &iterator
            )
            guard result == KERN_SUCCESS else { continue }
            // Draining arms the notification; devices already present are not changes.
            releaseServices(in: iterator)
            iterators.append(iterator)
        }
    }

    func invalidate() {
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        for iterator in iterators { IOObjectRelease(iterator) }
        iterators.removeAll()
        if let notificationPort { IONotificationPortDestroy(notificationPort) }
        notificationPort = nil
        deviceSink?.release()
        deviceSink = nil
    }

    deinit { invalidate() }
}

private final class MultitouchDeviceSink: Sendable {
    let handler: @Sendable () -> Void

    init(handler: @escaping @Sendable () -> Void) {
        self.handler = handler
    }
}

private func releaseServices(in iterator: io_iterator_t) {
    var service = IOIteratorNext(iterator)
    while service != 0 {
        IOObjectRelease(service)
        service = IOIteratorNext(iterator)
    }
}

private let multitouchDeviceCallback: IOServiceMatchingCallback = { context, iterator in
    releaseServices(in: iterator)
    guard let context else { return }
    Unmanaged<MultitouchDeviceSink>.fromOpaque(context).takeUnretainedValue().handler()
}
