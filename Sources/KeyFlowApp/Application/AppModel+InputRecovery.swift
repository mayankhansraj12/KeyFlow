import Foundation

extension AppModel: InputRecoveryHandling {
    var inputRecoveryIsUrgent: Bool {
        switch engineStatus {
        case .running, .starting: false
        case .stopped, .permissionRequired, .failed: true
        }
    }

    func recoverInput() {
        refreshPermissions()
    }

    func suspendInputForSystemSleep() {
        runtime.suspendInputForSystemSleep()
    }

    func restartMultitouchInput() {
        runtime.restartMultitouch()
        refreshPermissions()
    }

    func recoverRuntimeInput(afterPermissionChangeFrom previous: PermissionStatus) {
        runtime.recoverInput(
            keyboard: .after(
                permissionChangeFrom: previous,
                to: permissionStatus,
                engineStatus: engineStatus
            )
        )
    }
}

extension KeyboardTapRecovery {
    /// A revoked input permission recreates the tap so its status reflects the loss.
    /// A tap waiting for permission is retried only when permissions change, so its
    /// status does not cycle through "starting" on every recovery pass.
    static func after(
        permissionChangeFrom previous: PermissionStatus,
        to current: PermissionStatus,
        engineStatus: KeyboardEngineStatus
    ) -> Self {
        let revoked =
            (previous.accessibilityGranted && !current.accessibilityGranted)
            || (previous.inputMonitoringGranted && !current.inputMonitoringGranted)
            || (previous.postEventGranted && !current.postEventGranted)
        if revoked { return .restart }
        if case .permissionRequired = engineStatus, previous == current { return .none }
        return .startIfStopped
    }
}
