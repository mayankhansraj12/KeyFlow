import Foundation

/// Whether the welcome guide was completed, stored in KeyFlow's own defaults.
@MainActor
protocol OnboardingStateStoring: AnyObject {
    var hasCompleted: Bool { get set }
}

@MainActor
final class UserDefaultsOnboardingState: OnboardingStateStoring {
    static let completedKey = "onboarding.completed"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasCompleted: Bool {
        get { defaults.bool(forKey: Self.completedKey) }
        set { defaults.set(newValue, forKey: Self.completedKey) }
    }
}

/// Decides when the welcome guide appears: only on a fresh install, so people
/// upgrading with an existing configuration never see it.
enum OnboardingPolicy {
    enum Decision: Equatable {
        /// Wait until the configuration has loaded.
        case undecided
        case present
        /// An existing setup: remember the guide as done without showing it.
        case markCompleted
        case none
    }

    static func decision(
        hasCompleted: Bool,
        configurationIsReady: Bool,
        isUntouchedConfiguration: Bool
    ) -> Decision {
        if hasCompleted { return .none }
        guard configurationIsReady else { return .undecided }
        return isUntouchedConfiguration ? .present : .markCompleted
    }

    /// The decision for the app's current configuration. What's New uses the
    /// same one, so an installation is new for both or for neither.
    @MainActor
    static func decision(for model: AppModel, hasCompleted: Bool) -> Decision {
        decision(
            hasCompleted: hasCompleted,
            configurationIsReady: model.configurationStatus == .ready,
            isUntouchedConfiguration: model.revision == 0 && model.mappings.isEmpty
                && model.gestureSettings == .default
        )
    }
}
