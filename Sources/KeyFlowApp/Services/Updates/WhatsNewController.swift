import Combine
import Foundation
import KeyFlowCore

/// Which build ran last, and whether its release notes are still unseen.
@MainActor
protocol WhatsNewStoring: AnyObject {
    var lastRunBuild: Int? { get set }
    var unseenBuild: Int? { get set }
}

@MainActor
final class UserDefaultsWhatsNewStore: WhatsNewStoring {
    static let lastRunBuildKey = "whatsNew.lastRunBuild"
    static let unseenBuildKey = "whatsNew.unseenBuild"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var lastRunBuild: Int? {
        get { defaults.object(forKey: Self.lastRunBuildKey) as? Int }
        set { defaults.set(newValue, forKey: Self.lastRunBuildKey) }
    }

    var unseenBuild: Int? {
        get { defaults.object(forKey: Self.unseenBuildKey) as? Int }
        set { defaults.set(newValue, forKey: Self.unseenBuildKey) }
    }
}

/// Opens the What's New window when the user asks for it.
@MainActor
protocol WhatsNewPresenting: AnyObject {
    func present()
}

/// Offers the running version's release notes after an update. It only ever
/// publishes that they are unseen; the Overview banner and the menu-bar menu
/// show that, and nothing opens or takes focus until the user chooses to.
@MainActor
final class WhatsNewController: ObservableObject {
    @Published private(set) var isUnseen = false

    let version: String
    /// Nil in a copy without bundled notes, where the feature stays quiet.
    let notes: ReleaseNotesDocument?
    weak var presenter: (any WhatsNewPresenting)?

    private let build: Int
    private let store: any WhatsNewStoring
    private let onboardingState: any OnboardingStateStoring
    private var hasRecordedLaunch = false
    private var configurationObservation: AnyCancellable?

    init(
        version: String,
        build: Int,
        notes: ReleaseNotesDocument?,
        store: any WhatsNewStoring,
        onboardingState: any OnboardingStateStoring
    ) {
        self.version = version
        self.build = build
        self.notes = notes
        self.store = store
        self.onboardingState = onboardingState
    }

    /// The controller for the running app.
    static func system(configuration: SoftwareUpdateConfiguration) -> WhatsNewController {
        WhatsNewController(
            version: configuration.version,
            build: configuration.build,
            notes: .bundled(),
            store: UserDefaultsWhatsNewStore(),
            onboardingState: UserDefaultsOnboardingState()
        )
    }

    /// The menu-bar item shown until the notes are seen, if any.
    var menuItemTitle: String? {
        isUnseen ? "What's New in KeyFlow \(version)…" : nil
    }

    /// Records this launch's build and works out whether its notes are news.
    /// Telling a new installation from an existing one needs the configuration,
    /// so this waits for one that is still loading or couldn't be read.
    func start(observing model: AppModel) {
        guard !hasRecordedLaunch, configurationObservation == nil else { return }
        recordLaunch(of: model)
        guard !hasRecordedLaunch else { return }
        // `@Published` emits before the property changes, so read it later.
        configurationObservation = model.$configurationStatus
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak model] _ in
                guard let self, let model else { return }
                recordLaunch(of: model)
            }
    }

    /// Opens the notes, from the banner, the menu, or the About page.
    func show() {
        guard notes != nil else { return }
        markSeen()
        presenter?.present()
    }

    /// Dismisses the banner without opening the notes.
    func markSeen() {
        store.unseenBuild = nil
        isUnseen = false
    }

    private func recordLaunch(of model: AppModel) {
        guard !hasRecordedLaunch else { return }
        let isNewInstallation: Bool
        switch OnboardingPolicy.decision(for: model, hasCompleted: onboardingState.hasCompleted) {
        case .undecided: return
        case .present: isNewInstallation = true
        case .markCompleted, .none: isNewInstallation = false
        }
        hasRecordedLaunch = true
        configurationObservation = nil
        guard build > 0 else { return }
        let showsNotes = WhatsNewPolicy.showsNotes(
            previousBuild: store.lastRunBuild,
            currentBuild: build,
            unseenBuild: store.unseenBuild,
            isNewInstallation: isNewInstallation
        )
        store.unseenBuild = showsNotes ? build : nil
        store.lastRunBuild = build
        isUnseen = showsNotes && notes != nil
    }
}
