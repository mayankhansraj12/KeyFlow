import Combine
import Foundation

/// The names of the user's shortcuts in the Shortcuts app, loaded on demand
/// and shared by every action editor.
@MainActor
final class ShortcutLibraryStore: ObservableObject {
    static let shared = ShortcutLibraryStore()

    enum State: Equatable {
        case idle
        case loading
        case loaded([String])
        case unavailable
    }

    @Published private(set) var state: State = .idle
    private let runner: any ShortcutsRunning

    init(runner: any ShortcutsRunning = SystemShortcutsRunner()) {
        self.runner = runner
    }

    var names: [String] {
        if case let .loaded(names) = state { return names }
        return []
    }

    func loadIfNeeded() {
        guard state == .idle else { return }
        reload()
    }

    func reload() {
        state = .loading
        Task {
            do {
                state = .loaded(try await runner.shortcutNames())
            } catch {
                state = .unavailable
            }
        }
    }

    /// Whether `name` is known to be missing: only after a successful load.
    func isMissing(_ name: String) -> Bool {
        guard case let .loaded(names) = state, !name.isEmpty else { return false }
        return !names.contains(name)
    }
}
