import KeyFlowCore
import SwiftUI

/// The Backups section: every backup and set-aside file with what it holds.
struct ConfigurationArchiveList: View {
    let archives: [ConfigurationArchiveDescriptor]
    let onRestore: (ConfigurationArchiveDescriptor) -> Void
    let onReveal: (ConfigurationArchiveDescriptor) -> Void
    let onTrash: (ConfigurationArchiveDescriptor) -> Void

    var body: some View {
        SettingsSection(
            "Backups",
            footer: "KeyFlow keeps up to ten recent backups and three from before each update. "
                + "Files set aside during a restore or reset are kept until you remove them."
        ) {
            if archives.isEmpty {
                SettingsRow("No backups yet", detail: "KeyFlow makes one the first time you change a setting.")
            } else {
                ForEach(archives) { archive in
                    SettingsRow(
                        ConfigurationArchivePresentation.title(for: archive),
                        detail: ConfigurationArchivePresentation.detail(for: archive)
                    ) {
                        HStack(spacing: KFSpacing.s) {
                            StatusBadge(
                                ConfigurationArchivePresentation.badge(for: archive.kind),
                                tone: archive.isDecodable ? .neutral : .caution
                            )
                            Menu("Actions") {
                                Button("Restore…") { onRestore(archive) }
                                    .disabled(!archive.isDecodable)
                                Button("Show in Finder") { onReveal(archive) }
                                if archive.isTrashable {
                                    Divider()
                                    Button("Move to Trash", role: .destructive) { onTrash(archive) }
                                }
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }
                    }
                }
            }
        }
    }
}

/// Words for archive rows, kept out of the view so they can be tested.
enum ConfigurationArchivePresentation {
    static func badge(for kind: ConfigurationArchiveDescriptor.Kind) -> String {
        switch kind {
        case .routine: "Backup"
        case .preMigration: "Before Update"
        case .corrupt: "Damaged"
        case .replaced: "Replaced"
        case .reset: "Before Reset"
        }
    }

    static func title(for archive: ConfigurationArchiveDescriptor) -> String {
        archive.date.formatted(date: .abbreviated, time: .shortened)
    }

    static func detail(for archive: ConfigurationArchiveDescriptor) -> String {
        guard archive.isDecodable else { return "This copy can't be read by this version of KeyFlow." }
        let shortcuts = archive.mappingCount.map { "\($0) shortcut\($0 == 1 ? "" : "s")" }
        let gestures = archive.customGestureCount.map { "\($0) custom gesture\($0 == 1 ? "" : "s")" }
        return [shortcuts, gestures].compactMap(\.self).joined(separator: ", ")
    }
}
