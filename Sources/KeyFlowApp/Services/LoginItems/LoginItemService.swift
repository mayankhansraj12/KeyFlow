import ServiceManagement

/// The launch-at-login state as macOS reports it.
enum LoginItemStatus: Equatable, Sendable {
    case enabled
    /// Registered, but switched off in System Settings › General › Login Items.
    case requiresApproval
    case disabled
    /// macOS cannot find the registration, typically for a copy outside /Applications.
    case unavailable

    /// The user asked for launch at login, whether or not macOS has approved it yet.
    var isRequested: Bool { self == .enabled || self == .requiresApproval }
}

@MainActor
protocol LoginItemServicing {
    var isEnabled: Bool { get }
    var status: LoginItemStatus { get }
    func setEnabled(_ enabled: Bool) throws
    func openLoginItemsSettings()
}

extension LoginItemServicing {
    var status: LoginItemStatus { isEnabled ? .enabled : .disabled }
    func openLoginItemsSettings() {}
}

@MainActor
protocol LoginItemRegistration: AnyObject {
    var isEnabled: Bool { get }
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
    func openSystemSettings()
}

extension LoginItemRegistration {
    var status: LoginItemStatus { isEnabled ? .enabled : .disabled }
    func openSystemSettings() {}
}

struct SystemLoginItemService: LoginItemServicing {
    private let registration: any LoginItemRegistration

    init(registration: (any LoginItemRegistration)? = nil) {
        self.registration = registration ?? MainApplicationLoginItemRegistration()
    }

    var isEnabled: Bool { registration.status == .enabled }
    var status: LoginItemStatus { registration.status }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try registration.register()
        } else {
            try registration.unregister()
        }
    }

    func openLoginItemsSettings() {
        registration.openSystemSettings()
    }
}

@MainActor
final class MainApplicationLoginItemRegistration: LoginItemRegistration {
    var isEnabled: Bool { status == .enabled }

    var status: LoginItemStatus {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .unavailable
        case .notRegistered: .disabled
        @unknown default: .disabled
        }
    }

    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
