import SwiftUI

/// Activity: the latest results of shortcuts and gestures, kept only in memory.
struct ActivityView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if model.activities.isEmpty {
                ContentUnavailableView(
                    "No Activity Yet",
                    systemImage: MainSection.activity.systemImage,
                    description: Text("Shortcuts and gestures you use appear here.")
                )
                .navigationTitle("Activity")
            } else {
                SettingsPage(
                    "Activity",
                    intro: "The latest 100 results are kept in memory and never written to disk."
                ) {
                    SettingsSection {
                        ForEach(model.activities) { ActivityRow(record: $0) }
                    }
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
