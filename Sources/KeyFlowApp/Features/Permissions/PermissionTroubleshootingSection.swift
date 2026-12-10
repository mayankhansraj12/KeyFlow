import SwiftUI

/// Collapsed help for when macOS still shows an old permission state: the raw
/// status, confirmed registration resets, and diagnostics.
struct PermissionTroubleshootingSection: View {
    @EnvironmentObject private var model: AppModel
    @State private var isExpanded = false
    @State private var pendingReset: PermissionItem.Kind?

    var body: some View {
        SettingsSection {
            DisclosureGroup("Troubleshooting", isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: KFSpacing.m) {
                    Text(
                        "Grant Access shows the macOS prompt first; if no prompt appears, choose it again to open "
                            + "System Settings and turn KeyFlow on there. Relaunch KeyFlow if macOS still shows the "
                            + "old state. A reset removes only KeyFlow's entry, so the current copy can be added again."
                    )
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    Text(PermissionPresentation.technicalSummary(for: model.permissionStatus))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    HStack(spacing: KFSpacing.s) {
                        Button("Reset Accessibility Entry…") { pendingReset = .accessibility }
                        Button("Reset Input Monitoring Entry…") { pendingReset = .inputMonitoring }
                        Button("Reset Screen Recording Entry…") { pendingReset = .screenRecording }
                    }
                    HStack(spacing: KFSpacing.s) {
                        Button("Show KeyFlow in Finder") { model.revealApplicationInFinder() }
                        Button("Export Diagnostics…") { model.exportDiagnostics() }
                    }
                }
                .padding(.top, KFSpacing.s)
            }
            .padding(KFLayout.rowPaddingH)
        }
        .confirmationDialog(
            "Reset KeyFlow's permission entry?",
            isPresented: Binding(get: { pendingReset != nil }, set: { if !$0 { pendingReset = nil } }),
            titleVisibility: .visible,
            presenting: pendingReset
        ) { kind in
            Button("Reset and Open System Settings", role: .destructive) { reset(kind) }
        } message: { _ in
            Text("macOS removes only KeyFlow's entry. You then turn KeyFlow on again in System Settings.")
        }
    }

    private func reset(_ kind: PermissionItem.Kind) {
        switch kind {
        case .accessibility: model.resetAccessibilityRegistration()
        case .inputMonitoring: model.resetInputMonitoringRegistration()
        case .screenRecording: model.resetScreenRecordingRegistration()
        }
    }
}
