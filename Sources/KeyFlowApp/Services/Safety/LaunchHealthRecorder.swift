import Combine
import Foundation
import KeyFlowCore

/// Keeps the launch ledger in user defaults and publishes whether this launch
/// started paused for safety.
@MainActor
final class LaunchHealthRecorder: ObservableObject {
    static let defaultsKey = "safety.launchHealth"

    @Published private(set) var startedPausedForSafety = false
    private let defaults: UserDefaults
    private var healthTask: Task<Void, Never>?

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// A recorder backed by a throwaway suite, for tests and previews.
    static func ephemeral() -> LaunchHealthRecorder {
        let name = "keyflow.launch-health.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return LaunchHealthRecorder(defaults: defaults)
    }

    var ledger: LaunchHealthLedger {
        guard let data = defaults.data(forKey: Self.defaultsKey),
            let ledger = try? JSONDecoder().decode(LaunchHealthLedger.self, from: data)
        else { return LaunchHealthLedger() }
        return ledger
    }

    /// Records the launch and returns whether KeyFlow should start paused.
    func beginLaunch() -> Bool {
        let decision = SafeStartPolicy.beginLaunch(ledger)
        store(decision.ledger)
        startedPausedForSafety = decision.startPaused
        if decision.startPaused {
            KeyFlowLog.application.notice(
                "Starting paused after \(decision.ledger.consecutiveUnhealthyLaunches, privacy: .public) unhealthy launches"
            )
        }
        return decision.startPaused
    }

    /// Marks the launch healthy after `delay` if `isHealthy` still holds then.
    func scheduleHealthyCheck(after delay: Duration, isHealthy: @escaping @MainActor () -> Bool) {
        healthTask?.cancel()
        healthTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, isHealthy() else { return }
            markHealthy()
        }
    }

    func markHealthy() {
        store(SafeStartPolicy.markHealthy(ledger))
    }

    func markQuit() {
        healthTask?.cancel()
        store(SafeStartPolicy.markQuit(ledger))
    }

    func dismissSafetyNotice() {
        startedPausedForSafety = false
    }

    private func store(_ ledger: LaunchHealthLedger) {
        if let data = try? JSONEncoder().encode(ledger) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
