import SwiftUI

/// Which main-window page is showing. Shared by the window, the menu-bar menu,
/// and menu commands; every launch starts on Overview.
@MainActor
final class MainWindowNavigator: ObservableObject {
    @Published var selection: MainSection = .overview

    func show(_ section: MainSection) {
        selection = section
    }
}

/// Lets a page link to another page without depending on the navigator, so
/// pages still render in tests that provide only an `AppModel`.
struct KeyFlowNavigateAction: Sendable {
    let handler: @MainActor @Sendable (MainSection) -> Void

    static let none = KeyFlowNavigateAction { _ in }

    @MainActor
    func callAsFunction(_ section: MainSection) {
        handler(section)
    }
}

extension EnvironmentValues {
    @Entry var keyFlowNavigate = KeyFlowNavigateAction.none
}
