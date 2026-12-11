import KeyFlowCore
import SwiftUI

/// What an import would change, with Merge or Replace and a final confirmation.
struct ImportPreviewSheet: View {
    let plan: ImportPlan
    let canMerge: Bool
    let onApply: (ImportMode) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mode: ImportMode = .merge
    @State private var isApplying = false
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: KFLayout.sectionSpacing) {
                    header
                    totals
                    modePicker
                    items
                    warnings
                    if let failure {
                        InlineBanner(tone: .critical, title: "Couldn't import", message: failure)
                    }
                }
                .padding(KFSpacing.xl)
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(mode == .merge ? "Add to My Settings" : "Replace Settings") { apply() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isApplying || (mode == .merge && !canMerge))
            }
            .padding(KFSpacing.l)
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 440, idealHeight: 560)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: KFSpacing.xs) {
            Text("Import Settings").font(.kfCardTitle)
            Text(
                "Exported from KeyFlow \(plan.appVersion) on "
                    + plan.exportedAt.formatted(date: .abbreviated, time: .shortened) + ". Contains: "
                    + plan.sections.map(\.displayName).joined(separator: ", ") + "."
            )
            .font(.kfRowDetail)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var totals: some View {
        HStack(spacing: KFSpacing.s) {
            MetricTile(value: "\(plan.count(.new))", label: "New")
            MetricTile(value: "\(plan.count(.conflictingTrigger))", label: "Same keys")
            MetricTile(value: "\(plan.count(.identical))", label: "Already here")
            MetricTile(value: "\(plan.count(.unsupported))", label: "Can't import")
        }
    }

    private var modePicker: some View {
        SettingsSection(footer: modeExplanation) {
            SettingsRow("How to import") {
                Picker("How to import", selection: $mode) {
                    Text("Merge").tag(ImportMode.merge)
                    Text("Replace").tag(ImportMode.replace)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: KFLayout.segmentedMaxWidth)
            }
        }
    }

    private var modeExplanation: String {
        switch mode {
        case .merge:
            "New shortcuts and custom gestures are added turned off, and custom gestures need a Test Lab pass on "
                + "this Mac. Everything else stays as it is."
        case .replace:
            "The sections in the file replace yours. KeyFlow backs up your current settings first. "
                + "Calibration and your screenshot folder are kept."
        }
    }

    @ViewBuilder
    private var items: some View {
        let all = plan.mappingItems + plan.gestureItems
        if !all.isEmpty {
            SettingsSection("Items") {
                ForEach(all) { item in
                    SettingsRow(item.name.isEmpty ? "Untitled" : item.name) {
                        StatusBadge(
                            ImportPresentation.badge(item.disposition), tone: ImportPresentation.tone(item.disposition))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var warnings: some View {
        if !plan.warnings.isEmpty {
            InlineBanner(
                tone: .caution,
                title: "Check before turning these on",
                message: plan.warnings.map(ImportPresentation.text).joined(separator: "\n")
            )
        }
    }

    private func apply() {
        isApplying = true
        failure = nil
        Task {
            do {
                try await onApply(mode)
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
            isApplying = false
        }
    }
}

/// Words and tones for import previews.
enum ImportPresentation {
    static func badge(_ disposition: ImportDisposition) -> String {
        switch disposition {
        case .new: "New"
        case .identical: "Already Here"
        case .conflictingTrigger: "Same Keys"
        case .unsupported: "Can't Import"
        }
    }

    static func tone(_ disposition: ImportDisposition) -> KFStatusTone {
        switch disposition {
        case .new: .positive
        case .identical: .neutral
        case .conflictingTrigger, .unsupported: .caution
        }
    }

    static func text(_ warning: ImportWarning) -> String {
        switch warning {
        case let .applicationPath(path): "Opens an app by path, which may not exist on this Mac: \(path)"
        case let .filePath(path): "Opens a file or folder that may not exist on this Mac: \(path)"
        case let .gestureLimit(limit): "Only \(limit) custom gestures fit; the rest are left out."
        }
    }
}
