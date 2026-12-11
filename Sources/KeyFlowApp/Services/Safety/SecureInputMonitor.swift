import Carbon.HIToolbox
import Combine
import Foundation

/// Answers whether macOS Secure Input is on. Only yes or no: the app holding
/// it is never asked for.
protocol SecureInputProbing: Sendable {
    func isSecureInputEnabled() -> Bool
}

struct CarbonSecureInputProbe: SecureInputProbing {
    func isSecureInputEnabled() -> Bool { IsSecureEventInputEnabled() }
}

/// While Secure Input is on (a password field, or Terminal's Secure Keyboard
/// Entry) macOS hides key presses from KeyFlow, so keyboard shortcuts cannot
/// work. The monitor checks once a second, publishes the state for the
/// interface, and clears any half-seen key state when Secure Input turns on.
@MainActor
final class SecureInputMonitor: ObservableObject {
    @Published private(set) var isSecureInputOn = false

    private let probe: any SecureInputProbing
    private let interval: Duration
    private var task: Task<Void, Never>?
    /// Called on the main actor each time Secure Input turns on.
    var onActivated: (() -> Void)?

    init(probe: any SecureInputProbing = CarbonSecureInputProbe(), interval: Duration = .seconds(1)) {
        self.probe = probe
        self.interval = interval
    }

    var isRunning: Bool { task != nil }

    func start() {
        guard task == nil else { return }
        poll()
        let interval = interval
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval, tolerance: interval / 2)
                guard !Task.isCancelled else { return }
                self?.poll()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isSecureInputOn = false
    }

    /// Reads the probe once. Exposed for tests and for an immediate check.
    func poll() {
        let isOn = probe.isSecureInputEnabled()
        guard isOn != isSecureInputOn else { return }
        isSecureInputOn = isOn
        KeyFlowLog.input.notice("Secure Input \(isOn ? "on" : "off", privacy: .public)")
        if isOn { onActivated?() }
    }
}
