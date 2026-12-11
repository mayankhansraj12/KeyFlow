import SwiftUI

extension AppModel {
    /// The Keep Mac Awake controller, when the real action executor is in use.
    var keepAwakeController: SystemKeepAwakeController? {
        (actionExecutor as? ActionExecutor)?.keepAwake
    }
}

/// The Overview notice while a Keep Mac Awake action holds the Mac awake.
struct KeepAwakeBanner: View {
    @ObservedObject var controller: SystemKeepAwakeController

    var body: some View {
        if controller.isKeepingAwake {
            InlineBanner(
                tone: .info,
                title: "Keeping your Mac awake",
                message: "A Keep Mac Awake action is on. It turns off when you run it again or quit KeyFlow."
            ) {
                Button("Turn Off") { _ = try? controller.toggle() }
            }
        }
    }
}

/// The menu-bar line while the Mac is kept awake, with a way to stop it.
struct KeepAwakeMenuItem: View {
    @ObservedObject var controller: SystemKeepAwakeController

    var body: some View {
        if controller.isKeepingAwake {
            Button("Stop Keeping Mac Awake") { _ = try? controller.toggle() }
        }
    }
}
