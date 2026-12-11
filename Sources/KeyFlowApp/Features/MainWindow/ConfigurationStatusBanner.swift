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
            banner(systemImage: "hourglass", tint: .secondary) {
                Text("Loading configuration…")
            }
        case let .readOnly(reason):
            banner(systemImage: "exclamationmark.triangle.fill", tint: .orange) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(reason.message)
                        .fixedSize(horizontal: false, vertical: true)
                    actions(for: reason)
                }
            }
        case .ready:
            if let notice = model.configurationNotice {
                banner(systemImage: "info.circle.fill", tint: .accentColor) {
                    HStack(alignment: .top) {
                        Text(notice).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Dismiss") { model.configurationNotice = nil }
                    }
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

    private func banner(
        systemImage: String,
        tint: Color,
        @ViewBuilder content: () -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage).foregroundStyle(tint)
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08))
        .overlay(alignment: .bottom) { Divider() }
    }
}
