import Combine
import Foundation

/// The kinds of KeyFlow window an alert can be attached to.
enum KeyFlowWindowRole: Equatable, Sendable {
    /// The main KeyFlow window, which shows the configuration banner.
    case main
    /// Sound Bar, Gesture Studio and Calibration.
    case auxiliary
}

struct ConfigurationAlert: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        /// `AppModel.errorMessage`: cleared when the alert is dismissed.
        case error
        /// A read-only state or notice that the main-window banner also shows.
        case banner
    }

    let source: Source
    let message: String
    /// Adds a button that opens the main window, where the banner offers the
    /// ways out of a configuration problem.
    let offersMainWindow: Bool
}

enum ConfigurationAlertResponse: Equatable, Sendable {
    case dismissed
    case showMainWindow
}

@MainActor
protocol ConfigurationAlertSurface: AnyObject {
    /// The role of the KeyFlow window the user is working in, or `nil` when no
    /// KeyFlow window is key.
    var keyWindowRole: KeyFlowWindowRole? { get }
    /// Attaches `alert` to the key KeyFlow window. Returns `false` when there
    /// is none; `completion` then never runs.
    func present(
        _ alert: ConfigurationAlert,
        completion: @escaping @MainActor (ConfigurationAlertResponse) -> Void
    ) -> Bool
    func showMainWindow()
}

/// Shows configuration refusals and errors in whichever KeyFlow window the
/// user is working in, not only the main window.
///
/// Errors (`AppModel.errorMessage`) are attached to the key KeyFlow window, or
/// wait until one becomes key. A read-only state or notice raised while
/// another window is key is announced there too, with a way to the main
/// window, whose banner stays the place to resolve it.
@MainActor
final class ConfigurationAlertPresenter {
    private weak var model: AppModel?
    private let surface: any ConfigurationAlertSurface
    private var subscriptions: Set<AnyCancellable> = []
    private var presented: ConfigurationAlert?
    /// A banner message not yet seen: shown in an auxiliary window, or dropped
    /// once the main window (and its banner) is key.
    private var pendingBannerMessage: String?
    private var lastStatus: ConfigurationStatus
    private var lastNotice: String?
    private var updateScheduled = false

    init(model: AppModel, surface: any ConfigurationAlertSurface) {
        self.model = model
        self.surface = surface
        lastStatus = model.configurationStatus
        lastNotice = model.configurationNotice
        // `@Published` emits before the property changes, so every handler
        // records the emitted value and defers reading the model.
        model.$errorMessage
            .sink { [weak self] _ in self?.scheduleUpdate() }
            .store(in: &subscriptions)
        model.$configurationStatus
            .sink { [weak self] status in self?.statusChanged(to: status) }
            .store(in: &subscriptions)
        model.$configurationNotice
            .sink { [weak self] notice in self?.noticeChanged(to: notice) }
            .store(in: &subscriptions)
    }

    /// Called whenever a KeyFlow window becomes key.
    func keyWindowChanged() {
        scheduleUpdate()
    }

    private func statusChanged(to status: ConfigurationStatus) {
        defer { lastStatus = status }
        guard status != lastStatus else { return }
        if case let .readOnly(reason) = status {
            pendingBannerMessage = reason.message
        } else if case .readOnly = lastStatus {
            // Resolved (for example by Reload) before the user saw it.
            pendingBannerMessage = nil
        }
        scheduleUpdate()
    }

    private func noticeChanged(to notice: String?) {
        defer { lastNotice = notice }
        guard notice != lastNotice else { return }
        if let notice {
            pendingBannerMessage = notice
        } else if pendingBannerMessage == lastNotice {
            pendingBannerMessage = nil
        }
        scheduleUpdate()
    }

    private func scheduleUpdate() {
        guard !updateScheduled else { return }
        updateScheduled = true
        Task { @MainActor [weak self] in
            self?.updateScheduled = false
            self?.update()
        }
    }

    private func update() {
        guard presented == nil, let model, let role = surface.keyWindowRole else { return }
        if role == .main {
            // The banner is visible there.
            pendingBannerMessage = nil
        }
        let alert: ConfigurationAlert
        if let message = model.errorMessage {
            let isReadOnly = if case .readOnly = model.configurationStatus { true } else { false }
            alert = ConfigurationAlert(
                source: .error,
                message: message,
                offersMainWindow: role == .auxiliary && isReadOnly
            )
        } else if let message = pendingBannerMessage {
            alert = ConfigurationAlert(source: .banner, message: message, offersMainWindow: true)
        } else {
            return
        }
        let accepted = surface.present(alert) { [weak self] response in
            self?.finish(alert, response: response)
        }
        guard accepted else { return }
        presented = alert
        if alert.source == .banner { pendingBannerMessage = nil }
    }

    private func finish(_ alert: ConfigurationAlert, response: ConfigurationAlertResponse) {
        presented = nil
        if alert.source == .error, model?.errorMessage == alert.message {
            model?.errorMessage = nil
        }
        if response == .showMainWindow {
            surface.showMainWindow()
        }
        scheduleUpdate()
    }
}
