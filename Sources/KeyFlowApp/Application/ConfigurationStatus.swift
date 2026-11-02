import Foundation

/// Whether the in-memory configuration may be edited and saved.
enum ConfigurationStatus: Equatable {
    /// The stored configuration has not finished loading; edits are refused so
    /// the load cannot silently replace them.
    case loading
    case ready
    /// Saving is refused until the user resolves the problem.
    case readOnly(ConfigurationReadOnlyReason)

    var allowsEditing: Bool { self == .ready }
}

enum ConfigurationReadOnlyReason: Equatable {
    /// The stored configuration could not be loaded or recovered.
    case loadFailed(message: String)
    /// Another KeyFlow process wrote a newer revision.
    case changedByAnotherProcess

    var message: String {
        switch self {
        case let .loadFailed(message):
            "KeyFlow could not load its configuration, so changes are not being saved. \(message)"
        case .changedByAnotherProcess:
            "The configuration was changed by another KeyFlow process. Reload it to continue; "
                + "changes made here since then have not been saved."
        }
    }
}
