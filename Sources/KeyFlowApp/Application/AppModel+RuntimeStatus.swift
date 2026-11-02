extension AppModel {
    var keyboardStatusDescription: String {
        switch engineStatus {
        case .stopped: "stopped"
        case .starting: "starting"
        case .running: "running"
        case let .permissionRequired(permission): "permission required: \(permission)"
        case let .failed(message): "failed: \(message)"
        }
    }

    var multitouchStatusDescription: String {
        switch multitouchStatus {
        case .starting: "starting"
        case .running: "running"
        case let .unavailable(issue): "unavailable: \(issue.diagnosticsDescription)"
        case let .failed(issue): "failed: \(issue.diagnosticsDescription)"
        }
    }
}
