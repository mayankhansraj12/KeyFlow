import KeyFlowCore
import SwiftUI

/// Explains loading, read-only and recovery states of the stored
/// configuration and offers the ways out of a failed load.
struct ConfigurationStatusBanner: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmsReset = false
    @State private var isWorking = false

    var body: some View {
        switch model.configurationStatus {
        case .loading:
            InlineBanner(tone: .info, title: "Loading configuration…", style: .window)
        case let .readOnly(reason):
            InlineBanner(tone: .critical, title: "Changes Aren't Being Saved", message: reason.message, style: .window)
            {
                actions(for: reason)
            }
        case .ready:
            if let notice = model.configurationNotice {
                InlineBanner(tone: .info, title: "Configuration Notice", message: notice, style: .window) {
                    Button("Dismiss") { model.configurationNotice = nil }
                }
            }
        }
    }

    @ViewBuilder
    private func actions(for reason: ConfigurationReadOnlyReason) -> some View {
        HStack {
            switch reason {
            case .changedByAnotherProcess:
                Button("Reload") { run { await model.reloadConfiguration() } }
            case .loadFailed:
                Button("Retry") { run { await model.reloadConfiguration() } }
                Button("Restore Newest Backup") { run { await model.restoreNewestConfigurationBackup() } }
                Button("Reset to Defaults…") { confirmsReset = true }
            }
        }
        .disabled(isWorking)
        .confirmationDialog(
            "Reset KeyFlow to default settings?",
            isPresented: $confirmsReset,
            titleVisibility: .visible
        ) {
            Button("Reset to Defaults", role: .destructive) {
                run { await model.resetConfigurationToDefaults() }
            }
        } message: {
            Text("The current configuration file is kept beside the new one, so it can still be recovered.")
        }
    }

    private func run(_ operation: @escaping @MainActor () async -> Void) {
        isWorking = true
        Task { @MainActor in
            await operation()
            isWorking = false
        }
    }
}
