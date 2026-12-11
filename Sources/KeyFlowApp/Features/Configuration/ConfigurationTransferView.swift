import AppKit
import KeyFlowCore
import SwiftUI
import UniformTypeIdentifiers

/// Backups and Transfer: export settings to a file, import them on this or
/// another Mac, and restore an earlier copy.
struct ConfigurationTransferView: View {
    @EnvironmentObject private var model: AppModel
    @State private var exportSections = Set(ExportSection.allCases)
    @State private var importPlan: ImportPlan?
    @State private var importError: String?
    @State private var archives: [ConfigurationArchiveDescriptor] = []
    @State private var pendingRestore: ConfigurationArchiveDescriptor?

    var body: some View {
        SettingsPage("Backups and Transfer") {
            exportSection
            importSection
            ConfigurationArchiveList(
                archives: archives,
                onRestore: { pendingRestore = $0 },
                onReveal: reveal,
                onTrash: trash
            )
        }
        .task { await reloadArchives() }
        .sheet(item: Binding(get: { importPlan.map(ImportPlanSheetItem.init) }, set: { importPlan = $0?.plan })) {
            item in
            ImportPreviewSheet(plan: item.plan, canMerge: model.isConfigurationEditable) { mode in
                try await model.applyImport(item.plan, mode: mode)
                await reloadArchives()
            }
        }
        .confirmationDialog(
            "Restore this backup?",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            titleVisibility: .visible,
            presenting: pendingRestore
        ) { archive in
            Button("Restore") {
                Task {
                    await model.restoreConfigurationArchive(id: archive.id)
                    await reloadArchives()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your current settings are set aside next to the configuration file first, so you can go back.")
        }
    }

    private var exportSection: some View {
        SettingsSection("Export", footer: "The file contains the names, keys, and actions of what you export.") {
            ForEach(ExportSection.allCases) { section in
                SettingsToggleRow(
                    title: section.displayName,
                    isOn: Binding(
                        get: { exportSections.contains(section) },
                        set: { if $0 { exportSections.insert(section) } else { exportSections.remove(section) } }
                    )
                )
            }
            SettingsRow(
                "Export to a file",
                detail: "Calibration and your custom screenshot folder stay on this Mac."
            ) {
                Button("Export…", action: export)
                    .disabled(exportSections.isEmpty)
            }
        }
    }

    private var importSection: some View {
        SettingsSection(
            "Import",
            footer: "You'll see what changes before anything is applied. Nothing in the file runs while it is checked."
        ) {
            SettingsRow("Import from a file", detail: importError ?? "Choose a KeyFlow export.") {
                Button("Choose File…", action: chooseImportFile)
            }
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.title = "Export KeyFlow Settings"
        panel.nameFieldStringValue = ConfigurationExporter.suggestedFileName()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try model.exportConfiguration(sections: ExportSection.allCases.filter(exportSections.contains))
            try data.write(to: url, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            model.errorMessage = "Could not export your settings: \(error.localizedDescription)"
        }
    }

    private func chooseImportFile() {
        let panel = NSOpenPanel()
        panel.title = "Import KeyFlow Settings"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importError = nil
        Task {
            do {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard size <= ImportInputGuard.maximumBytes else { throw ConfigurationImportError.fileTooLarge }
                importPlan = try await model.planImport(try Data(contentsOf: url))
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    private func reloadArchives() async {
        archives = await model.configurationArchives()
    }

    private func reveal(_ archive: ConfigurationArchiveDescriptor) {
        Task {
            guard let url = await model.configurationArchiveURL(id: archive.id) else { return }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func trash(_ archive: ConfigurationArchiveDescriptor) {
        Task {
            await model.trashConfigurationArchive(id: archive.id)
            await reloadArchives()
        }
    }
}

/// Identifies a plan for `.sheet(item:)`.
private struct ImportPlanSheetItem: Identifiable {
    let id = UUID()
    let plan: ImportPlan
}
