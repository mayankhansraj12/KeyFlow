import KeyFlowCore
import SwiftUI

/// Custom Gestures: the gestures taught in Gesture Studio, with their status.
struct CustomGesturesSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var studioLaunch: GestureStudioLaunchContext
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let gestures = model.gestureSettings.customGestures
        SettingsPage("Custom Gestures") {
            SettingsSection {
                FeatureHeader(
                    title: "Custom Gestures",
                    detail: "Teach KeyFlow your own trackpad gestures in Gesture Studio.",
                    systemImage: MainSection.customGestures.systemImage
                )
                SettingsRow("Gesture Studio", detail: "Record, test, and organize your gestures.") {
                    Button("Open Gesture Studio") { openStudio(.library) }
                        .buttonStyle(.borderedProminent)
                }
            }
            if gestures.isEmpty {
                ContentUnavailableView {
                    Label("No Custom Gestures Yet", systemImage: MainSection.customGestures.systemImage)
                } description: {
                    Text("Perform a gesture a few times and KeyFlow learns it.")
                } actions: {
                    Button("New Gesture") { openStudio(.creator) }
                }
            } else {
                SettingsSection(
                    "My Gestures",
                    footer: "Gesture Studio uses the trackpad only while it is the front window."
                ) {
                    ForEach(gestures) { definition in
                        SettingsNavigationRow(
                            title: definition.displayName,
                            detail: "\(definition.fingerCountLabel), \(definition.conciseBehavior)",
                            systemImage: definition.gestureSymbolName,
                            value: CustomGesturesSettingsView.status(for: definition).text
                        ) { openStudio(.library, gestureID: definition.id) }
                    }
                }
            }
        }
    }

    private func openStudio(_ section: GestureStudioSection, gestureID: UUID? = nil) {
        studioLaunch.request(section, gestureID: gestureID)
        openWindow(id: KeyFlowWindowID.gestureStudio)
    }

    /// A saved gesture's status in one word.
    static func status(for definition: CustomGestureDefinition) -> (text: String, tone: KFStatusTone) {
        if definition.qualificationLabel == "Needs Retest" { return ("Needs Retest", .caution) }
        switch definition.qualification.state {
        case .draft: return ("Draft", .neutral)
        case .unsupported: return ("Unavailable", .critical)
        case .qualified, .needsRetest: return definition.isEnabled ? ("Ready", .positive) : ("Off", .neutral)
        }
    }
}
