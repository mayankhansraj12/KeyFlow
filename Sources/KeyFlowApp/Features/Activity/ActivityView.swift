import SwiftUI

/// Activity: the latest results of shortcuts and gestures, kept only in memory.
struct ActivityView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsPage(
            "Activity",
            intro: "The latest 100 results are kept in memory and never written to disk."
        ) {
            TriggerInspectorSection()
            if model.activities.isEmpty {
                SettingsSection("Recent") {
                    SettingsRow("No activity yet", detail: "Shortcuts and gestures you use appear here.")
                }
            } else {
                SettingsSection("Recent") {
                    ForEach(model.activities) { ActivityRow(record: $0) }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Clear") { model.clearActivity() }
                    .disabled(model.activities.isEmpty)
            }
        }
    }
}
